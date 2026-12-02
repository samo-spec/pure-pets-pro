//
//  AdminLoginViewController.m
//  Pure Pets Pro
//
//  Hosts the modern SwiftUI login surface while preserving the existing
//  Firebase auth and Pro-access gating pipeline.
//

#import "AdminLoginViewController.h"
#import "PPFirebaseCompat.h"
#import "PurePetsPro-Swift.h"
#import "PPProviderApplicationStatusViewController.h"
#import "AdminDashboardViewController.h"
#import "PPDeliveryCompanyService.h"
#import "SceneDelegate.h"
#import "PPProRememberedAccountStore.h"
#import "PPProSessionCoordinator.h"
#import <CommonCrypto/CommonCrypto.h>
@import GoogleSignIn;

extern BOOL PPAdminLoginInProgress(void);
extern void PPAdminSetLoginInProgress(BOOL);
extern NSString * const LanguageDidChangeNotification;
extern NSString * const UserManagerAuthStateDidChangeNotification;

static NSString * const kPPFIRAuthDeserializedResponseKey = @"FIRAuthErrorUserInfoDeserializedResponseKey";

static NSUInteger const kPPMinPhoneDigits = 8;

static BOOL PPProIdentityPortalPresentationTest(void) {
#if DEBUG
    return [NSProcessInfo.processInfo.arguments containsObject:@"-PPProIdentityPortalUITest"];
#else
    return NO;
#endif
}
static NSInteger const kPPAppleRetryMax = 1;
static NSTimeInterval const kPPSMSCooldownSeconds = 30.0;

static BOOL PPProLoginUserDocIsBlocked(NSDictionary *root) {
    return [AppManager isProAccountBlocked:root];
}

@interface PPNoPermissionBottomSheetViewController : UIViewController
@end

@implementation PPNoPermissionBottomSheetViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor ppSurface];
    if (@available(iOS 13.0, *)) {
        self.view.backgroundColor = [UIColor ppElevatedSurface];
    }
    
    UIImageView *iconView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"exclamationmark.triangle.fill"]];
    iconView.tintColor = [UIColor ppWarning];
    iconView.contentMode = UIViewContentModeScaleAspectFit;
    
    UILabel *titleLabel = [[UILabel alloc] init];
    titleLabel.text = kLang(@"StatusAccessDenied");
    titleLabel.font = [Styling fontBold:22];
    titleLabel.textColor = [UIColor ppTextPrimary];
    titleLabel.textAlignment = NSTextAlignmentCenter;
    
    UILabel *msgLabel = [[UILabel alloc] init];
    msgLabel.text = kLang(@"StatusNoPartnerAccess");
    msgLabel.font = [UIFont systemFontOfSize:16];
    msgLabel.textColor = [UIColor ppTextSecondary];
    msgLabel.textAlignment = NSTextAlignmentCenter;
    msgLabel.numberOfLines = 0;
    
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[iconView, titleLabel, msgLabel]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 16;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    
    [self.view addSubview:stack];
    
    [NSLayoutConstraint activateConstraints:@[
        [iconView.heightAnchor constraintEqualToConstant:60],
        [iconView.widthAnchor constraintEqualToConstant:60],
        [stack.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:32],
        [stack.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-32]
    ]];
}

@end

@interface AdminLoginViewController () <PPProLoginSurfaceControllerDelegate>

@property (nonatomic, strong) PPProLoginSurfaceController *surfaceController;
@property (nonatomic, copy, nullable) NSString *verificationID;
@property (nonatomic, copy, nullable) NSString *currentNonce;
@property (nonatomic, copy) NSString *countryCode;
@property (nonatomic, copy) NSString *phoneText;
@property (nonatomic, assign) BOOL isAuthenticating;
@property (nonatomic, assign) BOOL resumePartnerApplicationAfterAuth;
@property (nonatomic, assign) BOOL hasProviderApplicationInReview;
@property (nonatomic, assign) NSInteger appleRetryCount;
@property (nonatomic, assign) NSInteger noPermissionAttempts;
@property (nonatomic, strong, nullable) id<FIRListenerRegistration> combinedReg;
@property (nonatomic, strong, nullable) NSDate *lastSMSSentDate;
@property (nonatomic, copy, nullable) NSString *lastVerifiedFullPhone;
@property (nonatomic, strong, nullable) NSUUID *stagedTransitionTicket;
@property (nonatomic, strong, nullable) id<PPProSessionSlotHandle> stagedSessionSlot;
@property (nonatomic, copy, nullable) NSString *stagedExpectedUID;
@property (nonatomic, copy, nullable) NSString *stagedAuthMethod;

@end

@implementation AdminLoginViewController

#pragma mark - Lifecycle

- (instancetype)init {
    self = [super init];
    if (self) {
        _countryCode = @"+974";
        _phoneText = @"";
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.edgesForExtendedLayout = UIRectEdgeAll;
    self.extendedLayoutIncludesOpaqueBars = YES;
    self.additionalSafeAreaInsets = UIEdgeInsetsZero;
    self.view.backgroundColor = [self pp_loginBaseBackgroundColor];
    if (PPProSessionCoordinator.shared.activeTransitionTicket &&
        PPProSessionCoordinator.shared.pendingSlot &&
        !self.stagedTransitionTicket) {
        self.stagedTransitionTicket = PPProSessionCoordinator.shared.activeTransitionTicket;
        self.stagedSessionSlot = PPProSessionCoordinator.shared.pendingSlot;
        self.stagedExpectedUID = self.initialSelectedRememberedUID;
        self.stagedAuthMethod = @"provisional";
    }
    [self pp_buildHostedSurface];
    [self pp_registerObservers];
    [self pp_refreshSurfaceState];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:YES animated:NO];
    [self setNeedsStatusBarAppearanceUpdate];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [PPHUD dismiss];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self.combinedReg remove];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (@available(iOS 13.0, *)) {
        if ([previousTraitCollection hasDifferentColorAppearanceComparedToTraitCollection:self.traitCollection]) {
            self.view.backgroundColor = [self pp_loginBaseBackgroundColor];
            [self setNeedsStatusBarAppearanceUpdate];
        }
    }
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    if (@available(iOS 13.0, *)) {
        BOOL isDark = (self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
        return isDark ? UIStatusBarStyleLightContent : UIStatusBarStyleDarkContent;
    }
    return UIStatusBarStyleLightContent;
}

#pragma mark - Base Styling

- (UIColor *)pp_loginBaseBackgroundColor {
    return [UIColor ppSurface];
}

#pragma mark - UI Hosting

- (void)pp_buildHostedSurface {
    self.surfaceController = [[PPProLoginSurfaceController alloc] init];
    self.surfaceController.delegate = self;
    self.surfaceController.presentationTestMode = PPProIdentityPortalPresentationTest();
    self.surfaceController.phoneText = self.phoneText ?: @"";
    self.surfaceController.countryCode = self.countryCode ?: @"+974";
    self.surfaceController.showsAppleButton = YES;
    if (self.initialSelectedRememberedUID.length > 0) {
        self.surfaceController.selectedRememberedAccountUID = self.initialSelectedRememberedUID;
    }
    self.surfaceController.isAddAccountFlow = self.isAddAccountFlow;

    [self addChildViewController:self.surfaceController];
    self.surfaceController.view.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.surfaceController.view];

    NSLayoutConstraint *bottom = [self.surfaceController.view.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor];
    bottom.priority = UILayoutPriorityRequired - 1;

    [NSLayoutConstraint activateConstraints:@[
        [self.surfaceController.view.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.surfaceController.view.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.surfaceController.view.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        bottom,
    ]];
    [self.surfaceController didMoveToParentViewController:self];
}

- (void)pp_registerObservers {
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(pp_handleLanguageDidChange)
                                                 name:LanguageDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(pp_handleSessionStateDidChange)
                                                 name:PPProSessionTransitionRecoveryRequiredNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(pp_handleSessionStateDidChange)
                                                 name:PPProSessionDidChangeActiveRuntimeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(pp_handleSessionStateDidChange)
                                                 name:PPProSessionAccountListDidChangeNotification
                                               object:nil];
}

- (void)pp_handleLanguageDidChange {
    [self pp_refreshSurfaceState];
}

- (void)pp_handleSessionStateDidChange {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self pp_refreshSurfaceState];
    });
}

- (void)pp_refreshSurfaceState {
    if (!self.surfaceController) {
        return;
    }

    self.surfaceController.phoneText = self.phoneText ?: @"";
    self.surfaceController.countryCode = self.countryCode ?: @"+974";
    self.surfaceController.isBusy = self.isAuthenticating;
    self.surfaceController.providerApplicationIntent = self.resumePartnerApplicationAfterAuth;
    self.surfaceController.requiresTransitionRecovery = [PPProSessionCoordinator.shared requiresTransitionRecovery];
    if (!self.surfaceController.requiresTransitionRecovery) self.surfaceController.recoveryStillRunning = NO;
    self.surfaceController.isAddAccountFlow = self.isAddAccountFlow;
#if DEBUG
    if (PPProIdentityPortalPresentationTest()) {
        self.surfaceController.rememberedAccounts = [NSProcessInfo.processInfo.arguments containsObject:@"-PPProIdentityPortalFixtureAccounts"] ?
            @[@{@"uid":@"fixture-A", @"label":@"a•••@example.invalid", @"method":@"google.com"},
              @{@"uid":@"fixture-B", @"label":@"•••• 4321", @"method":@"phone"}] : @[];
    } else
#endif
    if ([PPProRememberedAccountStore rolloutEnabled] && (![PPProSessionCoordinator.shared currentUser] || self.isAddAccountFlow)) {
        self.surfaceController.rememberedAccounts = [PPProRememberedAccountStore recordsWithError:nil] ?: @[];
    } else {
        self.surfaceController.rememberedAccounts = @[];
    }
    if (@available(iOS 13.0, *)) {
        self.surfaceController.showsAppleButton = YES;
    } else {
        self.surfaceController.showsAppleButton = NO;
    }
    [self.surfaceController refreshLocalizationContext];
    [self pp_updatePhoneContinueStateAnimated:NO];
}

