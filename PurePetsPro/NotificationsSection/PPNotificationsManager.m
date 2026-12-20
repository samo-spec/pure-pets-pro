#import "PPNotificationsManager.h"
#import "AppDelegate.h"
#import <UserNotifications/UserNotifications.h>
#import <UIKit/UIKit.h>

#import "PPFirebaseCompat.h"
#import "FirebaseInstallations/FIRInstallations.h"
@import FirebaseMessaging;

static NSString * const kPPNotificationTokenDefaultsKey = @"SavedDeviceToken";

NSString * const kPPNotificationDeactivationReasonLogout = @"logout";
NSString * const kPPNotificationDeactivationReasonAccountSwitch = @"account_switch";
static NSString * const kPPNotificationDeactivationReasonTokenDeleted = @"token_deleted";
static NSString * const kPPNotificationDeactivationReasonManual = @"manual";
static NSString * const kPPNotificationV2ProAppID = @"pro_ios";
static NSString * const kPPNotificationV2ProBindingDefaultsKey = @"PPNotificationV2ProBindingV1";

@interface PPNotificationsManager ()
+ (NSString *)pp_trimmedString:(id)value;
@end

static NSString *PPNotificationV2ProEnvironment(void)
{
    NSString *configured = [PPNotificationsManager pp_trimmedString:
        [NSBundle.mainBundle objectForInfoDictionaryKey:@"PPNotificationsEnvironment"]
    ].lowercaseString;
    if ([configured isEqualToString:@"sandbox"] || [configured isEqualToString:@"production"]) {
        return configured;
    }
    return @"production";
}

@implementation PPNotificationsManager
@synthesize deviceToken = _deviceToken;

+ (instancetype)sharedManager {
    static PPNotificationsManager *sharedInstance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sharedInstance = [[self alloc] init];
    });
    return sharedInstance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(tokenUpdated:)
                                                     name:@"FCMTokenUpdated"
                                                   object:nil];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - Token lifecycle

- (void)tokenUpdated:(NSNotification *)notification {
    NSString *token = notification.object;
    if (![token isKindOfClass:[NSString class]] || token.length == 0) return;
    self.deviceToken = token;
}

- (void)setDeviceToken:(NSString *)deviceToken {
    NSString *safeToken = [PPNotificationsManager pp_trimmedString:deviceToken];
    _deviceToken = [safeToken copy];

    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if (safeToken.length) {
        [defaults setObject:safeToken forKey:kPPNotificationTokenDefaultsKey];
    } else {
        [defaults removeObjectForKey:kPPNotificationTokenDefaultsKey];
    }
}

- (NSString *)deviceToken {
    NSString *cached = _deviceToken;
    if (cached.length) return cached;
    cached = [[NSUserDefaults standardUserDefaults] stringForKey:kPPNotificationTokenDefaultsKey];
    _deviceToken = [[PPNotificationsManager pp_trimmedString:cached] copy];
    return _deviceToken;
}

- (BOOL)isTokenAvailable {
    return self.deviceToken.length > 0;
}

- (void)getDeviceTokenWithCompletion:(void (^)(NSString * _Nullable, NSError * _Nullable))completion {
    if (self.isTokenAvailable) {
        if (completion) completion(self.deviceToken, nil);
        return;
    }

    [[FIRMessaging messaging] tokenWithCompletion:^(NSString * _Nullable token, NSError * _Nullable error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (error) {
                if (completion) completion(nil, error);
                return;
            }

            NSString *safe = [PPNotificationsManager pp_trimmedString:token];
            if (safe.length == 0) {
                NSError *noTokenError = [NSError errorWithDomain:@"PPNotificationsManager"
                                                             code:1001
                                                         userInfo:@{NSLocalizedDescriptionKey: @"No token available"}];
                if (completion) completion(nil, noTokenError);
                return;
            }

            self.deviceToken = safe;
            if (completion) completion(safe, nil);
        });
    }];
}

