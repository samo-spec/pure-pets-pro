//
//  AppManager.m
//  PurePetsAdmin
//






#import "AppManager.h"
#import <math.h>
@import FirebaseCore;
@import FirebaseAppCheck;
#import "PPFirebaseCompat.h"
#import "PPStaffAuth.h"
#import "PPFulfillmentManager.h"
#import "PPRolePermission.h"
#import <CoreFoundation/CoreFoundation.h>
@import GoogleSignIn;

@interface PPStaffAuth (PPAppManagerCacheAccess)
@property (nonatomic, strong, nullable, readwrite) PPStaffDoc *cachedCurrentStaff;
@end
#import <TargetConditionals.h>

static BOOL PPAppCheckTruthyString(NSString *value) {
    NSString *trimmed = [value isKindOfClass:NSString.class]
        ? [[value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString]
        : @"";
    if (trimmed.length == 0) {
        return NO;
    }
    return [@[@"1", @"true", @"yes", @"y", @"on"] containsObject:trimmed];
}

static NSString * const PPForceAppCheckDeviceCheckProviderDefaultsKey = @"PPForceAppCheckDeviceCheckProvider";
static NSString * const PPForceAppCheckAppAttestProviderDefaultsKey = @"PPForceAppCheckAppAttestProvider";

typedef void (^PPAppCheckTokenHandler)(FIRAppCheckToken * _Nullable token, NSError * _Nullable error);

static BOOL PPAppCheckErrorLooksLikeAppAttestFailure(NSError *error) {
    if (![error isKindOfClass:NSError.class]) {
        return NO;
    }

    NSMutableArray<NSString *> *messages = [NSMutableArray array];
    NSArray *rawMessages = @[
        error.localizedDescription ?: @"",
        error.localizedFailureReason ?: @"",
        [error.userInfo[NSLocalizedDescriptionKey] isKindOfClass:NSString.class] ? error.userInfo[NSLocalizedDescriptionKey] : @"",
        [error.userInfo[NSLocalizedFailureReasonErrorKey] isKindOfClass:NSString.class] ? error.userInfo[NSLocalizedFailureReasonErrorKey] : @"",
        [error.userInfo[NSDebugDescriptionErrorKey] isKindOfClass:NSString.class] ? error.userInfo[NSDebugDescriptionErrorKey] : @""
    ];
    for (id rawMessage in rawMessages) {
        if ([rawMessage isKindOfClass:NSString.class] && [(NSString *)rawMessage length] > 0) {
            [messages addObject:(NSString *)rawMessage];
        }
    }

    for (NSString *message in messages) {
        NSString *lowercase = message.lowercaseString;
        if ([lowercase containsString:@"exchangeappattestattestation"] ||
            [lowercase containsString:@"app attest"] ||
            [lowercase containsString:@"app attestation failed"] ||
            ([lowercase containsString:@"permission_denied"] &&
             [lowercase containsString:@"firebaseappcheck.googleapis.com"])) {
            return YES;
        }
    }

    NSError *underlyingError = error.userInfo[NSUnderlyingErrorKey];
    if ([underlyingError isKindOfClass:NSError.class] && underlyingError != error) {
        return PPAppCheckErrorLooksLikeAppAttestFailure(underlyingError);
    }

    return NO;
}

static void PPFetchAppCheckTokenFromProvider(id<FIRAppCheckProvider> provider,
                                             BOOL limitedUse,
                                             PPAppCheckTokenHandler handler) {
    if (!provider) {
        if (handler) {
            NSError *providerError =
                [NSError errorWithDomain:@"PurePetsPro.AppCheck"
                                    code:1
                                userInfo:@{NSLocalizedDescriptionKey: @"Missing App Check provider."}];
            handler(nil, providerError);
        }
        return;
    }

    if (limitedUse && [provider respondsToSelector:@selector(getLimitedUseTokenWithCompletion:)]) {
        [provider getLimitedUseTokenWithCompletion:handler];
        return;
    }

    [provider getTokenWithCompletion:handler];
}

static NSString *PPAdminSafeClaimString(id value)
{
    if ([value isKindOfClass:NSString.class]) {
        return [[value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
            lowercaseString];
    }
    if ([value respondsToSelector:@selector(stringValue)]) {
        NSString *valueString = [(NSString *)[value stringValue] ?: @"" copy];
        return [[valueString stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
    }
    return @"";
}

static BOOL PPAdminSafeClaimBoolValue(id value)
{
    if ([value isKindOfClass:NSNumber.class] ||
        [value isKindOfClass:NSString.class] ||
        [value respondsToSelector:@selector(boolValue)]) {
        return [value boolValue];
    }
    return NO;
}

static BOOL PPProStrictTrue(id value) {
    return [value isKindOfClass:NSNumber.class] &&
           CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID() &&
           [value boolValue];
}

static BOOL PPProAccountIsBlocked(NSDictionary *root) {
    if (![root isKindOfClass:NSDictionary.class]) return NO;
    for (NSString *key in @[@"isBlocked", @"blocked", @"banned", @"deactivated", @"isDeleted",
                            @"deleted", @"isSuspended", @"suspended", @"isDisabled", @"disabled"]) {
        if (PPProStrictTrue(root[key])) return YES;
    }
    for (NSString *key in @[@"status", @"accountStatus"]) {
        if ([@[@"blocked", @"deleted", @"suspended", @"disabled", @"banned", @"inactive", @"deactivated", @"rejected"] containsObject:PPAdminSafeClaimString(root[key])]) {
            return YES;
        }
    }
    return NO;
}

static NSDate *PPProTermEnd(id rawDate) {
    if ([rawDate isKindOfClass:NSDate.class]) return rawDate;
    if ([rawDate isKindOfClass:FIRTimestamp.class]) return [(FIRTimestamp *)rawDate dateValue];
    if ([rawDate isKindOfClass:NSNumber.class] && isfinite([rawDate doubleValue])) {
        return [NSDate dateWithTimeIntervalSince1970:[rawDate doubleValue] / 1000.0];
    }
    return nil;
}

// A provider feature must be backed by a current, versioned activity term.
// Driver and staff membership are evaluated independently by their own services.
static BOOL PPProSubscriptionIsActive(id value) {
    if (![value isKindOfClass:NSDictionary.class]) return NO;
    id schemaVersion = value[@"schemaVersion"];
    if (![schemaVersion isKindOfClass:NSNumber.class] ||
        CFGetTypeID((__bridge CFTypeRef)schemaVersion) == CFBooleanGetTypeID() ||
        [schemaVersion doubleValue] != 1 || ![value[@"status"] isEqual:@"active"]) return NO;
    id expires = value[@"expiresAt"];
    if (expires == NSNull.null) return YES; // One-time agreements explicitly carry null.
    NSDate *end = PPProTermEnd(expires);
    return end && end.timeIntervalSinceNow > 0;
}

static BOOL PPProSameTerm(NSDictionary *term, NSDictionary *other) {
    if (!PPProSubscriptionIsActive(term) || !PPProSubscriptionIsActive(other)) return NO;
    for (NSDictionary *entry in @[term, other]) {
        id version = entry[@"version"];
        if (![version isKindOfClass:NSNumber.class] ||
            CFGetTypeID((__bridge CFTypeRef)version) == CFBooleanGetTypeID() ||
            [version doubleValue] < 1 || [version doubleValue] > 9007199254740991.0 ||
            [version doubleValue] != [version integerValue]) return NO;
    }
    return [term[@"planId"] isKindOfClass:NSString.class] && [term[@"planId"] length] &&
        [term[@"planId"] isEqual:other[@"planId"]] && [term[@"version"] isEqual:other[@"version"]] &&
        [term[@"expiresAt"] isEqual:other[@"expiresAt"]];
}

static BOOL PPProFeatureEntitled(NSDictionary *root, NSString *canonical, NSString *activity, NSString *capability) {
    if (![root isKindOfClass:NSDictionary.class] || PPProAccountIsBlocked(root) ||
        [root[@"isActive"] isEqual:@NO] || (!root[@"status"] && !root[@"accountStatus"])) return NO;
    BOOL staffSeller = [root[@"accountType"] isEqual:@"staff"] &&
        [@[@"marketplace", @"pharmacy"] containsObject:activity];
    if (![root[@"accountType"] isEqual:@"user"] && !staffSeller) return NO;
    for (NSString *key in @[@"status", @"accountStatus"]) {
        if (root[key] && ![@[@"active", @"approved"] containsObject:root[key]]) return NO;
    }
    NSDictionary *restrictions = PPSafeDict(root[@"restrictions"]);
    for (NSString *key in @[@"purchaseBlocked", @"withdrawalBlocked", @"postingBlocked"]) {
        if ([restrictions[key] isEqual:@YES]) return NO;
    }
    NSDictionary *features = PPSafeDict(root[@"features"]);
    NSDictionary *terms = PPSafeDict(root[@"subscriptions"]);
    if (!PPProStrictTrue(features[canonical]) || !PPProStrictTrue(features[capability]) ||
        !PPProSubscriptionIsActive(terms[activity]) || !PPProSameTerm(terms[activity], terms[canonical])) return NO;
    id profileID = terms[activity][@"profileId"];
    if (![profileID isKindOfClass:NSString.class] || ![profileID length] ||
        ![profileID isEqual:terms[canonical][@"profileId"]]) return NO;
    if (staffSeller && [profileID isEqual:[NSString stringWithFormat:@"%@_%@", PPFulfillmentOfficialOwnerUID, activity]]) return NO;
    for (id accountTerm in @[terms[@"pro"] ?: NSNull.null, root[@"subscription"] ?: NSNull.null]) {
        if (accountTerm != NSNull.null && !PPProSubscriptionIsActive(accountTerm)) return NO;
    }
    return YES;
}

static BOOL PPUserDocAllowsProAccess(NSDictionary *root) {
    if (![root isKindOfClass:NSDictionary.class] || PPProAccountIsBlocked(root)) return NO;
    for (NSString *activity in @[@"service", @"marketplace", @"vet", @"pharmacy", @"delivery_company"]) {
        if ([AppManager allowsProviderType:activity forUserDocument:root]) return YES;
    }
    return NO;
}

typedef void (^PPUsersColRootCompletion)(NSDictionary * _Nullable root, NSError * _Nullable error);

static void PPFetchUsersColRootForAuthIdentity(FIRFirestore *db,
                                               NSString *uid,
                                               PPUsersColRootCompletion completion)
{
    NSString *safeUID = PPSafeString(uid);
    if (safeUID.length == 0) {
        if (completion) completion(nil, nil);
        return;
    }

    FIRDocumentReference *userRef =
        [[db collectionWithPath:kPPUsersCol] documentWithPath:safeUID];
    [userRef getDocumentWithSource:FIRFirestoreSourceServer completion:^(FIRDocumentSnapshot * _Nullable snapshot, NSError * _Nullable error) {
        if (error) {
            if (completion) completion(nil, error);
            return;
        }

        // Owner identity is the Firebase Auth UID. Missing profiles enter the
        // existing onboarding flow; collection queries are staff-only in Infra.
        if (completion) completion(snapshot.exists ? (snapshot.data ?: @{}) : nil, nil);
    }];
}

static BOOL PPShouldUseDebugAppCheckProvider(void) {
#if TARGET_OS_SIMULATOR
    return YES;
#elif DEBUG
    // In Debug builds (e.g. running from Xcode on connected physical device),
    // default to Debug provider unless explicitly forced to production App Attest.
    NSProcessInfo *processInfo = [NSProcessInfo processInfo];
    NSDictionary<NSString *, NSString *> *env = processInfo.environment ?: @{};
    if (PPAppCheckTruthyString(env[@"PP_FORCE_APPCHECK_APPACTEST_PROVIDER"])) {
        return NO;
    }
    return YES;
#else
    // Release builds always attest the real app, regardless of local defaults.
    return NO;
#endif
}

static BOOL PPShouldUseDeviceCheckAppCheckProvider(void) {
#if TARGET_OS_SIMULATOR
    return NO;
#else
    NSProcessInfo *processInfo = [NSProcessInfo processInfo];
    NSDictionary<NSString *, NSString *> *env = processInfo.environment ?: @{};
    NSString *forceEnv = env[@"PP_FORCE_APPCHECK_DEVICECHECK_PROVIDER"];
    BOOL forceFromEnv = PPAppCheckTruthyString(forceEnv);

    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    id forceDefaultsValue = [defaults objectForKey:PPForceAppCheckDeviceCheckProviderDefaultsKey];
    BOOL forceDefaultsEnabled = NO;
    if ([forceDefaultsValue isKindOfClass:NSNumber.class]) {
        forceDefaultsEnabled = [(NSNumber *)forceDefaultsValue boolValue];
    } else if ([forceDefaultsValue isKindOfClass:NSString.class]) {
        forceDefaultsEnabled = PPAppCheckTruthyString((NSString *)forceDefaultsValue);
    }

    return forceFromEnv || forceDefaultsEnabled;
#endif
}

static BOOL PPShouldUseAppAttestAppCheckProvider(void) {
#if TARGET_OS_SIMULATOR
    return NO;
#else
    NSProcessInfo *processInfo = [NSProcessInfo processInfo];
    NSDictionary<NSString *, NSString *> *env = processInfo.environment ?: @{};
    NSString *forceEnv = env[@"PP_FORCE_APPCHECK_APPACTEST_PROVIDER"];
    BOOL forceFromEnv = PPAppCheckTruthyString(forceEnv);

    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    id forceDefaultsValue = [defaults objectForKey:PPForceAppCheckAppAttestProviderDefaultsKey];
    BOOL forceDefaultsEnabled = NO;
    if ([forceDefaultsValue isKindOfClass:NSNumber.class]) {
        forceDefaultsEnabled = [(NSNumber *)forceDefaultsValue boolValue];
    } else if ([forceDefaultsValue isKindOfClass:NSString.class]) {
        forceDefaultsEnabled = PPAppCheckTruthyString((NSString *)forceDefaultsValue);
    }

    return forceFromEnv || forceDefaultsEnabled;
#endif
}

@interface PPResilientAppCheckProvider : NSObject <FIRAppCheckProvider>

- (instancetype)initWithAppAttestProvider:(id<FIRAppCheckProvider>)appAttestProvider
                      deviceCheckProvider:(id<FIRAppCheckProvider>)deviceCheckProvider;

@end

@interface PPResilientAppCheckProvider ()

@property (nonatomic, strong, nullable) id<FIRAppCheckProvider> appAttestProvider;
@property (nonatomic, strong, nullable) id<FIRAppCheckProvider> deviceCheckProvider;
@property (atomic, assign) BOOL usingDeviceCheckFallback;

@end

@implementation PPResilientAppCheckProvider

- (instancetype)initWithAppAttestProvider:(id<FIRAppCheckProvider>)appAttestProvider
                      deviceCheckProvider:(id<FIRAppCheckProvider>)deviceCheckProvider {
    self = [super init];
    if (self) {
        _appAttestProvider = appAttestProvider;
        _deviceCheckProvider = deviceCheckProvider;
        _usingDeviceCheckFallback = NO;
    }
    return self;
}

- (void)getTokenWithCompletion:(void (^)(FIRAppCheckToken * _Nullable, NSError * _Nullable))handler {
    [self pp_getTokenLimitedUse:NO completion:handler];
}

- (void)getLimitedUseTokenWithCompletion:(void (^)(FIRAppCheckToken * _Nullable, NSError * _Nullable))handler {
    [self pp_getTokenLimitedUse:YES completion:handler];
}

- (void)pp_getTokenLimitedUse:(BOOL)limitedUse completion:(PPAppCheckTokenHandler)handler {
    id<FIRAppCheckProvider> deviceCheckProvider = self.deviceCheckProvider;
    if (self.usingDeviceCheckFallback || !self.appAttestProvider) {
        PPFetchAppCheckTokenFromProvider(deviceCheckProvider, limitedUse, handler);
        return;
    }

    __weak typeof(self) weakSelf = self;
    PPFetchAppCheckTokenFromProvider(self.appAttestProvider, limitedUse, ^(FIRAppCheckToken * _Nullable token, NSError * _Nullable error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) {
            if (handler) {
                handler(token, error);
            }
            return;
        }

        if (!error || !PPAppCheckErrorLooksLikeAppAttestFailure(error)) {
            if (handler) {
                handler(token, error);
            }
            return;
        }

        self.usingDeviceCheckFallback = YES;
        DLog(@"[AppCheck] App Attest failed for PurePetsPro. Falling back to DeviceCheck for this launch. Error: %@",
              error.localizedDescription ?: @"unknown error");
        PPFetchAppCheckTokenFromProvider(deviceCheckProvider, limitedUse, ^(FIRAppCheckToken * _Nullable fallbackToken, NSError * _Nullable fallbackError) {
            if (fallbackToken || !fallbackError) {
                if (handler) {
                    handler(fallbackToken, nil);
                }
                return;
            }

            if (handler) {
                handler(nil, fallbackError ?: error);
            }
        });
    });
}

@end

@interface PPAppCheckProviderFactory : NSObject <FIRAppCheckProviderFactory>
@end

@implementation PPAppCheckProviderFactory

- (id<FIRAppCheckProvider>)createProviderWithApp:(FIRApp *)app {
    if (PPShouldUseDebugAppCheckProvider()) {
        DLog(@"[AppCheck] Using Debug provider for PurePetsPro.");
        return [[FIRAppCheckDebugProvider alloc] initWithApp:app];
    }

    if (PPShouldUseDeviceCheckAppCheckProvider()) {
        DLog(@"[AppCheck] DeviceCheck provider forced for PurePetsPro.");
        return [[FIRDeviceCheckProvider alloc] initWithApp:app];
    }

    if (PPShouldUseAppAttestAppCheckProvider() && @available(iOS 14.0, *)) {
        DLog(@"[AppCheck] AppAttest provider forced.");
        id<FIRAppCheckProvider> attestProvider = [[FIRAppAttestProvider alloc] initWithApp:app];
        if (attestProvider) {
            return attestProvider;
        }
        DLog(@"[AppCheck] AppAttest provider forced but unavailable. Falling back to DeviceCheck.");
    }

    // Best practice fallback sequence for iOS:
    // 1. App Attest (iOS 14+)
    // 2. DeviceCheck

    if (@available(iOS 14.0, *)) {
        id<FIRAppCheckProvider> attestProvider = [[FIRAppAttestProvider alloc] initWithApp:app];
        if (attestProvider) {
            id<FIRAppCheckProvider> deviceCheckProvider = [[FIRDeviceCheckProvider alloc] initWithApp:app];
            if (deviceCheckProvider) {
                DLog(@"[AppCheck] Using App Attest provider with DeviceCheck fallback.");
                return [[PPResilientAppCheckProvider alloc] initWithAppAttestProvider:attestProvider
                                                                   deviceCheckProvider:deviceCheckProvider];
            }

            DLog(@"[AppCheck] Using App Attest provider.");
            return attestProvider;
        }
    }

    DLog(@"[AppCheck] Using DeviceCheck provider (fallback).");
    return [[FIRDeviceCheckProvider alloc] initWithApp:app];
}

@end

typedef void (^PPOrganizationAccessCompletion)(NSDictionary * _Nullable, NSError * _Nullable);

@interface AppManager ()
@property (nonatomic, copy) NSString *organizationUID;
@property (nonatomic, assign) NSUInteger organizationGeneration;
@property (nonatomic, assign) BOOL organizationMember;
@property (nonatomic, assign) BOOL organizationApplicant;
@property (nonatomic, assign) BOOL organizationOwnerActive;
@property (nonatomic, assign) BOOL organizationApply;
@property (nonatomic, assign) BOOL organizationOnly;
@property (nonatomic, assign) NSUInteger organizationRequest;
@property (nonatomic, strong) NSMutableArray<PPOrganizationAccessCompletion> *organizationCompletions;

@property (nonatomic, assign) BOOL googleSignInAppCheckReady;
@property (nonatomic, assign) BOOL googleSignInAppCheckConfiguring;
@property (nonatomic, assign) NSUInteger googleSignInAppCheckGeneration;
@property (nonatomic, strong) NSMutableArray *googleSignInAppCheckCompletions;
@end

@implementation AppManager

+ (BOOL)allowsMarketplaceForUserDocument:(NSDictionary *)root {
    return [self allowsProviderType:@"marketplace" forUserDocument:root];
}

+ (BOOL)allowsPharmacyForUserDocument:(NSDictionary *)root {
    return [self allowsProviderType:@"pharmacy" forUserDocument:root];
}

+ (BOOL)allowsProviderType:(NSString *)type forUserDocument:(NSDictionary *)root {
    if (!type.length) return NO;
    NSArray *keys = @{@"marketplace": @[@"production", @"canAccessProviderMarketplace"],
                      @"pharmacy": @[@"pharmacy", @"canPharmacy"],
                      @"service": @[@"serviceProvider", @"canOfferServices"],
                      @"vet": @[@"veterinarians", @"canVet"],
                      @"delivery_company": @[@"delivery", @"canDeliveryCompany"]}[type];
    return keys.count == 2 && PPProFeatureEntitled(root, keys[0], type, keys[1]);
}

+ (BOOL)allowsProviderType:(NSString *)type forUserDocument:(NSDictionary *)root
                   profile:(NSDictionary *)profile ownerUID:(NSString *)uid {
    if (!uid.length || ![self allowsProviderType:type forUserDocument:root] ||
        ![profile isKindOfClass:NSDictionary.class] || ![profile[@"userId"] isEqual:uid] ||
        ![profile[@"providerType"] isEqual:type] || ![profile[@"status"] isEqual:@"active"] ||
        ![profile[@"operationalState"] isEqual:@"active"] || [profile[@"isActive"] isEqual:@NO] ||
        (profile[@"reviewState"] && ![profile[@"reviewState"] isEqual:@"approved"])) return NO;
    NSDictionary *mirror = root[@"subscriptions"][type];
    NSDictionary *term = profile[@"subscription"];
    NSString *profileID = [NSString stringWithFormat:@"%@_%@", uid, type];
    if (![mirror[@"profileId"] isEqual:profileID] || !PPProSameTerm(mirror, term) ||
        ![profile[@"planId"] isEqual:term[@"planId"]]) return NO;
    NSDictionary *plan = PPSafeDict(term[@"planSnapshot"]);
    return [plan[@"providerType"] isEqual:type] && [plan[@"status"] isEqual:@"active"] &&
        ([plan[@"billingInterval"] isEqual:@"one_time"] || PPProTermEnd(term[@"expiresAt"]).timeIntervalSinceNow > 0);
}

+ (NSDate *)nextProviderExpirationForUserDocument:(NSDictionary *)root profiles:(NSArray<NSDictionary *> *)profiles {
    NSMutableArray *terms = [NSMutableArray array];
    if (root[@"subscription"]) [terms addObject:root[@"subscription"]];
    if ([root[@"subscriptions"] isKindOfClass:NSDictionary.class]) [terms addObjectsFromArray:[root[@"subscriptions"] allValues]];
    for (NSDictionary *profile in profiles) {
        if (profile[@"subscription"]) [terms addObject:profile[@"subscription"]];
    }
    NSDate *next = nil;
    for (id term in terms) {
        if (![term isKindOfClass:NSDictionary.class] || ![term[@"schemaVersion"] isEqual:@1]) continue;
        NSDate *end = PPProTermEnd(term[@"expiresAt"]);
        if (end.timeIntervalSinceNow > 0 && (!next || [end compare:next] == NSOrderedAscending)) next = end;
    }
    return next;
}

- (void)pp_logAndProbeDebugAppCheckIfNeeded {
    if (!PPShouldUseDebugAppCheckProvider()) {
        return;
    }

    FIRApp *defaultApp = [FIRApp defaultApp];
    if (!defaultApp) {
        return;
    }

    FIRAppCheckDebugProvider *provider = [[FIRAppCheckDebugProvider alloc] initWithApp:defaultApp];
    (void)provider;

    [[FIRAppCheck appCheck] tokenForcingRefresh:YES completion:^(FIRAppCheckToken * _Nullable token, NSError * _Nullable error) {
        if (error) {
            DLog(@"[AppCheck] Debug token exchange failed for app %@ (%@): %@",
                  defaultApp.options.googleAppID ?: @"unknown-app",
                  defaultApp.options.projectID ?: @"unknown-project",
                  error.localizedDescription ?: @"unknown error");
            return;
        }

        DLog(@"[AppCheck] Debug token exchange succeeded. Token expiration: %@",
              token.expirationDate ?: [NSNull null]);
    }];
}

- (void)prepareGoogleSignInWithCompletion:(void (^)(NSError * _Nullable))callback {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self prepareGoogleSignInWithCompletion:callback]; });
        return;
    }
    if (self.googleSignInAppCheckReady) {
        if (callback) callback(nil);
        return;
    }
    if (!self.googleSignInAppCheckCompletions) self.googleSignInAppCheckCompletions = [NSMutableArray array];
    if (callback) [self.googleSignInAppCheckCompletions addObject:[callback copy]];
    if (self.googleSignInAppCheckConfiguring) return;
    self.googleSignInAppCheckConfiguring = YES;
    NSUInteger generation = ++self.googleSignInAppCheckGeneration;

    void (^completion)(NSError *) = ^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.googleSignInAppCheckGeneration != generation || !self.googleSignInAppCheckConfiguring) return;
            self.googleSignInAppCheckConfiguring = NO;
            self.googleSignInAppCheckReady = error == nil;
            NSArray *callbacks = self.googleSignInAppCheckCompletions.copy;
            [self.googleSignInAppCheckCompletions removeAllObjects];
            if (error) DLog(@"[GoogleSignIn][AppCheck] Configuration failed (%@/%ld).", error.domain, (long)error.code);
            for (void (^pending)(NSError *) in callbacks) pending(error);
        });
    };
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(30 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self.googleSignInAppCheckGeneration == generation && self.googleSignInAppCheckConfiguring) {
            completion([NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil]);
        }
    });
    FIRApp *defaultApp = [FIRApp defaultApp];
    if (!defaultApp) {
        completion([NSError errorWithDomain:@"PurePetsPro.GoogleAppCheck" code:1 userInfo:nil]);
        return;
    }