#pragma mark - Surface Delegate

- (void)proLoginSurface:(PPProLoginSurfaceController *)controller didChangePhoneText:(NSString *)text {
    (void)controller;
    self.phoneText = text ?: @"";
    [self pp_updatePhoneContinueStateAnimated:YES];
}

- (void)proLoginSurface:(PPProLoginSurfaceController *)controller didChangeCountryCode:(NSString *)code {
    (void)controller;
    if (code.length) self.countryCode = code;
}

- (void)proLoginSurfaceDidRequestCountryCode:(PPProLoginSurfaceController *)controller {
    (void)controller;
    [self pp_pickCountryCode];
}

- (void)proLoginSurfaceDidTapPhoneContinue:(PPProLoginSurfaceController *)controller {
    if (PPProIdentityPortalPresentationTest()) return;
    if (controller.countryCode.length > 0) {
        self.countryCode = controller.countryCode;
    }
    [self pp_handlePhoneSignIn];
}

- (void)proLoginSurfaceDidTapApple:(PPProLoginSurfaceController *)controller {
    if (PPProIdentityPortalPresentationTest()) return;
    (void)controller;
    [self pp_handleAppleSignIn];
}

- (void)proLoginSurfaceDidTapGoogle:(PPProLoginSurfaceController *)controller {
    if (PPProIdentityPortalPresentationTest()) return;
    (void)controller;
    [self pp_handleGoogleSignIn];
}

- (void)proLoginSurfaceDidTapSupport:(PPProLoginSurfaceController *)controller {
    (void)controller;
    [self pp_onRequestSupport];
}

- (void)proLoginSurfaceDidTapLanguage:(PPProLoginSurfaceController *)controller {
    if (PPProIdentityPortalPresentationTest()) return;
    (void)controller;
    [self pp_onLanguageChange];
}

- (void)proLoginSurfaceDidTapProviderApplication:(PPProLoginSurfaceController *)controller {
    if (self.isAuthenticating || PPProSessionCoordinator.shared.requiresTransitionRecovery) return;
    self.resumePartnerApplicationAfterAuth = YES;
    controller.providerApplicationIntent = YES;
    [controller focusLoginFormCard];
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, kLang(@"ProLoginProviderIntentTitle"));
}

- (void)proLoginSurfaceDidCancelProviderApplication:(PPProLoginSurfaceController *)controller {
    if (self.isAuthenticating) return;
    self.resumePartnerApplicationAfterAuth = NO;
    controller.providerApplicationIntent = NO;
}

- (void)proLoginSurfaceDidTapRecoveryRetry:(PPProLoginSurfaceController *)controller {
    (void)controller;
    if (PPProIdentityPortalPresentationTest() || self.isAuthenticating) return;
    self.isAuthenticating = YES;
    self.surfaceController.recoveryStillRunning = NO;
    [self pp_setInteractionEnabled:NO];
    // Recovery status is presented inline by the login surface.

    __weak typeof(self) weakSelf = self;
    [PPProSessionCoordinator.shared retryTransitionRecoverySignOutWithCompletion:^(BOOL cleared, NSError * _Nullable error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            self.isAuthenticating = NO;
            [self pp_setInteractionEnabled:YES];
            [self pp_refreshSurfaceState];
            if (!cleared && [error.domain isEqualToString:PPProSessionCoordinatorErrorDomain] &&
                error.code == PPProSessionCoordinatorErrorRecoveryInProgress) {
                self.surfaceController.recoveryStillRunning = YES;
                UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, error.localizedDescription);
                return; // Recovery remains locked; late verified completion refreshes the surface.
            }
            if (!cleared || error) {
                [PPAlertHelper showErrorIn:self
                                     title:kLang(@"Error")
                                  subtitle:error.localizedDescription ?: kLang(@"ProIdentityRecoveryMessage")];
            }
        });
    }];
}

- (void)proLoginSurface:(PPProLoginSurfaceController *)controller didRequestRemoveRememberedAccount:(NSString *)uid {
    (void)controller;
    if (PPProIdentityPortalPresentationTest() || self.isAuthenticating || !uid.length) return;
    if (![PPProRememberedAccountStore rolloutEnabled]) return;

    NSString *label = @"";
    for (NSDictionary<NSString *, NSString *> *record in self.surfaceController.rememberedAccounts) {
        if ([record[@"uid"] isEqualToString:uid]) {
            label = record[@"label"] ?: @"";
            break;
        }
    }
    NSString *message = [NSString stringWithFormat:kLang(@"ProIdentityRemoveAccountMessage"),
                         label.length > 0 ? label : uid];
    __weak typeof(self) weakSelf = self;
    [PPAlertHelper showConfirmationIn:self
                                title:kLang(@"ProIdentityRemoveAccountTitle")
                             subtitle:message
                        confirmButton:kLang(@"ProIdentityRemoveAccount")
                         cancelButton:kLang(@"Cancel")
                                 icon:[UIImage systemImageNamed:@"trash"]
                         confirmBlock:^(__unused NSString * _Nullable text, BOOL didConfirm) {
        if (!didConfirm) return;
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || self.isAuthenticating) return;
        self.isAuthenticating = YES;
        [self pp_setInteractionEnabled:NO];
        self.surfaceController.isRemovingRememberedAccount = YES;
        // Inline progress only; do not trap the portal behind a global HUD.

        [PPProSessionCoordinator.shared removeRememberedAccountWithUID:uid
                                                            completion:^(BOOL removed, NSError * _Nullable error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) innerSelf = weakSelf;
                if (!innerSelf) return;
                innerSelf.surfaceController.isRemovingRememberedAccount = NO;
                innerSelf.isAuthenticating = NO;
                [innerSelf pp_setInteractionEnabled:YES];
                [innerSelf pp_refreshSurfaceState];
                if (!removed || error) {
                    [PPAlertHelper showErrorIn:innerSelf
                                         title:kLang(@"Error")
                                      subtitle:error.localizedDescription ?: kLang(@"StatusLoginFailed")];
                }
            });
        }];
    } cancelBlock:nil];
}

- (void)pp_cancelStagedTransitionIfNeededWithCompletion:(nullable void (^)(void))completion {
    NSUUID *pendingTicket = self.stagedTransitionTicket ?: (!PPProSessionCoordinator.shared.requiresTransitionRecovery ? PPProSessionCoordinator.shared.activeTransitionTicket : nil);
    id<PPProSessionSlotHandle> pendingSlot = self.stagedSessionSlot ?: (!PPProSessionCoordinator.shared.requiresTransitionRecovery ? PPProSessionCoordinator.shared.pendingSlot : nil);
    [self pp_clearStagedAuthTransition];
    if (pendingTicket || pendingSlot) {
        [PPProSessionCoordinator.shared cancelPendingAuthenticationForTicket:pendingTicket
                                                                  completion:^(__unused BOOL cleared, __unused NSError *err) {
            if (completion) completion();
        }];
    } else if (completion) {
        completion();
    }
}

- (void)proLoginSurface:(PPProLoginSurfaceController *)controller didRequestQuickSwitchToUID:(NSString *)uid {
    (void)controller;
    if (PPProIdentityPortalPresentationTest() || self.isAuthenticating || !uid.length) return;
    if (![PPProRememberedAccountStore rolloutEnabled]) return;

    self.isAuthenticating = YES;
    [self pp_setInteractionEnabled:NO];
    [PPHUD showIndeterminateIn:self.view title:kLang(@"Please wait") subtitle:kLang(@"ProIdentityVerifying")];
    PPAdminSetLoginInProgress(YES);

    __weak typeof(self) weakSelf = self;
    void (^runFastSwitch)(void) = ^{
        [PPProSessionCoordinator.shared fastSwitchToRememberedUID:uid
                                                           fromUID:[PPProSessionCoordinator.shared activeUID]
                                                        completion:^(BOOL switched,
                                                                     BOOL requiresReauth,
                                                                     NSUUID * _Nullable ticket,
                                                                     id<PPProSessionSlotHandle> _Nullable stagedSlot,
                                                                     NSError * _Nullable error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) innerSelf = weakSelf;
                if (!innerSelf) return;
                if (switched) {
                    [innerSelf pp_clearStagedAuthTransition];
                    innerSelf.isAuthenticating = NO;
                    [innerSelf pp_setInteractionEnabled:YES];
                    [innerSelf pp_gatekeepServiceProviderForUID:uid];
                    return;
                }
                [PPHUD dismiss];
                PPAdminSetLoginInProgress(NO);
                innerSelf.isAuthenticating = NO;
                [innerSelf pp_setInteractionEnabled:YES];
                if (requiresReauth) {
                    if (ticket || stagedSlot) {
                        innerSelf.stagedTransitionTicket = ticket;
                        innerSelf.stagedSessionSlot = stagedSlot;
                        innerSelf.stagedExpectedUID = uid;
                        innerSelf.stagedAuthMethod = @"provisional";
                    } else {
                        [innerSelf pp_clearStagedAuthTransition];
                    }
                    innerSelf.surfaceController.selectedRememberedAccountUID = uid;
                    [innerSelf pp_refreshSurfaceState];
                    [innerSelf.surfaceController continueRememberedAccountWithUID:uid];
                    return;
                }
                [innerSelf pp_refreshSurfaceState];
                if (error) {
                    [PPAlertHelper showErrorIn:innerSelf
                                         title:kLang(@"Error")
                                      subtitle:error.localizedDescription ?: kLang(@"StatusLoginFailed")];
                }
            });
        }];
    };

    [self pp_cancelStagedTransitionIfNeededWithCompletion:runFastSwitch];
}

