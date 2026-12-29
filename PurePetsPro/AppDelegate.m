//
//  AppDelegate.m
//  PurePetsAdmin
//
//  Created by Mohammed Ahmed on 20/08/2025.
//

#import "AppDelegate.h"
#import "PPFulfillmentManager.h"
#import "PPStaffAuth.h"
#import "PPDeliveryCompanyService.h"
#import "SceneDelegate.h"
#import "PPFirebaseCompat.h"
#import "PPProInAppNotificationPresenter.h"
#import "PPProRememberedAccountStore.h"
#import "PPNotificationsManager.h"
#import "SDImageCache.h"
#import "SDImageCacheConfig.h"
#import <sys/utsname.h>
#import <CommonCrypto/CommonDigest.h>
@import FirebaseMessaging;
@import GoogleSignIn;
// AppDelegate.m
#if DEBUG
#import <Foundation/Foundation.h>
#endif
#import "FirebaseInstallations/FIRInstallations.h"
typedef NS_ENUM(NSInteger, PPProForegroundNotificationResult) {
    PPProForegroundNotificationUnhandled,
    PPProForegroundNotificationSuppressed,
    PPProForegroundNotificationShown
};

static NSString * const kPPProNotificationV2AppID = @"pro_ios";
static NSString * const kPPProNotificationV2BindingDefaultsKey = @"PPNotificationV2ProBindingV1";
static NSTimeInterval const kPPProNotificationLeaseRefreshLeadMillis = 24.0 * 60.0 * 60.0 * 1000.0;
static NSTimeInterval const kPPProNotificationBindingRecheckSeconds = 300.0;

static NSString *PPAdminRouteTrimmedString(id value)
{
    if (![value isKindOfClass:NSString.class]) return @"";
    return [(NSString *)value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static NSString *PPProFCMTokenHash(NSString *token)
{
    NSData *bytes = [token dataUsingEncoding:NSUTF8StringEncoding];
    if (!bytes.length) return @"";
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(bytes.bytes, (CC_LONG)bytes.length, digest);
    NSMutableString *hash = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
    for (NSUInteger i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [hash appendFormat:@"%02x", digest[i]];
    return hash;
}

static BOOL PPAdminIsCompanyDeliveryPayload(NSDictionary *payload)
{
    NSDictionary *safePayload = [payload isKindOfClass:NSDictionary.class] ? payload : @{};
    NSString *type = [PPAdminRouteTrimmedString(safePayload[@"type"]) lowercaseString];
    NSString *notificationType = [PPAdminRouteTrimmedString(safePayload[@"notificationType"]) lowercaseString];
    NSString *route = [PPAdminRouteTrimmedString(safePayload[@"route"]) lowercaseString];
    return [type hasPrefix:@"company_delivery"] ||
           [notificationType hasPrefix:@"company_delivery"] ||
           [route isEqualToString:@"fleet_partner"];
}

static BOOL PPAdminPayloadTargetsOtherApp(NSDictionary *payload)
{
    NSDictionary *safePayload = [payload isKindOfClass:NSDictionary.class] ? payload : @{};
    NSDictionary *data = [safePayload[@"data"] isKindOfClass:NSDictionary.class] ? safePayload[@"data"] : @{};
    NSString *targetApp = [PPAdminRouteTrimmedString(safePayload[@"targetApp"] ?: safePayload[@"targetAppId"] ?: safePayload[@"appId"] ?: data[@"targetApp"] ?: data[@"targetAppId"] ?: data[@"appId"]) lowercaseString];
    return targetApp.length > 0 && ![targetApp isEqualToString:@"pro_ios"];
}

/// The account a notification is addressed to: checks standard and nested keys across payload sources.
static NSString *PPProNotificationRecipientUID(NSDictionary *payload)
{
    NSDictionary *safePayload = [payload isKindOfClass:NSDictionary.class] ? payload : @{};
    NSDictionary *meta = [safePayload[@"meta"] isKindOfClass:NSDictionary.class] ? safePayload[@"meta"] : @{};
    NSDictionary *data = [safePayload[@"data"] isKindOfClass:NSDictionary.class] ? safePayload[@"data"] : @{};
    NSArray<NSString *> *candidateKeys = @[
        @"targetUid", @"targetUID", @"targetUserId", @"targetUserID",
        @"recipientUid", @"recipientUID", @"recipientId", @"recipient_uid",
        @"userId", @"userID", @"uid",
        @"driverUid", @"driverUID", @"providerUid", @"providerUID", @"deliveryUserId"
    ];
    for (NSDictionary *source in @[safePayload, meta, data]) {
        for (NSString *key in candidateKeys) {
            NSString *value = PPAdminRouteTrimmedString(source[key]);
            if (value.length > 0) return value;
        }
    }
    return @"";
}

static NSString *PPProCurrentSignedInUID(void)
{
    NSString *firUID = PPAdminRouteTrimmedString([PPProSessionCoordinator.shared activeUID]);
    if (firUID.length > 0) return firUID;
    if ([PPProSessionCoordinator.shared requiresTransitionRecovery]) return @"";
    NSString *userMgrUID = PPAdminRouteTrimmedString([UserManager shared].currentUser.uid ?: [UserManager shared].currentUser.ID);
    return userMgrUID;
}

/// A push reaches this device only while the device is bound to its
/// recipient. Unaddressed broadcast pushes (e.g. driver pool or company offers)
/// are accepted; pushes explicitly addressed to another account are rejected.
static BOOL PPProPushIsForSignedInAccount(NSDictionary *payload)
{
    NSString *currentUID = PPProCurrentSignedInUID();
    if (currentUID.length == 0) return NO;
    return [AppDelegate pp_notificationPayload:payload
                              isAddressedToUID:currentUID
                             requiresRecipient:NO];
}

static BOOL PPProPayloadHasSupportedSchema(NSDictionary *payload)
{
    NSDictionary *safePayload = [payload isKindOfClass:NSDictionary.class] ? payload : @{};
    NSDictionary *meta = [safePayload[@"meta"] isKindOfClass:NSDictionary.class] ? safePayload[@"meta"] : @{};
    NSDictionary *data = [safePayload[@"data"] isKindOfClass:NSDictionary.class] ? safePayload[@"data"] : @{};
    NSString *type = [PPAdminRouteTrimmedString(safePayload[@"notificationType"] ?: safePayload[@"type"] ?: safePayload[@"eventType"] ?: safePayload[@"templateKey"] ?: data[@"notificationType"] ?: data[@"type"]) lowercaseString];
    type = [type stringByReplacingOccurrencesOfString:@"." withString:@"_"];
    type = [type stringByReplacingOccurrencesOfString:@"-" withString:@"_"];
    BOOL isProviderOrderCancellation = [type isEqualToString:@"provider_order_cancelled"];

    id rawSchema = safePayload[@"schemaVersion"] ?: meta[@"schemaVersion"] ?: data[@"schemaVersion"];
    if (!rawSchema) return !isProviderOrderCancellation;

    NSString *schema = @"";
    if ([rawSchema isKindOfClass:NSString.class]) {
        schema = [PPAdminRouteTrimmedString(rawSchema) lowercaseString];
    } else if ([rawSchema isKindOfClass:NSNumber.class]) {
        schema = [[(NSNumber *)rawSchema stringValue] lowercaseString];
    }
    if (schema.length == 0) return NO;

    static NSSet<NSString *> *supportedSchemas;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        supportedSchemas = [NSSet setWithArray:@[
            @"1", @"2", @"1.0", @"1.0.0", @"2.0", @"2.0.0",
            @"order.lifecycle.v1", @"order.lifecycle.v2",
            @"order.fulfillment.v1", @"order.fulfillment.v2",
            @"delivery.v1", @"delivery.v2",
            @"company.delivery.v1", @"driver.task.v1",
            @"fleet_partner", @"fulfillment_order"
        ]];
    });
    if (![supportedSchemas containsObject:schema] &&
        ![schema hasPrefix:@"order."] &&
        ![schema hasPrefix:@"delivery."] &&
        ![schema hasPrefix:@"fulfillment."] &&
        ![schema hasPrefix:@"driver."] &&
        ![schema hasPrefix:@"company."]) {
        return NO;
    }
    if (!isProviderOrderCancellation) return YES;

    NSString *notificationID = PPAdminRouteTrimmedString(safePayload[@"notificationId"]);
    if (notificationID.length == 0) notificationID = PPAdminRouteTrimmedString(meta[@"notificationId"]);
    if (notificationID.length == 0) notificationID = PPAdminRouteTrimmedString(data[@"notificationId"]);
    NSString *fulfillmentID = PPAdminRouteTrimmedString(safePayload[@"fulfillmentId"] ?: safePayload[@"fulfillmentID"]);
    if (fulfillmentID.length == 0) fulfillmentID = PPAdminRouteTrimmedString(meta[@"fulfillmentId"] ?: meta[@"fulfillmentID"]);
    if (fulfillmentID.length == 0) fulfillmentID = PPAdminRouteTrimmedString(data[@"fulfillmentId"] ?: data[@"fulfillmentID"]);
    if (![schema isEqualToString:@"2"] && ![schema isEqualToString:@"2.0"] && ![schema hasPrefix:@"order.fulfillment"] &&
        (notificationID.length == 0 || notificationID.length > 500 || [notificationID containsString:@"/"] ||
         fulfillmentID.length == 0 || fulfillmentID.length > 500 || [fulfillmentID containsString:@"/"])) {
        return NO;
    }

    BOOL hasProIOSAudience = NO;
    for (NSDictionary *source in @[safePayload, meta, data]) {
        NSString *targetApp = [PPAdminRouteTrimmedString(source[@"targetApp"] ?: source[@"targetAppId"] ?: source[@"appId"]) lowercaseString];
        if (targetApp.length > 0) {
            if (![targetApp isEqualToString:@"pro_ios"]) return NO;
            hasProIOSAudience = YES;
        }

        id appIDs = source[@"targetApps"] ?: source[@"appIds"];
        if ([appIDs isKindOfClass:NSArray.class]) {
            for (id appID in (NSArray *)appIDs) {
                if ([[PPAdminRouteTrimmedString(appID) lowercaseString] isEqualToString:@"pro_ios"]) {
                    hasProIOSAudience = YES;
                    break;
                }
            }
        }
    }
    return hasProIOSAudience;
}

static NSString *PPProNormalizedNotificationType(NSDictionary *payload)
{
    NSDictionary *safePayload = [payload isKindOfClass:NSDictionary.class] ? payload : @{};
    NSString *value = PPAdminRouteTrimmedString(safePayload[@"notificationType"] ?: safePayload[@"type"] ?: safePayload[@"eventType"] ?: safePayload[@"templateKey"]);
    value = value.lowercaseString;
    value = [value stringByReplacingOccurrencesOfString:@"." withString:@"_"];
    value = [value stringByReplacingOccurrencesOfString:@"-" withString:@"_"];
    return value;
}

static BOOL PPProIsProviderOrderCancelledPayload(NSDictionary *payload)
{
    return [PPProNormalizedNotificationType(payload) isEqualToString:@"provider_order_cancelled"];
}

static NSString *PPProOrderReferenceFromPayload(NSDictionary *payload)
{
    NSDictionary *safePayload = [payload isKindOfClass:NSDictionary.class] ? payload : @{};
    for (NSString *key in @[@"orderNumber", @"parentOrderNumber", @"orderReference", @"orderId", @"parentOrderId"]) {
        NSString *value = PPAdminRouteTrimmedString(safePayload[key]);
        if (value.length > 0) return value;
    }
    return @"";
}

static NSString *PPProLocalizedProviderCancellationTitle(NSDictionary *payload, NSString *fallback)
{
    NSString *format = kLang(@"pp_pro_notification_order_cancelled_title_format");
    NSString *orderReference = PPProOrderReferenceFromPayload(payload);
    if (format.length > 0 && ![format isEqualToString:@"pp_pro_notification_order_cancelled_title_format"] && orderReference.length > 0) {
        return [NSString stringWithFormat:format, orderReference];
    }
    NSString *title = kLang(@"pp_pro_notification_order_cancelled_title");
    return title.length > 0 && ![title isEqualToString:@"pp_pro_notification_order_cancelled_title"] ? title : (fallback ?: @"");
}

static NSString *PPProLocalizedProviderCancellationBody(NSString *fallback)
{
    NSString *body = kLang(@"pp_pro_notification_order_cancelled_body");
    return body.length > 0 && ![body isEqualToString:@"pp_pro_notification_order_cancelled_body"] ? body : (fallback ?: @"");
}

static NSString *PPAdminNotificationEnvironment(void)
{
    NSString *configuredEnvironment = [PPAdminRouteTrimmedString(
        [NSBundle.mainBundle objectForInfoDictionaryKey:@"PPNotificationsEnvironment"]
    ) lowercaseString];
    if ([configuredEnvironment isEqualToString:@"sandbox"] ||
        [configuredEnvironment isEqualToString:@"production"]) {
        return configuredEnvironment;
    }

    // Pro is connected to the production Firebase project in every build
    // configuration. This value selects the Notifications V2 event audience;
    // it is independent from the APNs development/production entitlement.
    return @"production";
}

static NSString *PPAdminCurrentDeviceModel(void)
{
    struct utsname systemInfo;
    if (uname(&systemInfo) != 0) {
        return PPAdminRouteTrimmedString(UIDevice.currentDevice.model);
    }
    return [NSString stringWithCString:systemInfo.machine encoding:NSUTF8StringEncoding] ?: @"";
}

static NSString * const kPPDriverCockpitShouldRefreshNotification = @"PPDriverCockpitShouldRefreshNotification";

/// UsersCol marks official workforce accounts with accountType "staff". Pro
/// hosts such an account only as a workforce driver (see Infra
/// STAFF_SCOPE_HOST_APP_IDS); the backend still authorizes every binding.
static BOOL PPProUserDocIsStaffAccount(NSDictionary *userDoc)
{
    if (![userDoc isKindOfClass:NSDictionary.class]) return NO;
    return [[PPAdminRouteTrimmedString(userDoc[@"accountType"]) lowercaseString] isEqualToString:@"staff"];
}

/// A push about the recipient's own driver task: workforce "driver_task"
/// (FULFILLMENT_V1 or COMPANY_DELIVERY_REQUEST) or partner "fleet_partner"
/// with partner company or partner fulfillment authority. Company and dispatcher pushes carry no task
/// authority and are not matched.
static BOOL PPProIsDriverTaskPayload(NSDictionary *payload)
{
    NSDictionary *safePayload = [payload isKindOfClass:NSDictionary.class] ? payload : @{};
    NSDictionary *data = [safePayload[@"data"] isKindOfClass:NSDictionary.class] ? safePayload[@"data"] : @{};
    NSString *route = [PPAdminRouteTrimmedString(safePayload[@"route"] ?: data[@"route"]) lowercaseString];
    NSString *authority = [PPAdminRouteTrimmedString(safePayload[@"authority"] ?: data[@"authority"]) uppercaseString];
    NSString *taskId = PPAdminRouteTrimmedString(safePayload[@"taskId"] ?: data[@"taskId"] ?: safePayload[@"orderId"] ?: data[@"orderId"]);
    if (taskId.length == 0) return NO;
    if ([route isEqualToString:@"driver_task"]) {
        return authority.length == 0 || [authority isEqualToString:@"FULFILLMENT_V1"] || [authority isEqualToString:@"COMPANY_DELIVERY_REQUEST"];
    }
    if (![route isEqualToString:@"fleet_partner"]) return NO;
    if ([authority isEqualToString:@"PARTNER_FULFILLMENT_V1"]) {
        NSString *company = PPAdminRouteTrimmedString(safePayload[@"carrierId"] ?: data[@"carrierId"] ?: safePayload[@"companyId"] ?: data[@"companyId"]);
        NSString *task = PPAdminRouteTrimmedString(safePayload[@"taskId"] ?: data[@"taskId"] ?: safePayload[@"requestId"] ?: data[@"requestId"]);
        return company.length && company.length <= 128 && ![company containsString:@"/"] &&
            task.length && task.length <= 256 && ![task containsString:@"/"];
    }
    return [authority isEqualToString:@"PARTNER_COMPANY_REQUEST"] || authority.length == 0;
}

@interface AppDelegate ()
@property (nonatomic, assign) FIRAuthStateDidChangeListenerHandle authStateHandle;
@property (nonatomic, strong, nullable) FIRAuth *authStateOwner;
@property (nonatomic, strong, nullable) id<NSObject> activeRuntimeObserver;
@property (nonatomic, strong, nullable) id<NSObject> sessionSuspendObserver;
@property (nonatomic, strong, nullable) id<NSObject> sessionCommitObserver;
@property (nonatomic, strong, nullable) id<NSObject> sessionRollbackObserver;
@property (nonatomic, strong, nullable) id<NSObject> sessionRecoveryObserver;
@property (nonatomic, copy) NSString *apnsTokenHexString;
@property (nonatomic, assign) BOOL notificationV2RegistrationInFlight;
@property (nonatomic, assign) BOOL notificationV2RegistrationNeedsForegroundRetry;
@property (nonatomic, assign) NSTimeInterval notificationV2LastRenewalAt;
@property (nonatomic, copy) NSString *notificationV2PendingReason;
@property (nonatomic, assign) BOOL notificationV2LogoutBarrierActive;
@property (nonatomic, assign) NSUInteger notificationV2LifecycleEpoch;
@property (nonatomic, strong) NSMutableArray *notificationV2LogoutBarrierWaiters;
@property (nonatomic, copy) NSString *notificationV2DriverCatchUpUID;
@property (nonatomic, strong) NSDate *notificationV2DriverCatchUpAt;
@property (nonatomic, assign) BOOL notificationV2TokenRotationInFlight;
@property (nonatomic, copy) NSString *notificationV2RotationPendingReason;
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *pp_unclaimedOrderReference;
@property (nonatomic, copy) NSString *pp_lastOrderResponseID;
@property (nonatomic, copy) NSDate *pp_lastOrderResponseDate;

- (void)pp_finishNotificationV2RegistrationCycle;
- (void)pp_resolveNotificationRegistrationFCMTokenWithCompletion:(void (^)(NSString * _Nullable token))completion;
- (void)pp_releaseNotificationV2LogoutBarrierWaiters;
- (BOOL)pp_hasCurrentNotificationV2BindingForUID:(NSString *)uid;
- (void)pp_handleApplicationDidBecomeActive:(NSNotification *)notification;
- (void)pp_handleDriverWorkspaceConfirmed:(NSNotification *)notification;
- (void)pp_removeDeliveredNotificationsNotForSignedInAccount;
- (void)pp_releaseNotificationV2BindingForAccountChangeThen:(dispatch_block_t)next;
- (BOOL)pp_notificationV2RegistrationIsCurrentForUID:(NSString *)uid epoch:(NSUInteger)epoch;
- (void)pp_compensateStaleNotificationV2Registration:(NSDictionary *)response
                                                  uid:(NSString *)uid
                                       installationId:(NSString *)installationId
                                           environment:(NSString *)environment
                                            completion:(dispatch_block_t)completion;
@end

@implementation AppDelegate

+ (BOOL)pp_isNotificationPayloadRoutable:(NSDictionary *)payload
{
    // Inbox rows carry no push stamp, so an unaddressed payload stays
    // routable here; one addressed to another account never is.
    return PPProPayloadHasSupportedSchema(payload) && !PPAdminPayloadTargetsOtherApp(payload) &&
        [self pp_notificationPayload:payload isAddressedToUID:[PPProSessionCoordinator.shared activeUID] requiresRecipient:NO];
}

+ (BOOL)pp_notificationPayload:(NSDictionary *)payload
              isAddressedToUID:(NSString *)uid
             requiresRecipient:(BOOL)requiresRecipient
{
    NSString *accountUID = PPAdminRouteTrimmedString(uid);
    if (![payload isKindOfClass:NSDictionary.class] || accountUID.length == 0) return NO;
    NSString *inboxOwner = PPAdminRouteTrimmedString(payload[@"targetUserID"]);
    if (inboxOwner.length && ![inboxOwner isEqualToString:accountUID]) return NO;
    NSString *recipientUID = PPProNotificationRecipientUID(payload);
    if (recipientUID.length == 0) return !requiresRecipient;
    return [recipientUID isEqualToString:accountUID];
}

static SceneDelegate *PPProActiveSceneDelegate(void)
{
    NSSet<UIScene *> *connectedScenes = UIApplication.sharedApplication.connectedScenes;
    for (UIScene *scene in connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) {
            continue;
        }
        if (scene.activationState == UISceneActivationStateForegroundActive ||
            scene.activationState == UISceneActivationStateForegroundInactive) {
            id delegate = scene.delegate;
            if ([delegate isKindOfClass:SceneDelegate.class]) {
                return (SceneDelegate *)delegate;
            }
        }
    }
    for (UIScene *scene in connectedScenes) {
        id delegate = scene.delegate;
        if ([delegate isKindOfClass:SceneDelegate.class]) {
            return (SceneDelegate *)delegate;
        }
    }
    return nil;
}