#if DEBUG || TARGET_OS_SIMULATOR
    if (PPShouldUseDebugAppCheckProvider()) {
        if (@available(iOS 14.0, *)) {
            // Google Identity has its own App Check client. Firebase's provider
            // factory alone does not configure it. The SDK owns the debug token.
            NSString *apiKey = defaultApp.options.APIKey;
            if (apiKey.length == 0) {
                completion([NSError errorWithDomain:@"PurePetsPro.GoogleAppCheck" code:2 userInfo:nil]);
                return;
            }
            [GIDSignIn.sharedInstance configureDebugProviderWithAPIKey:apiKey completion:completion];
            return;
        }
    }
#endif
    [GIDSignIn.sharedInstance configureWithCompletion:completion];
}

+ (instancetype)shared {
    static AppManager *sharedInstance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sharedInstance = [[self alloc] initPrivate];
    });
    return sharedInstance;
}

- (instancetype)initPrivate {
    if (self = [super init]) {
        _appVersion = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
        DLog(@"Initialized AppManager, version: %@", _appVersion);
    }
    return self;
}

- (instancetype)init {
    @throw [NSException exceptionWithName:@"Singleton"
                                   reason:@"Use +[AppManager shared]"
                                 userInfo:nil];
    return nil;
}

#pragma mark - Firebase