- (void)proLoginSurfaceDidTapCancelAddAccount:(PPProLoginSurfaceController *)controller {
    (void)controller;
    if (PPProIdentityPortalPresentationTest() || self.isAuthenticating) return;
    NSArray<NSDictionary<NSString *, NSString *> *> *records = [PPProRememberedAccountStore recordsWithError:nil] ?: @[];
    NSString *fallbackUID = nil;
    for (NSDictionary<NSString *, NSString *> *rec in records) {
        NSString *status = rec[@"sessionStatus"] ?: @"";
        if (rec[@"uid"].length > 0 &&
            ![status isEqualToString:PPProSessionStatusRevoked] &&
            ![status isEqualToString:PPProSessionStatusExpired]) {
            fallbackUID = rec[@"uid"];
            break;
        }
    }
    if (fallbackUID.length > 0) {
        [self proLoginSurface:self.surfaceController didRequestQuickSwitchToUID:fallbackUID];
        return;
    }
    [self pp_cancelStagedTransitionIfNeededWithCompletion:nil];
    self.isAddAccountFlow = NO;
    [self pp_refreshSurfaceState];
}

- (void)proLoginSurfaceDidTapSignOutAll:(PPProLoginSurfaceController *)controller {
    (void)controller;
    if (PPProIdentityPortalPresentationTest() || self.isAuthenticating) return;
    if (![PPProRememberedAccountStore rolloutEnabled]) return;

    __weak typeof(self) weakSelf = self;
    [PPAlertHelper showConfirmationIn:self
                                title:kLang(@"ProIdentitySignOutAllTitle")
                             subtitle:kLang(@"ProIdentitySignOutAllMessage")
                        confirmButton:kLang(@"ProIdentitySignOutAll")
                         cancelButton:kLang(@"Cancel")
                                 icon:[UIImage systemImageNamed:@"rectangle.portrait.and.arrow.right"]
                         confirmBlock:^(__unused NSString * _Nullable text, BOOL didConfirm) {
        if (!didConfirm) return;
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || self.isAuthenticating) return;
        self.isAuthenticating = YES;
        [self pp_setInteractionEnabled:NO];
        [PPHUD showIndeterminateIn:self.view title:kLang(@"Please wait") subtitle:nil];
        void (^performSignOutAll)(void) = ^{
            [PPProSessionCoordinator.shared signOutAllAccountsWithReason:@"sign_out_all"
                                                              completion:^(BOOL signedOutAll, NSError * _Nullable error) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [PPHUD dismiss];
                    __strong typeof(weakSelf) innerSelf = weakSelf;
                    if (!innerSelf) return;
                    innerSelf.isAuthenticating = NO;
                    [innerSelf pp_setInteractionEnabled:YES];
                    [innerSelf pp_clearStagedAuthTransition];
                    innerSelf.isAddAccountFlow = NO;
                    [innerSelf pp_refreshSurfaceState];
                    if (!signedOutAll || error) {
                        [PPAlertHelper showErrorIn:innerSelf
                                             title:kLang(@"Error")
                                          subtitle:error.localizedDescription ?: kLang(@"StatusLoginFailed")];
                    }
                });
            }];
        };
        [self pp_cancelStagedTransitionIfNeededWithCompletion:performSignOutAll];
    } cancelBlock:nil];
}

#pragma mark - Input State

- (NSString *)pp_numericPhoneDigits {
    NSString *source = self.phoneText ?: @"";
    NSCharacterSet *nonDigits = [[NSCharacterSet decimalDigitCharacterSet] invertedSet];
    return [[source componentsSeparatedByCharactersInSet:nonDigits] componentsJoinedByString:@""];
}

- (void)pp_updatePhoneContinueStateAnimated:(BOOL)animated {
    (void)animated;
    BOOL hasValidPhone = [self pp_numericPhoneDigits].length >= kPPMinPhoneDigits;
    self.surfaceController.isPhoneContinueEnabled = hasValidPhone && !self.isAuthenticating;
}

#pragma mark - Country Code / Support / Language

- (void)pp_pickCountryCode {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:kLang(@"ProLoginCountryCode")
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleAlert];

    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.text = self.countryCode;
        textField.keyboardType = UIKeyboardTypePhonePad;
    }];

    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:kLang(@"OK_Title")
                                              style:UIAlertActionStyleDefault
                                            handler:^(__unused UIAlertAction *action) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) {
            return;
        }

        NSString *value = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!value.length) {
            return;
        }

        if (![value hasPrefix:@"+"]) {
            value = [NSString stringWithFormat:@"+%@", value];
        }

        self.countryCode = value;
        [self pp_refreshSurfaceState];
    }]];

    [alert addAction:[UIAlertAction actionWithTitle:kLang(@"Cancel")
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)pp_onLanguageChange {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:kLang(@"Confirm_LanguageChange_Title")
                                                                   message:kLang(@"Confirm_LanguageChange_Msg")
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:kLang(@"Cancel")
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:kLang(@"OK_Title")
                                              style:UIAlertActionStyleDefault
                                            handler:^(__unused UIAlertAction *action) {
        Language.languageVal == 0
            ? [Language userSelectedLanguage:LanguageCode[1]]
            : [Language userSelectedLanguage:LanguageCode[0]];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)pp_onRequestSupport {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:kLang(@"ProLoginSupportTitle")
                                                                   message:kLang(@"ProLoginSupportMessage")
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:kLang(@"OK_Title")
                                              style:UIAlertActionStyleDefault
                                            handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - Phone Auth

- (void)pp_handlePhoneSignIn {
    if (self.isAuthenticating) {
        return;
    }

    NSString *digits = [self pp_numericPhoneDigits];
    if (digits.length < kPPMinPhoneDigits) {
        [PPAlertHelper showWarningIn:self title:kLang(@"Warning") subtitle:kLang(@"ProLoginPhoneRequired")];
        return;
    }

    // Rate-limit: enforce cooldown between SMS sends
    if (self.lastSMSSentDate) {
        NSTimeInterval elapsed = -[self.lastSMSSentDate timeIntervalSinceNow];
        if (elapsed < kPPSMSCooldownSeconds) {
            NSInteger remaining = (NSInteger)ceil(kPPSMSCooldownSeconds - elapsed);
            NSString *msg = [NSString stringWithFormat:@"%@ %lds", kLang(@"ProLoginSMSCooldown"), (long)remaining];
            [PPAlertHelper showWarningIn:self title:kLang(@"Warning") subtitle:msg];
            return;
        }
    }

    NSString *code = self.countryCode ?: @"+974";
    if (![code hasPrefix:@"+"]) {
        code = [NSString stringWithFormat:@"+%@", code];
    }
    NSString *full = [NSString stringWithFormat:@"%@%@", code, digits];
    self.lastVerifiedFullPhone = full;

    [self.view endEditing:YES];
    [self pp_sendVerificationCodeToPhone:full isResend:NO];
}

- (void)pp_clearStagedAuthTransition {
    self.stagedTransitionTicket = nil;
    self.stagedSessionSlot = nil;
    self.stagedExpectedUID = nil;
    self.stagedAuthMethod = nil;
}

- (NSString *)pp_authMethodForCredential:(FIRAuthCredential *)credential {
    NSString *provider = [credential.provider lowercaseString] ?: @"";
    if ([provider containsString:@"apple"]) return @"apple.com";
    if ([provider containsString:@"google"]) return @"google.com";
    return @"phone";
}

- (void)pp_prepareAuthenticationForMethod:(NSString *)method
                              expectedUID:(nullable NSString *)expectedUID
                               completion:(void (^)(BOOL allowed,
                                                    NSUUID * _Nullable ticket,
                                                    id<PPProSessionSlotHandle> _Nullable slot,
                                                    NSError * _Nullable error))completion {
    NSString *safeExpected = [expectedUID stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (safeExpected.length == 0) safeExpected = nil;
    NSString *safeMethod = method.length > 0 ? method : @"phone";

    BOOL sameExpected = (self.stagedExpectedUID == nil && safeExpected == nil) ||
        (safeExpected && [self.stagedExpectedUID isEqualToString:safeExpected]);
    if ((self.stagedTransitionTicket || self.stagedSessionSlot) &&
        sameExpected &&
        ([self.stagedAuthMethod isEqualToString:safeMethod] ||
         [self.stagedAuthMethod isEqualToString:@"provisional"])) {
        self.stagedAuthMethod = safeMethod;
        if (completion) completion(YES, self.stagedTransitionTicket, self.stagedSessionSlot, nil);
        return;
    }

    __weak typeof(self) weakSelf = self;
    void (^startPrepare)(void) = ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        NSString *sourceUID = [PPProSessionCoordinator.shared activeUID];
        void (^handlePrepared)(BOOL, NSUUID * _Nullable, id<PPProSessionSlotHandle> _Nullable, NSError * _Nullable) =
            ^(BOOL allowed, NSUUID * _Nullable ticket, id<PPProSessionSlotHandle> _Nullable slot, NSError * _Nullable error) {
                __strong typeof(weakSelf) innerSelf = weakSelf;
                if (!innerSelf) return;
                if (allowed) {
                    innerSelf.stagedTransitionTicket = ticket;
                    innerSelf.stagedSessionSlot = slot;
                    innerSelf.stagedExpectedUID = safeExpected;
                    innerSelf.stagedAuthMethod = safeMethod;
                } else {
                    [innerSelf pp_clearStagedAuthTransition];
                }
                if (completion) completion(allowed, ticket, slot, error);
            };
        if (safeExpected.length > 0) {
            [PPProSessionCoordinator.shared beginRememberedAccountSignInOrSwitchToUID:safeExpected
                                                                             fromUID:sourceUID
                                                                          completion:handlePrepared];
        } else {
            [PPProSessionCoordinator.shared beginProvisionalSignInFromUID:sourceUID
                                                               completion:handlePrepared];
        }
    };

    [self pp_cancelStagedTransitionIfNeededWithCompletion:startPrepare];
}

- (void)pp_sendVerificationCodeToPhone:(NSString *)fullPhone isResend:(BOOL)isResend {
    self.isAuthenticating = YES;
    [self pp_setInteractionEnabled:NO];
    NSString *hudTitle = isResend ? kLang(@"ProLoginResendingCode") : kLang(@"ProLoginSendingCode");
    [PPHUD showIndeterminateIn:self.view title:hudTitle subtitle:nil];
    PPAdminSetLoginInProgress(YES);

    NSString *expectedUID = [PPProRememberedAccountStore rolloutEnabled] ? [self.surfaceController.selectedRememberedAccountUID copy] : nil;
    __weak typeof(self) weakSelf = self;
    [self pp_prepareAuthenticationForMethod:@"phone" expectedUID:expectedUID completion:^(BOOL allowed, NSUUID * _Nullable ticket, __unused id<PPProSessionSlotHandle> _Nullable slot, NSError * _Nullable prepError) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        if (!allowed) {
            [PPHUD dismiss];
            self.isAuthenticating = NO;
            [self pp_setInteractionEnabled:YES];
            PPAdminSetLoginInProgress(NO);
            [self pp_refreshSurfaceState];
            [PPAlertHelper showErrorIn:self
                                 title:kLang(@"Error")
                              subtitle:prepError.localizedDescription ?: kLang(@"ProLoginCodeSendFailed")];
            return;
        }

        FIRPhoneAuthProvider *phoneProvider = [PPProSessionCoordinator.shared activePhoneProvider] ?: [FIRPhoneAuthProvider provider];
        [phoneProvider verifyPhoneNumber:fullPhone
                              UIDelegate:nil
                              completion:^(NSString * _Nullable verificationID, NSError * _Nullable error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [PPHUD dismiss];
                __strong typeof(weakSelf) self = weakSelf;
                if (!self) {
                    return;
                }

                self.isAuthenticating = NO;
                [self pp_setInteractionEnabled:YES];

                if (error) {
                    PPAdminSetLoginInProgress(NO);
                    [PPProSessionCoordinator.shared cancelPendingAuthenticationForTicket:ticket completion:nil];
                    [self pp_clearStagedAuthTransition];
                    [self pp_refreshSurfaceState];
                    NSString *friendlyMessage = [self pp_friendlyPhoneErrorMessage:error];
                    [PPAlertHelper showErrorIn:self title:kLang(@"Error") subtitle:friendlyMessage];
                    return;
                }

                if (verificationID.length == 0) {
                    PPAdminSetLoginInProgress(NO);
                    [PPProSessionCoordinator.shared cancelPendingAuthenticationForTicket:ticket completion:nil];
                    [self pp_clearStagedAuthTransition];
                    [self pp_refreshSurfaceState];
                    [PPAlertHelper showErrorIn:self title:kLang(@"Error") subtitle:kLang(@"ProLoginCodeSendFailed")];
                    return;
                }

                self.verificationID = verificationID;
                self.lastSMSSentDate = [NSDate date];
                // The challenge belongs only to this login attempt, never a previous account.
                [self pp_promptForVerificationCode:fullPhone];
            });
        }];
    }];
}

