//
//  PPProviderApplicationStatusViewController.m
//  PurePetsPro
//
//  Owns partner application navigation and typed correction presentation.

#import "PPProviderApplicationStatusViewController.h"
#import "PPBecomeProviderBottomSheetViewController.h"
#import "AdminDashboardViewController.h"
#import "PPDesignTokens.h"
#import "Language.h"
#import "PurePetsPro-Swift.h"
#import "PPFirebaseCompat.h"
#import "PPAlertHelper.h"
#import "SceneDelegate.h"
#import "PPDeliveryCompanyService.h"
#import "UserManager.h"

@interface PPProviderApplicationStatusViewController () <PPBecomeProviderBottomSheetViewControllerDelegate>
@property (nonatomic, strong) PPProviderApplicationStatusStudioHostingController *hostingController;
@property (nonatomic, strong) id<FIRListenerRegistration> applicationIntentListener;
@property (nonatomic, assign) NSUInteger applicationIntentGeneration;
@property (nonatomic, assign) BOOL isResolvingApplicationIntent;
@property (nonatomic, copy) NSString *actorUID;
@property (nonatomic, assign) BOOL isClosingStatus;
@end

@implementation PPProviderApplicationStatusViewController

#pragma mark - Lifecycle

- (void)viewDidLoad {
    [super viewDidLoad];
    self.actorUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    self.view.backgroundColor = [UIColor ppBackground];
    self.view.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];

    __weak typeof(self) weakSelf = self;
    self.hostingController = [[PPProviderApplicationStatusStudioHostingController alloc]
                              initOnPresentApply:^(PPProviderType type) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf pp_presentBecomeProviderWithType:type];
    } onTransitionToDashboard:^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf pp_openWorkspaceExplicitly];
    } onClose:^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf pp_closeStatusExplicitly];
    }];

    self.hostingController.focusedApplicationID = self.focusedApplicationID;
    if ([self pp_marketplaceDashboard]) {
        self.hostingController.onRefreshMarketplace = ^(NSString *uid) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (![strongSelf pp_matchesMarketplaceActor:uid]) return;
            [[strongSelf pp_marketplaceDashboard] refreshMarketplaceAccessForOwnerUID:uid];
        };
        self.hostingController.onOpenMarketplace = ^BOOL(NSString *uid) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (![strongSelf pp_matchesMarketplaceActor:uid] || strongSelf.presentedViewController ||
                strongSelf.isResolvingApplicationIntent || !strongSelf.viewIfLoaded.window) return NO;
            return [[strongSelf pp_marketplaceDashboard] openMarketplaceInventoryForOwnerUID:uid fromController:strongSelf];
        };
    }
    self.hostingController.allowsAutomaticDashboardTransition = !self.suppressAutoDashboardTransition && !self.prefersAutoPresentBecomeProvider;
    self.hostingController.onAutomaticDashboardTransition = ^{
        __strong typeof(weakSelf) self = weakSelf;
        [self pp_transitionToDashboard];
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

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.prefersAutoPresentBecomeProvider) {
        self.prefersAutoPresentBecomeProvider = NO;
        [self pp_presentBecomeProviderWithType:PPProviderTypeUnspecified];
    }
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [self pp_cancelApplicationIntent];
}

- (void)pp_cancelApplicationIntent {
    self.applicationIntentGeneration += 1;
    [self.applicationIntentListener remove];
    self.applicationIntentListener = nil;
    if (self.isResolvingApplicationIntent) [PPHUD dismiss];
    self.isResolvingApplicationIntent = NO;
}

- (void)dealloc {
    [self.applicationIntentListener remove];
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleDefault;
}

#pragma mark - Transitions & Navigation