- (void)refreshTokenWithCompletion:(void (^)(NSString * _Nullable, NSError * _Nullable))completion {
    [[FIRMessaging messaging] deleteTokenWithCompletion:^(NSError * _Nullable error) {
        if (error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(nil, error);
            });
            return;
        }
        [self getDeviceTokenWithCompletion:completion];
    }];
}

- (void)deactivateNotificationDeviceV2WithReason:(NSString *)reason
                                      completion:(void (^)(NSError * _Nullable))completion {
    NSString *safeUID = [PPNotificationsManager pp_trimmedString:[PPProSessionCoordinator.shared activeUID]];
    if (safeUID.length == 0) {
        NSLog(@"PPLAB NotificationsV2 deactivation skipped | appId=%@ hasUID=no", kPPNotificationV2ProAppID);
        if (completion) completion(nil);
        return;
    }

    NSString *safeReason = [PPNotificationsManager pp_trimmedString:reason];
    NSSet<NSString *> *allowedReasons = [NSSet setWithArray:@[
        kPPNotificationDeactivationReasonLogout,
        kPPNotificationDeactivationReasonAccountSwitch,
        kPPNotificationDeactivationReasonTokenDeleted,
        kPPNotificationDeactivationReasonManual
    ]];
    if (![allowedReasons containsObject:safeReason]) {
        NSLog(@"PPLAB NotificationsV2 deactivation skipped | appId=%@ hasUID=yes invalidReason=yes", kPPNotificationV2ProAppID);
        if (completion) completion(nil);
        return;
    }

    NSDictionary *binding = [NSUserDefaults.standardUserDefaults dictionaryForKey:kPPNotificationV2ProBindingDefaultsKey];
    NSString *bindingUID = [PPNotificationsManager pp_trimmedString:binding[@"uid"]];
    NSString *installationId = [PPNotificationsManager pp_trimmedString:binding[@"installationId"]];
    NSString *appId = [PPNotificationsManager pp_trimmedString:binding[@"appId"]];
    NSString *environment = [PPNotificationsManager pp_trimmedString:binding[@"environment"]];
    NSString *bindingGeneration = [PPNotificationsManager pp_trimmedString:binding[@"bindingGeneration"]];
    NSString *fcmTokenHash = [PPNotificationsManager pp_trimmedString:binding[@"fcmTokenHash"]];
    BOOL bindingEnvironmentIsSupported = [environment isEqualToString:@"production"] ||
        [environment isEqualToString:@"sandbox"] ||
        [environment isEqualToString:PPNotificationV2ProEnvironment()];
    BOOL bindingMatchesSession = [bindingUID isEqualToString:safeUID] &&
        [appId isEqualToString:kPPNotificationV2ProAppID] &&
        bindingEnvironmentIsSupported &&
        installationId.length > 0 && bindingGeneration.length > 0 && fcmTokenHash.length > 0;
    if (!bindingMatchesSession) {
        NSLog(@"PPLAB NotificationsV2 deactivation skipped | appId=%@ reason=%@ binding_match=no",
              kPPNotificationV2ProAppID,
              safeReason);
        if (completion) completion(nil);
        return;
    }

    NSString *activeUID = [PPNotificationsManager pp_trimmedString:[PPProSessionCoordinator.shared activeUID]];
    if (![activeUID isEqualToString:safeUID]) {
        NSLog(@"PPLAB NotificationsV2 deactivation cancelled | appId=%@ reason=%@ auth_changed=yes",
              kPPNotificationV2ProAppID,
              safeReason);
        if (completion) completion(nil);
        return;
    }

    FIRFunctions *functions = [PPProSessionCoordinator.shared activeFunctions];
    if (!functions) {
        if (completion) completion([NSError errorWithDomain:@"PPNotificationsManager" code:401 userInfo:nil]);
        return;
    }
    FIRHTTPSCallable *callable = [functions HTTPSCallableWithName:@"deactivateNotificationDeviceV2"];
    callable.timeoutInterval = 30.0;

    NSDictionary *payload = @{
        @"installationId": installationId,
        @"reason": safeReason,
        @"appId": @"pro_ios",
        @"environment": environment,
        @"bindingGeneration": bindingGeneration,
        @"expectedFcmTokenHash": fcmTokenHash
    };

    NSLog(@"PPLAB NotificationsV2 deactivation start | appId=%@ reason=%@ hasBinding=yes",
          kPPNotificationV2ProAppID,
          safeReason);

    [callable callWithObject:payload completion:^(FIRHTTPSCallableResult * _Nullable result, NSError * _Nullable error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (error) {
                NSLog(@"PPLAB NotificationsV2 deactivation failed | appId=%@ reason=%@ error=%@",
                      kPPNotificationV2ProAppID,
                      safeReason,
                      error.localizedDescription ?: @"unknown");
                if (completion) completion(error);
                return;
            }

            NSDictionary *response = [result.data isKindOfClass:NSDictionary.class] ? result.data : @{};
            BOOL ok = [response[@"ok"] respondsToSelector:@selector(boolValue)] && [response[@"ok"] boolValue];
            BOOL deactivated = [response[@"deactivated"] respondsToSelector:@selector(boolValue)] && [response[@"deactivated"] boolValue];
            BOOL stale = [response[@"stale"] respondsToSelector:@selector(boolValue)] && [response[@"stale"] boolValue];
            if (ok) {
                NSDictionary *storedBinding = [NSUserDefaults.standardUserDefaults dictionaryForKey:kPPNotificationV2ProBindingDefaultsKey];
                if ([[PPNotificationsManager pp_trimmedString:storedBinding[@"uid"]] isEqualToString:safeUID] &&
                    [[PPNotificationsManager pp_trimmedString:storedBinding[@"bindingGeneration"]] isEqualToString:bindingGeneration]) {
                    [NSUserDefaults.standardUserDefaults removeObjectForKey:kPPNotificationV2ProBindingDefaultsKey];
                }
            }
            NSLog(@"PPLAB NotificationsV2 deactivation finish | appId=%@ reason=%@ ok=%@ deactivated=%@ stale=%@",
                  kPPNotificationV2ProAppID,
                  safeReason,
                  ok ? @"yes" : @"no",
                  deactivated ? @"yes" : @"no",
                  stale ? @"yes" : @"no");
            if (completion) completion(nil);
        });
    }];
}