- (NSString *)pp_friendlyPhoneErrorMessage:(NSError *)error {
    if (!error) {
        return kLang(@"ProLoginCodeSendFailed");
    }

    NSInteger code = error.code;
    // FIRAuthErrorCode values
    if (code == 17010) { // tooManyRequests
        return kLang(@"ProLoginTooManyRequests");
    }
    if (code == 17042) { // invalidPhoneNumber
        return kLang(@"ProLoginInvalidPhone");
    }
    if (code == 17062) { // captchaCheckFailed
        return kLang(@"ProLoginCaptchaFailed");
    }
    if (code == 17999) { // internalError — often App Check
        if ([self pp_errorLooksLikeAppCheckFailure:error]) {
            return kLang(@"StatusAppCheckInvalid");
        }
    }
    return error.localizedDescription ?: kLang(@"ProLoginCodeSendFailed");
}

- (void)pp_promptForVerificationCode:(NSString *)phone {
    NSString *message = [NSString stringWithFormat:@"%@ %@", kLang(@"ProLoginCodeSentTo"), phone];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:kLang(@"ProLoginEnterCode")
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];

    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.keyboardType = UIKeyboardTypeNumberPad;
        textField.placeholder = @"-  -  -  -  -  -";
        textField.textContentType = UITextContentTypeOneTimeCode;
    }];

    __weak typeof(self) weakSelf = self;
    UIAlertAction *verifyAction = [UIAlertAction actionWithTitle:kLang(@"ProLoginVerify")
                                              style:UIAlertActionStyleDefault
                                            handler:^(__unused UIAlertAction *action) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) {
            return;
        }

        NSString *code = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (code.length != 6) return;
        [self pp_signInWithPhoneVerificationCode:code];
    }];
    verifyAction.enabled = NO;
    [alert addAction:verifyAction];
    UITextField *codeField = alert.textFields.firstObject;
    __weak UIAlertAction *weakVerifyAction = verifyAction;
    __weak UITextField *weakCodeField = codeField;
    [codeField addAction:[UIAction actionWithHandler:^(__kindof UIAction * _Nonnull action) {
        (void)action;
        UITextField *field = weakCodeField;
        NSString *code = field.text ?: @"";
        NSCharacterSet *notASCII = [[NSCharacterSet characterSetWithCharactersInString:@"0123456789"] invertedSet];
        NSString *digits = [[code componentsSeparatedByCharactersInSet:notASCII] componentsJoinedByString:@""];
        weakVerifyAction.enabled = digits.length == 6 && [digits isEqualToString:code];
    }] forControlEvents:UIControlEventEditingChanged];

    [alert addAction:[UIAlertAction actionWithTitle:kLang(@"ProLoginResendCode")
                                              style:UIAlertActionStyleDefault
                                            handler:^(__unused UIAlertAction *action) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) {
            return;
        }

        // Check cooldown before resending
        if (self.lastSMSSentDate) {
            NSTimeInterval elapsed = -[self.lastSMSSentDate timeIntervalSinceNow];
            if (elapsed < kPPSMSCooldownSeconds) {
                NSInteger remaining = (NSInteger)ceil(kPPSMSCooldownSeconds - elapsed);
                NSString *msg = [NSString stringWithFormat:@"%@ %lds", kLang(@"ProLoginSMSCooldown"), (long)remaining];
                [PPAlertHelper showWarningIn:self title:kLang(@"Warning") subtitle:msg];
                // Re-show the verification prompt
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    [self pp_promptForVerificationCode:phone];
                });
                return;
            }
        }

        [self pp_sendVerificationCodeToPhone:phone isResend:YES];
        // Successful resend completion opens the new challenge.
    }]];

    [alert addAction:[UIAlertAction actionWithTitle:kLang(@"Cancel")
                                              style:UIAlertActionStyleCancel
                                            handler:^(__unused UIAlertAction *action) {
        __strong typeof(weakSelf) self = weakSelf;
        PPAdminSetLoginInProgress(NO);
        if (self) {
            [PPProSessionCoordinator.shared cancelPendingAuthenticationForTicket:self.stagedTransitionTicket completion:nil];
            [self pp_clearStagedAuthTransition];
            [self pp_refreshSurfaceState];
        }
    }]];

    [self presentViewController:alert animated:YES completion:nil];
}

- (void)pp_signInWithPhoneVerificationCode:(NSString *)code {
    NSString *verificationID = self.verificationID;
    if (!verificationID.length) {
        [PPAlertHelper showErrorIn:self title:kLang(@"Error") subtitle:kLang(@"ProLoginCodeExpired")];
        PPAdminSetLoginInProgress(NO);
        return;
    }

    FIRPhoneAuthProvider *phoneProvider = [PPProSessionCoordinator.shared activePhoneProvider] ?: [FIRPhoneAuthProvider provider];
    FIRAuthCredential *credential = [phoneProvider credentialWithVerificationID:verificationID
                                                               verificationCode:code];
    [PPHUD showIndeterminateIn:self.view title:kLang(@"ProLoginVerifyingCode") subtitle:nil];
    [self pp_signInWithCredential:credential displayName:nil];
}

#pragma mark - Apple Sign-In

- (void)pp_handleAppleSignIn {
    if (self.isAuthenticating) {
        return;
    }

    self.appleRetryCount = 0;
    [self pp_startAppleSignIn];
}

- (void)pp_startAppleSignIn {
    if (@available(iOS 13.0, *)) {
        self.isAuthenticating = YES;
        [self pp_setInteractionEnabled:NO];

        NSString *nonce = [self pp_randomNonce:32];
        self.currentNonce = nonce;

        ASAuthorizationAppleIDProvider *provider = [[ASAuthorizationAppleIDProvider alloc] init];
        ASAuthorizationAppleIDRequest *request = [provider createRequest];
        request.requestedScopes = @[ASAuthorizationScopeFullName, ASAuthorizationScopeEmail];
        request.nonce = [self pp_sha256Nonce:nonce];

        ASAuthorizationController *controller = [[ASAuthorizationController alloc] initWithAuthorizationRequests:@[request]];
        controller.delegate = self;
        controller.presentationContextProvider = self;
        [controller performRequests];
    } else {
        [PPAlertHelper showWarningIn:self title:kLang(@"Error") subtitle:kLang(@"ProLoginAppleRequires13")];
    }
}