- (void)pp_presentBecomeProviderWithType:(PPProviderType)type {
    NSString *uid = [PPProSessionCoordinator.shared activeUID] ?: @"";
    if (!uid.length || ![uid isEqualToString:self.actorUID] || self.isResolvingApplicationIntent || self.presentedViewController) return;
    SceneDelegate *sceneDelegate = (SceneDelegate *)self.view.window.windowScene.delegate;
    if ([sceneDelegate isKindOfClass:SceneDelegate.class]) [sceneDelegate cancelPendingProAccessRouting];
    self.isResolvingApplicationIntent = YES;
    NSUInteger generation = ++self.applicationIntentGeneration;
    [PPHUD showIndeterminateIn:self.view title:kLang(@"Please wait") subtitle:kLang(@"ProSubscription_Loading")];
    __weak typeof(self) weakSelf = self;
    // A staged login checks membership without populating the active session.
    // Resolve both sources before freezing the activity list for this sheet.
    NSUInteger sessionGeneration = PPProSessionCoordinator.shared.sessionGeneration;
    __block BOOL checkingOrganization = type == PPProviderTypeOrganization || type == PPProviderTypeUnspecified;
    __block PPProviderOnboardingState *latestState = nil;
    void (^resolveIntent)(NSError *) = ^(NSError *error) {
        // The asynchronous hop also lets the returned registration be assigned
        // before a synchronous/cached callback attempts to remove it.
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self || generation != self.applicationIntentGeneration) return;
            PPProviderOnboardingState *state = latestState;
            if (sessionGeneration != PPProSessionCoordinator.shared.sessionGeneration ||
                ![PPProSessionCoordinator.shared.activeUID isEqualToString:uid] ||
                ![PPProSessionCoordinator.shared.currentUser.uid isEqualToString:uid] || !self.view.window ||
                (state && ![state.uid isEqualToString:uid])) {
                [self pp_cancelApplicationIntent];
                return;
            }
            if (!error && !state.initialDataAuthoritative) return;
            if (!error && !state.isBlocked && checkingOrganization) return;
            [self pp_cancelApplicationIntent];
            if (error) {
                [PPAlertHelper showErrorIn:self title:kLang(@"ProviderHeroErrorBadge") subtitle:kLang(@"ProSubscription_LoadFailed")];
                return;
            }
            if (state.isBlocked || state.eligibleProviderTypes.count == 0) {
                [PPAlertHelper showInfoIn:self title:kLang(@"ProSubscription_Title")
                                subtitle:kLang(state.isBlocked ? @"ProviderSubscriptionCardBlockedSubtitle" : @"ProSubscription_NoFeaturesAvailable")];
                return;
            }
            NSArray<NSNumber *> *eligibleTypes = state.eligibleProviderTypes;
            if (type != PPProviderTypeUnspecified && ![eligibleTypes containsObject:@(type)]) {
                [PPAlertHelper showInfoIn:self title:kLang(@"ProSubscription_Title")
                                subtitle:kLang(@"ProSubscription_NoFeaturesAvailable")];
                return;
            }
            // A typed application or correction must stay on the requested track.
            if (type != PPProviderTypeUnspecified) {
                eligibleTypes = @[@(type)];
            }
            PPProviderType preferredType = type == PPProviderTypeUnspecified ? eligibleTypes.firstObject.integerValue : type;
            PPBecomeProviderBottomSheetViewController *sheet = [[PPBecomeProviderBottomSheetViewController alloc]
                                                                initWithState:state
                                                                eligibleProviderTypes:eligibleTypes
                                                                preferredProviderType:preferredType];
            sheet.delegate = self;
            [self presentViewController:sheet animated:YES completion:nil];
        });
    };
    self.applicationIntentListener = [[PPProviderApplicationManager shared] observeProviderStateForCurrentUser:^(PPProviderOnboardingState *state, NSError *error) {
        latestState = state;
        resolveIntent(error);
    }];
    if (checkingOrganization) {
        [PPProviderApplicationManager organizationAccessWithCompletion:^(__unused NSDictionary *access, NSError *error) {
            checkingOrganization = NO;
            // A failed organization check must not block the other activities.
            resolveIntent(type == PPProviderTypeOrganization ? error : nil);
        }];
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || generation != self.applicationIntentGeneration || !self.isResolvingApplicationIntent ||
            ![[PPProSessionCoordinator.shared activeUID] isEqualToString:uid]) return;
        [self pp_cancelApplicationIntent];
        [PPAlertHelper showErrorIn:self title:kLang(@"ProviderHeroErrorBadge") subtitle:kLang(@"ProSubscription_LoadFailed")];
    });
}

