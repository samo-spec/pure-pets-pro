//
//  PPProviderSubscriptionManagmetVC.m
//  PurePetsPro
//
//  Hosts the owned subscription inventory or an explicitly selected agreement.
//  UIKit owns profile navigation; the manager preserves server-owned requests.
//

#import "PPProviderSubscriptionManagmetVC.h"
#import "PPBecomeProviderBottomSheetViewController.h"
#import "PPDesignTokens.h"
#import "Language.h"
#import "PPAlertHelper.h"
#import "PurePetsPro-Swift.h"
#import "PPProviderApplicationStatusViewController.h"
#import "PPDeliveryCompanyService.h"
#import "PPFirebaseCompat.h"
#import "UserManager.h"
#import "UserModel.h"
#import "SceneDelegate.h"

@interface PPProviderSubscriptionManagmetVC () <PPBecomeProviderBottomSheetViewControllerDelegate>
@property (nonatomic, strong) PPProviderSubscriptionStudioHostingController *hostingController;
@property (nonatomic, copy) NSString *actorUID;
@end

@implementation PPProviderSubscriptionManagmetVC

#pragma mark - Lifecycle

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor ppBackground];
    self.view.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    self.actorUID = [PPProSessionCoordinator.shared activeUID] ?: @"";

    __weak typeof(self) weakSelf = self;
    self.hostingController = [[PPProviderSubscriptionStudioHostingController alloc]
                              initOnUpgradePlan:^(PPProviderType type) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf pp_presentBecomeProviderForUpgradeWithType:type];
    } onClose:^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        if (strongSelf.navigationController && strongSelf.navigationController.viewControllers.firstObject != strongSelf) {
            [strongSelf.navigationController popViewControllerAnimated:YES];
        } else {
            [strongSelf dismissViewControllerAnimated:YES completion:nil];
        }
    }];

    self.hostingController.selectedSubscriptionProfileID = self.selectedSubscriptionProfileID;
    self.hostingController.opensAccounting = self.opensAccounting;
    self.hostingController.accountingOrderID = self.accountingOrderID;
    self.hostingController.showsPayoutsFirst = self.showsPayoutsFirst;
    UserModel *user = [UserManager shared].currentUser;
    self.hostingController.workforceOnly = [user.uid isEqualToString:self.actorUID] && [user.accountType isEqualToString:@"staff"];
    self.hostingController.onSelectSubscription = ^(NSString *profileID) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || ![self.actorUID isEqualToString:[PPProSessionCoordinator.shared activeUID]] || !profileID.length) return;
        PPProviderSubscriptionManagmetVC *detail = [[PPProviderSubscriptionManagmetVC alloc] init];
        detail.selectedSubscriptionProfileID = profileID;
        detail.suppressAutoDashboardTransition = YES;
        detail.prefersAutoPresentBecomeProvider = NO;
        [self.navigationController pushViewController:detail animated:YES];
    };
    self.hostingController.onApplications = ^(BOOL addFeature) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || ![self.actorUID isEqualToString:[PPProSessionCoordinator.shared activeUID]]) return;
        SceneDelegate *scene = (SceneDelegate *)self.view.window.windowScene.delegate;
        if ([scene isKindOfClass:SceneDelegate.class]) [scene cancelPendingProAccessRouting];
        PPProviderApplicationStatusViewController *controller = [[PPProviderApplicationStatusViewController alloc] init];
        controller.prefersAutoPresentBecomeProvider = addFeature;
        controller.suppressAutoDashboardTransition = YES;
        [self.navigationController pushViewController:controller animated:YES];
    };
    self.hostingController.onMarketplaceSetup = ^(NSString *profileID) {
        __strong typeof(weakSelf) self = weakSelf;
        NSString *uid = PPProSessionCoordinator.shared.activeUID;
        if (!self || !uid.length || ![uid isEqualToString:self.actorUID] ||
            ![profileID isEqualToString:self.selectedSubscriptionProfileID] ||
            ![profileID isEqualToString:[uid stringByAppendingString:@"_marketplace"]] ||
            PPProSessionCoordinator.shared.requiresTransitionRecovery ||
            self.navigationController.topViewController != self || self.presentedViewController) return;
        SceneDelegate *scene = (SceneDelegate *)self.view.window.windowScene.delegate;
        if ([scene isKindOfClass:SceneDelegate.class]) [scene cancelPendingProAccessRouting];
        PPProviderApplicationStatusViewController *status = [PPProviderApplicationStatusViewController new];
        status.focusedApplicationID = profileID;
        status.prefersAutoPresentBecomeProvider = NO;
        status.suppressAutoDashboardTransition = YES;
        [self.navigationController pushViewController:status animated:!UIAccessibilityIsReduceMotionEnabled()];
    };
    self.hostingController.onMessage = ^(NSString *title, NSString *body) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || ![self.actorUID isEqualToString:[PPProSessionCoordinator.shared activeUID]]) return;
        [PPAlertHelper showInfoIn:self title:title subtitle:body];
    };
    self.hostingController.view.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];

    [self addChildViewController:self.hostingController];
    self.hostingController.view.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.hostingController.view];

    [NSLayoutConstraint activateConstraints:@[
        [self.hostingController.view.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.hostingController.view.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.hostingController.view.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.hostingController.view.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];

    [self.hostingController didMoveToParentViewController:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:YES animated:animated];
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleDefault;
}

#pragma mark - Plan Upgrade Presentation

- (void)pp_presentBecomeProviderForUpgradeWithType:(PPProviderType)type {
    // The application endpoint creates new provider tracks; it cannot change
    // an existing paid term. Do not submit a duplicate application as an upgrade.
    [PPAlertHelper showInfoIn:self title:kLang(@"ProSubscription_ChangesTitle")
                    subtitle:kLang(@"ProSubscription_ChangesBody")];
}

#pragma mark - PPBecomeProviderBottomSheetViewControllerDelegate

- (void)becomeProviderBottomSheetDidSubmitApplication:(PPBecomeProviderBottomSheetViewController *)controller {
    // State updates automatically via Firestore snapshot listener
}

@end