- (nullable NSString *)pp_displayNameFromAppleFullName:(NSPersonNameComponents * _Nullable)fullName API_AVAILABLE(ios(13.0)) {
    if (!fullName) {
        return nil;
    }

    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    NSString *given = [fullName.givenName stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *family = [fullName.familyName stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (given.length > 0) {
        [parts addObject:given];
    }
    if (family.length > 0) {
        [parts addObject:family];
    }
    NSString *combined = [parts componentsJoinedByString:@" "];
    return combined.length > 0 ? combined : nil;
}

- (void)authorizationController:(ASAuthorizationController *)controller
   didCompleteWithAuthorization:(ASAuthorization *)authorization API_AVAILABLE(ios(13.0)) {
    if (![authorization.credential isKindOfClass:[ASAuthorizationAppleIDCredential class]]) {
        self.isAuthenticating = NO;
        [self pp_setInteractionEnabled:YES];
        return;
    }

    ASAuthorizationAppleIDCredential *appleCredential = (ASAuthorizationAppleIDCredential *)authorization.credential;
    NSData *tokenData = appleCredential.identityToken;

    // Retry on missing token (Apple sometimes returns nil on first attempt)
    if (tokenData.length == 0) {
        [self pp_retryAppleSignInOrFail];
        return;
    }

    NSString *identityToken = [[NSString alloc] initWithData:tokenData encoding:NSUTF8StringEncoding];
    if (!identityToken.length || self.currentNonce.length == 0) {
        [self pp_retryAppleSignInOrFail];
        return;
    }

    // Extract display name — Apple only provides this on the FIRST sign-in
    NSString *displayName = [self pp_displayNameFromAppleFullName:appleCredential.fullName];

    FIRAuthCredential *credential = [FIROAuthProvider appleCredentialWithIDToken:identityToken
                                                                        rawNonce:self.currentNonce
                                                                        fullName:appleCredential.fullName];

    [PPHUD showIndeterminateIn:self.view title:kLang(@"ProLoginAppleSigningIn") subtitle:nil];
    PPAdminSetLoginInProgress(YES);
    [self pp_signInWithCredential:credential displayName:displayName];
}

- (void)pp_retryAppleSignInOrFail {
    if (self.appleRetryCount < kPPAppleRetryMax) {
        self.appleRetryCount += 1;
        self.isAuthenticating = NO;
        [self pp_setInteractionEnabled:YES];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [self pp_startAppleSignIn];
        });
    } else {
        self.isAuthenticating = NO;
        [self pp_setInteractionEnabled:YES];
        [PPAlertHelper showErrorIn:self title:kLang(@"Error") subtitle:kLang(@"ProLoginAppleTokenMissing")];
    }
}

- (void)authorizationController:(ASAuthorizationController *)controller
          didCompleteWithError:(NSError *)error API_AVAILABLE(ios(13.0)) {
    dispatch_async(dispatch_get_main_queue(), ^{
        self.isAuthenticating = NO;
        [self pp_setInteractionEnabled:YES];
        [PPHUD dismiss];

        if (error.code == ASAuthorizationErrorCanceled) {
            return;
        }

        // Specific Apple error handling
        NSString *subtitle;
        if (error.code == ASAuthorizationErrorFailed) {
            subtitle = kLang(@"ProLoginAppleAuthFailed");
        } else if (error.code == ASAuthorizationErrorNotHandled) {
            subtitle = kLang(@"ProLoginAppleNotHandled");
        } else {
            subtitle = error.localizedDescription ?: kLang(@"ProLoginAppleFailed");
        }
        [PPAlertHelper showErrorIn:self title:kLang(@"Error") subtitle:subtitle];
    });
}

- (ASPresentationAnchor)presentationAnchorForAuthorizationController:(ASAuthorizationController *)controller API_AVAILABLE(ios(13.0)) {
    return self.view.window;
}

#pragma mark - Google Sign-In

- (void)pp_handleGoogleSignIn {
    if (self.isAuthenticating) {
        return;
    }

    NSString *clientID = [self pp_googleClientID];
    if (clientID.length == 0 || ![self pp_hasGoogleURLSchemeForClientID:clientID]) {
        [PPAlertHelper showErrorIn:self title:kLang(@"Error") subtitle:kLang(@"ProLoginGoogleConfigMissing")];
        return;
    }

    self.isAuthenticating = YES;
    [self pp_setInteractionEnabled:NO];
    [PPHUD showIndeterminateIn:self.view title:kLang(@"ProLoginGoogleConnecting") subtitle:nil];
    PPAdminSetLoginInProgress(YES);

    __weak typeof(self) weakSelf = self;
    [AppMgr prepareGoogleSignInWithCompletion:^(NSError *configurationError) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        if (configurationError) {
            [PPHUD dismiss];
            self.isAuthenticating = NO;
            [self pp_setInteractionEnabled:YES];
            PPAdminSetLoginInProgress(NO);
            [PPAlertHelper showErrorIn:self title:kLang(@"Error") subtitle:kLang(@"StatusAppCheckInvalid")];
            return;
        }
        [GIDSignIn.sharedInstance signInWithPresentingViewController:self
                                                            hint:nil
                                                      completion:^(GIDSignInResult *result, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) self = weakSelf;
                if (!self) {
                    return;
                }

                if (error) {
                    [PPHUD dismiss];
                    self.isAuthenticating = NO;
                    [self pp_setInteractionEnabled:YES];
                    PPAdminSetLoginInProgress(NO);
                    if (error.code != kGIDSignInErrorCodeCanceled) {
                        [PPAlertHelper showErrorIn:self title:kLang(@"Error") subtitle:error.localizedDescription];
                    }
                    return;
                }

                NSString *identityToken = result.user.idToken.tokenString;
                NSString *accessToken = result.user.accessToken.tokenString;
                if (!identityToken || !accessToken) {
                    [PPHUD dismiss];
                    self.isAuthenticating = NO;
                    [self pp_setInteractionEnabled:YES];
                    PPAdminSetLoginInProgress(NO);
                    [PPAlertHelper showErrorIn:self title:kLang(@"Error") subtitle:kLang(@"ProLoginGoogleTokenMissing")];
                    return;
                }

                FIRAuthCredential *credential = [FIRGoogleAuthProvider credentialWithIDToken:identityToken accessToken:accessToken];
                [self pp_signInWithCredential:credential displayName:result.user.profile.name];
            });
        }];
    }];
}

