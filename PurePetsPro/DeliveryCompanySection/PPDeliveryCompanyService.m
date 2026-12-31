#import "PPDeliveryCompanyService.h"
#import "PPFirebaseCompat.h"
#import "AppManager.h"
#import <QuartzCore/QuartzCore.h>
#if __has_include(<FirebaseAppCheck/FirebaseAppCheck.h>)
#import <FirebaseAppCheck/FirebaseAppCheck.h>
#elif __has_feature(modules)
@import FirebaseAppCheck;
#endif

NSString * const PPDeliveryCompanyMembershipDidChangeNotification = @"PPDeliveryCompanyMembershipDidChangeNotification";
NSString * const PPDeliveryDriverWorkspaceConfirmedNotification = @"PPDeliveryDriverWorkspaceConfirmedNotification";

static NSString * const PPDCFunctionCreate = @"createCompanyDeliveryRequest";
static NSString * const PPDCFunctionGetProfile = @"getDeliveryCompanyProfile";
static NSString * const PPDCFunctionListRequests = @"listCompanyDeliveryRequests";
static NSString * const PPDCFunctionGetRequest = @"getCompanyDeliveryRequest";
static NSString * const PPDCFunctionListAssigned = @"listMyAssignedCompanyDeliveries";
static NSString * const PPDCFunctionListMembers = @"listCompanyMembers";
static NSString * const PPDCFunctionAccept = @"acceptCompanyDeliveryRequest";
static NSString * const PPDCFunctionReject = @"rejectCompanyDeliveryRequest";
static NSString * const PPDCFunctionAssign = @"assignCompanyDeliveryDriver";
static NSString * const PPDCFunctionReassign = @"reassignCompanyDeliveryDriver";
static NSString * const PPDCFunctionUpdateStatus = @"updateCompanyDeliveryStatus";
static NSString * const PPDCFunctionComplete = @"completeCompanyDeliveryRequest";
static NSString * const PPDCFunctionCancel = @"cancelCompanyDeliveryRequest";
static NSString * const PPDCFunctionInviteMember = @"inviteDeliveryCompanyMember";
static NSString * const PPDCFunctionDisableMember = @"disableDeliveryCompanyMember";
static NSString * const PPDCFunctionSetOrderAcceptance = @"setDeliveryCompanyOrderAcceptance";
static NSString * const PPDCFunctionGetMyCompanies = @"getMyDeliveryCompanies";
static NSString * const PPDCConfiguredCompanyDefaultsPrefix = @"PPDeliveryCompanyConfiguredID";

@interface PPDriverAcceptanceObservation : NSObject
@property (nonatomic, strong) id<FIRListenerRegistration> registration;
@end
@implementation PPDriverAcceptanceObservation
- (void)dealloc { [_registration remove]; }
@end

@interface PPDeliveryCompanyService ()
@property (nonatomic, strong, readwrite, nullable) PPDeliveryCompanyProfile *verifiedProfile;
@property (nonatomic, copy, readwrite) NSArray<PPDeliveryCompanyProfile *> *discoveredProfiles;
@property (nonatomic, copy) NSString *verifiedUID;
/// Account for which the last membership discovery found a driver workspace.
@property (nonatomic, copy) NSString *driverWorkspaceUID;
/// Full membership discovery, independent of the configured-company profile.
@property (nonatomic, copy) NSString *deliveryWorkspaceUID;
@property (nonatomic, assign, readwrite) BOOL isRefreshingProfile;
@property (nonatomic, strong) NSMutableArray *profileRefreshCompletions;
@property (nonatomic, copy) NSString *discoveringMembershipsUID;
@property (nonatomic, assign) NSUInteger discoveringMembershipsGeneration;
@property (nonatomic, strong) NSMutableArray *membershipDiscoveryCompletions;
@property (nonatomic, copy) NSString *lastMembershipDiscoveryUID;
@property (nonatomic, assign) NSUInteger lastMembershipDiscoveryGeneration;
@property (nonatomic, assign) CFTimeInterval lastMembershipDiscoveryTimestamp;
/// Memory-only retry identity, scoped to issuer + carrier + target + role.
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *memberInvitationCommandIDs;
@end

@implementation PPDeliveryCompanyService

+ (instancetype)shared {
    static PPDeliveryCompanyService *service;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ service = [[self alloc] init]; });
    return service;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        __weak typeof(self) weakSelf = self;
        [PPProSessionCoordinator.shared registerSessionTeardownHandler:^(__unused NSString *reason) {
            [weakSelf resetSessionState];
        } forKey:@"PPDeliveryCompanyService"];
    }
    return self;
}

- (void)clearWorkspaceDiscovery {
    self.discoveredProfiles = @[];
    self.driverWorkspaceUID = @"";
    self.deliveryWorkspaceUID = @"";
    [self invalidateRecentMembershipDiscovery];
}

- (void)resetSessionState {
    self.verifiedProfile = nil;
    self.verifiedUID = @"";
    [self clearWorkspaceDiscovery];
    self.isRefreshingProfile = NO;
    self.discoveringMembershipsUID = @"";
    self.discoveringMembershipsGeneration = 0;
    [self.profileRefreshCompletions removeAllObjects];
    [self.membershipDiscoveryCompletions removeAllObjects];
    [self.memberInvitationCommandIDs removeAllObjects];
    [[NSNotificationCenter defaultCenter] postNotificationName:PPDeliveryCompanyMembershipDidChangeNotification object:self];
}

- (void)invalidateRecentMembershipDiscovery {
    self.lastMembershipDiscoveryUID = @"";
    self.lastMembershipDiscoveryGeneration = 0;
    self.lastMembershipDiscoveryTimestamp = 0;
}

- (NSString *)defaultsKey {
    NSString *uid = [PPProSessionCoordinator.shared activeUID] ?: @"guest";
    return [NSString stringWithFormat:@"%@.%@", PPDCConfiguredCompanyDefaultsPrefix, uid];
}

