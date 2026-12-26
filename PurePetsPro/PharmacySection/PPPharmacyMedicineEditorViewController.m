#import "PPPharmacyMedicineEditorViewController.h"
#import "PPVetManager.h"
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
        _medicine = medicine ? [medicine copy] : [PPVetMedicineModel pharmacyDraft];
        _completion = [completion copy];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.ppBackground;
    self.view.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    if (!self.medicine.pharmacyScopeIsCurrent) return;
    self.editorState = [PPPharmacyEditorState new];
    __weak typeof(self) ws = self;
    UIViewController *host = [PPPharmacyMedicineStudioHostingBridge makeViewControllerWithMedicine:self.medicine
        state:self.editorState onSave:^(PPVetMedicineModel *draft, UIImage *image) {
            [ws saveDraft:draft image:image];
        } onDismiss:^{
            [ws pp_performBackNavigation];
        } onOpenVariantStudio:^(PPVetMedicineModel *item) {
            [ws pp_openVariantStudioForMedicine:item];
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
    if (!self.medicine.pharmacyScopeIsCurrent) [self pp_performBackNavigation];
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
        [self.editorState failWithMessage:kLang(@"Rx_ScopeChanged")];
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
                [self.editorState failWithMessage:kLang(@"Rx_ScopeChanged")];
                return;
            }
            if (error) {
                [self.editorState failWithMessage:error.localizedDescription ?: kLang(@"ProInventory_SaveFailed")];
                return;
            }
            if (self.completion) self.completion(draft, image);
            if (self.navigationController.topViewController == self || !self.navigationController) {
                [self pp_performBackNavigation];
                [PPHUD showSuccess:adding ? kLang(@"Pharmacy_Added_Success") : kLang(@"Pharmacy_Updated_Success") subtitle:nil];
            }
        });
    };
    if (adding) [PPVetManager.sharedManager addMedicine:draft image:image completion:finish];
    else [PPVetManager.sharedManager updateMedicine:draft image:image completion:finish];
}

- (void)pp_openVariantStudioForMedicine:(PPVetMedicineModel *)med {
    if (self.saving || med != self.medicine || !med.medicineID.length || !med.pharmacyScopeIsCurrent) {
        [self.editorState failWithMessage:kLang(@"Rx_ScopeChanged")];
        return;
    }
    PPAccessoryVariantStudioHostController *host = [[PPAccessoryVariantStudioHostController alloc] initWithAccessory:med.asPetAccessory];
    __weak typeof(self) ws = self;
    host.onSaved = ^(PetAccessory *saved) {
        __strong typeof(ws) self = ws;
        if (!self || !med.pharmacyScopeIsCurrent || ![med.medicineID isEqualToString:saved.accessoryID] ||
            ![saved.ownerID isEqualToString:med.userId]) return;
        [med applyVariantAccessory:saved];
        [self.editorState variantChanged];
        if (self.completion) self.completion([med copy], nil);
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:host];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    nav.sheetPresentationController.detents = @[UISheetPresentationControllerDetent.largeDetent];
    nav.sheetPresentationController.prefersGrabberVisible = YES;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)pp_performBackNavigation {
    if (self.saving) return;
    if (self.navigationController.viewControllers.count > 1 && self.navigationController.topViewController == self) {
        [self.navigationController popViewControllerAnimated:YES];
    } else if (self.presentingViewController || self.navigationController.presentingViewController) {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}
@end
