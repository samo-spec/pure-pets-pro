#import "PPPharmacyMedicineEditorViewController.h"
#import "PPVetManager.h"
#import "PPPharmacyMedicinesViewController.h"
#import "Language.h"
#import "PPDesignTokens.h"
#import "PPHUD.h"
#import "PPAlertHelper.h"
#import "PurePetsPro-Swift.h"
#import "PetAccessory.h"

@interface PPPharmacyMedicineEditorViewController ()
@property (nonatomic, strong) PPVetMedicineModel *medicine;
@property (nonatomic, copy) PPPharmacyMedicineEditorCompletion completion;
@property (nonatomic, strong) PPPharmacyEditorState *editorState;
@property (nonatomic) BOOL saving;
@property (nonatomic) BOOL wasSwipeEnabled;
@property (nonatomic) BOOL wasNavigationHidden;
@end

@implementation PPPharmacyMedicineEditorViewController

- (instancetype)initWithMedicine:(PPVetMedicineModel *)medicine completion:(PPPharmacyMedicineEditorCompletion)completion {
    if ((self = [super init])) {
        // Seed the model's shared upload cache before the first save attempt.
        _medicine = [(medicine ?: [PPVetMedicineModel pharmacyDraft]) copy];
        _completion = [completion copy];
    }
    return self;
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleDefault;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.ppBackground;
    self.view.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    if (!self.medicine) return;
    self.editorState = [PPPharmacyEditorState new];
    self.editorState.branchDisplayName = self.branchDisplayName ?: @"";
    if (!self.medicine.pharmacyScopeIsCurrent) [self.editorState scopeChanged];
    __weak typeof(self) ws = self;
    self.editorState.openLots = ^{
        __strong typeof(ws) self = ws;
        if (!self || self.saving || self.presentedViewController || !self.medicine.medicineID.length) return;
        if (!self.medicine.pharmacyScopeIsCurrent) {
            [self.editorState scopeChanged];
            return;
        }
        if (self.onOpenLots) self.onOpenLots(self, self.medicine);
    };
    UIViewController *host = [PPPharmacyMedicineStudioHostingBridge makeViewControllerWithMedicine:self.medicine
        state:self.editorState onSave:^(PPVetMedicineModel *draft, UIImage *image) {
            [ws saveDraft:draft image:image];
        } onDismiss:^{
            [ws pp_performBackNavigation];
        } onVariantCommit:^(PetAccessory *saved) {
            __strong typeof(ws) self = ws;
            [self pp_acceptVariant:saved forMedicine:self.medicine afterSave:NO];
        }];
    [self addChildViewController:host];
    host.view.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:host.view];
    [NSLayoutConstraint activateConstraints:@[
        [host.view.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [host.view.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [host.view.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [host.view.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];
    [host didMoveToParentViewController:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.wasNavigationHidden = self.navigationController.navigationBarHidden;
    self.wasSwipeEnabled = self.navigationController.interactivePopGestureRecognizer.enabled;
    [self.navigationController setNavigationBarHidden:YES animated:animated];
    self.navigationController.interactivePopGestureRecognizer.enabled = NO;
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (!self.medicine) [self pp_performBackNavigation];
    else if (!self.medicine.pharmacyScopeIsCurrent) [self.editorState scopeChanged];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    self.navigationController.interactivePopGestureRecognizer.enabled = self.wasSwipeEnabled;
    [self.navigationController setNavigationBarHidden:self.wasNavigationHidden animated:animated];
}

- (void)saveDraft:(PPVetMedicineModel *)draft image:(UIImage *)image {
    if (self.saving) return;
    if (!self.medicine.pharmacyScopeIsCurrent || !draft.pharmacyScopeIsCurrent ||
        ![self.medicine.medicineID isEqualToString:draft.medicineID]) {
        [self.editorState scopeChanged];
        return;
    }
    self.saving = YES;
    BOOL adding = !draft.medicineID.length;
    __weak typeof(self) ws = self;
    PPVetVoidBlock finish = ^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(ws) self = ws;
            if (!self) return;
            self.saving = NO;
            if (!draft.pharmacyScopeIsCurrent) {
                [self.editorState scopeChanged];
                return;
            }
            if (error) {
                // Only the manager's photo failure offers image recovery. Never classify an
                // ambiguous write result or a changed account as a failed upload.
                NSString *guidance = error.userInfo[NSLocalizedRecoverySuggestionErrorKey];
                if (image && [error.domain isEqualToString:@"pp.vet.manager"] && error.code == 409 &&
                    [guidance isKindOfClass:NSString.class] && guidance.length) {
                    [self.editorState photoUploadFailedWithMessage:guidance];
                } else {
                    [self.editorState failWithMessage:error.localizedDescription ?: kLang(@"ProInventory_SaveFailed")];
                }
                return;
            }
            if (self.completion) self.completion(draft, image);
            if (self.navigationController.topViewController == self || !self.navigationController) {
                if (self.editorState.variantsAfterSave && draft.medicineID.length &&
                    !draft.isDisabled && PPAccessoryVariantService.shared.canManageVariants && !self.presentedViewController) {
                    // A new medicine receives its ID and revision only after the manager confirms the write.
                    self.medicine = draft;
                    [self pp_openVariantStudioForMedicine:draft afterSave:YES];
                    return;
                }
                // Finish the saved editor first so closing Lots cannot return to a submitted draft.
                UINavigationController *navigation = self.navigationController;
                BOOL openLots = self.editorState.lotsAfterSave && draft.medicineID.length &&
                    self.onOpenLots && navigation.viewControllers.count > 1;
                [self pp_performBackNavigation];
                if (openLots) {
                    void (^present)(UIViewController *, PPVetMedicineModel *) = self.onOpenLots;
                    __weak UIViewController *owner = navigation.topViewController;
                    void (^showLots)(void) = ^{
                        UIViewController *target = owner;
                        if (target && target.navigationController.topViewController == target &&
                            target.viewIfLoaded.window && draft.pharmacyScopeIsCurrent) present(target, draft);
                    };
                    if (![navigation.transitionCoordinator animateAlongsideTransition:nil
                        completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
                            if (!context.isCancelled) showLots();
                        }]) dispatch_async(dispatch_get_main_queue(), showLots);
                }
                if (self.onConfirmedSave) self.onConfirmedSave(draft);
                else [PPHUD showSuccess:adding ? kLang(@"Pharmacy_Added_Success") : kLang(@"Pharmacy_Updated_Success") subtitle:nil];
            }
        });
    };
    if (adding) [PPVetManager.sharedManager addMedicine:draft image:image completion:finish];
    else [PPVetManager.sharedManager updateMedicine:draft image:image completion:finish];
}

- (void)pp_acceptVariant:(PetAccessory *)saved forMedicine:(PPVetMedicineModel *)med afterSave:(BOOL)afterSave {
    if (med != self.medicine || !med.pharmacyScopeIsCurrent || ![med.medicineID isEqualToString:saved.accessoryID] ||
        ![saved.ownerID isEqualToString:med.userId] || ![saved.branchID isEqualToString:med.inventoryBranch] ||
        saved.revision < med.revision || med.isDisabled) return;
    [med applyVariantAccessory:saved];
    if (med.usesBranchStock && !med.usesTrackedStock && saved.quantity >= 0 && saved.quantity <= 9007199254740991LL) {
        med.stockQuantity = saved.quantity;
        med.isAvailable = saved.quantity > 0 && med.isPublished && !med.isDisabled && !med.stockPaused;
    }
    if (!afterSave) [self.editorState variantChanged];
    if (self.completion) self.completion([med copy], nil);
}

- (void)pp_openVariantStudioForMedicine:(PPVetMedicineModel *)med afterSave:(BOOL)afterSave {
    if (self.saving || med != self.medicine || !med.medicineID.length || !med.pharmacyScopeIsCurrent) {
        [self.editorState scopeChanged];
        return;
    }
    if (self.presentedViewController || !PPAccessoryVariantService.shared.canManageVariants || med.isDisabled) return;
    PPAccessoryVariantStudioHostController *host = [[PPAccessoryVariantStudioHostController alloc] initWithAccessory:med.asPetAccessory];
    host.pharmacyPresentation = YES;
    host.pharmacyBranchDisplayName = self.branchDisplayName;
    __weak typeof(self) ws = self;
    host.onInventoryReloadRequired = ^{
        if (med.pharmacyScopeIsCurrent && !afterSave) [ws.editorState failWithMessage:kLang(@"Rx_BalanceChanged")];
    };
    host.onSaved = ^(PetAccessory *saved) {
        [ws pp_acceptVariant:saved forMedicine:med afterSave:afterSave];
    };
    if (afterSave) {
        host.onStudioClosed = ^{
            __strong typeof(ws) self = ws;
            if (!self || (self.navigationController && self.navigationController.topViewController != self)) return;
            [self pp_performBackNavigation];
            if (med.pharmacyScopeIsCurrent && self.onConfirmedSave) self.onConfirmedSave(med);
            else if (med.pharmacyScopeIsCurrent) [PPHUD showSuccess:kLang(@"Pharmacy_Updated_Success") subtitle:nil];
        };
    }
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:host];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    nav.sheetPresentationController.detents = @[UISheetPresentationControllerDetent.largeDetent];
    nav.sheetPresentationController.prefersGrabberVisible = YES;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)pp_performBackNavigation {
    if (self.saving) return;
    if (self.navigationController.viewControllers.count > 1 && self.navigationController.topViewController == self) {
        if (!self.medicine.pharmacyScopeIsCurrent) {
            for (UIViewController *controller in self.navigationController.viewControllers.reverseObjectEnumerator) {
                if ([controller isKindOfClass:PPPharmacyMedicinesViewController.class]) {
                    [self.navigationController popToViewController:controller animated:YES];
                    return;
                }
            }
        }
        [self.navigationController popViewControllerAnimated:YES];
    } else if (self.presentingViewController || self.navigationController.presentingViewController) {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}
@end