- (void)pp_closeStatusExplicitly {
    if (self.isClosingStatus || self.presentedViewController) return;
    [self pp_cancelApplicationIntent];
    self.prefersAutoPresentBecomeProvider = NO;
    UINavigationController *nav = self.navigationController;
    if (nav && nav.viewControllers.firstObject != self) {
        [nav popViewControllerAnimated:YES];
        return;
    }
    if (nav.presentingViewController || self.presentingViewController) {
        [(nav.presentingViewController ? nav : self) dismissViewControllerAnimated:YES completion:nil];
        return;
    }
    // A login-origin status controller is the navigation root: dismiss has
    // no presenter. Leave through the existing verified sign-out owner.
    NSString *uid = [PPProSessionCoordinator.shared activeUID] ?: @"";
    if (!uid.length || ![uid isEqualToString:self.actorUID]) return;
    __weak typeof(self) weakSelf = self;
    [PPAlertHelper showConfirmationIn:self title:kLang(@"ProStatus_ExitTitle")
                              subtitle:kLang(@"ProStatus_ExitMessage")
                           placeholder:nil confirmButton:kLang(@"LogOut")
                          cancelButton:kLang(@"Cancel") confirmBlock:^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || self.isClosingStatus || ![[PPProSessionCoordinator.shared activeUID] isEqualToString:uid]) return;
        self.isClosingStatus = YES;
        SceneDelegate *scene = (SceneDelegate *)self.view.window.windowScene.delegate;
        if ([scene isKindOfClass:SceneDelegate.class]) [scene cancelPendingProAccessRouting];
        [PPHUD showIndeterminateIn:self.view title:kLang(@"Please wait") subtitle:nil];
        [UserManager.shared signOutWithCompletion:^(NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [PPHUD dismiss];
                self.isClosingStatus = NO;
                if (error && !PPProSessionTransitionWasCancelled(error) && self.view.window) {
                    [PPAlertHelper showErrorIn:self title:kLang(@"Error") subtitle:error.localizedDescription ?: kLang(@"StatusLoginFailed")];
                }
                // UserManager publishes the verified auth change to SceneDelegate.
            });
        }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (!self.isClosingStatus || !self.view.window) return;
            [PPHUD dismiss];
            [PPAlertHelper showInfoIn:self title:kLang(@"ProStatus_ExitTitle") subtitle:kLang(@"ProStatus_ExitPending")];
        });
    } cancelBlock:nil];
}

- (void)pp_transitionToDashboard {
    if (self.suppressAutoDashboardTransition || self.prefersAutoPresentBecomeProvider ||
        self.isResolvingApplicationIntent || self.presentedViewController) {
        return;
    }

    if (self.presentingViewController && !self.navigationController) {
        [self dismissViewControllerAnimated:YES completion:nil];
        return;
    }

    SceneDelegate *sceneDelegate = (SceneDelegate *)self.view.window.windowScene.delegate;
    if ([sceneDelegate isKindOfClass:SceneDelegate.class]) {
        [sceneDelegate updateRootForUser:[PPProSessionCoordinator.shared currentUser] animated:YES];
    }
}

- (BOOL)pp_matchesMarketplaceActor:(NSString *)uid {
    return uid.length && !self.isClosingStatus && [self.actorUID isEqualToString:uid] &&
           [PPProSessionCoordinator.shared.activeUID isEqualToString:uid] &&
           [PPProSessionCoordinator.shared.currentUser.uid isEqualToString:uid] &&
           !PPProSessionCoordinator.shared.requiresTransitionRecovery;
}

- (AdminDashboardViewController *)pp_marketplaceDashboard {
    UIViewController *root = self.navigationController.viewControllers.firstObject;
    if ([root isKindOfClass:AdminDashboardViewController.class]) return (AdminDashboardViewController *)root;
    for (UIViewController *lane in self.tabBarController.viewControllers) {
        if (![lane isKindOfClass:UINavigationController.class]) continue;
        root = ((UINavigationController *)lane).viewControllers.firstObject;
        if ([root isKindOfClass:AdminDashboardViewController.class]) return (AdminDashboardViewController *)root;
    }
    return nil;
}

- (void)pp_openWorkspaceExplicitly {
    if (self.isResolvingApplicationIntent || self.presentedViewController || !self.view.window) return;
    FIRUser *user = [PPProSessionCoordinator.shared currentUser];
    if (!user.uid.length || ![user.uid isEqualToString:self.actorUID] || PPProSessionCoordinator.shared.requiresTransitionRecovery) return;
    SceneDelegate *sceneDelegate = (SceneDelegate *)self.view.window.windowScene.delegate;
    if (![sceneDelegate isKindOfClass:SceneDelegate.class]) return;
    UINavigationController *nav = self.navigationController;
    // Returning to the existing authenticated dashboard is navigation, not a new grant.
    if ([nav.viewControllers.firstObject isKindOfClass:AdminDashboardViewController.class]) {
        [nav popToRootViewControllerAnimated:YES];
        return;
    }
    UITabBarController *tabs = self.tabBarController;
    for (UIViewController *lane in tabs.viewControllers) {
        if ([lane isKindOfClass:UINavigationController.class] &&
            [((UINavigationController *)lane).viewControllers.firstObject isKindOfClass:AdminDashboardViewController.class]) {
            [nav popToRootViewControllerAnimated:NO];
            tabs.selectedViewController = lane;
            [(UINavigationController *)lane popToRootViewControllerAnimated:YES];
            return;
        }
    }
    [sceneDelegate updateRootForUser:user animated:YES];
}

#pragma mark - PPBecomeProviderBottomSheetViewControllerDelegate

- (void)becomeProviderBottomSheetDidSubmitApplication:(PPBecomeProviderBottomSheetViewController *)controller {
    // Refresh state handled automatically via Firestore listener in hosting view
}

@end