- (void)configureFirebase {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        [FIRAppCheck setAppCheckProviderFactory:[[PPAppCheckProviderFactory alloc] init]];
        if (PPShouldUseDebugAppCheckProvider()) {
            DLog(@"[AppCheck] Debug provider active. Register the debug token in Firebase Console > App Check > Manage debug tokens.");
        }

        if (![FIRApp defaultApp]) {
            [FIRApp configure];
            DLog(@"Firebase configured ✅");
            [self prepareGoogleSignInWithCompletion:nil];
            [self pp_logAndProbeDebugAppCheckIfNeeded];
            
            [FUM startAuthListenerWithChangeBlock:^(FIRUser * _Nullable authUser, UserModel * _Nullable userModel) { }];
            
        } else {
            DLog(@"Firebase already configured, skipping");
            [self prepareGoogleSignInWithCompletion:nil];
            [self pp_logAndProbeDebugAppCheckIfNeeded];
        }
    });
}

- (void)checkIfAdmin:(void(^)(BOOL isAdmin))completion {
    FIRUser *user = [PPProSessionCoordinator.shared currentUser];
    self.currentUser = user;
    
    if (!user) {
        if (completion) completion(NO);
        return;
    }
    
    [user getIDTokenResultForcingRefresh:YES completion:^(FIRAuthTokenResult * _Nullable tokenResult,
                                           NSError * _Nullable error) {
        if (error || !tokenResult) {
            if (completion) completion(NO);
            return;
        }
        
        NSDictionary *claims = tokenResult.claims ?: @{};
        BOOL isAdminFlag = PPAdminSafeClaimBoolValue(claims[@"admin"]) ||
                           PPAdminSafeClaimBoolValue(claims[@"superAdmin"]) ||
                           PPAdminSafeClaimBoolValue(claims[@"isSuperAdmin"]) ||
                           PPAdminSafeClaimBoolValue(claims[@"isAdmin"]) ||
                           PPAdminSafeClaimBoolValue(claims[@"isAdminAll"]);
        BOOL isPrivilegedRole = PPIsAllowedAdminRole(PPParseRoleFromUserDoc(claims));
        if (isAdminFlag || isPrivilegedRole) {
            if (completion) completion(YES);
            return;
        }

        [[PPStaffAuth shared] fetchStaffDoc:user.uid completion:^(PPStaffDoc * _Nullable staffDoc, NSError * _Nullable staffError) {
            if (staffError) {
                DLog(@"[AdminAccess] staff_users lookup failed: %@", staffError.localizedDescription);
                if (completion) completion(NO);
                return;
            }

            UserRole mappedRole = staffDoc ? [PPStaffAuth legacyRoleFromStaffRole:staffDoc.role] : UserRoleUnknown;
            BOOL allowed = (staffDoc != nil &&
                            staffDoc.isActive &&
                            PPIsAllowedAdminRole(mappedRole));
            if (allowed && staffDoc) {
                [PPStaffAuth shared].cachedCurrentStaff = staffDoc;   // cache for downstream use
            }
            if (completion) completion(allowed);
        }];
    }];
}