- (NSString *)configuredCompanyID {
    NSString *value = [[NSUserDefaults standardUserDefaults] stringForKey:self.defaultsKey];
    return [value isKindOfClass:NSString.class] ? [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : @"";
}

- (NSError *)normalizedError:(NSError *)error {
    if (!error) return nil;
    NSString *message = error.localizedDescription ?: kLang(@"DeliveryCompany_Error_Generic");
    id details = error.userInfo[@"details"];
    if ([details isKindOfClass:NSDictionary.class]) {
        NSString *detailMessage = [details[@"message"] isKindOfClass:NSString.class] ? details[@"message"] : nil;
        if (detailMessage.length) message = detailMessage;
    } else if ([details isKindOfClass:NSString.class] && [details length]) {
        message = details;
    }

    NSString *lower = message.lowercaseString;
    NSString *domainCode = [details isKindOfClass:NSDictionary.class] && [details[@"domainCode"] isKindOfClass:NSString.class]
        ? details[@"domainCode"] : @"";
    if ([domainCode isEqualToString:@"DELIVERY_DRIVER_PROVISIONING_AUTHORITY_REQUIRED"]) {
        message = kLang(@"DriverRegistration_WorkforceAuthorityRequired");
    } else if ([domainCode isEqualToString:@"DELIVERY_WORKFORCE_GRANT_REQUIRED"]) {
        message = kLang(@"DriverRegistration_ExistingStaffGrantRequired");
    } else if ([domainCode isEqualToString:@"DELIVERY_DRIVER_TARGET_ACCOUNT_INACTIVE"]) {
        message = kLang(@"DriverRegistration_AccountInactive");
    } else if ([domainCode isEqualToString:@"DELIVERY_DRIVER_TARGET_REGISTRATION_REQUIRED"]) {
        message = kLang(@"DriverRegistration_AccountRequired");
    } else if ([domainCode isEqualToString:@"DELIVERY_DRIVER_AMBIGUOUS_IDENTIFIER"]) {
        message = kLang(@"Delivery_Driver_Error_Ambiguous_Identifier");
    } else if (error.code == FIRFunctionsErrorCodeUnauthenticated ||
        [lower containsString:@"unauthenticated"] ||
        [lower containsString:@"authentication is required"] ||
        [lower containsString:@"authentication required"]) {
        message = kLang(@"DeliveryCompany_Error_Unauthenticated");
    } else if (error.code == FIRFunctionsErrorCodePermissionDenied ||
               [lower containsString:@"not a member"] ||
               [lower containsString:@"permission denied"]) {
        message = kLang(@"DeliveryCompany_Error_NotMember");
    }

    // Keep the server's domainCode and recovery details when localizing the
    // message. Dropping them turns a permission denial into a generic outage.
    NSMutableDictionary *info = error.userInfo.mutableCopy ?: [NSMutableDictionary dictionary];
    info[NSLocalizedDescriptionKey] = message;
    info[NSUnderlyingErrorKey] = error;
    return [NSError errorWithDomain:@"PurePetsPro.DeliveryCompany" code:error.code userInfo:info];
}

- (void)callFunction:(NSString *)name
             payload:(NSDictionary *)payload
          completion:(PPDeliveryCompanyActionCompletion)completion {
    PPProSessionCoordinator *session = PPProSessionCoordinator.shared;
    NSUInteger generation = session.sessionGeneration;
    NSString *uid = session.currentUser.uid;
    BOOL staged = !uid.length && [name isEqualToString:PPDCFunctionGetMyCompanies];
    if (staged) uid = session.stagedAuthenticatedUID;
    [self callFunction:name payload:payload allowRetry:YES uid:uid generation:generation staged:staged completion:completion];
}

static BOOL PPDCIsTransientReadDiscoveryError(NSString *functionName, NSError *error) {
    if (!error || ![functionName isEqualToString:PPDCFunctionGetMyCompanies]) {
        return NO;
    }
    if ([error.domain isEqualToString:FIRFunctionsErrorDomain]) {
        return error.code == FIRFunctionsErrorCodeUnavailable ||
               error.code == FIRFunctionsErrorCodeDeadlineExceeded ||
               error.code == FIRFunctionsErrorCodeResourceExhausted ||
               error.code == FIRFunctionsErrorCodeAborted ||
               error.code == FIRFunctionsErrorCodeInternal;
    }
    if ([error.domain isEqualToString:NSURLErrorDomain]) {
        return error.code != NSURLErrorCancelled;
    }
    return NO;
}

- (void)callFunction:(NSString *)name
             payload:(NSDictionary *)payload
          allowRetry:(BOOL)allowRetry
                 uid:(NSString *)uid
          generation:(NSUInteger)generation
              staged:(BOOL)stagedDiscovery
          completion:(PPDeliveryCompanyActionCompletion)completion {
    PPProSessionCoordinator *session = PPProSessionCoordinator.shared;
    FIRAuth *auth = [session activeAuth];
    FIRUser *currentUser = stagedDiscovery ? session.stagedAuthenticatedUser : session.currentUser;
    FIRFunctions *functions = stagedDiscovery ? session.bootstrapFunctionsForStagedSlot : session.activeFunctions;
    BOOL (^sameAccount)(void) = ^BOOL{
        NSString *activeUID = stagedDiscovery ? session.stagedAuthenticatedUID : session.currentUser.uid;
        return uid.length && session.sessionGeneration == generation && [uid isEqualToString:activeUID];
    };
    if (!functions || ![uid isEqualToString:currentUser.uid] || !sameAccount()) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSError *authError = [NSError errorWithDomain:@"PurePetsPro.DeliveryCompany"
                                                     code:FIRFunctionsErrorCodeUnauthenticated
                                                 userInfo:@{
                NSLocalizedDescriptionKey: kLang(@"DeliveryCompany_Error_NotLoggedIn")
            }];
            if (completion) completion(nil, authError);
        });
        return;
    }

    FIRHTTPSCallable *callable = [functions HTTPSCallableWithName:name];
    callable.timeoutInterval = 30.0;
    __weak typeof(self) weakSelf = self;
    [callable callWithObject:payload ?: @{} completion:^(FIRHTTPSCallableResult * _Nullable result, NSError * _Nullable error) {
        if (error && allowRetry && sameAccount() && (error.code == FIRFunctionsErrorCodeUnauthenticated ||
                                    [error.localizedDescription.lowercaseString containsString:@"unauthenticated"])) {
            __block BOOL finishedRefresh = NO;
            void (^finishAndRetry)(BOOL) = ^(BOOL canRetry) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (finishedRefresh) return;
                    finishedRefresh = YES;
                    __strong typeof(weakSelf) strongSelf = weakSelf;
                    if (!strongSelf || !sameAccount()) {
                        NSError *changed = [NSError errorWithDomain:@"PurePetsPro.DeliveryCompany"
                                                               code:FIRFunctionsErrorCodeUnauthenticated
                                                           userInfo:@{NSLocalizedDescriptionKey: kLang(@"DeliveryCompany_Error_NotLoggedIn")}];
                        if (completion) completion(nil, changed);
                        return;
                    }
                    if (!canRetry) {
                        if (completion) completion(nil, [strongSelf normalizedError:error]);
                        return;
                    }
                    [strongSelf callFunction:name payload:payload allowRetry:NO uid:uid generation:generation staged:stagedDiscovery completion:completion];
                });
            };
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                finishAndRetry(NO);
            });
            FIRApp *targetApp = auth.app ?: [session activeAuth].app;
            [currentUser getIDTokenForcingRefresh:YES completion:^(NSString * _Nullable token, NSError * _Nullable tokenError) {
                BOOL authRefreshed = token.length > 0 && tokenError == nil;
                #if __has_include(<FirebaseAppCheck/FirebaseAppCheck.h>) || defined(PP_FIREBASE_APP_CHECK_IMPORTED)
                // Always refresh App Check on the exact named FIRApp slot bound to the callable,
                // never a different account's default app.
                FIRAppCheck *appCheck = targetApp ? [FIRAppCheck appCheckWithApp:targetApp] : [FIRAppCheck appCheck];
                if (appCheck) {
                    [appCheck tokenForcingRefresh:YES completion:^(FIRAppCheckToken * _Nullable appCheckToken, NSError * _Nullable appCheckError) {
                        finishAndRetry(authRefreshed || (appCheckToken.token.length > 0 && appCheckError == nil));
                    }];
                    return;
                }
                #endif
                finishAndRetry(authRefreshed);
            }];
            return;
        }

        if (error && allowRetry && sameAccount() && PPDCIsTransientReadDiscoveryError(name, error)) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf || !sameAccount()) {
                    NSError *changed = [NSError errorWithDomain:@"PurePetsPro.DeliveryCompany"
                                                           code:FIRFunctionsErrorCodeUnauthenticated
                                                       userInfo:@{NSLocalizedDescriptionKey: kLang(@"DeliveryCompany_Error_NotLoggedIn")}];
                    if (completion) completion(nil, changed);
                    return;
                }
                [strongSelf callFunction:name payload:payload allowRetry:NO uid:uid generation:generation staged:stagedDiscovery completion:completion];
            });
            return;
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            if (!sameAccount()) {
                NSError *changed = [NSError errorWithDomain:@"PurePetsPro.DeliveryCompany" code:FIRFunctionsErrorCodeUnauthenticated
                    userInfo:@{NSLocalizedDescriptionKey:kLang(@"DeliveryCompany_Error_NotLoggedIn")}];
                if (completion) completion(nil, changed);
                return;
            }
            if (error) {
                if (completion) completion(nil, [self normalizedError:error]);
                return;
            }
            NSDictionary *data = [result.data isKindOfClass:NSDictionary.class] ? result.data : @{};
            if (completion) completion(data, nil);
        });
    }];
}