extern BOOL PP_TouchDotsEnabled;

- (void)pp_storeFCMToken:(NSString *)token {
    NSString *safeToken = PPAdminRouteTrimmedString(token);
    if (safeToken.length == 0) {
        return;
    }

    self.fcmToken = safeToken;
    PPNotifications.deviceToken = safeToken;
}

- (void)pp_resolveCurrentFCMTokenWithCompletion:(void (^)(NSString * _Nullable token))completion {
    NSString *resolvedToken = PPAdminRouteTrimmedString(self.fcmToken);
    if (resolvedToken.length == 0) {
        resolvedToken = PPAdminRouteTrimmedString([FIRMessaging messaging].FCMToken);
    }
    if (resolvedToken.length > 0) {
        if (completion) completion(resolvedToken);
        return;
    }

    [[FIRMessaging messaging] tokenWithCompletion:^(NSString * _Nullable token, NSError * _Nullable error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSString *safeToken = PPAdminRouteTrimmedString(token);
            if (safeToken.length > 0) {
                [self pp_storeFCMToken:safeToken];
            } else if (error) {
                DLog(@"[FIRMessaging] Unable to resolve current FCM token: %@", error.localizedDescription);
            }
            if (completion) completion(safeToken.length > 0 ? safeToken : nil);
        });
    }];
}


// Registration must resolve the Firebase token after the current APNs token
// has been forwarded. A previously cached FCM token is not proof of a live
// Apple transport or a current server lease.
- (void)pp_resolveNotificationRegistrationFCMTokenWithCompletion:(void (^)(NSString * _Nullable token))completion {
    if (self.apnsTokenHexString.length == 0) {
        if (completion) completion(nil);
        return;
    }
    [[FIRMessaging messaging] tokenWithCompletion:^(NSString * _Nullable token, NSError * _Nullable error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSString *safeToken = error ? @"" : PPAdminRouteTrimmedString(token);
            if (safeToken.length > 0) [self pp_storeFCMToken:safeToken];
            if (completion) completion(safeToken.length > 0 ? safeToken : nil);
        });
    }];
}

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
#if DEBUG
    if ([NSProcessInfo.processInfo.arguments containsObject:@"-PPProIdentityPortalUITest"]) {
        // Presentation-only test launch. Do not initialize Firebase, Auth or push.
        [self setupAppAppearance];
        return YES;
    }