- (void)checkIfCurrentUserCanAccessPro:(void(^)(BOOL allowed))completion
{
    NSString *uid = PPSafeString([PPProSessionCoordinator.shared activeUID]);
    [self checkIfUserWithUID:uid canAccessPro:^(BOOL allowed, NSDictionary * _Nullable userDoc, NSError * _Nullable error) {
        (void)userDoc;
        (void)error;
        if (completion) completion(allowed);
    }];
}

- (BOOL)pp_organizationSessionMatches {
    return self.organizationGeneration == PPProSessionCoordinator.shared.sessionGeneration &&
           [self.organizationUID isEqualToString:PPProSessionCoordinator.shared.activeUID];
}

- (BOOL)hasOrganizationWorkspace { return [self pp_organizationSessionMatches] && self.organizationMember; }
- (BOOL)ownsActiveOrganization { return self.hasOrganizationWorkspace && self.organizationOwnerActive; }
- (BOOL)hasOrganizationOnboarding { return [self pp_organizationSessionMatches] && self.organizationApplicant; }
- (BOOL)canApplyForOrganization { return [self pp_organizationSessionMatches] && self.organizationApply; }
- (BOOL)organizationWorkspaceOnly { return self.hasOrganizationWorkspace && self.organizationOnly; }

- (void)resolveOrganizationAccessForUID:(NSString *)uid
                            completion:(void (^)(NSDictionary *, NSError *))completion {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self resolveOrganizationAccessForUID:uid completion:completion];
        });
        return;
    }
    PPProSessionCoordinator *session = PPProSessionCoordinator.shared;
    BOOL staged = !session.activeUID.length && [session.stagedAuthenticatedUID isEqualToString:uid];
    FIRFunctions *functions = staged ? session.bootstrapFunctionsForStagedSlot : session.activeFunctions;
    if (!functions || !uid.length || (!staged && ![uid isEqualToString:session.activeUID])) {
        if (!functions && !staged && [uid isEqualToString:session.activeUID] && self.canApplyForOrganization) {
            self.organizationApply = NO;
            [NSNotificationCenter.defaultCenter postNotificationName:@"PPProOrganizationAccessChanged" object:self];
        }
        completion(nil, nil);
        return;
    }
    NSUInteger generation = session.sessionGeneration;
    // The status view and the picker can refresh concurrently. A superseded
    // response must never release the picker before the newest check commits.
    NSUInteger request = staged ? 0 : ++self.organizationRequest;
    if (!staged) {
        if (!self.organizationCompletions) self.organizationCompletions = [NSMutableArray array];
        [self.organizationCompletions addObject:^(NSDictionary *access, NSError *error) {
            if (generation == session.sessionGeneration && [uid isEqualToString:session.activeUID]) {
                completion(access, error);
            } else {
                completion(nil, nil);
            }
        }];
    }
    FIRHTTPSCallable *callable = [functions HTTPSCallableWithName:@"communityBrowse"];
    callable.timeoutInterval = 12;
    [callable callWithObject:@{@"action": @"organization_access", @"protocolVersion": @1}
                   completion:^(FIRHTTPSCallableResult *result, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!staged && request != self.organizationRequest) return;
            NSArray<PPOrganizationAccessCompletion> *callbacks = staged ? @[completion] : self.organizationCompletions.copy;
            if (!staged) self.organizationCompletions = nil;
            NSString *current = staged ? session.stagedAuthenticatedUID : session.activeUID;
            if (generation != session.sessionGeneration || ![current isEqualToString:uid]) {
                for (PPOrganizationAccessCompletion callback in callbacks) callback(nil, nil);
                return;
            }
            NSDictionary *access = [result.data isKindOfClass:NSDictionary.class] ? result.data : nil;
            if (error || !PPProStrictTrue(access[@"ok"])) access = nil;
            NSDictionary *summary = [access[@"onboarding"] isKindOfClass:NSDictionary.class] ? access[@"onboarding"] : nil;
            BOOL member = NO;
            BOOL activeOwner = NO;
            NSMutableArray *usableMemberships = [NSMutableArray array];
            NSArray *memberships = [access[@"memberships"] isKindOfClass:NSArray.class] ? access[@"memberships"] : @[];
            for (NSDictionary *item in memberships) {
                if (![item isKindOfClass:NSDictionary.class] || !PPSafeString(item[@"organizationId"]).length ||
                    ![item[@"permissions"] isKindOfClass:NSArray.class]) continue;
                NSArray *permissions = item[@"permissions"];
                BOOL owner = [item[@"role"] isEqual:@"owner"];
                BOOL ownerApproved = [summary[@"organizationId"] isEqual:item[@"organizationId"]] &&
                    [summary[@"providerStatus"] isEqual:@"approved"];
                if (owner && !ownerApproved) continue;
                BOOL operational = PPProStrictTrue(item[@"operational"]) && (!owner || [summary[@"nextAction"] isEqual:@"active"]);
                BOOL recovery = PPProStrictTrue(item[@"recoveryOnly"]) && !PPProStrictTrue(item[@"operational"]);
                if (recovery || (operational && ([permissions containsObject:@"application.review"] ||
                                                 [permissions containsObject:@"listing.manage"] ||
                                                 [permissions containsObject:@"organization.manage"]))) {
                    member = YES;
                    activeOwner = activeOwner || (owner && operational);
                    [usableMemberships addObject:item];
                }
            }
            if (!staged) {
                BOOL previous = self.hasOrganizationWorkspace;
                BOOL couldApply = self.canApplyForOrganization;
                self.organizationUID = uid;
                self.organizationGeneration = generation;
                self.organizationMember = member;
                self.organizationOwnerActive = activeOwner;
                self.organizationApplicant = PPSafeString(summary[@"organizationId"]).length > 0;
                self.organizationApply = PPProStrictTrue(access[@"enabled"]) &&
                    (!self.organizationApplicant || [@[@"submit", @"correct"] containsObject:summary[@"nextAction"] ?: @""]);
                if (previous != member || couldApply != self.canApplyForOrganization) {
                    [NSNotificationCenter.defaultCenter postNotificationName:@"PPProOrganizationAccessChanged" object:self];
                }
            }
            NSMutableDictionary *projection = [access mutableCopy];
            projection[@"workspaceAvailable"] = member ? @YES : @NO;
            projection[@"memberships"] = usableMemberships.copy;
            for (PPOrganizationAccessCompletion callback in callbacks) callback(projection, error);
        });
    }];
}