- (void)refreshConfiguredProfileWithCompletion:(PPDeliveryCompanyProfileCompletion)completion {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self refreshConfiguredProfileWithCompletion:completion]; });
        return;
    }
    NSString *currentUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    if (self.verifiedUID.length && ![self.verifiedUID isEqualToString:currentUID]) {
        self.verifiedProfile = nil;
        self.discoveredProfiles = @[];
        self.verifiedUID = @"";
    }
    NSString *companyID = self.configuredCompanyID;
    if (!companyID.length) {
        self.verifiedProfile = nil;
        if (completion) completion(nil, nil);
        return;
    }
    if (!self.profileRefreshCompletions) self.profileRefreshCompletions = [NSMutableArray array];
    if (completion) [self.profileRefreshCompletions addObject:[completion copy]];
    if (self.isRefreshingProfile) return;
    self.isRefreshingProfile = YES;
    NSUInteger refreshGeneration = PPProSessionCoordinator.shared.sessionGeneration;
    [self callFunction:PPDCFunctionGetProfile
               payload:@{@"companyId": companyID}
            completion:^(NSDictionary * _Nullable result, NSError * _Nullable error) {
        if (refreshGeneration != PPProSessionCoordinator.shared.sessionGeneration) return;
        self.isRefreshingProfile = NO;
        NSArray *completions = self.profileRefreshCompletions.copy;
        [self.profileRefreshCompletions removeAllObjects];
        void (^finish)(PPDeliveryCompanyProfile *, NSError *) = ^(PPDeliveryCompanyProfile *profile, NSError *profileError) {
            for (PPDeliveryCompanyProfileCompletion pending in completions) pending(profile, profileError);
        };
        NSString *activeUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
        if (![activeUID isEqualToString:currentUID]) {
            self.verifiedProfile = nil;
            self.discoveredProfiles = @[];
            self.verifiedUID = @"";
            NSError *sessionError = [NSError errorWithDomain:@"com.firebase.functions"
                                                       code:FIRFunctionsErrorCodeUnauthenticated
                                                   userInfo:@{NSLocalizedDescriptionKey: kLang(@"DeliveryCompany_Error_Unauthenticated")}];
            finish(nil, sessionError);
            return;
        }
        if (![self.configuredCompanyID isEqualToString:companyID]) {
            // A response for a disconnected/replaced company cannot restore it.
            NSError *contextError = [NSError errorWithDomain:@"PurePetsPro.DeliveryCompany" code:2 userInfo:@{
                NSLocalizedDescriptionKey: kLang(@"DeliveryCompany_Setup_CompanyIDRequired"),
                @"details": @{@"domainCode": @"DELIVERY_COMPANY_NOT_CONFIGURED"}
            }];
            finish(nil, contextError);
            return;
        }
        if (error) {
            self.verifiedProfile = nil;
            self.verifiedUID = @"";
            [self invalidateRecentMembershipDiscovery];
            [self discoverCompanyMembershipsWithCompletion:^(__unused NSArray *profiles, __unused NSError *discoveryError) {}];
            finish(nil, error);
            return;
        }
        PPDeliveryCompanyProfile *profile = [PPDeliveryCompanyProfile modelFromResponse:result ?: @{}];
        self.verifiedProfile = [profile.companyID isEqualToString:companyID] ? profile : nil;
        // A configured-company read cannot replace the account's full workspace list.
        self.verifiedUID = self.verifiedProfile ? currentUID : @"";
        [[NSNotificationCenter defaultCenter] postNotificationName:PPDeliveryCompanyMembershipDidChangeNotification object:self];
        NSError *profileError = self.verifiedProfile ? nil :
            [NSError errorWithDomain:@"PurePetsPro.DeliveryCompany" code:2
                             userInfo:@{NSLocalizedDescriptionKey: kLang(@"DeliveryCompany_Error_InvalidProfile")}];
        finish(self.verifiedProfile, profileError);
    }];
}