#endif
    
    // PPImageCollectionRow auto-registers via +load — no manual registration needed.

    // Configure Firebase as early as possible for Messaging/Auth consumers.
    [AppMgr configureFirebase];
    
    // In AppDelegate.m - application:didFinishLaunchingWithOptions:
    [[NSUserDefaults standardUserDefaults] setBool:NO forKey:@"_UIConstraintBasedLayoutLogUnsatisfiable"];
    
 
    [self setupAppAppearance];          // keep your existing method
    NSString *lang = [Language currentLanguageCode];
    [Language userSelectedLanguage:lang];

    
    [[NSUserDefaults standardUserDefaults] setObject:@[lang] forKey:@"AppleLanguages"];

    DLog(@"AppleLanguages  lang %@" ,lang);
    // --- Push Notifications ---
    // Set Firebase Messaging delegate
    [FIRMessaging messaging].delegate = self;
    
    // Start token sync observer
    [self pp_registerForAdminTokenSync];

    // A failed V2 registration must get another chance after a server-side
    // eligibility correction even when APNs/FCM do not issue a new token.
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(pp_handleApplicationDidBecomeActive:)
                                                 name:UIApplicationDidBecomeActiveNotification
                                               object:nil];
    // Fleet access can arrive after the first registration attempt while the
    // app stays open; a confirmed driver workspace gets push registration too.
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(pp_handleDriverWorkspaceConfirmed:)
                                                 name:PPDeliveryDriverWorkspaceConfirmedNotification
                                               object:nil];
    
    // Request permissions and register for remote notifications
    [self registerForRemoteNotifications];

    // ✅ iOS 12 fallback (no SceneDelegate)
        if (@available(iOS 13.0, *)) {
            // handled by SceneDelegate
        } else {
            self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
            AdminLoginViewController *rootVC = [AdminLoginViewController new];
            PPNavigationController *nav = [[PPNavigationController alloc] initWithRootViewController:rootVC];
            self.window.rootViewController = nav;
            [self.window makeKeyAndVisible];
        }
    
    
    return YES;
}


#pragma mark - UISceneSession lifecycle (iOS 13+)

- (UISceneConfiguration *)application:(UIApplication *)application
  configurationForConnectingSceneSession:(UISceneSession *)connectingSceneSession
                               options:(UISceneConnectionOptions *)options API_AVAILABLE(ios(13.0)) {
    UISceneConfiguration *config = [[UISceneConfiguration alloc] initWithName:@"Default Configuration"
                                                                 sessionRole:connectingSceneSession.role];
    config.delegateClass = [SceneDelegate class];
    return config;
}

- (BOOL)application:(UIApplication *)application
            openURL:(NSURL *)url
            options:(NSDictionary<UIApplicationOpenURLOptionsKey,id> *)options
{
    (void)application;
    (void)options;
    if ([GIDSignIn.sharedInstance handleURL:url]) {
        return YES;
    }
    return [PPProSessionCoordinator.shared canHandleAuthURL:url];
}

// ===============================  NOTIFICATIONS ===========================================================//



#pragma mark - Remote Notifications Registration

- (void)registerForRemoteNotifications {
    if ([UNUserNotificationCenter class] != nil) {
        // iOS 10 or later
        UNUserNotificationCenter *center = [UNUserNotificationCenter currentNotificationCenter];
        center.delegate = self;
        [center requestAuthorizationWithOptions:(UNAuthorizationOptionAlert | UNAuthorizationOptionSound | UNAuthorizationOptionBadge)
                              completionHandler:^(BOOL granted, NSError * _Nullable error) {
            if (error) {
                DLog(@"Error requesting notification authorization: %@", error);
            }
        }];
    } else {
        // iOS 9 or earlier
        UIUserNotificationType allNotificationTypes = (UIUserNotificationTypeSound | UIUserNotificationTypeAlert | UIUserNotificationTypeBadge);
        UIUserNotificationSettings *settings = [UIUserNotificationSettings settingsForTypes:allNotificationTypes categories:nil];
        [[UIApplication sharedApplication] registerUserNotificationSettings:settings];
    }
    
    [[UIApplication sharedApplication] registerForRemoteNotifications];
}

#pragma mark - APNs Token Methods

// This method is called when APNs has assigned the device a unique token
- (void)application:(UIApplication *)application didRegisterForRemoteNotificationsWithDeviceToken:(NSData *)deviceToken {
    // Convert device token to string
    const char *data = [deviceToken bytes];
    NSMutableString *tokenString = [NSMutableString string];
    for (NSUInteger i = 0; i < [deviceToken length]; i++) {
        [tokenString appendFormat:@"%02.2hhX", data[i]];
    }

    self.apnsTokenHexString = [tokenString copy];
    DLog(@"[NotificationsV2] APNs token updated. reason=apns_registration hasToken=%@", self.apnsTokenHexString.length > 0 ? @"yes" : @"no");

    // Forward APNs token across active/staged FirebaseAuth slots (Phone Auth + reCAPTCHA).
    [[PPProSessionCoordinator shared] setAPNSTokenForActiveAuths:deviceToken];
    // Forward the token to Firebase Messaging
    [FIRMessaging messaging].APNSToken = deviceToken;
    [self pp_attemptNotificationV2RegistrationForReason:@"apns_registration"];
}

// This method is called if APNs registration fails
- (void)application:(UIApplication *)application didFailToRegisterForRemoteNotificationsWithError:(NSError *)error {
    self.apnsTokenHexString = nil;
    self.notificationV2RegistrationNeedsForegroundRetry = YES;
    DLog(@"[FIRMessaging] Failed to register for remote notifications: %@", error);
}

#pragma mark - FIRMessagingDelegate Methods

// This method is called whenever FCM receives a new registration token
- (void)messaging:(FIRMessaging *)messaging didReceiveRegistrationToken:(NSString *)fcmToken {
    (void)messaging;
    NSString *safeToken = PPAdminRouteTrimmedString(fcmToken);
    if (safeToken.length == 0) {
        return;
    }
    DLog(@"[NotificationsV2] FCM token updated. reason=fcm_refresh hasToken=yes");
    [self pp_storeFCMToken:safeToken];
    
    // Send token to your server if needed
    [self sendTokenToServer:safeToken];
    
    // Post notification that token has been updated
    [[NSNotificationCenter defaultCenter] postNotificationName:@"FCMTokenUpdated" object:safeToken];
}

#pragma mark - Handle Token

- (void)pp_attachAuthStateListenerToActiveAuth {
    if (self.authStateHandle) {
        if (self.authStateOwner) {
            [self.authStateOwner removeAuthStateDidChangeListener:self.authStateHandle];
        }
        self.authStateHandle = nil;
        self.authStateOwner = nil;
    }
    FIRAuth *activeAuth = [PPProSessionCoordinator.shared activeAuth];
    if (!activeAuth && ![PPProRememberedAccountStore rolloutEnabled]) {
        activeAuth = [FIRAuth auth];
    }
    if (!activeAuth) return;
    self.authStateOwner = activeAuth;
    __weak typeof(self) weakSelf = self;
    self.authStateHandle = [activeAuth addAuthStateDidChangeListener:^(FIRAuth * _Nonnull auth, FIRUser * _Nullable user) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;

        // Notification Center belongs to one login at a time.
        [strongSelf pp_removeDeliveredNotificationsNotForSignedInAccount];
        NSString *uid = PPAdminRouteTrimmedString([PPProSessionCoordinator.shared activeUID]);
        if (auth == [PPProSessionCoordinator.shared activeAuth] && uid.length == 0) {
            uid = PPAdminRouteTrimmedString(user.uid);
        }
        NSDictionary *binding = [NSUserDefaults.standardUserDefaults dictionaryForKey:kPPProNotificationV2BindingDefaultsKey];
        NSString *boundUID = [binding isKindOfClass:NSDictionary.class] ? PPAdminRouteTrimmedString(binding[@"uid"]) : @"";
        // UserManager's logout holds the barrier and releases its own binding.
        // Any other sign-out or account switch would leave this device bound
        // to the previous login, which then keeps receiving that account's pushes.
        BOOL leftForeignBinding = !strongSelf.notificationV2LogoutBarrierActive &&
            boundUID.length > 0 && ![boundUID isEqualToString:uid];
        if (uid.length == 0) {
            [[UNUserNotificationCenter currentNotificationCenter] setBadgeCount:0 withCompletionHandler:nil];
            if (leftForeignBinding) [strongSelf pp_releaseNotificationV2BindingForAccountChangeThen:nil];
            return;
        }
        if (leftForeignBinding) {
            [[UNUserNotificationCenter currentNotificationCenter] setBadgeCount:0 withCompletionHandler:nil];
            [strongSelf pp_releaseNotificationV2BindingForAccountChangeThen:^{
                [strongSelf pp_attemptNotificationV2RegistrationForReason:@"account_switch"];
            }];
            return;
        }
        
        [strongSelf pp_resolveCurrentFCMTokenWithCompletion:^(NSString * _Nullable token) {
            if (token.length > 0) {
                [strongSelf pp_storeFCMToken:token];
            }
        }];
        [strongSelf pp_attemptNotificationV2RegistrationForReason:@"auth_change"];
    }];
}

- (void)pp_registerForAdminTokenSync {
    __weak typeof(self) weakSelf = self;
    [[PPProSessionCoordinator shared] registerNotificationBarrierHandler:^(NSString * _Nonnull reason, void (^ _Nonnull done)(NSError * _Nullable)) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            if (done) done(nil);
            return;
        }
        [strongSelf pp_beginNotificationV2LogoutBarrierWithCompletion:^{
            NSString *mappedReason = [reason isEqualToString:kPPNotificationDeactivationReasonLogout]
                ? kPPNotificationDeactivationReasonLogout
                : kPPNotificationDeactivationReasonAccountSwitch;
            BOOL hasActiveSession = ([PPProSessionCoordinator.shared activeFunctions] != nil &&
                                     [PPProSessionCoordinator.shared activeUID].length > 0);
            __block BOOL barrierCompleted = NO;
            void (^completeBarrierOnce)(NSError * _Nullable) = ^(NSError * _Nullable err) {
                dispatch_block_t deliver = ^{
                    if (barrierCompleted) return;
                    barrierCompleted = YES;
                    if (done) done(err);
                };
                if (NSThread.isMainThread) deliver();
                else dispatch_async(dispatch_get_main_queue(), deliver);
            };
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6.0 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                if (barrierCompleted) return;
                DLog(@"[PPNotificationsV2] coordinator barrier timeout | reason=%@ hasActive=%@",
                      mappedReason, hasActiveSession ? @"yes" : @"no");
                NSError *timeoutErr = hasActiveSession
                    ? [NSError errorWithDomain:@"PPNotificationsManager"
                                          code:408
                                      userInfo:@{NSLocalizedDescriptionKey: @"Notification deactivation timed out"}]
                    : nil;
                completeBarrierOnce(timeoutErr);
            });
            void (^finishBarrier)(NSError * _Nullable) = ^(NSError * _Nullable deactivateError) {
                [PPNotifications invalidateLocalDeviceTokenWithCompletion:^(NSError * _Nullable rotErr) {
                    NSError *barrierError = deactivateError ?: rotErr;
                    completeBarrierOnce(barrierError);
                }];
            };
            if (hasActiveSession) {
                [PPNotifications deactivateNotificationDeviceV2WithReason:mappedReason completion:finishBarrier];
            } else {
                finishBarrier(nil);
            }
        }];
    }];

    // Clear Notification Center, pending requests, badge and driver catch-up timers immediately on suspend.
    if (!self.sessionSuspendObserver) {
        self.sessionSuspendObserver = [[NSNotificationCenter defaultCenter] addObserverForName:PPProSessionDidSuspendNotification
                                                                                        object:nil
                                                                                         queue:NSOperationQueue.mainQueue
                                                                                    usingBlock:^(__unused NSNotification * _Nonnull note) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            strongSelf.pp_unclaimedOrderReference = nil;
            strongSelf.notificationV2DriverCatchUpUID = @"";
            strongSelf.notificationV2DriverCatchUpAt = nil;
            UNUserNotificationCenter *center = [UNUserNotificationCenter currentNotificationCenter];
            [center removeAllDeliveredNotifications];
            [center removeAllPendingNotificationRequests];
            if (@available(iOS 16.0, *)) {
                [center setBadgeCount:0 withCompletionHandler:nil];
            }
        }];
    }

    // Only lower the Notification V2 logout barrier once coordinator commit or rollback completes.
    if (!self.sessionCommitObserver) {
        self.sessionCommitObserver = [[NSNotificationCenter defaultCenter] addObserverForName:PPProSessionDidCommitNotification
                                                                                       object:nil
                                                                                        queue:NSOperationQueue.mainQueue
                                                                                   usingBlock:^(__unused NSNotification * _Nonnull note) {
            [weakSelf pp_endNotificationV2LogoutBarrier];
        }];
    }
    if (!self.sessionRollbackObserver) {
        self.sessionRollbackObserver = [[NSNotificationCenter defaultCenter] addObserverForName:PPProSessionTransitionDidRollbackNotification
                                                                                         object:nil
                                                                                          queue:NSOperationQueue.mainQueue
                                                                                     usingBlock:^(__unused NSNotification * _Nonnull note) {
            [weakSelf pp_endNotificationV2LogoutBarrier];
        }];
    }
    if (!self.sessionRecoveryObserver) {
        self.sessionRecoveryObserver = [[NSNotificationCenter defaultCenter] addObserverForName:PPProSessionTransitionRecoveryRequiredNotification
                                                                                         object:nil
                                                                                          queue:NSOperationQueue.mainQueue
                                                                                     usingBlock:^(__unused NSNotification * _Nonnull note) {
            [weakSelf pp_endNotificationV2LogoutBarrier];
        }];
    }

    // 1. Resolve the current token and register the V2 device binding.
    [self pp_resolveCurrentFCMTokenWithCompletion:^(NSString * _Nullable token) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || token.length == 0) return;
        NSString *currentUID = [PPProSessionCoordinator.shared activeUID];
        if (currentUID.length > 0) {
            [strongSelf pp_attemptNotificationV2RegistrationForReason:@"launch_sync"];
        }
    }];

    // 2. Listen for auth changes on the active account runtime and re-attach when the slot swaps.
    [self pp_attachAuthStateListenerToActiveAuth];
    if (!self.activeRuntimeObserver) {
        self.activeRuntimeObserver = [[NSNotificationCenter defaultCenter] addObserverForName:PPProSessionDidChangeActiveRuntimeNotification
                                                                                     object:nil
                                                                                      queue:NSOperationQueue.mainQueue
                                                                                 usingBlock:^(__unused NSNotification * _Nonnull note) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            [strongSelf pp_attachAuthStateListenerToActiveAuth];
            [strongSelf pp_removeDeliveredNotificationsNotForSignedInAccount];
            if ([PPProSessionCoordinator.shared activeUID].length > 0) {
                [strongSelf pp_attemptNotificationV2RegistrationForReason:@"account_switch"];
            }
        }];
    }
}