- (void)checkIfUserWithUID:(NSString *)uid
              canAccessPro:(void(^)(BOOL allowed, NSDictionary * _Nullable userDoc, NSError * _Nullable error))completion
{
    NSString *safeUID = PPSafeString(uid);
    NSString *activeUID = PPSafeString([PPProSessionCoordinator.shared activeUID]);
    NSString *stagedUID = PPSafeString([PPProSessionCoordinator.shared stagedAuthenticatedUID]);
    BOOL isStagedPending = (activeUID.length == 0 && stagedUID.length > 0);
    NSString *effectiveUID = isStagedPending ? stagedUID : activeUID;
    if (safeUID.length == 0 || ![effectiveUID isEqualToString:safeUID]) {
        if (completion) completion(NO, nil, nil);
        return;
    }

    FIRFirestore *db = isStagedPending
        ? [PPProSessionCoordinator.shared bootstrapFirestoreForStagedSlot]
        : [PPProSessionCoordinator.shared activeFirestore];
    if (!db) {
        if (completion) completion(NO, nil, nil);
        return;
    }
    PPFetchUsersColRootForAuthIdentity(db, safeUID, ^(NSDictionary * _Nullable root, NSError * _Nullable error) {
        NSString *nowUID = PPSafeString([PPProSessionCoordinator.shared activeUID]);
        if (nowUID.length == 0) {
            nowUID = PPSafeString([PPProSessionCoordinator.shared stagedAuthenticatedUID]);
        }
        if (![nowUID isEqualToString:safeUID]) {
            if (completion) completion(NO, nil, nil);
            return;
        }
        if (error) {
            if (completion) completion(NO, nil, error);
            return;
        }
        // Populate the canonical staff grant before dashboard visibility and V2
        // registration are evaluated. Staff status never grants provider access.
        if (!isStagedPending && [root[@"accountType"] isEqual:@"staff"] && !PPProAccountIsBlocked(root)) {
            NSUInteger generation = PPProSessionCoordinator.shared.sessionGeneration;
            [[PPStaffAuth shared] refreshCurrentStaff:^(__unused PPStaffDoc *staff, __unused NSError *staffError) {
                BOOL current = generation == PPProSessionCoordinator.shared.sessionGeneration &&
                    [PPProSessionCoordinator.shared.activeUID isEqualToString:safeUID];
                BOOL ownOrders = current && !staffError && [PPFulfillmentManager canObserveOfficialOrdersForUID:safeUID];
                if (completion) completion(current && (ownOrders || PPUserDocAllowsProAccess(root)), current ? root : nil, nil);
            }];
            return;
        }
        BOOL provider = PPUserDocAllowsProAccess(root);
        if (!root || PPProAccountIsBlocked(root) || [root[@"accountType"] isEqual:@"staff"]) {
            if (completion) completion(provider, root, nil);
            return;
        }
        NSUInteger generation = PPProSessionCoordinator.shared.sessionGeneration;
        [self resolveOrganizationAccessForUID:safeUID completion:^(NSDictionary *access, __unused NSError *accessError) {
            NSString *current = isStagedPending ? PPProSessionCoordinator.shared.stagedAuthenticatedUID : PPProSessionCoordinator.shared.activeUID;
            if (generation != PPProSessionCoordinator.shared.sessionGeneration || ![current isEqualToString:safeUID]) {
                if (completion) completion(NO, nil, nil);
                return;
            }
            // The applicant may resume the protected status screen, never the dashboard.
            BOOL member = PPProStrictTrue(access[@"workspaceAvailable"]);
            if (!isStagedPending) self.organizationOnly = member && !provider;
            NSMutableDictionary *sessionDoc = [root mutableCopy];
            sessionDoc[@"ppOrganizationApplicant"] = [access[@"onboarding"] isKindOfClass:NSDictionary.class] ? @YES : @NO;
            sessionDoc[@"ppOrganizationOnly"] = member && !provider ? @YES : @NO;
            if (completion) completion(provider || member, sessionDoc.copy, nil);
        }];
    });
}