- (void)discoverCompanyMembershipsWithCompletion:(void(^)(NSArray<PPDeliveryCompanyProfile *> * _Nullable profiles, NSError * _Nullable error))rawCompletion {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self discoverCompanyMembershipsWithCompletion:rawCompletion];
        });
        return;
    }
    PPProSessionCoordinator *session = PPProSessionCoordinator.shared;
    NSUInteger currentGeneration = session.sessionGeneration;
    NSString *currentUID = [session activeUID] ?: @"";
    if (currentUID.length == 0) {
        currentUID = [session stagedAuthenticatedUID] ?: @"";
    }
    if (self.verifiedUID.length && ![self.verifiedUID isEqualToString:currentUID]) {
        self.verifiedProfile = nil;
        self.discoveredProfiles = @[];
        self.verifiedUID = @"";
        [self invalidateRecentMembershipDiscovery];
    }
    CFTimeInterval now = CACurrentMediaTime();
    if (currentUID.length > 0 &&
        [self.lastMembershipDiscoveryUID isEqualToString:currentUID] &&
        self.lastMembershipDiscoveryGeneration == currentGeneration &&
        self.lastMembershipDiscoveryTimestamp > 0 &&
        (now - self.lastMembershipDiscoveryTimestamp) < 3.0) {
        if (rawCompletion) rawCompletion(self.discoveredProfiles ?: @[], nil);
        return;
    }
    if (self.discoveringMembershipsUID.length > 0 &&
        (![self.discoveringMembershipsUID isEqualToString:currentUID] ||
         self.discoveringMembershipsGeneration != currentGeneration)) {
        self.discoveringMembershipsUID = @"";
        self.discoveringMembershipsGeneration = 0;
        [self.membershipDiscoveryCompletions removeAllObjects];
    }
    if (!self.membershipDiscoveryCompletions) {
        self.membershipDiscoveryCompletions = [NSMutableArray array];
    }
    if (rawCompletion) {
        [self.membershipDiscoveryCompletions addObject:[rawCompletion copy]];
    }
    if (currentUID.length > 0 &&
        [self.discoveringMembershipsUID isEqualToString:currentUID] &&
        self.discoveringMembershipsGeneration == currentGeneration) {
        return;
    }
    self.discoveringMembershipsUID = currentUID;
    self.discoveringMembershipsGeneration = currentGeneration;
    void (^completion)(NSArray<PPDeliveryCompanyProfile *> * _Nullable, NSError * _Nullable) =
        ^(NSArray<PPDeliveryCompanyProfile *> * _Nullable resolvedProfiles, NSError * _Nullable resolvedError) {
        BOOL ownsQueue = [self.discoveringMembershipsUID isEqualToString:currentUID] &&
                         self.discoveringMembershipsGeneration == currentGeneration;
        NSArray *pending = ownsQueue
            ? self.membershipDiscoveryCompletions.copy
            : (rawCompletion ? @[[rawCompletion copy]] : @[]);
        if (ownsQueue) {
            self.discoveringMembershipsUID = @"";
            self.discoveringMembershipsGeneration = 0;
            [self.membershipDiscoveryCompletions removeAllObjects];
        }
        for (void (^pendingCompletion)(NSArray<PPDeliveryCompanyProfile *> * _Nullable, NSError * _Nullable) in pending) {
            pendingCompletion(resolvedProfiles, resolvedError);
        }
    };
    [self callFunction:PPDCFunctionGetMyCompanies payload:@{} completion:^(NSDictionary * _Nullable result, NSError * _Nullable error) {
        NSString *activeUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
        if (activeUID.length == 0) {
            activeUID = [PPProSessionCoordinator.shared stagedAuthenticatedUID] ?: @"";
        }
        if (session.sessionGeneration != currentGeneration) return;
        if (![activeUID isEqualToString:currentUID]) {
            if (completion) completion(@[], nil);
            return;
        }
        if (error) {
            // A failed refresh cannot keep a delivery Home grant alive.
            [self invalidateRecentMembershipDiscovery];
            self.discoveredProfiles = @[];
            self.driverWorkspaceUID = @"";
            self.deliveryWorkspaceUID = @"";
            [[NSNotificationCenter defaultCenter] postNotificationName:PPDeliveryCompanyMembershipDidChangeNotification object:self];
            if (completion) completion(nil, error);
            return;
        }
        NSMutableArray<PPDeliveryCompanyProfile *> *profiles = [NSMutableArray array];
        NSArray *items = [result[@"companies"] isKindOfClass:NSArray.class] ? result[@"companies"] : @[];
        BOOL anyDriverWorkspace = NO;
        BOOL anyDeliveryWorkspace = NO;
        for (NSDictionary *item in items) {
            if (![item isKindOfClass:NSDictionary.class]) {
                continue;
            }
            PPDeliveryCompanyProfile *profile = [PPDeliveryCompanyProfile modelFromResponse:item];
            if (profile.companyID.length > 0) {
                [profiles addObject:profile];
                if (profile.hasDriverWorkspace) anyDriverWorkspace = YES;
                if (profile.hasDriverWorkspace || profile.hasDispatchWorkspace) anyDeliveryWorkspace = YES;
            }
        }
        self.discoveredProfiles = profiles.copy;
        self.deliveryWorkspaceUID = anyDeliveryWorkspace ? currentUID : @"";
        self.driverWorkspaceUID = anyDriverWorkspace ? currentUID : @"";
        self.lastMembershipDiscoveryUID = currentUID;
        self.lastMembershipDiscoveryGeneration = currentGeneration;
        self.lastMembershipDiscoveryTimestamp = CACurrentMediaTime();
        [[NSNotificationCenter defaultCenter] postNotificationName:PPDeliveryCompanyMembershipDidChangeNotification object:self];
        if (anyDriverWorkspace) {
            [[NSNotificationCenter defaultCenter] postNotificationName:PPDeliveryDriverWorkspaceConfirmedNotification object:self];
        }
        if (completion) completion(self.discoveredProfiles, nil);
    }];
}