- (BOOL)pp_hasCurrentNotificationV2BindingForUID:(NSString *)uid
{
    NSString *safeUID = PPAdminRouteTrimmedString(uid);
    NSDictionary *binding = [NSUserDefaults.standardUserDefaults dictionaryForKey:kPPProNotificationV2BindingDefaultsKey];
    if (![binding isKindOfClass:NSDictionary.class] || safeUID.length == 0) {
        return NO;
    }

    NSString *bindingUID = PPAdminRouteTrimmedString(binding[@"uid"]);
    NSString *installationId = PPAdminRouteTrimmedString(binding[@"installationId"]);
    NSString *appId = PPAdminRouteTrimmedString(binding[@"appId"]);
    NSString *environment = PPAdminRouteTrimmedString(binding[@"environment"]);
    NSString *bindingGeneration = PPAdminRouteTrimmedString(binding[@"bindingGeneration"]);
    NSString *fcmTokenHash = PPAdminRouteTrimmedString(binding[@"fcmTokenHash"]);
    NSNumber *lease = [binding[@"leaseExpiresAtMillis"] isKindOfClass:NSNumber.class]
        ? binding[@"leaseExpiresAtMillis"] : nil;
    NSTimeInterval refreshAt = NSDate.date.timeIntervalSince1970 * 1000.0 + kPPProNotificationLeaseRefreshLeadMillis;
    return [bindingUID isEqualToString:safeUID] &&
        [appId isEqualToString:kPPProNotificationV2AppID] &&
        [environment isEqualToString:PPAdminNotificationEnvironment()] &&
        self.apnsTokenHexString.length > 0 && installationId.length > 0 &&
        bindingGeneration.length > 0 && fcmTokenHash.length > 0 &&
        [fcmTokenHash isEqualToString:PPProFCMTokenHash(self.fcmToken)] &&
        lease.doubleValue > refreshAt;
}

- (void)pp_handleApplicationDidBecomeActive:(NSNotification *)notification
{
    (void)notification;
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self pp_handleApplicationDidBecomeActive:nil];
        });
        return;
    }

    if (self.notificationV2LogoutBarrierActive) {
        return;
    }

    // Anything iOS showed while the app was in the background is checked
    // against the account signed in now.
    [self pp_removeDeliveredNotificationsNotForSignedInAccount];

    NSString *uid = PPAdminRouteTrimmedString([PPProSessionCoordinator.shared activeUID]);
    if (uid.length == 0) {
        return;
    }

    if (self.apnsTokenHexString.length == 0) {
        self.notificationV2RegistrationNeedsForegroundRetry = YES;
        [UIApplication.sharedApplication registerForRemoteNotifications];
        return;
    }
    NSTimeInterval sinceRenewal = NSDate.date.timeIntervalSince1970 - self.notificationV2LastRenewalAt;
    if (!self.notificationV2RegistrationNeedsForegroundRetry &&
        [self pp_hasCurrentNotificationV2BindingForUID:uid] &&
        sinceRenewal >= 0 && sinceRenewal < kPPProNotificationBindingRecheckSeconds) {
        return;
    }

    [self pp_attemptNotificationV2RegistrationForReason:@"foreground_retry"];
}

/// A driver whose first registration was denied or skipped (for example,
/// before the fleet grant was active) would otherwise get no assignment
/// pushes until the app is relaunched or backgrounded. When the server
/// confirms driver work and this account has no current binding, register
/// again, at most once every two minutes per account.
- (void)pp_handleDriverWorkspaceConfirmed:(NSNotification *)notification
{
    (void)notification;
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self pp_handleDriverWorkspaceConfirmed:nil];
        });
        return;
    }
    if (self.notificationV2LogoutBarrierActive || self.notificationV2RegistrationInFlight) {
        return;
    }
    NSString *uid = PPAdminRouteTrimmedString([PPProSessionCoordinator.shared activeUID]);
    if (uid.length == 0) {
        return;
    }
    if (!self.notificationV2RegistrationNeedsForegroundRetry &&
        [self pp_hasCurrentNotificationV2BindingForUID:uid]) {
        return;
    }
    NSDate *now = [NSDate date];
    if ([self.notificationV2DriverCatchUpUID isEqualToString:uid] && self.notificationV2DriverCatchUpAt &&
        [now timeIntervalSinceDate:self.notificationV2DriverCatchUpAt] < 120.0) {
        return;
    }
    self.notificationV2DriverCatchUpUID = uid;
    self.notificationV2DriverCatchUpAt = now;
    [self pp_attemptNotificationV2RegistrationForReason:@"driver_workspace"];
}

/// Notification Center is per device, not per login. Remove every delivered
/// notification that is not addressed to the account signed in now, and all
/// of them when nobody is signed in.
- (void)pp_removeDeliveredNotificationsNotForSignedInAccount
{
    NSString *uid = PPAdminRouteTrimmedString([PPProSessionCoordinator.shared activeUID]);
    UNUserNotificationCenter *center = [UNUserNotificationCenter currentNotificationCenter];
    if (uid.length == 0) {
        [center removeAllDeliveredNotifications];
        return;
    }
    [center getDeliveredNotificationsWithCompletionHandler:^(NSArray<UNNotification *> * _Nonnull notifications) {
        NSMutableArray<NSString *> *foreignIdentifiers = [NSMutableArray array];
        for (UNNotification *notification in notifications ?: @[]) {
            NSDictionary *payload = [notification.request.content.userInfo isKindOfClass:NSDictionary.class]
                ? notification.request.content.userInfo
                : @{};
            NSString *identifier = PPAdminRouteTrimmedString(notification.request.identifier);
            if (identifier.length > 0 &&
                ![AppDelegate pp_notificationPayload:payload isAddressedToUID:uid requiresRecipient:YES]) {
                [foreignIdentifiers addObject:identifier];
            }
        }
        if (foreignIdentifiers.count > 0) {
            [center removeDeliveredNotificationsWithIdentifiers:foreignIdentifiers];
        }
    }];
}

/// Deleting the FCM token retires every binding that still names the previous
/// login on this device: Notifications V2 deactivates a binding whose token
/// FCM no longer accepts. The next registration then uses a new token.
- (void)pp_releaseNotificationV2BindingForAccountChangeThen:(dispatch_block_t)next
{
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self pp_releaseNotificationV2BindingForAccountChangeThen:next];
        });
        return;
    }
    if (self.notificationV2TokenRotationInFlight) {
        if (next) self.notificationV2RotationPendingReason = @"account_switch";
        return;
    }
    self.notificationV2TokenRotationInFlight = YES;
    // A registration still in flight was made for the previous login or token.
    self.notificationV2LifecycleEpoch += 1;
    DLog(@"[PPNotificationsV2] releasing previous login binding | appId=%@", kPPProNotificationV2AppID);

    __weak typeof(self) weakSelf = self;
    [PPNotifications invalidateLocalDeviceTokenWithCompletion:^(NSError * _Nullable error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.notificationV2TokenRotationInFlight = NO;
        if (error) {
            DLog(@"[PPNotificationsV2] previous login token release failed | error=%@", error.localizedDescription ?: @"unknown");
            strongSelf.notificationV2RegistrationNeedsForegroundRetry = YES;
        }
        NSString *pendingReason = PPAdminRouteTrimmedString(strongSelf.notificationV2RotationPendingReason);
        strongSelf.notificationV2RotationPendingReason = nil;
        if (next) {
            next();
        } else if (pendingReason.length > 0) {
            [strongSelf pp_attemptNotificationV2RegistrationForReason:pendingReason];
        }
    }];
}

- (void)sendTokenToServer:(NSString *)token {
    [self pp_storeFCMToken:token];
    [self pp_attemptNotificationV2RegistrationForReason:@"fcm_refresh"];
}

- (void)pp_beginNotificationV2LogoutBarrierWithCompletion:(dispatch_block_t)completion
{
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self pp_beginNotificationV2LogoutBarrierWithCompletion:completion];
        });
        return;
    }

    if (!self.notificationV2LogoutBarrierActive) {
        self.notificationV2LogoutBarrierActive = YES;
        self.notificationV2LifecycleEpoch += 1;
        self.notificationV2PendingReason = nil;
        DLog(@"[PPNotificationsV2] logout barrier raised | appId=%@ epoch=%lu inFlight=%@",
              kPPProNotificationV2AppID,
              (unsigned long)self.notificationV2LifecycleEpoch,
              self.notificationV2RegistrationInFlight ? @"yes" : @"no");

    }

    if (completion) {
        if (!self.notificationV2LogoutBarrierWaiters) {
            self.notificationV2LogoutBarrierWaiters = [NSMutableArray array];
        }
        [self.notificationV2LogoutBarrierWaiters addObject:[completion copy]];
    }

    NSUInteger barrierEpoch = self.notificationV2LifecycleEpoch;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || !strongSelf.notificationV2LogoutBarrierActive ||
            strongSelf.notificationV2LifecycleEpoch != barrierEpoch ||
            strongSelf.notificationV2LogoutBarrierWaiters.count == 0) {
            return;
        }
        DLog(@"[PPNotificationsV2] logout barrier timeout | appId=%@ epoch=%lu inFlight=%@ continuing=yes",
              kPPProNotificationV2AppID,
              (unsigned long)barrierEpoch,
              strongSelf.notificationV2RegistrationInFlight ? @"yes" : @"no");
        [strongSelf pp_releaseNotificationV2LogoutBarrierWaiters];
    });

    if (!self.notificationV2RegistrationInFlight) {
        [self pp_releaseNotificationV2LogoutBarrierWaiters];
    }
}