- (NSString *)pp_googleClientID {
    NSString *clientID = [FIRApp defaultApp].options.clientID;
    if (clientID.length > 0) {
        return [clientID stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    }

    NSString *infoClientID = NSBundle.mainBundle.infoDictionary[@"GIDClientID"];
    if ([infoClientID isKindOfClass:NSString.class]) {
        return [infoClientID stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    }
    return @"";
}

- (BOOL)pp_hasGoogleURLSchemeForClientID:(NSString *)clientID {
    NSString *trimmedClientID = [clientID stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *suffix = @".apps.googleusercontent.com";
    if (![trimmedClientID hasSuffix:suffix] || trimmedClientID.length <= suffix.length) {
        return NO;
    }

    NSString *clientPrefix = [trimmedClientID substringToIndex:trimmedClientID.length - suffix.length];
    NSString *requiredScheme = [NSString stringWithFormat:@"com.googleusercontent.apps.%@", clientPrefix];
    NSArray *urlTypes = [NSBundle.mainBundle.infoDictionary[@"CFBundleURLTypes"] isKindOfClass:NSArray.class]
        ? NSBundle.mainBundle.infoDictionary[@"CFBundleURLTypes"]
        : @[];
    for (NSDictionary *urlType in urlTypes) {
        NSArray *schemes = [urlType[@"CFBundleURLSchemes"] isKindOfClass:NSArray.class] ? urlType[@"CFBundleURLSchemes"] : @[];
        for (NSString *scheme in schemes) {
            if ([scheme isKindOfClass:NSString.class] && [scheme isEqualToString:requiredScheme]) {
                return YES;
            }
        }
    }
    return NO;
}

#pragma mark - Shared Credential Sign-In

- (void)pp_signInWithCredential:(FIRAuthCredential *)credential displayName:(NSString *_Nullable)name {
    NSString *expectedUID = [PPProRememberedAccountStore rolloutEnabled] ? [self.surfaceController.selectedRememberedAccountUID copy] : nil;
    NSString *authMethod = [self pp_authMethodForCredential:credential];
    __weak typeof(self) weakSelf = self;
    [self pp_prepareAuthenticationForMethod:authMethod
                                expectedUID:expectedUID
                                 completion:^(BOOL allowed,
                                              NSUUID * _Nullable ticket,
                                              id<PPProSessionSlotHandle> _Nullable slot,
                                              NSError * _Nullable prepError) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        if (!allowed) {
            [PPHUD dismiss];
            PPAdminSetLoginInProgress(NO);
            self.isAuthenticating = NO;
            [self pp_setInteractionEnabled:YES];
            [self pp_clearStagedAuthTransition];
            [self pp_refreshSurfaceState];
            [PPAlertHelper showErrorIn:self
                                 title:kLang(@"Error")
                              subtitle:prepError.localizedDescription ?: kLang(@"StatusLoginFailed")];
            return;
        }

        [PPProSessionCoordinator.shared authenticateStagedSlot:slot
                                              withCredential:credential
                                                 expectedUID:expectedUID
                                                  completion:^(FIRUser * _Nullable user, NSString * _Nullable authenticatedUID, NSError * _Nullable error) {
            [PPHUD dismiss];
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) {
                return;
            }

            self.isAuthenticating = NO;
            [self pp_setInteractionEnabled:YES];

            if ([error.domain isEqualToString:PPProSessionCoordinatorErrorDomain] && error.code == PPProSessionCoordinatorErrorIdentityMismatch) {
                // Never bootstrap a different identity chosen by the authentication provider.
                PPAdminSetLoginInProgress(YES);
                [self pp_setInteractionEnabled:NO];
                self.isAuthenticating = YES;
                void (^finishMismatch)(BOOL, NSError * _Nullable) = ^(BOOL recoveryRequired, NSError * _Nullable finalError) {
                    __strong typeof(weakSelf) innerSelf = weakSelf;
                    if (!innerSelf) return;
                    PPAdminSetLoginInProgress(NO);
                    innerSelf.isAuthenticating = NO;
                    [innerSelf pp_setInteractionEnabled:YES];
                    [innerSelf pp_clearStagedAuthTransition];
                    [innerSelf pp_refreshSurfaceState];
                    if (recoveryRequired) {
                        [PPAlertHelper showErrorIn:innerSelf
                                             title:kLang(@"Error")
                                          subtitle:finalError.localizedDescription ?: kLang(@"ProIdentityWrongAccount")];
                    } else {
                        [PPAlertHelper showErrorIn:innerSelf title:kLang(@"Error") subtitle:kLang(@"ProIdentityWrongAccount")];
                    }
                };
                if (ticket || slot || [PPProRememberedAccountStore rolloutEnabled]) {
                    [PPProSessionCoordinator.shared handleAuthenticationFailureForTicket:ticket
                                                                         provisionalSlot:slot
                                                                                   error:nil
                                                                     mismatchExpectedUID:expectedUID
                                                                              completion:finishMismatch];
                } else {
                    [UserManager.shared forceSecuritySignOutWithCompletion:^(NSError *logoutError) {
                        if (logoutError) {
                            [PPProSessionCoordinator.shared handleAuthenticationFailureForTicket:ticket
                                                                                 provisionalSlot:slot
                                                                                           error:logoutError
                                                                             mismatchExpectedUID:expectedUID
                                                                                      completion:finishMismatch];
                            return;
                        }
                        finishMismatch(NO, nil);
                    }];
                }
                return;
            }

            if (error || !user || !authenticatedUID.length) {
                PPAdminSetLoginInProgress(NO);
                [PPProSessionCoordinator.shared handleAuthenticationFailureForTicket:ticket
                                                                     provisionalSlot:slot
                                                                               error:error
                                                                 mismatchExpectedUID:nil
                                                                          completion:^(__unused BOOL recoveryRequired, NSError * _Nullable finalError) {
                    __strong typeof(weakSelf) innerSelf = weakSelf;
                    if (!innerSelf) return;
                    [innerSelf pp_clearStagedAuthTransition];
                    [innerSelf pp_refreshSurfaceState];
                    NSString *subtitle = [innerSelf pp_friendlyFirebaseAuthErrorMessage:error ?: finalError];
                    [PPAlertHelper showErrorIn:innerSelf title:kLang(@"Error") subtitle:subtitle];
                }];
                return;
            }

            if (expectedUID.length && ![user.uid isEqualToString:expectedUID]) {
                PPAdminSetLoginInProgress(YES);
                [self pp_setInteractionEnabled:NO];
                self.isAuthenticating = YES;
                [PPProSessionCoordinator.shared handleAuthenticationFailureForTicket:ticket
                                                                     provisionalSlot:slot
                                                                               error:nil
                                                                 mismatchExpectedUID:expectedUID
                                                                          completion:^(__unused BOOL recoveryRequired, NSError * _Nullable finalError) {
                    __strong typeof(weakSelf) innerSelf = weakSelf;
                    if (!innerSelf) return;
                    PPAdminSetLoginInProgress(NO);
                    innerSelf.isAuthenticating = NO;
                    [innerSelf pp_setInteractionEnabled:YES];
                    [innerSelf pp_clearStagedAuthTransition];
                    [innerSelf pp_refreshSurfaceState];
                    [PPAlertHelper showErrorIn:innerSelf
                                         title:kLang(@"Error")
                                      subtitle:finalError.localizedDescription ?: kLang(@"ProIdentityWrongAccount")];
                }];
                return;
            }

            NSString *trimmedName = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (trimmedName.length > 0 && (user.displayName.length == 0 || [user.displayName hasPrefix:@"user"])) {
                FIRUserProfileChangeRequest *changeRequest = [user profileChangeRequest];
                changeRequest.displayName = trimmedName;
                [changeRequest commitChangesWithCompletion:^(NSError * _Nullable profileError) {
                    if (profileError) {
                        DLog(@"[Auth] Failed to update displayName: %@", profileError.localizedDescription);
                    }
                }];
            }

            NSDictionary *extra = trimmedName.length > 0 ? @{@"UserName": trimmedName} : nil;
            NSString *maskedLabel = [PPProRememberedAccountStore maskedLabelForPhone:user.phoneNumber email:user.email];

            [PPHUD showIndeterminateIn:self.view title:kLang(@"Please wait") subtitle:kLang(@"StatusLoggingIn")];
            [user getIDTokenResultForcingRefresh:YES completion:^(__unused FIRAuthTokenResult * _Nullable tokenResult, NSError * _Nullable tokenError) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    __strong typeof(weakSelf) tokenSelf = weakSelf;
                    if (!tokenSelf) return;
                    if (tokenError) {
                        [PPHUD dismiss];
                        PPAdminSetLoginInProgress(NO);
                        [PPProSessionCoordinator.shared handleAuthenticationFailureForTicket:ticket
                                                                             provisionalSlot:slot
                                                                                       error:tokenError
                                                                         mismatchExpectedUID:nil
                                                                                  completion:^(__unused BOOL rec, NSError * _Nullable finalErr) {
                            __strong typeof(weakSelf) innerSelf = weakSelf;
                            if (!innerSelf) return;
                            [innerSelf pp_clearStagedAuthTransition];
                            [innerSelf pp_refreshSurfaceState];
                            [PPAlertHelper showErrorIn:innerSelf
                                                 title:kLang(@"Error")
                                              subtitle:[innerSelf pp_friendlyFirebaseAuthErrorMessage:tokenError ?: finalErr]];
                        }];
                        return;
                    }

                    // P0-02: Separate Authenticated (staged bootstrap) from Authorized (Pro verified & installed).
                    [[FUManager shared] ensureUserDocumentExistsForCurrentUserWithExtra:extra
                                                                             completion:^(NSError *documentError) {
                        dispatch_async(dispatch_get_main_queue(), ^{
                            __strong typeof(weakSelf) readySelf = weakSelf;
                            if (!readySelf) return;
                            if (documentError) {
                                DLog(@"[Auth] ensureUserDocument error: %@", documentError.localizedDescription);
                            }
                            [AppMgr checkIfUserWithUID:user.uid canAccessPro:^(BOOL allowed, NSDictionary * _Nullable userDoc, NSError * _Nullable accessError) {
                                dispatch_async(dispatch_get_main_queue(), ^{
                                    __strong typeof(weakSelf) gateSelf = weakSelf;
                                    if (!gateSelf) return;

                                    void (^abortStagedSession)(NSError * _Nullable, NSString * _Nullable) = ^(NSError * _Nullable causeErr, NSString * _Nullable alertSubtitle) {
                                        [PPHUD dismiss];
                                        PPAdminSetLoginInProgress(NO);
                                        [PPProSessionCoordinator.shared handleAuthenticationFailureForTicket:ticket
                                                                                             provisionalSlot:slot
                                                                                                       error:causeErr
                                                                                         mismatchExpectedUID:nil
                                                                                                  completion:^(__unused BOOL rec, __unused NSError * _Nullable fErr) {
                                            __strong typeof(weakSelf) innerSelf = weakSelf;
                                            if (!innerSelf) return;
                                            [innerSelf pp_clearStagedAuthTransition];
                                            [innerSelf pp_refreshSurfaceState];
                                            if (alertSubtitle.length > 0) {
                                                [PPAlertHelper showErrorIn:innerSelf title:kLang(@"Error") subtitle:alertSubtitle];
                                            }
                                        }];
                                    };

                                    void (^commitAuthorizedSessionAndRoute)(void) = ^{
                                        [PPProSessionCoordinator.shared completeAuthenticationForTicket:ticket
                                                                                        provisionalSlot:slot
                                                                                       authenticatedUID:user.uid
                                                                                            expectedUID:expectedUID
                                                                                            maskedLabel:maskedLabel
                                                                                                 method:authMethod
                                                                                      proAccessVerified:YES
                                                                                             completion:^(BOOL installed, NSError * _Nullable installError) {
                                            __strong typeof(weakSelf) innerSelf = weakSelf;
                                            if (!innerSelf) return;
                                            [innerSelf pp_clearStagedAuthTransition];
                                            if (!installed || ![[PPProSessionCoordinator.shared activeUID] isEqualToString:user.uid]) {
                                                [PPHUD dismiss];
                                                PPAdminSetLoginInProgress(NO);
                                                innerSelf.isAuthenticating = NO;
                                                [innerSelf pp_setInteractionEnabled:YES];
                                                [innerSelf pp_refreshSurfaceState];
                                                [PPAlertHelper showErrorIn:innerSelf
                                                                     title:kLang(@"Error")
                                                                  subtitle:installError.localizedDescription ?: kLang(@"StatusLoginFailed")];
                                                return;
                                            }
                                            [innerSelf pp_gatekeepServiceProviderForUID:user.uid];
                                        }];
                                    };

                                    if (accessError) {
                                        NSString *msg = [gateSelf pp_errorLooksLikeAppCheckFailure:accessError]
                                            ? kLang(@"StatusAppCheckInvalid")
                                            : kLang(@"StatusUserDocError");
                                        abortStagedSession(accessError, msg);
                                        return;
                                    }

                                    if (PPProLoginUserDocIsBlocked(userDoc ?: @{})) {
                                        gateSelf.noPermissionAttempts++;
                                        abortStagedSession(nil, kLang(@"StatusNoPartnerAccess"));
                                        return;
                                    }

                                    NSDictionary *onboarding = [userDoc[@"onboarding"] isKindOfClass:NSDictionary.class] ? userDoc[@"onboarding"] : @{};
                                    NSDictionary *applicationRoot = onboarding.count > 0 ? onboarding : userDoc;
                                    NSString *applicationStatus = [PPSafeString(applicationRoot[@"partnerApplicationStatus"]).lowercaseString
                                                                  stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                                    BOOL inReview = [@[@"pending", @"under_review"] containsObject:applicationStatus];
                                    gateSelf.hasProviderApplicationInReview = inReview;

                                    if (allowed || inReview || gateSelf.resumePartnerApplicationAfterAuth) {
                                        commitAuthorizedSessionAndRoute();
                                        return;
                                    }

                                    // Check staged delivery company membership before committing or rejecting.
                                    [PPDeliveryCompanyService.shared discoverCompanyMembershipsWithCompletion:^(NSArray<PPDeliveryCompanyProfile *> * _Nullable profiles, NSError * _Nullable membershipErr) {
                                        dispatch_async(dispatch_get_main_queue(), ^{
                                            __strong typeof(weakSelf) memberSelf = weakSelf;
                                            if (!memberSelf) return;
                                            BOOL requiresSel = NO;
                                            PPDeliveryCompanyProfile *profile = [PPDeliveryCompanyService.shared preferredProfileFromProfiles:profiles ?: @[] requiresSelection:&requiresSel];
                                            if (profile.companyID.length > 0) {
                                                commitAuthorizedSessionAndRoute();
                                                return;
                                            }
                                            [PPHUD dismiss];
                                            PPAdminSetLoginInProgress(NO);
                                            [memberSelf pp_setInteractionEnabled:YES];
                                            if (membershipErr) {
                                                [PPAlertHelper showThreeActionConfirmationIn:memberSelf
                                                                                       title:kLang(@"ProAccess_CheckFailedTitle")
                                                                                    subtitle:kLang(@"ProAccess_CheckFailedBody")
                                                                               primaryButton:kLang(@"TryAgain")
                                                                                primaryStyle:UIAlertActionStyleDefault
                                                                             secondaryButton:kLang(@"ProAccess_BecomePartner")
                                                                              secondaryStyle:UIAlertActionStyleDefault
                                                                              tertiaryButton:kLang(@"ProAccess_UseAnotherAccount")
                                                                               tertiaryStyle:UIAlertActionStyleDefault
                                                                                primaryBlock:^{
                                                    PPAdminSetLoginInProgress(YES);
                                                    [memberSelf pp_signInWithCredential:credential displayName:name];
                                                } secondaryBlock:^{
                                                    memberSelf.resumePartnerApplicationAfterAuth = YES;
                                                    commitAuthorizedSessionAndRoute();
                                                } tertiaryBlock:^{
                                                    abortStagedSession(nil, nil);
                                                }];
                                                return;
                                            }
                                            [PPAlertHelper showInfoIn:memberSelf
                                                                title:kLang(@"ProAccess_NotEnabledTitle")
                                                             subtitle:kLang(@"ProAccess_NotEnabledBody")
                                                        primaryButton:kLang(@"ProAccess_BecomePartner")
                                                      secondaryButton:kLang(@"ProAccess_UseAnotherAccount")
                                                         primaryBlock:^{
                                                memberSelf.resumePartnerApplicationAfterAuth = YES;
                                                commitAuthorizedSessionAndRoute();
                                            } secondaryBlock:^{
                                                abortStagedSession(nil, nil);
                                            }];
                                        });
                                    }];
                                });
                            }];
                        });
                    }];
                });
            }];
        }];
    }];
}