- (void)verifyAndStoreCompanyID:(NSString *)companyID completion:(PPDeliveryCompanyProfileCompletion)completion {
    NSString *cleanID = [companyID stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!cleanID.length) {
        NSError *error = [NSError errorWithDomain:@"PurePetsPro.DeliveryCompany"
                                             code:1
                                         userInfo:@{NSLocalizedDescriptionKey: kLang(@"DeliveryCompany_Setup_CompanyIDRequired")}];
        completion(nil, error);
        return;
    }
    [self callFunction:PPDCFunctionGetProfile
               payload:@{@"companyId": cleanID}
            completion:^(NSDictionary * _Nullable result, NSError * _Nullable error) {
        if (error) {
            completion(nil, error);
            return;
        }
        PPDeliveryCompanyProfile *profile = [PPDeliveryCompanyProfile modelFromResponse:result ?: @{}];
        if (!profile.companyID.length) {
            NSError *invalid = [NSError errorWithDomain:@"PurePetsPro.DeliveryCompany"
                                                   code:2
                                               userInfo:@{NSLocalizedDescriptionKey: kLang(@"DeliveryCompany_Error_InvalidProfile")}];
            completion(nil, invalid);
            return;
        }
        [self storeVerifiedProfile:profile];
        completion(profile, nil);
    }];
}

- (void)storeVerifiedProfile:(PPDeliveryCompanyProfile *)profile {
    if (!profile.companyID.length) {
        return;
    }
    [[NSUserDefaults standardUserDefaults] setObject:profile.companyID forKey:self.defaultsKey];
    self.verifiedProfile = profile;
    // Selection is local. Only getMyDeliveryCompanies supplies discovery results.
    self.verifiedUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    [[NSNotificationCenter defaultCenter] postNotificationName:PPDeliveryCompanyMembershipDidChangeNotification object:self];
}

- (void)disconnectCompany {
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:self.defaultsKey];
    self.verifiedProfile = nil;
    self.verifiedUID = @"";
    [self clearWorkspaceDiscovery];
    [[NSNotificationCenter defaultCenter] postNotificationName:PPDeliveryCompanyMembershipDidChangeNotification object:self];
}

- (void)listRequestsForProfile:(PPDeliveryCompanyProfile *)profile
                 nextPageToken:(NSString *)nextPageToken
                    completion:(PPDeliveryCompanyRequestsCompletion)completion {
    if (profile.companyID.length == 0) {
        NSError *contextError = [NSError errorWithDomain:@"PurePetsPro.DeliveryCompany" code:2 userInfo:@{
            NSLocalizedDescriptionKey: kLang(@"DeliveryCompany_Setup_CompanyIDRequired"),
            @"details": @{@"domainCode": @"DELIVERY_COMPANY_NOT_CONFIGURED"}
        }];
        if (completion) completion(nil, nil, contextError);
        return;
    }
    BOOL driver = profile.isDriver;
    if (profile.isRestrictedWorkspace) {
        // A restricted membership has no workspace to list; asking the
        // dispatcher endpoint would only return a permission error.
        if (completion) completion(@[], nil, nil);
        return;
    }
    NSString *function = driver ? PPDCFunctionListAssigned : PPDCFunctionListRequests;
    NSMutableDictionary *payload = [@{@"companyId": profile.companyID ?: @"", @"pageSize": @20} mutableCopy];
    if (nextPageToken.length) payload[@"nextPageToken"] = nextPageToken;
    [self callFunction:function payload:payload completion:^(NSDictionary * _Nullable result, NSError * _Nullable error) {
        if (error) {
            completion(nil, nil, error);
            return;
        }
        NSMutableArray *requests = [NSMutableArray array];
        for (NSDictionary *item in [result[@"requests"] isKindOfClass:NSArray.class] ? result[@"requests"] : @[]) {
            if ([item isKindOfClass:NSDictionary.class]) [requests addObject:[PPDeliveryCompanyRequest modelFromDictionary:item]];
        }
        NSString *token = [result[@"nextPageToken"] isKindOfClass:NSString.class] ? result[@"nextPageToken"] : nil;
        completion(requests.copy, token, nil);
    }];
}

- (void)getRequestWithID:(NSString *)requestID completion:(PPDeliveryCompanyRequestCompletion)completion {
    NSMutableDictionary *payload = [@{
        @"requestId": requestID ?: @"",
        @"includeEvents": @YES
    } mutableCopy];
    if (self.verifiedProfile.companyID.length > 0) {
        payload[@"companyId"] = self.verifiedProfile.companyID;
    }
    [self callFunction:PPDCFunctionGetRequest
               payload:payload
            completion:^(NSDictionary * _Nullable result, NSError * _Nullable error) {
        if (error) {
            completion(nil, error);
            return;
        }
        NSDictionary *requestData = [result[@"request"] isKindOfClass:NSDictionary.class] ? result[@"request"] : @{};
        NSMutableDictionary *request = [requestData mutableCopy];
        request[@"id"] = requestID ?: @"";
        request[@"events"] = [result[@"events"] isKindOfClass:NSArray.class] ? result[@"events"] : @[];
        completion([PPDeliveryCompanyRequest modelFromDictionary:request], nil);
    }];
}

- (void)listMembersForCompanyID:(NSString *)companyID completion:(PPDeliveryCompanyMembersCompletion)completion {
    [self callFunction:PPDCFunctionListMembers
               payload:@{@"companyId": companyID ?: @""}
            completion:^(NSDictionary * _Nullable result, NSError * _Nullable error) {
        if (error) {
            completion(nil, error);
            return;
        }
        NSMutableArray *members = [NSMutableArray array];
        for (NSDictionary *item in [result[@"members"] isKindOfClass:NSArray.class] ? result[@"members"] : @[]) {
            if ([item isKindOfClass:NSDictionary.class]) [members addObject:[PPDeliveryCompanyMember modelFromDictionary:item]];
        }
        [members sortUsingComparator:^NSComparisonResult(PPDeliveryCompanyMember *a, PPDeliveryCompanyMember *b) {
            if (a.isActiveDriver != b.isActiveDriver) return a.isActiveDriver ? NSOrderedAscending : NSOrderedDescending;
            return [a.displayName localizedCaseInsensitiveCompare:b.displayName];
        }];
        completion(members.copy, nil);
    }];
}