- (void)pp_releaseNotificationV2LogoutBarrierWaiters
{
    NSArray *waiters = [self.notificationV2LogoutBarrierWaiters copy] ?: @[];
    [self.notificationV2LogoutBarrierWaiters removeAllObjects];
    for (id waiterObject in waiters) {
        dispatch_block_t waiter = (dispatch_block_t)waiterObject;
        waiter();
    }
}

- (void)pp_endNotificationV2LogoutBarrier
{
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self pp_endNotificationV2LogoutBarrier];
        });
        return;
    }

    self.notificationV2LogoutBarrierActive = NO;
    self.notificationV2PendingReason = nil;
    [self.notificationV2LogoutBarrierWaiters removeAllObjects];
    DLog(@"[PPNotificationsV2] logout barrier lowered | appId=%@ epoch=%lu",
          kPPProNotificationV2AppID,
          (unsigned long)self.notificationV2LifecycleEpoch);
}

- (void)pp_abortNotificationV2LogoutBarrierAndRefreshForReason:(NSString *)reason
{
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self pp_abortNotificationV2LogoutBarrierAndRefreshForReason:reason];
        });
        return;
    }

    [self pp_endNotificationV2LogoutBarrier];
    NSString *safeReason = PPAdminRouteTrimmedString(reason);
    [self pp_attemptNotificationV2RegistrationForReason:safeReason.length > 0 ? safeReason : @"logout_aborted"];
}

- (BOOL)pp_notificationV2RegistrationIsCurrentForUID:(NSString *)uid epoch:(NSUInteger)epoch
{
    NSString *activeUID = PPAdminRouteTrimmedString([PPProSessionCoordinator.shared activeUID]);
    return !self.notificationV2LogoutBarrierActive &&
        epoch == self.notificationV2LifecycleEpoch &&
        [activeUID isEqualToString:PPAdminRouteTrimmedString(uid)];
}

- (void)pp_compensateStaleNotificationV2Registration:(NSDictionary *)response
                                                  uid:(NSString *)uid
                                       installationId:(NSString *)installationId
                                           environment:(NSString *)environment
                                            completion:(dispatch_block_t)completion
{
    dispatch_block_t finish = completion ?: ^{};
    BOOL ok = [response[@"ok"] respondsToSelector:@selector(boolValue)] && [response[@"ok"] boolValue];
    NSString *bindingGeneration = PPAdminRouteTrimmedString(response[@"bindingGeneration"]);
    NSString *fcmTokenHash = PPAdminRouteTrimmedString(response[@"fcmTokenHash"]);
    NSString *activeUID = PPAdminRouteTrimmedString([PPProSessionCoordinator.shared activeUID]);
    if (!ok || ![activeUID isEqualToString:PPAdminRouteTrimmedString(uid)] ||
        PPAdminRouteTrimmedString(installationId).length == 0 ||
        bindingGeneration.length == 0 || fcmTokenHash.length == 0) {
        DLog(@"[PPNotificationsV2] stale registration discarded | appId=%@ compensated=no hasAuth=%@ hasBinding=%@",
              kPPProNotificationV2AppID,
              [activeUID isEqualToString:PPAdminRouteTrimmedString(uid)] ? @"yes" : @"no",
              bindingGeneration.length > 0 && fcmTokenHash.length > 0 ? @"yes" : @"no");
        // The server accepted a binding for a login that has already left this
        // device, and the session now signed in cannot deactivate it. Replacing
        // the token retires that binding so its pushes stop arriving here.
        BOOL serverKeptPreviousLogin = ok && bindingGeneration.length > 0 && fcmTokenHash.length > 0 &&
            ![activeUID isEqualToString:PPAdminRouteTrimmedString(uid)] &&
            !self.notificationV2LogoutBarrierActive;
        if (serverKeptPreviousLogin) {
            __weak typeof(self) weakSelf = self;
            [self pp_releaseNotificationV2BindingForAccountChangeThen:activeUID.length > 0 ? ^{
                [weakSelf pp_attemptNotificationV2RegistrationForReason:@"account_switch"];
            } : nil];
        }
        finish();
        return;
    }

    NSDictionary *payload = @{
        @"installationId": PPAdminRouteTrimmedString(installationId),
        @"reason": @"logout",
        @"appId": kPPProNotificationV2AppID,
        @"environment": PPAdminRouteTrimmedString(environment).length > 0 ? PPAdminRouteTrimmedString(environment) : PPAdminNotificationEnvironment(),
        @"bindingGeneration": bindingGeneration,
        @"expectedFcmTokenHash": fcmTokenHash
    };
    FIRFunctions *functions = [PPProSessionCoordinator.shared activeFunctions];
    if (!functions) {
        finish();
        return;
    }
    FIRHTTPSCallable *callable = [functions HTTPSCallableWithName:@"deactivateNotificationDeviceV2"];
    callable.timeoutInterval = 10.0;
    [callable callWithObject:payload completion:^(FIRHTTPSCallableResult * _Nullable result, NSError * _Nullable error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSDictionary *deactivateResponse = [result.data isKindOfClass:NSDictionary.class] ? result.data : @{};
            BOOL deactivateOK = [deactivateResponse[@"ok"] respondsToSelector:@selector(boolValue)] && [deactivateResponse[@"ok"] boolValue];
            DLog(@"[PPNotificationsV2] stale registration compensated | appId=%@ ok=%@ error=%@",
                  kPPProNotificationV2AppID,
                  deactivateOK ? @"yes" : @"no",
                  error.localizedDescription ?: @"none");
            finish();
        });
    }];
}

- (void)pp_attemptNotificationV2RegistrationForReason:(NSString *)reason {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self pp_attemptNotificationV2RegistrationForReason:reason];
        });
        return;
    }

    NSString *safeReason = PPAdminRouteTrimmedString(reason);
    if (self.notificationV2LogoutBarrierActive) {
        DLog(@"[PPNotificationsV2] registration blocked | reason=%@ appId=%@ logoutBarrier=yes epoch=%lu",
              safeReason.length > 0 ? safeReason : @"unknown",
              kPPProNotificationV2AppID,
              (unsigned long)self.notificationV2LifecycleEpoch);
        return;
    }
    if (self.notificationV2TokenRotationInFlight) {
        // The previous login's token is being replaced; register afterwards.
        self.notificationV2RotationPendingReason = safeReason.length > 0 ? safeReason : @"coalesced";
        return;
    }

    NSString *uid = PPAdminRouteTrimmedString([PPProSessionCoordinator.shared activeUID]);
    if (uid.length == 0) {
        DLog(@"[PPNotificationsV2] registration skipped | reason=%@ appId=%@ hasUID=no",
              safeReason.length > 0 ? safeReason : @"unknown",
              kPPProNotificationV2AppID);
        return;
    }

    if (self.notificationV2RegistrationInFlight) {
        self.notificationV2PendingReason = safeReason.length > 0 ? safeReason : @"coalesced";
        DLog(@"[PPNotificationsV2] registration coalesced | reason=%@ appId=%@",
              self.notificationV2PendingReason,
              kPPProNotificationV2AppID);
        return;
    }
    self.notificationV2RegistrationNeedsForegroundRetry = YES;
    // The APNs callback or the next foreground retries once transport is ready.
    if (self.apnsTokenHexString.length == 0) return;
    NSUInteger registrationEpoch = self.notificationV2LifecycleEpoch;
    self.notificationV2RegistrationInFlight = YES;

    __weak typeof(self) weakSelf = self;
    [self pp_resolveNotificationRegistrationFCMTokenWithCompletion:^(NSString * _Nullable token) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;

        if (![strongSelf pp_notificationV2RegistrationIsCurrentForUID:uid epoch:registrationEpoch]) {
            DLog(@"[PPNotificationsV2] registration cancelled | reason=%@ appId=%@ staleEpoch=yes",
                  safeReason.length > 0 ? safeReason : @"unknown",
                  kPPProNotificationV2AppID);
            [strongSelf pp_finishNotificationV2RegistrationCycle];
            return;
        }

        NSString *safeToken = PPAdminRouteTrimmedString(token);
        if (safeToken.length == 0) {
            DLog(@"[PPNotificationsV2] registration skipped | reason=%@ appId=%@ hasUID=yes hasFCM=no",
                  safeReason.length > 0 ? safeReason : @"unknown",
                  kPPProNotificationV2AppID);
            [strongSelf pp_finishNotificationV2RegistrationCycle];
            return;
        }

        [PPFIRInstallation installationIDWithCompletion:^(NSString * _Nullable installationId, NSError * _Nullable installationError) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf) return;

                if (![strongSelf pp_notificationV2RegistrationIsCurrentForUID:uid epoch:registrationEpoch]) {
                    DLog(@"[PPNotificationsV2] registration cancelled | reason=%@ appId=%@ auth_changed_or_stale=yes",
                          safeReason.length > 0 ? safeReason : @"unknown",
                          kPPProNotificationV2AppID);
                    [strongSelf pp_finishNotificationV2RegistrationCycle];
                    return;
                }

                NSString *safeInstallationId = PPAdminRouteTrimmedString(installationId);
                if (safeInstallationId.length == 0) {
                    DLog(@"[PPNotificationsV2] registration skipped | reason=%@ appId=%@ hasUID=yes hasFCM=yes hasInstallation=no error=%@",
                          safeReason.length > 0 ? safeReason : @"unknown",
                          kPPProNotificationV2AppID,
                          installationError.localizedDescription ?: @"unknown");
                    [strongSelf pp_finishNotificationV2RegistrationCycle];
                    return;
                }

                // Paid provider access and fleet membership are independent.
                // Resolve live driver workspaces before choosing hosted staff
                // or member-only order scopes; Infra validates every grant.
                [AppMgr checkIfUserWithUID:uid canAccessPro:^(BOOL allowed, NSDictionary * _Nullable userDoc, NSError * _Nullable accessError) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        __strong typeof(weakSelf) strongSelf = weakSelf;
                        if (!strongSelf) return;

                        if (![strongSelf pp_notificationV2RegistrationIsCurrentForUID:uid epoch:registrationEpoch]) {
                            DLog(@"[PPNotificationsV2] registration cancelled | reason=%@ appId=%@ auth_changed_or_stale=yes",
                                  safeReason.length > 0 ? safeReason : @"unknown",
                                  kPPProNotificationV2AppID);
                            [strongSelf pp_finishNotificationV2RegistrationCycle];
                            return;
                        }

                        if (accessError) {
                            [strongSelf pp_finishNotificationV2RegistrationCycle];
                            return;
                        }
                        NSDictionary *features = [userDoc[@"features"] isKindOfClass:NSDictionary.class] ? userDoc[@"features"] : @{};
                        BOOL staffAccount = PPProUserDocIsStaffAccount(userDoc);
                        BOOL officialUID = [uid isEqualToString:PPFulfillmentOfficialOwnerUID];
                        PPStaffDoc *staff = [PPStaffAuth shared].cachedCurrentStaff;
                        BOOL officialOrders = staffAccount && [staff.uid isEqualToString:uid] && staff.isActive &&
                            [staff.permissions containsObject:kStaffPermPaymentsManage] &&
                            [staff.permissions containsObject:kStaffPermNotificationsView];
                        BOOL sellerOnly = staffAccount && !officialUID && ([features[@"production"] isEqual:@YES] ||
                            [features[@"canAccessProviderMarketplace"] isEqual:@YES] ||
                            [features[@"pharmacy"] isEqual:@YES] || [features[@"canPharmacy"] isEqual:@YES]);
                        // A seller with a staff login receives only its own seller
                        // alerts. The official account uses the staff actor.
                        if (sellerOnly) officialOrders = NO;
                        if (officialOrders || (allowed && (!staffAccount || sellerOnly))) {
                            [strongSelf pp_sendNotificationV2RegistrationForUID:uid
                                                                      token:safeToken
                                                             installationId:safeInstallationId
                                                                hostedStaff:officialOrders applicantOnly:NO sellerOnly:sellerOnly officialOrders:officialOrders
                                                           organizationOnly:[userDoc[@"ppOrganizationOnly"] isEqual:@YES]
                                                         deliveryCompanyIDs:@[]
                                                                     reason:safeReason
                                                                      epoch:registrationEpoch];
                            return;
                        }
                        // Membership is an independent Pro grant. Resolve the
                        // live server workspace before choosing notification
                        // scopes; a profile flag never grants staff authority.
                        [PPDeliveryCompanyService.shared discoverCompanyMembershipsWithCompletion:^(NSArray<PPDeliveryCompanyProfile *> * _Nullable profiles, NSError * _Nullable membershipError) {
                            __strong typeof(weakSelf) self = weakSelf;
                            if (!self) return;
                            if (![self pp_notificationV2RegistrationIsCurrentForUID:uid epoch:registrationEpoch] || membershipError) {
                                [self pp_finishNotificationV2RegistrationCycle];
                                return;
                            }
                            BOOL hostedStaff = NO;
                            NSMutableArray<NSString *> *companyIDs = [NSMutableArray array];
                            for (PPDeliveryCompanyProfile *profile in profiles) {
                                if (profile.isOfficialDriverWorkspace) hostedStaff = YES;
                                if ([profile.workspaceKinds containsObject:@"PARTNER_DRIVER"] && profile.companyID.length > 0 && companyIDs.count < 10) {
                                    [companyIDs addObject:profile.companyID];
                                }
                            }
                            [self pp_sendNotificationV2RegistrationForUID:uid token:safeToken installationId:safeInstallationId
                                hostedStaff:hostedStaff applicantOnly:(!hostedStaff && companyIDs.count == 0) sellerOnly:NO officialOrders:NO organizationOnly:NO deliveryCompanyIDs:(hostedStaff ? @[] : companyIDs.copy)
                                reason:safeReason epoch:registrationEpoch];
                        }];
                    });
                }];
            });
        }];
    }];
}