+ (BOOL)isProAccountBlocked:(NSDictionary *)userDoc {
    return PPProAccountIsBlocked(userDoc);
}

#pragma mark - MainKinds

- (void)fetchMainKindsWithCompletion:(void(^)(NSArray<MainKindsModel *> * _Nullable kinds, NSError * _Nullable error))completion {
    FIRFirestore *db = [PPProSessionCoordinator.shared activeFirestore];
    if (!db) {
        if (completion) completion(nil, nil);
        return;
    }
    
    DLog(@"Fetching visible MainKindsCollection from Firestore…");
    FIRQuery *query = [[[db collectionWithPath:@"MainKindsCollection"]
                        queryWhereField:@"is_visible_in_user_app" isEqualTo:@YES]
                       queryOrderedByField:@"sortingKey" descending:NO];
    [query getDocumentsWithCompletion:^(FIRQuerySnapshot * _Nullable snapshot,
                                        NSError * _Nullable error) {
        if (error) {
            DLog(@"❌ Error fetching MainKinds: %@", error.localizedDescription);
            if (completion) completion(nil, error);
            return;
        }
        
        NSMutableArray<MainKindsModel *> *result = [NSMutableArray array];
        for (FIRDocumentSnapshot *doc in snapshot.documents) {
            MainKindsModel *kind = [[MainKindsModel alloc] initWithSnapshot:doc];
            if (!kind.isVisibleInUserApp) { continue; }
            [result addObject:kind];
            DLog(@"Loaded MainKind: %@ (id=%@)", kind.KindNameEn ?: @"?", doc.documentID);
        }
        
        self.MainKindsArray = result;
        DLog(@"✅ Finished fetching MainKinds. Count = %lu", (unsigned long)result.count);
        
        if (completion) completion(result, nil);
    }];
}

@end