- (NSString *)pp_friendlyFirebaseAuthErrorMessage:(NSError *)error {
    if (!error) {
        return kLang(@"StatusLoginFailed");
    }

    NSInteger code = error.code;
    // Common FIRAuthErrorCode values
    if (code == 17005) { // userDisabled
        return kLang(@"ProLoginAccountDisabled");
    }
    if (code == 17009) { // wrongPassword
        return kLang(@"ProLoginWrongCredentials");
    }
    if (code == 17010) { // tooManyRequests
        return kLang(@"ProLoginTooManyRequests");
    }
    if (code == 17020) { // networkError
        return kLang(@"ProLoginNetworkError");
    }
    if (code == 17999) { // internalError
        if ([self pp_errorLooksLikeAppCheckFailure:error]) {
            return kLang(@"StatusAppCheckInvalid");
        }
    }
    if (code == 17044) { // invalidVerificationCode
        return kLang(@"ProLoginInvalidCode");
    }
    if (code == 17051) { // sessionExpired
        return kLang(@"ProLoginCodeExpired");
    }
    return error.localizedDescription ?: kLang(@"StatusLoginFailed");
}

#pragma mark - Service Provider Gate

- (void)pp_continueToProviderOnboarding {
    SceneDelegate *sceneDelegate = (SceneDelegate *)self.view.window.windowScene.delegate;
    if ([sceneDelegate isKindOfClass:SceneDelegate.class]) [sceneDelegate cancelPendingProAccessRouting];
    PPAdminSetLoginInProgress(NO);
    PPProviderApplicationStatusViewController *statusController = [[PPProviderApplicationStatusViewController alloc] init];
    statusController.prefersAutoPresentBecomeProvider = self.resumePartnerApplicationAfterAuth;
    self.resumePartnerApplicationAfterAuth = NO;
    self.surfaceController.providerApplicationIntent = NO;
    [self.navigationController setViewControllers:@[statusController] animated:YES];
}

- (void)pp_preflightDeliveryCompanyMembershipForUID:(NSString *)uid {
    [PPHUD showIndeterminateIn:self.view title:kLang(@"Please wait") subtitle:kLang(@"StatusLoggingIn")];
    __weak typeof(self) weakSelf = self;
    [PPDeliveryCompanyService.shared discoverCompanyMembershipsWithCompletion:^(NSArray<PPDeliveryCompanyProfile *> * _Nullable profiles,
                                                                                NSError * _Nullable error) {
        [PPHUD dismiss];
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) {
            return;
        }

        NSString *activeUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
        if (![activeUID isEqualToString:uid]) {
            PPAdminSetLoginInProgress(NO);
            return;
        }

        BOOL requiresSelection = NO;
        PPDeliveryCompanyProfile *profile = [PPDeliveryCompanyService.shared preferredProfileFromProfiles:profiles ?: @[]
                                                                                       requiresSelection:&requiresSelection];
        if (profile.companyID.length > 0) {
            DLog(@"[ProGate] delivery company membership granted uid=%@ company=%@ role=%@ selection=%@",
                 uid, profile.companyID, profile.role, requiresSelection ? @"required" : @"resolved");
            // A usable workspace becomes the dashboard company (several are
            // ordered by preferredProfileFromProfiles:); a restricted
            // membership is never remembered.
            if (!profile.isRestrictedWorkspace) {
                [PPDeliveryCompanyService.shared storeVerifiedProfile:profile];
            }
            PPAdminSetLoginInProgress(NO);

            SceneDelegate *sceneDelegate = (SceneDelegate *)self.view.window.windowScene.delegate;
            if ([sceneDelegate isKindOfClass:SceneDelegate.class]) {
                [sceneDelegate showDeliveryWorkspaceForProfile:profile hasProviderDashboard:NO animated:YES];
            } else {
                AdminDashboardViewController *dashboard =
                    [[AdminDashboardViewController alloc] initWithDeliveryCompanyProfile:profile];
                [self.navigationController setViewControllers:@[dashboard] animated:YES];
            }
            return;
        }

        if (error) {
            // Failure to check membership is not evidence of no membership.
            PPAdminSetLoginInProgress(NO);
            [self pp_setInteractionEnabled:YES];
            [PPAlertHelper showThreeActionConfirmationIn:self
                                        title:kLang(@"ProAccess_CheckFailedTitle")
                                     subtitle:kLang(@"ProAccess_CheckFailedBody")
                                primaryButton:kLang(@"TryAgain")
                                 primaryStyle:UIAlertActionStyleDefault
                              secondaryButton:kLang(@"ProAccess_BecomePartner")
                               secondaryStyle:UIAlertActionStyleDefault
                               tertiaryButton:kLang(@"ProAccess_UseAnotherAccount")
                                tertiaryStyle:UIAlertActionStyleDefault
                                 primaryBlock:^{
                __strong typeof(weakSelf) retrySelf = weakSelf;
                if (!retrySelf || ![PPProSessionCoordinator.shared.currentUser.uid isEqualToString:uid]) return;
                PPAdminSetLoginInProgress(YES);
                [retrySelf pp_gatekeepServiceProviderForUID:uid];
            } secondaryBlock:^{
                __strong typeof(weakSelf) onboardingSelf = weakSelf;
                if (!onboardingSelf || ![PPProSessionCoordinator.shared.currentUser.uid isEqualToString:uid]) return;
                onboardingSelf.resumePartnerApplicationAfterAuth = YES;
                [onboardingSelf pp_continueToProviderOnboarding];
            } tertiaryBlock:^{
                if ([PPProSessionCoordinator.shared.currentUser.uid isEqualToString:uid]) [UserManager.shared forceSecuritySignOutWithCompletion:nil];
            }];
            return;
        }
        PPAdminSetLoginInProgress(NO);
        [self pp_setInteractionEnabled:YES];
        if (self.hasProviderApplicationInReview) {
            [self pp_continueToProviderOnboarding];
            return;
        }
        [PPAlertHelper showInfoIn:self title:kLang(@"ProAccess_NotEnabledTitle")
                         subtitle:kLang(@"ProAccess_NotEnabledBody")
                    primaryButton:kLang(@"ProAccess_BecomePartner")
                  secondaryButton:kLang(@"ProAccess_UseAnotherAccount")
                     primaryBlock:^{
            __strong typeof(weakSelf) onboardingSelf = weakSelf;
            if (!onboardingSelf || ![PPProSessionCoordinator.shared.currentUser.uid isEqualToString:uid]) return;
            onboardingSelf.resumePartnerApplicationAfterAuth = YES;
            [onboardingSelf pp_continueToProviderOnboarding];
        } secondaryBlock:^{
            if ([PPProSessionCoordinator.shared.currentUser.uid isEqualToString:uid]) [UserManager.shared forceSecuritySignOutWithCompletion:nil];
        }];
    }];
}