- (void)pp_sendNotificationV2RegistrationForUID:(NSString *)uid
                                          token:(NSString *)safeToken
                                 installationId:(NSString *)safeInstallationId
                                    hostedStaff:(BOOL)hostedStaff
                                  applicantOnly:(BOOL)applicantOnly
                                     sellerOnly:(BOOL)sellerOnly
                                 officialOrders:(BOOL)officialOrders
                                organizationOnly:(BOOL)organizationOnly
                             deliveryCompanyIDs:(NSArray<NSString *> *)deliveryCompanyIDs
                                         reason:(NSString *)safeReason
                                          epoch:(NSUInteger)registrationEpoch {
    __weak typeof(self) weakSelf = self;
    NSString *bundleId = PPAdminRouteTrimmedString(NSBundle.mainBundle.bundleIdentifier);
    NSString *locale = PPAdminRouteTrimmedString([Language currentLanguageCode]);
    NSString *timezone = PPAdminRouteTrimmedString(NSTimeZone.localTimeZone.name);
    NSString *appVersion = PPAdminRouteTrimmedString(AppMgr.appVersion);
    NSString *osVersion = PPAdminRouteTrimmedString(UIDevice.currentDevice.systemVersion);
    NSString *deviceModel = PPAdminCurrentDeviceModel();
    NSString *apnsTokenHex = PPAdminRouteTrimmedString(self.apnsTokenHexString);
    if (apnsTokenHex.length == 0 || ![safeToken isEqualToString:self.fcmToken] ||
        ![self pp_notificationV2RegistrationIsCurrentForUID:uid epoch:registrationEpoch]) {
        self.notificationV2RegistrationNeedsForegroundRetry = YES;
        [self pp_finishNotificationV2RegistrationCycle];
        return;
    }
    // Hosted staff registrations carry no provider scope, no
    // providerIds and the staff capability alone (Infra contract).
    NSArray<NSString *> *notificationScopes = officialOrders ? @[@"staff.orders"] : sellerOnly ? @[@"provider.orders"] : applicantOnly ? @[@"applicant.access", @"provider.onboarding"] : hostedStaff
        ? @[@"staff.delivery"]
        : (deliveryCompanyIDs.count > 0 ? @[@"provider.orders", @"provider.onboarding"]
            : @[@"provider.orders", @"provider.chat", @"provider.account", @"provider.settlements", @"provider.onboarding", @"provider.community"]);
    if (organizationOnly && !applicantOnly && !hostedStaff && !sellerOnly && !officialOrders) {
        notificationScopes = @[@"provider.community", @"provider.chat"];
        // Activation keeps the owner's application and plan updates on the
        // identity-bound onboarding scope. A team membership alone is insufficient.
        if (AppMgr.hasOrganizationOnboarding) {
            notificationScopes = [notificationScopes arrayByAddingObject:@"provider.onboarding"];
        }
    }
    NSArray<NSString *> *providerIds = (applicantOnly || hostedStaff) ? @[] : @[uid];
    // Functions checks capabilities using strict JavaScript Boolean equality.
    // Objective-C logical expressions can box as numeric 0/1; emit CFBoolean
    // literals explicitly so Firebase serializes true/false rather than numbers.
    NSDictionary *capabilities = @{
        @"customer": @NO,
        @"provider": (!applicantOnly && !hostedStaff) ? @YES : @NO,
        @"staff": (!applicantOnly && hostedStaff) ? @YES : @NO
    };

    NSMutableDictionary *payload = [@{
        @"installationId": safeInstallationId,
        @"platform": @"ios",
        @"appId": @"pro_ios",
        @"bundleId": bundleId,
        @"environment": PPAdminNotificationEnvironment(),
        @"fcmToken": safeToken,
        @"notificationScopes": notificationScopes,
        @"providerIds": providerIds,
        @"deliveryCompanyIds": deliveryCompanyIDs ?: @[],
        @"capabilities": capabilities,
        @"locale": locale,
        @"timezone": timezone,
        @"appVersion": appVersion,
        @"osVersion": osVersion,
        @"deviceModel": deviceModel
    } mutableCopy];

    if (officialOrders) payload[@"officialFulfillmentOnly"] = @YES;
    if (apnsTokenHex.length > 0) {
        // Backend contract: this legacy key carries raw APNs hex;
        // notificationsV2 hashes it in Infra before persistence.
        payload[@"apnsTokenHash"] = apnsTokenHex;
    }

    FIRFunctions *functions = [PPProSessionCoordinator.shared activeFunctions];
    if (!functions) {
        self.notificationV2RegistrationNeedsForegroundRetry = YES;
        [self pp_finishNotificationV2RegistrationCycle];
        return;
    }
    FIRHTTPSCallable *callable = [functions HTTPSCallableWithName:@"registerNotificationDeviceV2"];
    callable.timeoutInterval = 30.0;

    NSLog(@"PPLAB NotificationsV2 registration start | reason=%@ hasUID=yes appId=pro_ios scopes=%lu providerIds=%lu hasAPNS=%@",
          safeReason.length > 0 ? safeReason : @"unknown",
          (unsigned long)notificationScopes.count,
          (unsigned long)providerIds.count,
          apnsTokenHex.length > 0 ? @"yes" : @"no");

    [callable callWithObject:[payload copy] completion:^(FIRHTTPSCallableResult * _Nullable result, NSError * _Nullable error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;

            if (error) {
                strongSelf.notificationV2RegistrationNeedsForegroundRetry = YES;
                DLog(@"[PPNotificationsV2] registration failed | reason=%@ appId=pro_ios scopes=%lu error=%@",
                      safeReason.length > 0 ? safeReason : @"unknown",
                      (unsigned long)notificationScopes.count,
                      error.localizedDescription ?: @"unknown");
                [strongSelf pp_finishNotificationV2RegistrationCycle];
                return;
            }

            NSDictionary *response = [result.data isKindOfClass:NSDictionary.class] ? result.data : @{};
            if (![strongSelf pp_notificationV2RegistrationIsCurrentForUID:uid epoch:registrationEpoch]) {
                DLog(@"[PPNotificationsV2] registration ignored | reason=%@ appId=%@ auth_changed_or_stale=yes",
                      safeReason.length > 0 ? safeReason : @"unknown",
                      kPPProNotificationV2AppID);
                [strongSelf pp_compensateStaleNotificationV2Registration:response
                                                                   uid:uid
                                                        installationId:safeInstallationId
                                                            environment:PPAdminNotificationEnvironment()
                                                             completion:^{
                    [strongSelf pp_finishNotificationV2RegistrationCycle];
                }];
                return;
            }

            BOOL ok = [response[@"ok"] respondsToSelector:@selector(boolValue)] ? [response[@"ok"] boolValue] : NO;
            NSArray *scopes = [response[@"scopes"] isKindOfClass:NSArray.class] ? response[@"scopes"] : @[];
            BOOL storedCurrentBinding = NO;
            if (ok) {
                NSString *bindingGeneration = PPAdminRouteTrimmedString(response[@"bindingGeneration"]);
                NSString *fcmTokenHash = PPAdminRouteTrimmedString(response[@"fcmTokenHash"]);
                NSString *environment = PPAdminRouteTrimmedString(response[@"environment"]);
                NSNumber *lease = [response[@"leaseExpiresAtMillis"] isKindOfClass:NSNumber.class]
                    ? response[@"leaseExpiresAtMillis"] : nil;
                NSString *expectedHash = PPProFCMTokenHash(safeToken);
                BOOL matchesRequest = [PPAdminRouteTrimmedString(response[@"uid"]) isEqualToString:uid] &&
                    [PPAdminRouteTrimmedString(response[@"installationId"]) isEqualToString:safeInstallationId] &&
                    [PPAdminRouteTrimmedString(response[@"appId"]) isEqualToString:kPPProNotificationV2AppID] &&
                    [environment isEqualToString:PPAdminNotificationEnvironment()] &&
                    [fcmTokenHash isEqualToString:expectedHash] && expectedHash.length > 0 &&
                    [expectedHash isEqualToString:PPProFCMTokenHash(strongSelf.fcmToken)] &&
                    [[NSSet setWithArray:scopes] isEqualToSet:[NSSet setWithArray:notificationScopes]] &&
                    [response[@"isActive"] respondsToSelector:@selector(boolValue)] && [response[@"isActive"] boolValue] &&
                    lease.doubleValue > NSDate.date.timeIntervalSince1970 * 1000.0 &&
                    strongSelf.apnsTokenHexString.length > 0 &&
                    [strongSelf.apnsTokenHexString isEqualToString:apnsTokenHex];
                if (matchesRequest && bindingGeneration.length > 0) {
                    NSDictionary *binding = @{
                        @"uid": uid,
                        @"installationId": safeInstallationId,
                        @"appId": kPPProNotificationV2AppID,
                        @"environment": environment,
                        @"bindingGeneration": bindingGeneration,
                        @"fcmTokenHash": fcmTokenHash,
                        @"leaseExpiresAtMillis": lease
                    };
                    [NSUserDefaults.standardUserDefaults setObject:binding forKey:kPPProNotificationV2BindingDefaultsKey];
                    strongSelf.notificationV2LastRenewalAt = NSDate.date.timeIntervalSince1970;
                    storedCurrentBinding = YES;
                }
            }
            strongSelf.notificationV2RegistrationNeedsForegroundRetry = !ok || !storedCurrentBinding;
            DLog(@"[PPNotificationsV2] registration finish | reason=%@ ok=%@ appId=%@ scopes=%lu isActive=%@",
                  safeReason.length > 0 ? safeReason : @"unknown",
                  storedCurrentBinding ? @"yes" : @"no",
                  PPAdminRouteTrimmedString(response[@"appId"]).length > 0 ? PPAdminRouteTrimmedString(response[@"appId"]) : @"pro_ios",
                  (unsigned long)scopes.count,
                  storedCurrentBinding ? @"yes" : @"no");
            [strongSelf pp_finishNotificationV2RegistrationCycle];
        });
    }];
}

- (void)pp_finishNotificationV2RegistrationCycle
{
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self pp_finishNotificationV2RegistrationCycle];
        });
        return;
    }

    self.notificationV2RegistrationInFlight = NO;
    if (self.notificationV2LogoutBarrierActive) {
        self.notificationV2PendingReason = nil;
        [self pp_releaseNotificationV2LogoutBarrierWaiters];
        return;
    }

    NSString *pendingReason = PPAdminRouteTrimmedString(self.notificationV2PendingReason);
    self.notificationV2PendingReason = nil;
    if (pendingReason.length > 0) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self pp_attemptNotificationV2RegistrationForReason:pendingReason];
        });
    }
}