- (void)createRequestForOrderID:(NSString *)orderID
                      companyID:(NSString *)companyID
          marketplaceProviderID:(NSString *)marketplaceProviderID
                       branchID:(NSString *)branchID
                  pickupAddress:(NSDictionary *)pickupAddress
                 dropoffAddress:(NSDictionary *)dropoffAddress
                    deliveryFee:(double)deliveryFee
                  paymentStatus:(NSString *)paymentStatus
                paymentProvider:(NSString *)paymentProvider
                   deliveryNote:(NSString *)deliveryNote
                     completion:(PPDeliveryCompanyActionCompletion)completion {
    NSMutableDictionary *payload = [@{
        @"orderId": orderID ?: @"",
        @"marketplaceProviderId": marketplaceProviderID ?: @""
    } mutableCopy];
    if (companyID.length > 0) payload[@"companyId"] = companyID;
    if (branchID.length > 0) payload[@"branchId"] = branchID;
    if (pickupAddress.count > 0) payload[@"pickupAddress"] = pickupAddress;
    if (dropoffAddress.count > 0) payload[@"dropoffAddress"] = dropoffAddress;
    if (deliveryFee > 0.0) payload[@"deliveryFee"] = @(deliveryFee);
    if (paymentStatus.length > 0) payload[@"paymentStatus"] = paymentStatus;
    if (paymentProvider.length > 0) payload[@"paymentProvider"] = paymentProvider;
    if (deliveryNote.length > 0) payload[@"deliveryNote"] = deliveryNote;
    [self callFunction:PPDCFunctionCreate payload:payload completion:completion];
}

- (void)acceptRequestID:(NSString *)requestID completion:(PPDeliveryCompanyActionCompletion)completion {
    NSMutableDictionary *payload = [@{@"requestId": requestID ?: @""} mutableCopy];
    if (self.verifiedProfile.companyID.length > 0) {
        payload[@"companyId"] = self.verifiedProfile.companyID;
    }
    [self callFunction:PPDCFunctionAccept payload:payload completion:completion];
}
- (void)rejectRequestID:(NSString *)requestID reason:(NSString *)reason completion:(PPDeliveryCompanyActionCompletion)completion {
    NSMutableDictionary *payload = [@{@"requestId": requestID ?: @""} mutableCopy];
    if (self.verifiedProfile.companyID.length > 0) {
        payload[@"companyId"] = self.verifiedProfile.companyID;
    }
    if (reason.length) payload[@"reason"] = reason;
    [self callFunction:PPDCFunctionReject payload:payload completion:completion];
}
- (void)assignRequestID:(NSString *)requestID driverUID:(NSString *)driverUID completion:(PPDeliveryCompanyActionCompletion)completion {
    [self callFunction:PPDCFunctionAssign payload:@{@"requestId": requestID ?: @"", @"driverUid": driverUID ?: @""} completion:completion];
}
- (void)reassignRequestID:(NSString *)requestID driverUID:(NSString *)driverUID completion:(PPDeliveryCompanyActionCompletion)completion {
    [self callFunction:PPDCFunctionReassign payload:@{@"requestId": requestID ?: @"", @"newDriverUid": driverUID ?: @""} completion:completion];
}
- (void)updateRequestID:(NSString *)requestID toStatus:(NSString *)status receiverName:(NSString *)receiverName completion:(PPDeliveryCompanyActionCompletion)completion {
    NSMutableDictionary *payload = [@{@"requestId": requestID ?: @"", @"toStatus": status ?: @""} mutableCopy];
    if (receiverName.length) payload[@"receiverName"] = receiverName;
    [self callFunction:PPDCFunctionUpdateStatus payload:payload completion:completion];
}
- (void)completeRequestID:(NSString *)requestID completion:(PPDeliveryCompanyActionCompletion)completion {
    [self callFunction:PPDCFunctionComplete payload:@{@"requestId": requestID ?: @""} completion:completion];
}
- (void)cancelRequestID:(NSString *)requestID reason:(NSString *)reason completion:(PPDeliveryCompanyActionCompletion)completion {
    NSMutableDictionary *payload = [@{@"requestId": requestID ?: @""} mutableCopy];
    if (reason.length) payload[@"reason"] = reason;
    [self callFunction:PPDCFunctionCancel payload:payload completion:completion];
}
- (void)inviteMemberIdentifier:(NSString *)targetIdentifier role:(NSString *)role companyID:(NSString *)companyID completion:(PPDeliveryCompanyActionCompletion)completion {
    NSString *identifier = [targetIdentifier stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self inviteMemberIdentifier:identifier role:role companyID:companyID completion:completion];
        });
        return;
    }
    NSString *issuerUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    NSData *identity = [NSJSONSerialization dataWithJSONObject:@[issuerUID, companyID ?: @"", identifier, role ?: @""] options:0 error:nil];
    NSString *identityKey = [[NSString alloc] initWithData:identity encoding:NSUTF8StringEncoding];
    if (!self.memberInvitationCommandIDs) self.memberInvitationCommandIDs = [NSMutableDictionary dictionary];
    NSString *commandID = self.memberInvitationCommandIDs[identityKey];
    if (!commandID) {
        commandID = NSUUID.UUID.UUIDString;
        self.memberInvitationCommandIDs[identityKey] = commandID;
    }
    [self callFunction:PPDCFunctionInviteMember
               payload:@{
        @"companyId": companyID ?: @"",
        @"targetIdentifier": identifier,
        @"targetUid": identifier,
        @"role": role ?: @"",
        @"commandId": commandID
    }
            completion:^(NSDictionary * _Nullable result, NSError * _Nullable error) {
        if (![[PPProSessionCoordinator.shared activeUID] isEqualToString:issuerUID]) return;
        if (!error) [self.memberInvitationCommandIDs removeObjectForKey:identityKey];
        if (completion) completion(result, error);
    }];
}
- (void)disableMemberUID:(NSString *)targetUID companyID:(NSString *)companyID completion:(PPDeliveryCompanyActionCompletion)completion {
    [self callFunction:PPDCFunctionDisableMember payload:@{@"companyId": companyID ?: @"", @"targetUid": targetUID ?: @""} completion:completion];
}
- (void)setOrderAcceptance:(BOOL)acceptingOrders forCompanyID:(NSString *)companyID completion:(PPDeliveryCompanyActionCompletion)completion {
    NSString *cleanID = [companyID stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
    [self callFunction:PPDCFunctionSetOrderAcceptance
               payload:@{@"companyId": cleanID, @"acceptingOrders": @(acceptingOrders)}
            completion:^(NSDictionary * _Nullable result, NSError * _Nullable error) {
        if (!error) {
            BOOL confirmed = result[@"acceptingOrders"] != nil ? [result[@"acceptingOrders"] boolValue] : acceptingOrders;
            if ([self.verifiedProfile.companyID isEqualToString:cleanID]) {
                self.verifiedProfile.acceptingOrders = confirmed;
            }
            for (PPDeliveryCompanyProfile *profile in self.discoveredProfiles ?: @[]) {
                if ([profile.companyID isEqualToString:cleanID]) {
                    profile.acceptingOrders = confirmed;
                }
            }
        }
        if (completion) completion(result, error);
    }];
}

#pragma mark - Driver cockpit

+ (NSString *)currentAccountUID {
    return [PPProSessionCoordinator.shared activeUID] ?: @"";
}

- (void)resolveDriverCockpitRequirementWithCompletion:(void(^)(BOOL requiresDriverCockpit, NSError * _Nullable error))completion {
    NSString *uid = [PPProSessionCoordinator.shared activeUID] ?: @"";
    if (!uid.length) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(NO, [NSError errorWithDomain:@"com.firebase.functions" code:FIRFunctionsErrorCodeUnauthenticated
                                           userInfo:@{NSLocalizedDescriptionKey: kLang(@"DeliveryCompany_Error_Unauthenticated")}]);
        });
        return;
    }
    [[AppManager shared] checkIfUserWithUID:uid canAccessPro:^(BOOL allowed, NSDictionary * _Nullable userDoc, NSError * _Nullable error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSString *activeUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
            if (![activeUID isEqualToString:uid]) {
                completion(NO, [NSError errorWithDomain:@"com.firebase.functions" code:FIRFunctionsErrorCodeUnauthenticated
                                               userInfo:@{NSLocalizedDescriptionKey: kLang(@"DeliveryCompany_Error_Unauthenticated")}]);
                return;
            }
            if (error) { completion(NO, error); return; }
            if ([AppManager isProAccountBlocked:userDoc ?: @{}]) {
                completion(NO, [NSError errorWithDomain:@"PurePetsPro.DeliveryCompany" code:403
                                               userInfo:@{NSLocalizedDescriptionKey: kLang(@"StatusAccountBlocked")}]);
                return;
            }
            NSString *accountType = [PPSafeString(userDoc[@"accountType"]).lowercaseString
                                    stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            // Staff never operates through the provider-only transition API.
            // The canonical cockpit independently resolves grants or recovery.
            if ([accountType isEqualToString:@"staff"]) { completion(YES, nil); return; }
            if (![accountType isEqualToString:@"user"]) {
                completion(NO, [NSError errorWithDomain:@"PurePetsPro.DeliveryCompany" code:403
                                               userInfo:@{NSLocalizedDescriptionKey: kLang(@"StatusNoPartnerAccess")}]);
                return;
            }
            [self discoverCompanyMembershipsWithCompletion:^(NSArray<PPDeliveryCompanyProfile *> * _Nullable profiles, NSError * _Nullable membershipError) {
                if (![[PPProSessionCoordinator.shared activeUID] isEqualToString:uid]) {
                    completion(NO, [NSError errorWithDomain:@"com.firebase.functions" code:FIRFunctionsErrorCodeUnauthenticated
                                                   userInfo:@{NSLocalizedDescriptionKey: kLang(@"DeliveryCompany_Error_Unauthenticated")}]);
                    return;
                }
                if (membershipError) { completion(NO, membershipError); return; }
                for (PPDeliveryCompanyProfile *profile in profiles ?: @[]) {
                    if (profile.hasDriverWorkspace || profile.isRestrictedWorkspace ||
                        [profile.role isEqualToString:PPDeliveryCompanyRoleDriver]) {
                        completion(YES, nil);
                        return;
                    }
                }
                if (!allowed) {
                    completion(NO, [NSError errorWithDomain:@"PurePetsPro.DeliveryCompany" code:403
                                                   userInfo:@{NSLocalizedDescriptionKey: kLang(@"StatusNoPartnerAccess")}]);
                    return;
                }
                completion(NO, nil);
            }];
        });
    }];
}

