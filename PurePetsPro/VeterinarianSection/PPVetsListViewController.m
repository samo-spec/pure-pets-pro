//
//  PPVetsListViewController.m
//  PurePetsPro
//
//  RUNA OMEGA Reinvention — Hosts the unified SwiftUI Living Clinical Roster
//  while preserving 100% of navigation contracts, permissions, and iPad key commands.
//

#import "PPVetsListViewController.h"
#import "PPVetModel.h"
#import "PPAddEditVetViewController.h"
#import "PPVetDetailViewController.h"
#import "PPProviderSubscriptionManagmetVC.h"
#import "PPProSessionCoordinator.h"
#import "PPDesignTokens.h"
#import "PurePetsPro-Swift.h"

@interface PPVetsListViewController ()
@property (nonatomic, strong) PPVetsRosterHostingController *hostingController;
@end

@implementation PPVetsListViewController

- (BOOL)pp_canCreateVetProfiles {
    UserModel *user = UsrMgr.currentUser;
    return user.canVetFeature && user.canPostVetProfilePermission;
}

- (BOOL)pp_canEditVetProfiles {
    UserModel *user = UsrMgr.currentUser;
    return user.canVetFeature && user.canEditVetInfoPermission;
}

- (BOOL)pp_canManageVetWorkspace {
    UserModel *user = UsrMgr.currentUser;
    return user.canVetFeature && user.canManageVetPermission;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor ppBackground];
    self.view.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;

    __weak typeof(self) weakSelf = self;
    self.hostingController = [[PPVetsRosterHostingController alloc]
        initWithOnBack:^{
            if (weakSelf.navigationController) {
                [weakSelf.navigationController popViewControllerAnimated:YES];
            } else {
                [weakSelf dismissViewControllerAnimated:YES completion:nil];
            }
        }
        onAddVet:^{
            [weakSelf addVetTapped];
        }
        onOpenDetail:^(PPVetModel *vet) {
            if (!vet) return;
            PPVetDetailViewController *vc = [[PPVetDetailViewController alloc] initWithVet:vet];
            [weakSelf.navigationController pushViewController:vc animated:YES];
        }
        onEditVet:^(PPVetModel *vet) {
            if (!vet || ![weakSelf pp_canEditVetProfiles]) return;
            PPAddEditVetViewController *vc = [[PPAddEditVetViewController alloc] initWithVet:vet];
            [weakSelf.navigationController pushViewController:vc animated:YES];
        }
        onManageSubscription:^(PPVetModel *vet) {
            [weakSelf manageSubscriptionForVet:vet];
        }];
    self.hostingController.view.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage;

    [self addChildViewController:self.hostingController];
    self.hostingController.view.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.hostingController.view];

    [NSLayoutConstraint activateConstraints:@[
        [self.hostingController.view.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.hostingController.view.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.hostingController.view.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.hostingController.view.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];

    [self.hostingController didMoveToParentViewController:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:YES animated:animated];
}

- (void)addVetTapped {
    if (![self pp_canCreateVetProfiles]) {
        [PPHUD showError:kLang(@"Error") subtitle:kLang(@"StatusNoAccess")];
        return;
    }
    PPAddEditVetViewController *vc = [[PPAddEditVetViewController alloc] initWithVet:nil];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)manageSubscriptionForVet:(PPVetModel *)vet {
    if (!vet || ![self pp_canManageVetWorkspace]) return;
    NSString *uid = PPProSessionCoordinator.shared.activeUID;
    if (!uid.length || ![uid isEqualToString:vet.userID] || PPProSessionCoordinator.shared.isSuspendedOrLocked ||
        PPProSessionCoordinator.shared.isTransitionInProgress) return;
    PPProviderSubscriptionManagmetVC *vc = [[PPProviderSubscriptionManagmetVC alloc] init];
    vc.selectedSubscriptionProfileID = [uid stringByAppendingString:@"_vet"];
    vc.suppressAutoDashboardTransition = YES;
    [self.navigationController pushViewController:vc animated:YES];
}

#pragma mark - iPad Hardware Key Commands

- (BOOL)canBecomeFirstResponder {
    return YES;
}

- (NSArray<UIKeyCommand *> *)keyCommands {
    if (UI_USER_INTERFACE_IDIOM() != UIUserInterfaceIdiomPad) {
        return nil;
    }
    return @[
        [UIKeyCommand keyCommandWithInput:@"n"
                            modifierFlags:UIKeyModifierCommand
                                   action:@selector(addVetTapped)
                     discoverabilityTitle:[Language isRTL] ? @"إضافة طبيب بيطري" : @"Add Veterinarian"],
        [UIKeyCommand keyCommandWithInput:@"r"
                            modifierFlags:UIKeyModifierCommand
                                   action:@selector(onRefresh)
                     discoverabilityTitle:[Language isRTL] ? @"تحديث القائمة" : @"Refresh List"],
        [UIKeyCommand keyCommandWithInput:@"f"
                            modifierFlags:UIKeyModifierCommand
                                   action:@selector(focusSearchField)
                     discoverabilityTitle:[Language isRTL] ? @"بحث في الأطباء" : @"Search Vets"],
        [UIKeyCommand keyCommandWithInput:UIKeyInputUpArrow
                            modifierFlags:0
                                   action:@selector(selectPreviousVet)
                     discoverabilityTitle:[Language isRTL] ? @"الطبيب السابق" : @"Previous Vet"],
        [UIKeyCommand keyCommandWithInput:UIKeyInputDownArrow
                            modifierFlags:0
                                   action:@selector(selectNextVet)
                     discoverabilityTitle:[Language isRTL] ? @"الطبيب التالي" : @"Next Vet"],
        [UIKeyCommand keyCommandWithInput:UIKeyInputEscape
                            modifierFlags:0
                                   action:@selector(handleEscapeKey)
                     discoverabilityTitle:[Language isRTL] ? @"رجوع" : @"Back"]
    ];
}

- (void)onRefresh {
    [self.hostingController refreshRoster];
}

- (void)focusSearchField {
    [self.hostingController focusSearch];
}

- (void)selectPreviousVet {
    [self.hostingController selectPreviousVet];
}

- (void)selectNextVet {
    [self.hostingController selectNextVet];
}

- (void)handleEscapeKey {
    [self.navigationController popViewControllerAnimated:YES];
}

@end