- (void)invalidateLocalDeviceTokenWithCompletion:(void (^)(NSError * _Nullable))completion {
    self.deviceToken = @"";
    [NSUserDefaults.standardUserDefaults removeObjectForKey:kPPNotificationV2ProBindingDefaultsKey];

    id<UIApplicationDelegate> applicationDelegate = UIApplication.sharedApplication.delegate;
    if ([applicationDelegate isKindOfClass:AppDelegate.class]) {
        ((AppDelegate *)applicationDelegate).fcmToken = @"";
    }

    [[FIRMessaging messaging] deleteTokenWithCompletion:^(NSError * _Nullable error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (error) {
                NSLog(@"[FIRMessaging] Failed invalidating local Pro token: %@", error.localizedDescription);
            } else {
                NSLog(@"[FIRMessaging] Invalidated local Pro token.");
            }
            if (completion) completion(error);
        });
    }];
}

- (void)checkNotificationPermissions:(void (^)(BOOL granted, BOOL provisional))completion {
    if (@available(iOS 10.0, *)) {
        [[UNUserNotificationCenter currentNotificationCenter] getNotificationSettingsWithCompletionHandler:^(UNNotificationSettings * _Nonnull settings) {
            BOOL granted = settings.authorizationStatus == UNAuthorizationStatusAuthorized;
            BOOL provisional = settings.authorizationStatus == UNAuthorizationStatusProvisional;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(granted, provisional);
            });
        }];
        return;
    }

    UIUserNotificationSettings *settings = [[UIApplication sharedApplication] currentUserNotificationSettings];
    BOOL granted = (settings.types != UIUserNotificationTypeNone);
    if (completion) completion(granted, NO);
}

+ (NSString *)pp_trimmedString:(id)value {
    if (![value isKindOfClass:[NSString class]]) return @"";
    return [value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

@end