- (NSObject *)observeOwnDriverAcceptanceForCompanyID:(NSString *)companyID
                                         completion:(void(^)(BOOL, NSError *))completion {
    PPDriverAcceptanceObservation *token = [PPDriverAcceptanceObservation new];
    NSString *uid = PPProSessionCoordinator.shared.activeUID ?: @"";
    FIRFirestore *db = [PPProSessionCoordinator.shared activeFirestore];
    if (!uid.length || !db || !companyID.length || [companyID containsString:@"/"]) return token;
    FIRCollectionReference *companies = [db collectionWithPath:@"deliveryCompanies"];
    FIRDocumentReference *member = [[[companies documentWithPath:companyID]
        collectionWithPath:@"members"] documentWithPath:uid];
    __weak PPDriverAcceptanceObservation *weakToken = token;
    token.registration = [member addSnapshotListenerWithIncludeMetadataChanges:YES listener:^(FIRDocumentSnapshot *snapshot, NSError *error) {
        // Metadata-only server confirmation matters when the first copy came
        // from cache. Neither cached grants nor pending local writes enable a claim.
        BOOL confirmed = snapshot && !snapshot.metadata.fromCache && !snapshot.metadata.hasPendingWrites;
        NSError *policyError = error;
        if (!policyError && !confirmed) {
            policyError = [NSError errorWithDomain:@"PurePetsPro.DriverCockpit" code:503
                userInfo:@{NSLocalizedDescriptionKey: kLang(@"Delivery_Driver_Acceptance_Sync_Error")}];
        }
        NSDictionary *data = [snapshot.data isKindOfClass:NSDictionary.class] ? snapshot.data : @{};
        BOOL restricted = [data[@"isActive"] isEqual:@NO];
        for (NSString *field in @[@"blocked", @"isBlocked", @"banned", @"disabled", @"isDisabled",
                                  @"suspended", @"isSuspended", @"deleted", @"isDeleted", @"deactivated"]) {
            if ([data[field] isEqual:@YES]) { restricted = YES; break; }
        }
        NSString *accountStatus = [data[@"accountStatus"] isKindOfClass:NSString.class] ?
            [[data[@"accountStatus"] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString] : @"";
        id memberUID = data[@"uid"], memberCompanyID = data[@"companyId"];
        BOOL uidMatches = !memberUID || memberUID == NSNull.null || [memberUID isEqual:@""] || [memberUID isEqual:uid];
        BOOL companyMatches = !memberCompanyID || memberCompanyID == NSNull.null || [memberCompanyID isEqual:@""] || [memberCompanyID isEqual:companyID];
        id grant = data[@"canSelfAcceptOrders"];
        BOOL explicitGrant = [grant isKindOfClass:NSNumber.class] &&
            CFGetTypeID((__bridge CFTypeRef)grant) == CFBooleanGetTypeID() && [grant boolValue];
        BOOL allowed = !policyError && confirmed && snapshot.exists && uidMatches && companyMatches && [data[@"status"] isEqual:@"active"] &&
            !restricted && (!accountStatus.length || [accountStatus isEqual:@"active"]) &&
            [data[@"role"] isEqual:@"driver"] && explicitGrant;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!weakToken || ![PPProSessionCoordinator.shared.activeUID ?: @"" isEqualToString:uid]) return;
            if (completion) completion(allowed, policyError);
        });
    }];
    return token;
}