#pragma mark - Get Current Token

// Method to get current FCM token
- (NSString *)getCurrentFCMToken {
    return self.fcmToken ?: @"";
}

// Method to check if token is available
- (BOOL)isFCMTokenAvailable {
    return self.fcmToken != nil && self.fcmToken.length > 0;
}

- (PPProForegroundNotificationResult)pp_showProInAppNotificationWithPayload:(NSDictionary *)payload
                                         title:(NSString *)title
                                          body:(NSString *)body {
    NSDictionary *safePayload = [payload isKindOfClass:NSDictionary.class] ? payload : @{};
    NSDictionary *dataDict = [safePayload[@"data"] isKindOfClass:NSDictionary.class] ? safePayload[@"data"] : nil;
    NSDictionary *apsDict = [safePayload[@"aps"] isKindOfClass:NSDictionary.class] ? safePayload[@"aps"] : nil;
    id apsAlert = apsDict[@"alert"];
    NSDictionary *alertDict = [apsAlert isKindOfClass:NSDictionary.class] ? (NSDictionary *)apsAlert : nil;
    NSString *alertString = [apsAlert isKindOfClass:NSString.class] ? (NSString *)apsAlert : nil;

    NSString *type = [PPAdminRouteTrimmedString(safePayload[@"type"] ?: dataDict[@"type"]) lowercaseString];
    NSString *notificationType = [PPAdminRouteTrimmedString(safePayload[@"notificationType"] ?: dataDict[@"notificationType"]) lowercaseString];
    NSString *eventType = [PPAdminRouteTrimmedString(safePayload[@"eventType"] ?: dataDict[@"eventType"]) lowercaseString];
    NSString *effectiveType = type.length > 0 ? type : (notificationType.length > 0 ? notificationType : eventType);

    NSString *effectiveTitle = title.length > 0 ? title : PPAdminRouteTrimmedString(safePayload[@"title"]);
    if (effectiveTitle.length == 0 && alertDict) effectiveTitle = PPAdminRouteTrimmedString(alertDict[@"title"]);
    if (effectiveTitle.length == 0 && dataDict) effectiveTitle = PPAdminRouteTrimmedString(dataDict[@"title"]);

    NSString *effectiveBody = body.length > 0 ? body : PPAdminRouteTrimmedString(safePayload[@"body"] ?: safePayload[@"message"]);
    if (effectiveBody.length == 0 && alertDict) effectiveBody = PPAdminRouteTrimmedString(alertDict[@"body"]);
    if (effectiveBody.length == 0 && alertString.length > 0) effectiveBody = PPAdminRouteTrimmedString(alertString);
    if (effectiveBody.length == 0 && dataDict) effectiveBody = PPAdminRouteTrimmedString(dataDict[@"body"] ?: dataDict[@"message"]);

    BOOL isProviderOrderCancellation = PPProIsProviderOrderCancelledPayload(safePayload) || (dataDict && PPProIsProviderOrderCancelledPayload(dataDict));
    if (isProviderOrderCancellation) {
        effectiveTitle = PPProLocalizedProviderCancellationTitle(safePayload, effectiveTitle);
        effectiveBody = PPProLocalizedProviderCancellationBody(effectiveBody);
    }
    NSString *subtitle = effectiveBody.length > 0 ? effectiveBody : kLang(@"New notification");

    BOOL isDriverTask = PPProIsDriverTaskPayload(safePayload) || (dataDict && PPProIsDriverTaskPayload(dataDict));
    BOOL isDeliveryOrOrderAction = isDriverTask ||
                                   [effectiveType containsString:@"delivery"] ||
                                   [effectiveType containsString:@"driver"] ||
                                   [effectiveType containsString:@"fulfillment"] ||
                                   [effectiveType containsString:@"order"];
    if (isDeliveryOrOrderAction) {
        // A visible driver cockpit or orders list re-reads its tasks at once
        [[NSNotificationCenter defaultCenter] postNotificationName:kPPDriverCockpitShouldRefreshNotification object:nil];
    }

    if (![PPProInAppNotificationPresenter notificationPreferencesAllowPayload:safePayload]) {
        DLog(@"[Push] Pro foreground notification suppressed by local notification settings. type=%@", effectiveType);
        return PPProForegroundNotificationSuppressed;
    }

    if (isDriverTask) {
        // Shown with the generic presenter so the payload keeps its route and
        // task authority for the cockpit hand-off on tap.
        [[PPProInAppNotificationPresenter sharedPresenter] showNotificationWithPayload:safePayload
                                                                                 title:effectiveTitle
                                                                              subtitle:subtitle
                                                                              iconName:@"truck.box.fill"
                                                                           accentColor:AppPrimaryClr];
        return PPProForegroundNotificationShown;
    }

    if (PPAdminIsCompanyDeliveryPayload(safePayload) || (dataDict && PPAdminIsCompanyDeliveryPayload(dataDict))) {
        [[PPProInAppNotificationPresenter sharedPresenter] showCompanyDeliveryNotificationWithPayload:safePayload
                                                                                                title:effectiveTitle
                                                                                             subtitle:subtitle];
        return PPProForegroundNotificationShown;
    }
    if ([effectiveType hasPrefix:@"order"] || isProviderOrderCancellation) {
        [[PPProInAppNotificationPresenter sharedPresenter] showNotificationWithPayload:safePayload
                                                                                 title:effectiveTitle
                                                                              subtitle:subtitle
                                                                              iconName:@"shippingbox.fill"
                                                                           accentColor:AppPrimaryClr];
        return PPProForegroundNotificationShown;
    }
    if ([effectiveType isEqualToString:@"provider_new_fulfillment"]) {
        [[PPProInAppNotificationPresenter sharedPresenter] showNotificationWithPayload:safePayload
                                                                                 title:effectiveTitle
                                                                              subtitle:effectiveBody
                                                                              iconName:@"shippingbox.fill"
                                                                           accentColor:AppPrimaryClr];
        return PPProForegroundNotificationShown;
    }
    if ([effectiveType hasPrefix:@"delivery"] || [effectiveType containsString:@"delivery"] || [effectiveType hasPrefix:@"request"] || [effectiveType hasPrefix:@"drivers_delivery_requested"] || [effectiveType hasPrefix:@"customer_delivery_requested"]) {
        [[PPProInAppNotificationPresenter sharedPresenter] showNotificationWithPayload:safePayload
                                                                                 title:effectiveTitle
                                                                              subtitle:effectiveBody
                                                                              iconName:@"bicycle"
                                                                           accentColor:[UIColor ppWarning]];
        return PPProForegroundNotificationShown;
    }
    if (effectiveType.length > 0 || effectiveTitle.length > 0 || effectiveBody.length > 0) {
        [[PPProInAppNotificationPresenter sharedPresenter] showNotificationWithPayload:safePayload
                                                                                 title:effectiveTitle
                                                                              subtitle:effectiveBody
                                                                              iconName:@"bell.badge.fill"
                                                                           accentColor:AppPrimaryClr];
        return PPProForegroundNotificationShown;
    }
    return PPProForegroundNotificationUnhandled;
}

- (void)pp_showProInAppNotificationAfterActivationWithPayload:(NSDictionary *)payload
                                                        title:(NSString *)title
                                                         body:(NSString *)body
                                                      attempt:(NSInteger)attempt {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive) {
            [self pp_showProInAppNotificationWithPayload:payload title:title body:body];
            return;
        }
        if (attempt >= 8) {
            return;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self pp_showProInAppNotificationAfterActivationWithPayload:payload title:title body:body attempt:attempt + 1];
        });
    });
}

static void PPRefreshPartnerFinance(NSDictionary *payload) {
    NSString *route = PPAdminRouteTrimmedString(payload[@"route"]);
    NSString *scope = PPAdminRouteTrimmedString(payload[@"scope"]);
    BOOL settlement = [route isEqualToString:@"provider/accounting"] && [scope isEqualToString:@"provider.settlements"];
    BOOL subscription = [scope isEqualToString:@"provider.account"] && PPAdminRouteTrimmedString(payload[@"subscriptionEvent"]).length;
    if (!settlement && !subscription) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (PPProPushIsForSignedInAccount(payload) && !PPProSessionCoordinator.shared.isSuspendedOrLocked &&
            !PPProSessionCoordinator.shared.isTransitionInProgress) {
            [NSNotificationCenter.defaultCenter postNotificationName:@"PPProviderFinanceChanged" object:nil];
        }
    });
}

#pragma mark - UNUserNotificationCenterDelegate

- (void)userNotificationCenter:(UNUserNotificationCenter *)center
         willPresentNotification:(UNNotification *)notification
           withCompletionHandler:(void (^)(UNNotificationPresentationOptions options))completionHandler {
    (void)center;
    UNNotificationContent *content = notification.request.content;
    NSDictionary *payload = [content.userInfo isKindOfClass:NSDictionary.class] ? content.userInfo : @{};
    if ([[PPProSessionCoordinator shared] canHandleAuthNotification:payload]) {
        completionHandler(UNNotificationPresentationOptionNone);
        return;
    }
    if (!PPProPushIsForSignedInAccount(payload)) {
        // Addressed to another login on this device: never shown, and kept
        // out of Notification Center.
        NSString *identifier = PPAdminRouteTrimmedString(notification.request.identifier);
        if (identifier.length > 0) {
            [[UNUserNotificationCenter currentNotificationCenter] removeDeliveredNotificationsWithIdentifiers:@[identifier]];
        }
        completionHandler(UNNotificationPresentationOptionNone);
        return;
    }
    if (![AppDelegate pp_isNotificationPayloadRoutable:payload]) {
        completionHandler(UNNotificationPresentationOptionNone);
        return;
    }
    
    PPRefreshPartnerFinance(payload);
    NSString *title = PPAdminRouteTrimmedString(content.title);
    NSString *body = PPAdminRouteTrimmedString(content.body);
    PPProForegroundNotificationResult result = [self pp_showProInAppNotificationWithPayload:payload title:title body:body];
    if (result == PPProForegroundNotificationSuppressed) {
        completionHandler(UNNotificationPresentationOptionNone);
        return;
    }
    BOOL allowsSound = [PPProInAppNotificationPresenter notificationPreferencesAllowSoundForPayload:payload];
    if (result == PPProForegroundNotificationShown) {
        if (allowsSound) [[PPProInAppNotificationPresenter sharedPresenter] playNotificationSoundForPayload:payload];
        completionHandler(UNNotificationPresentationOptionNone);
        return;
    }

    UNNotificationPresentationOptions options;
    if (@available(iOS 14.0, *)) {
        options = UNNotificationPresentationOptionBanner | UNNotificationPresentationOptionList;
    } else {
        options = UNNotificationPresentationOptionAlert;
    }
    if (allowsSound) options |= UNNotificationPresentationOptionSound;
    completionHandler(options);
}

- (void)userNotificationCenter:(UNUserNotificationCenter *)center
 didReceiveNotificationResponse:(UNNotificationResponse *)response
          withCompletionHandler:(void (^)(void))completionHandler {
    (void)center;
    dispatch_async(dispatch_get_main_queue(), ^{
        [self pp_routeNotificationResponse:response inScene:PPProActiveSceneDelegate()];
        if (completionHandler) completionHandler();
    });
}