- (void)pp_gatekeepServiceProviderForUID:(NSString *)uid {
    if (!uid.length) {
        [PPHUD dismiss];
        PPAdminSetLoginInProgress(NO);
        [PPAlertHelper showErrorIn:self title:kLang(@"Error") subtitle:kLang(@"StatusUserDocError")];
        [UserManager.shared forceSecuritySignOutWithCompletion:nil];
        return;
    }

    [PPHUD showIndeterminateIn:self.view title:kLang(@"Please wait") subtitle:kLang(@"StatusLoggingIn")];

    __weak typeof(self) weakSelf = self;
    [AppMgr checkIfUserWithUID:uid canAccessPro:^(BOOL allowed, NSDictionary * _Nullable userDoc, NSError * _Nullable error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self || ![PPProSessionCoordinator.shared.currentUser.uid isEqualToString:uid]) {
                return;
            }
            [PPHUD dismiss];
            if (error) {
                DLog(@"[ProGate] fetch error: %@", error.localizedDescription);
                if ([self pp_errorLooksLikeAppCheckFailure:error]) {
                    PPAdminSetLoginInProgress(NO);
                    [PPAlertHelper showErrorIn:self title:kLang(@"Error") subtitle:kLang(@"StatusAppCheckInvalid")];
                    return;
                }

                PPAdminSetLoginInProgress(NO);
                [PPAlertHelper showErrorIn:self title:kLang(@"Error") subtitle:kLang(@"StatusUserDocError")];
                [UserManager.shared forceSecuritySignOutWithCompletion:nil];
                return;
            }

            if (!allowed) {
                DLog(@"[ProGate] user authenticated but not yet approved for provider access uid=%@", uid);

                if (PPProLoginUserDocIsBlocked(userDoc ?: @{})) {
                    [UserManager.shared forceSecuritySignOutWithCompletion:nil];
                    PPAdminSetLoginInProgress(NO);
                    self.noPermissionAttempts++;
                    if (self.noPermissionAttempts == 1) {
                        [PPAlertHelper showErrorIn:self title:kLang(@"StatusAccessDenied") subtitle:kLang(@"StatusNoPartnerAccess")];
                    } else {
                        PPNoPermissionBottomSheetViewController *sheet = [[PPNoPermissionBottomSheetViewController alloc] init];
                        if (@available(iOS 15.0, *)) {
                            if (sheet.sheetPresentationController) {
                                sheet.sheetPresentationController.detents = @[[UISheetPresentationControllerDetent mediumDetent]];
                                sheet.sheetPresentationController.prefersGrabberVisible = YES;
                            }
                        }
                        [self presentViewController:sheet animated:YES completion:nil];
                    }
                    return;
                }

                if (self.resumePartnerApplicationAfterAuth) {
                    [self pp_continueToProviderOnboarding];
                    return;
                }
                NSDictionary *onboarding = [userDoc[@"onboarding"] isKindOfClass:NSDictionary.class] ? userDoc[@"onboarding"] : @{};
                NSDictionary *applicationRoot = onboarding.count > 0 ? onboarding : userDoc;
                NSString *applicationStatus = [PPSafeString(applicationRoot[@"partnerApplicationStatus"]).lowercaseString
                                              stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                self.hasProviderApplicationInReview = [@[@"pending", @"under_review"] containsObject:applicationStatus];
                [self pp_preflightDeliveryCompanyMembershipForUID:uid];
                return;
            }

            DLog(@"[ProGate] service provider access granted uid=%@", uid);
            if (self.resumePartnerApplicationAfterAuth) {
                [self pp_continueToProviderOnboarding];
                return;
            }
            [self pp_finishLoginAndStartUserStream];
        });
    }];
}

#pragma mark - Finish Login

- (void)pp_finishLoginAndStartUserStream {
    if (self.combinedReg) {
        [self.combinedReg remove];
        self.combinedReg = nil;
    }

    __weak typeof(self) weakSelf = self;
    self.combinedReg = [[FUManager shared] listenCombinedUser:^(UserModel * _Nullable user, NSError * _Nullable error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) {
                return;
            }

            if (error || !user) {
                PPAdminSetLoginInProgress(NO);
                [PPHUD dismiss];
                [self.combinedReg remove];
                self.combinedReg = nil;
                [PPAlertHelper showErrorIn:self title:kLang(@"Error")
                                subtitle:error.localizedDescription ?: kLang(@"StatusUserDocError")];
                if (![self pp_errorLooksLikeAppCheckFailure:error]) {
                    [UserManager.shared signOut];
                }
                return;
            }

            [UsrMgr p_cacheUser:user];
            [PPHUD dismiss];
            PPAdminSetLoginInProgress(NO);
            [[NSNotificationCenter defaultCenter] postNotificationName:UserManagerAuthStateDidChangeNotification object:nil];
        });
    }];
}

#pragma mark - Interaction Helpers

- (void)pp_setInteractionEnabled:(BOOL)enabled {
    self.surfaceController.isBusy = !enabled;
    [self pp_updatePhoneContinueStateAnimated:YES];
}

#pragma mark - Apple Nonce Helpers

- (NSString *)pp_randomNonce:(NSUInteger)length {
    NSString *characters = @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._";
    NSMutableString *string = [NSMutableString stringWithCapacity:length];
    uint8_t buffer[length];
    SecRandomCopyBytes(kSecRandomDefault, length, buffer);
    for (NSUInteger i = 0; i < length; i++) {
        [string appendFormat:@"%C", [characters characterAtIndex:buffer[i] % characters.length]];
    }
    return string;
}

- (NSString *)pp_sha256Nonce:(NSString *)input {
    const char *utf8 = [input UTF8String];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(utf8, (CC_LONG)strlen(utf8), digest);
    NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
        [hex appendFormat:@"%02x", digest[i]];
    }
    return hex;
}

#pragma mark - Error Helpers

- (BOOL)pp_errorLooksLikeAppCheckFailure:(NSError *_Nullable)error {
    if (![error isKindOfClass:NSError.class]) {
        return NO;
    }

    NSArray<NSString *> *messages = @[
        error.localizedDescription ?: @"",
        [self pp_authBackendMessageFromError:error] ?: @""
    ];
    for (NSString *message in messages) {
        NSString *lowercase = message.lowercaseString;
        if ([lowercase containsString:@"appcheck"] ||
            [lowercase containsString:@"app check"] ||
            [lowercase containsString:@"app attest"] ||
            [lowercase containsString:@"app check token is invalid"]) {
            return YES;
        }
    }

    NSError *underlying = error.userInfo[NSUnderlyingErrorKey];
    if ([underlying isKindOfClass:NSError.class] && underlying != error) {
        return [self pp_errorLooksLikeAppCheckFailure:underlying];
    }
    return NO;
}

- (NSString *)pp_authBackendMessageFromError:(NSError *_Nullable)error {
    if (!error) {
        return @"";
    }

    id payload = error.userInfo[kPPFIRAuthDeserializedResponseKey];
    NSString *message = [self pp_messageFromDeserializedPayload:payload];
    if (message.length) {
        return message;
    }

    NSError *underlying = error.userInfo[NSUnderlyingErrorKey];
    if ([underlying isKindOfClass:NSError.class]) {
        message = [self pp_messageFromDeserializedPayload:underlying.userInfo[kPPFIRAuthDeserializedResponseKey]];
        if (message.length) {
            return message;
        }
    }
    return @"";
}

- (NSString *)pp_messageFromDeserializedPayload:(id)payload {
    if (![payload isKindOfClass:NSDictionary.class]) {
        return @"";
    }

    NSDictionary *dictionary = (NSDictionary *)payload;
    NSString *message = [dictionary[@"message"] isKindOfClass:NSString.class] ? dictionary[@"message"] : @"";
    if (message.length) {
        return message;
    }

    id errorObject = [dictionary[@"error"] isKindOfClass:NSDictionary.class] ? dictionary[@"error"] : nil;
    if (errorObject) {
        message = [errorObject[@"message"] isKindOfClass:NSString.class] ? errorObject[@"message"] : @"";
    }
    return message;
}

@end