- (void)callDriverCockpitFunction:(NSString *)name
                          payload:(NSDictionary<NSString *,id> *)payload
                       completion:(PPDriverCockpitCompletion)completion {
    static NSSet<NSString *> *allowedFunctions;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        allowedFunctions = [NSSet setWithArray:@[
            @"getDriverDeliveryWorkspace",
            @"executeDriverDeliveryTask",
            @"deliveryTransitionFulfillment",
            @"setDriverDeliveryAvailability",
            PPDCFunctionGetMyCompanies,
            PPDCFunctionListAssigned,
            PPDCFunctionGetRequest,
            PPDCFunctionUpdateStatus,
            PPDCFunctionAssign,
            @"setCompanyDriverAvailability",
        ]];
    });
    // This bridge only handles single-company driver commands. Parent and
    // batch transitions have their own callers and authorization contracts.
    BOOL invalidPartnerCommand = [name isEqualToString:@"deliveryTransitionFulfillment"] &&
        (!PPSafeString(payload[@"driverCompanyId"]).length || !PPSafeString(payload[@"fulfillmentID"]).length ||
         !PPSafeString(payload[@"commandId"]).length || !PPSafeString(payload[@"expectedState"]).length ||
         ![payload[@"expectedRevision"] isKindOfClass:NSNumber.class] || payload[@"fulfillmentIDs"] ||
         payload[@"parentOrderID"] || payload[@"orderId"]);
    if (invalidPartnerCommand || ![allowedFunctions containsObject:name ?: @""]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSError *error = [NSError errorWithDomain:@"PurePetsPro.DriverCockpit"
                                                 code:FIRFunctionsErrorCodeInvalidArgument
                                             userInfo:@{NSLocalizedDescriptionKey: kLang(@"DriverCockpit_Error_Generic")}];
            if (completion) completion(nil, error);
        });
        return;
    }
    [self callFunction:name payload:payload ?: @{} completion:^(NSDictionary * _Nullable result, NSError * _Nullable error) {
        // These calls succeed only for an authorized driver, official or partner.
        static NSSet<NSString *> *driverConfirmingFunctions;
        static dispatch_once_t confirmOnce;
        dispatch_once(&confirmOnce, ^{
            driverConfirmingFunctions = [NSSet setWithArray:@[@"getDriverDeliveryWorkspace", @"setDriverDeliveryAvailability",
                                                              PPDCFunctionListAssigned, @"setCompanyDriverAvailability"]];
        });
        if (!error && [driverConfirmingFunctions containsObject:name]) {
            [[NSNotificationCenter defaultCenter] postNotificationName:PPDeliveryDriverWorkspaceConfirmedNotification object:self];
        }
        if (completion) completion(result, error);
    }];
}

- (PPDeliveryCompanyProfile *)preferredProfileFromProfiles:(NSArray<PPDeliveryCompanyProfile *> *)profiles
                                         requiresSelection:(BOOL *)requiresSelection {
    if (requiresSelection) *requiresSelection = NO;
    // The company destination must stay distinct from the driver's cockpit.
    // Apply the remembered selection within the eligible workspace kind only.
    NSMutableArray<PPDeliveryCompanyProfile *> *usable = [NSMutableArray array];
    NSMutableArray<PPDeliveryCompanyProfile *> *dispatch = [NSMutableArray array];
    for (PPDeliveryCompanyProfile *profile in profiles ?: @[]) {
        if (!profile.companyID.length || profile.isRestrictedWorkspace) continue;
        [usable addObject:profile];
        if (profile.hasDispatchWorkspace) [dispatch addObject:profile];
    }
    NSArray<PPDeliveryCompanyProfile *> *candidates = dispatch.count ? dispatch : usable;
    NSString *configured = self.configuredCompanyID;
    for (PPDeliveryCompanyProfile *profile in candidates) {
        if ([profile.companyID isEqualToString:configured]) return profile;
    }
    if (candidates.count > 0) {
        if (requiresSelection) *requiresSelection = candidates.count > 1;
        return candidates.firstObject;
    }
    for (PPDeliveryCompanyProfile *profile in profiles ?: @[]) {
        if (profile.companyID.length > 0) return profile;
    }
    return nil;
}

- (BOOL)canViewDashboardFleetMembers {
    if (!self.hasDiscoveredDeliveryWorkspace) return NO;
    PPDeliveryCompanyProfile *profile = [self preferredProfileFromProfiles:self.discoveredProfiles requiresSelection:NULL];
    return profile.hasDispatchWorkspace && profile.canViewMembers;
}

- (BOOL)hasDiscoveredDriverWorkspace {
    NSString *uid = [PPProSessionCoordinator.shared activeUID] ?: @"";
    return uid.length > 0 && [self.driverWorkspaceUID isEqualToString:uid];
}

- (BOOL)hasDiscoveredDeliveryWorkspace {
    NSString *uid = [PPProSessionCoordinator.shared activeUID] ?: @"";
    return uid.length > 0 && [self.deliveryWorkspaceUID isEqualToString:uid];
}

@end