+ (NSDictionary<NSString *, NSString *> *)pp_orderReferenceForPayload:(NSDictionary *)payload
{
    if (![payload isKindOfClass:NSDictionary.class] || !PPProPayloadHasSupportedSchema(payload) ||
        ![PPAdminRouteTrimmedString(payload[@"targetApp"]) isEqualToString:kPPProNotificationV2AppID] ||
        ![[payload[@"schemaVersion"] description] isEqualToString:@"2"]) return nil;
    NSString *scope = PPAdminRouteTrimmedString(payload[@"scope"]);
    NSString *notificationID = PPAdminRouteTrimmedString(payload[@"notificationId"]);
    NSString *targetUID = PPAdminRouteTrimmedString(payload[@"targetUid"]);
    if (![@[@"staff.orders", @"staff.delivery", @"provider.orders"] containsObject:scope] ||
        !targetUID.length || targetUID.length > 128 ||
        ![self pp_notificationPayload:payload isAddressedToUID:targetUID requiresRecipient:YES] ||
        !notificationID.length || notificationID.length > 500 || [notificationID containsString:@"/"] ||
        [notificationID isEqualToString:@"."] || [notificationID isEqualToString:@".."] ||
        ([notificationID hasPrefix:@"__"] && [notificationID hasSuffix:@"__"])) return nil;
    // No title, body, order data, route or claimed authorization.
    return @{@"notificationId": notificationID, @"targetUid": targetUID, @"scope": scope};
}

- (void)pp_routeNotificationResponse:(UNNotificationResponse *)response inScene:(SceneDelegate *)scene
{
    // A delegate callback can arrive before the first UIWindowScene exists.
    if (scene && self.pp_unclaimedOrderReference) {
        NSDictionary *reference = self.pp_unclaimedOrderReference;
        self.pp_unclaimedOrderReference = nil;
        [scene deferOrderNotificationReference:reference];
    }
    if (!response || [response.actionIdentifier isEqualToString:UNNotificationDismissActionIdentifier]) return;
    NSDictionary *payload = response.notification.request.content.userInfo;
    if (![payload isKindOfClass:NSDictionary.class] ||
        [PPProSessionCoordinator.shared canHandleAuthNotification:payload] ||
        !PPProPayloadHasSupportedSchema(payload) || PPAdminPayloadTargetsOtherApp(payload)) return;

    NSDictionary *reference = [AppDelegate pp_orderReferenceForPayload:payload];
    if (reference) {
        NSString *notificationID = reference[@"notificationId"];
        // One iOS response can arrive through both entry points, even after a long restore.
        if ([notificationID isEqualToString:self.pp_lastOrderResponseID] &&
            [response.notification.date isEqualToDate:self.pp_lastOrderResponseDate]) return;
        self.pp_lastOrderResponseID = notificationID;
        self.pp_lastOrderResponseDate = response.notification.date;
        NSString *uid = PPProSessionCoordinator.shared.activeUID;
        if (!uid.length || !scene.window || scene.pp_waitingForLaunchSession) {
            if (self.notificationV2LogoutBarrierActive || PPProSessionCoordinator.shared.isTransitionInProgress ||
                (uid.length && ![uid isEqualToString:reference[@"targetUid"]])) return;
            if (scene.window) [scene deferOrderNotificationReference:reference];
            else self.pp_unclaimedOrderReference = reference;
            return;
        }
    } else if ([[payload[@"schemaVersion"] description] isEqualToString:@"2"] &&
               [@[@"staff.orders", @"staff.delivery", @"provider.orders"] containsObject:PPAdminRouteTrimmedString(payload[@"scope"])]) {
        // A malformed targeted push must not fall back to broadcast handling.
        return;
    }
    if (!PPProPushIsForSignedInAccount(payload)) {
        NSString *identifier = PPAdminRouteTrimmedString(response.notification.request.identifier);
        if (identifier.length) {
            [[UNUserNotificationCenter currentNotificationCenter] removeDeliveredNotificationsWithIdentifiers:@[identifier]];
        }
        return;
    }
    if ([AppDelegate pp_isNotificationPayloadRoutable:payload]) {
        [scene openNotificationsTabFromNotificationPayload:payload];
    }
}

#pragma mark - Remote Notification (Data-Only Handling)

- (void)application:(UIApplication *)application
didReceiveRemoteNotification:(NSDictionary *)userInfo
fetchCompletionHandler:(void (^)(UIBackgroundFetchResult))completionHandler {
    if ([[PPProSessionCoordinator shared] canHandleAuthNotification:userInfo]) {
        if (completionHandler) {
            completionHandler(UIBackgroundFetchResultNoData);
        }
        return;
    }
    if (!PPProPushIsForSignedInAccount(userInfo) || ![AppDelegate pp_isNotificationPayloadRoutable:userInfo]) {
        if (completionHandler) {
            completionHandler(UIBackgroundFetchResultNoData);
        }
        return;
    }
    PPRefreshPartnerFinance(userInfo);
    // Visible APNs deliveries can also trigger this background-fetch callback.
    // Their sole presentation owner is willPresentNotification: (or iOS).
    NSDictionary *aps = [userInfo[@"aps"] isKindOfClass:NSDictionary.class] ? userInfo[@"aps"] : nil;
    if (aps[@"alert"] || aps[@"sound"]) {
        if (PPProIsDriverTaskPayload(userInfo)) {
            [[NSNotificationCenter defaultCenter] postNotificationName:kPPDriverCockpitShouldRefreshNotification object:nil];
        }
        if (completionHandler) completionHandler(UIBackgroundFetchResultNoData);
        return;
    }
    NSString *type = [userInfo[@"type"] isKindOfClass:NSString.class] ? userInfo[@"type"] : @"";
    NSString *notificationType = [userInfo[@"notificationType"] isKindOfClass:NSString.class] ? userInfo[@"notificationType"] : @"";
    NSString *effectiveType = type.length > 0 ? type : notificationType;
    NSString *orderId = [[userInfo[@"orderId"] isKindOfClass:NSString.class] ? userInfo[@"orderId"] : @""
                        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *title = [userInfo[@"title"] isKindOfClass:NSString.class] ? userInfo[@"title"] : kLang(@"pp_pro_notification_new_delivery_request_title");
    NSString *body = [userInfo[@"body"] isKindOfClass:NSString.class] ? userInfo[@"body"] : kLang(@"pp_pro_notification_new_delivery_request_body");
    BOOL isProviderOrderCancellation = PPProIsProviderOrderCancelledPayload(userInfo);
    if (isProviderOrderCancellation) {
        title = PPProLocalizedProviderCancellationTitle(userInfo, title);
        body = PPProLocalizedProviderCancellationBody(body);
    }
    
    DLog(@"[Push] didReceiveRemoteNotification | type=%@ notificationType=%@ effectiveType=%@ orderId=%@ title=%@ body=%@",
          type, notificationType, effectiveType, orderId, title, body);

    if (PPProIsDriverTaskPayload(userInfo)) {
        [[NSNotificationCenter defaultCenter] postNotificationName:kPPDriverCockpitShouldRefreshNotification object:nil];
    }
    
    if (application.applicationState == UIApplicationStateActive ||
        application.applicationState == UIApplicationStateInactive) {
        BOOL didShowLocalNotification = NO;
        BOOL allowsProForegroundAlert = [PPProInAppNotificationPresenter notificationPreferencesAllowPayload:userInfo];
        if (!allowsProForegroundAlert) {
            didShowLocalNotification = YES;
            DLog(@"[Push] Pro data notification suppressed by local notification settings. type=%@", effectiveType);
        } else if (PPAdminIsCompanyDeliveryPayload(userInfo)) {
            [[PPProInAppNotificationPresenter sharedPresenter] showCompanyDeliveryNotificationWithPayload:userInfo
                                                                                                    title:title
                                                                                                 subtitle:body];
            didShowLocalNotification = YES;
            DLog(@"[Push] Showing in-app company delivery notification banner");
        } else if ([effectiveType hasPrefix:@"delivery"] || [effectiveType hasPrefix:@"request"] || [effectiveType hasPrefix:@"drivers_delivery_requested"] || [effectiveType hasPrefix:@"customer_delivery_requested"]) {
            [[PPProInAppNotificationPresenter sharedPresenter] showNotificationWithPayload:userInfo
                                                                                     title:title
                                                                                  subtitle:body
                                                                                  iconName:@"bicycle"
                                                                               accentColor:[UIColor ppWarning]];
            didShowLocalNotification = YES;
            DLog(@"[Push] Showing in-app delivery notification banner");
        } else if ([effectiveType isEqualToString:@"provider_new_fulfillment"] || isProviderOrderCancellation) {
            [[PPProInAppNotificationPresenter sharedPresenter] showNotificationWithPayload:userInfo
                                                                                     title:title
                                                                                  subtitle:body
                                                                                  iconName:@"shippingbox.fill"
                                                                               accentColor:AppPrimaryClr];
            didShowLocalNotification = YES;
            DLog(@"[Push] Showing in-app fulfillment notification banner");
        } else if ([effectiveType hasPrefix:@"order"]) {
            [[PPProInAppNotificationPresenter sharedPresenter] showNotificationWithPayload:userInfo
                                                                                     title:title
                                                                                  subtitle:body
                                                                                  iconName:@"shippingbox.fill"
                                                                               accentColor:AppPrimaryClr];
            didShowLocalNotification = YES;
            DLog(@"[Push] Showing in-app order notification banner");
        } else if (type.length > 0 || notificationType.length > 0) {
            [[PPProInAppNotificationPresenter sharedPresenter] showNotificationWithPayload:userInfo
                                                                                     title:title
                                                                                  subtitle:body
                                                                                  iconName:@"bell.badge.fill"
                                                                               accentColor:AppPrimaryClr];
            didShowLocalNotification = YES;
            DLog(@"[Push] Showing generic in-app notification banner");
        }
    }

    if ((PPAdminIsCompanyDeliveryPayload(userInfo) || [effectiveType hasPrefix:@"delivery"] || [effectiveType hasPrefix:@"request"] || [effectiveType hasPrefix:@"drivers_delivery_requested"] || [effectiveType hasPrefix:@"customer_delivery_requested"] || [effectiveType isEqualToString:@"provider_new_fulfillment"] || [effectiveType hasPrefix:@"order"] || type.length > 0 || notificationType.length > 0) &&
        [PPProInAppNotificationPresenter notificationPreferencesAllowSoundForPayload:userInfo]) {
        [[PPProInAppNotificationPresenter sharedPresenter] playNotificationSoundForPayload:userInfo];
    }
    
    if (completionHandler) {
        completionHandler(UIBackgroundFetchResultNewData);
    }
}





// =======================================================================================================================================================================/

- (void)setupAppAppearance {
    DLog(@"[AppDelegate] setupAppAppearance called");

    SDImageCacheConfig *cacheConfig = SDImageCache.sharedImageCache.config;
    cacheConfig.maxMemoryCost = 50 * 1024 * 1024;
    cacheConfig.maxDiskSize = 250 * 1024 * 1024;
    cacheConfig.shouldUseWeakMemoryCache = YES;
    
    // Theme preference defaults to PPProThemePreferenceSystem via PPProCurrentThemePreference fallback

    DLog(@"[AppDelegate] [Language languageVal] %ld",[Language languageVal]);
    //if(!Language.languageVal)
    //    [Language userSelectedLanguage:LanguageCode[1]];

    NSDictionary *titleAttrs = @{
        NSFontAttributeName: [Styling fontBold:22],
        NSForegroundColorAttributeName: PrimaryTextClr
    };
    NSDictionary *largeTitleAttrs = @{
        NSFontAttributeName: [Styling fontBold:30],
        NSForegroundColorAttributeName: PrimaryTextClr
    };
    if (@available(iOS 13.0, *)) {
        UINavigationBarAppearance *appearance = [[UINavigationBarAppearance alloc] init];
        [appearance configureWithTransparentBackground];
        appearance.titleTextAttributes = titleAttrs;
        appearance.largeTitleTextAttributes = largeTitleAttrs;
        [UINavigationBar appearance].standardAppearance = appearance;
        [UINavigationBar appearance].scrollEdgeAppearance = appearance;
        [UINavigationBar appearance].compactAppearance = appearance;
    } else {
        [UINavigationBar appearance].titleTextAttributes = titleAttrs;
    }
}


#pragma mark - UISceneSession lifecycle



- (void)application:(UIApplication *)application didDiscardSceneSessions:(NSSet<UISceneSession *> *)sceneSessions {
    // Called when the user discards a scene session.
    // If any sessions were discarded while the application was not running, this will be called shortly after application:didFinishLaunchingWithOptions.
    // Use this method to release any resources that were specific to the discarded scenes, as they will not return.
}


@end
