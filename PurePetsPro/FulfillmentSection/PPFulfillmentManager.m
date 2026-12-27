#import "PPFulfillmentManager.h"
#import "AppManager.h"
#import "PPProviderApplicationManager.h"
#import "PPStaffAuth.h"
#import "PPFulfillmentModel.h"
#import "PPFirebaseCompat.h"
#import <CommonCrypto/CommonDigest.h>

static NSString * const kColFulfillmentOrders = @"FulfillmentOrders";
NSString * const PPFulfillmentOfficialOwnerUID = @"PUIDPOFFICILAL20262214";

// Infra FULFILLMENT_STATUS. The platform lane names every status so it is
// served by the deployed (ownerID, ownerType, status, createdAt) index.
static NSArray<NSString *> *PPFulfillmentCanonicalStatuses(void) {
    return @[@"new_request", @"accepted", @"rejected", @"preparing", @"ready_for_pickup",
             @"delivery_requested", @"delivery_assigned", @"awaiting_handover", @"handed_over",
             @"in_transit", @"delivered", @"payment_pending", @"payment_confirmed", @"completed",
             @"cancelled", @"failed", @"returned"];
}

static NSString *PPFulfillmentTrimmedString(NSString *value) {
    return [value isKindOfClass:NSString.class]
        ? [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]
        : @"";
}

static NSError *PPFulfillmentManagerError(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:@"PPFulfillmentManager"
                               code:code
                           userInfo:message.length > 0 ? @{NSLocalizedDescriptionKey: message} : nil];
}

static BOOL PPFulfillmentValidPickupBranch(NSString *value) {
    return [value isKindOfClass:NSString.class] && PPFulfillmentTrimmedString(value).length > 0 &&
        PPFulfillmentTrimmedString(value).length <= 200 && [value rangeOfString:@"/"].location == NSNotFound;
}

static BOOL PPDeliveryRevisionIsValid(id value) {
    if (![value isKindOfClass:NSString.class] || [(NSString *)value length] != 64) return NO;
    NSCharacterSet *hex = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"];
    return [(NSString *)value rangeOfCharacterFromSet:hex.invertedSet].location == NSNotFound;
}

static NSString *PPPickupFulfillmentCommandID(NSString *uid, NSString *fulfillmentID,
                                               NSString *status, NSString *action,
                                               NSString *note, NSString *branchID) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:@[uid, fulfillmentID, status, action, note, branchID]
                                                  options:0 error:nil];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
    NSMutableString *result = [@"pro-official-pickup-v1-" mutableCopy];
    for (NSUInteger index = 0; index < CC_SHA256_DIGEST_LENGTH; index++) [result appendFormat:@"%02x", digest[index]];
    return result;
}

static NSString *PPPartnerPickupFulfillmentCommandID(NSString *uid, NSString *fulfillmentID,
                                                      NSString *status, NSString *action,
                                                      NSString *note, NSString *branchID) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:@[uid, fulfillmentID, status, action, note, branchID]
                                                  options:0 error:nil];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
    NSMutableString *result = [@"pro-partner-pickup-v1-" mutableCopy];
    for (NSUInteger index = 0; index < CC_SHA256_DIGEST_LENGTH; index++) [result appendFormat:@"%02x", digest[index]];
    return result;
}

static NSString *PPProviderFulfillmentCommandID(NSString *uid,
                                                NSString *fulfillmentID,
                                                NSString *expectedStatus,
                                                NSString *action,
                                                NSString *note) {
    NSString *basis = [@[ @"pure-pets-pro-provider-transition-v1",
                           PPFulfillmentTrimmedString(uid),
                           PPFulfillmentTrimmedString(fulfillmentID),
                           PPFulfillmentTrimmedString(expectedStatus).lowercaseString,
                           PPFulfillmentTrimmedString(action).lowercaseString,
                           PPFulfillmentTrimmedString(note) ] componentsJoinedByString:@"\0"];
    NSData *data = [basis dataUsingEncoding:NSUTF8StringEncoding] ?: NSData.data;
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
    NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
    for (NSUInteger index = 0; index < CC_SHA256_DIGEST_LENGTH; index++) {
        [hex appendFormat:@"%02x", digest[index]];
    }
    return [@"pro-provider-v1-" stringByAppendingString:hex];
}

// Separate namespace so an official command never collides with a provider one.
static NSString *PPOfficialFulfillmentCommandID(NSString *uid,
                                                NSString *fulfillmentID,
                                                NSString *expectedStatus,
                                                NSString *action,
                                                NSString *note) {
    NSString *providerID = PPProviderFulfillmentCommandID([@"official\0" stringByAppendingString:PPFulfillmentTrimmedString(uid)],
                                                          fulfillmentID, expectedStatus, action, note);
    return [@"pro-official-v1-" stringByAppendingString:[providerID substringFromIndex:@"pro-provider-v1-".length]];
}

// One owner for account/profile watches and all bounded child query pages.
// Direct legacy notifications/detail reads remain supported by document Rules;
// missing providerProfileID fields cannot be safely discovered by this query.
@interface PPProviderFulfillmentQueue : NSObject <FIRListenerRegistration>
@property (nonatomic, copy) NSString *uid;
@property (nonatomic, strong) FIRFirestore *db;
@property (nonatomic, copy) void (^handler)(NSArray<PPFulfillmentModel *> *, NSError *, BOOL);
@property (nonatomic, strong) id<FIRListenerRegistration> accountListener;
@property (nonatomic, strong) id<FIRListenerRegistration> profilesListener;
@property (nonatomic, strong) id authHandle;
@property (nonatomic, strong) FIRAuth *authOwner;
@property (nonatomic, strong) id suspendObserver;
@property (nonatomic, strong) NSDictionary *account;
@property (nonatomic, strong) NSArray<FIRDocumentSnapshot *> *profiles;
@property (nonatomic, strong) NSMutableArray<id<FIRListenerRegistration>> *children;
@property (nonatomic, strong) NSMutableDictionary<NSString *, FIRQuerySnapshot *> *snapshots;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSError *> *errors;
@property (nonatomic) NSUInteger generation;
@property (nonatomic) NSInteger limit;
@property (nonatomic) BOOL removed;
@property (nonatomic) BOOL authorityFromCache;
@property (nonatomic) BOOL accountFromCache;
@property (nonatomic) BOOL profilesFromCache;
@property (nonatomic, strong) NSTimer *expiryTimer;
- (void)start;
- (void)loadMore;
- (BOOL)hasMore;
@end

@implementation PPProviderFulfillmentQueue
- (BOOL)sessionCurrent {
    FIRUser *activeUser = [PPProSessionCoordinator.shared currentUser];
    return !self.removed && [activeUser.uid isEqualToString:self.uid] && !activeUser.isAnonymous;
}
- (void)clearQueries {
    [self.expiryTimer invalidate];
    self.expiryTimer = nil;
    self.generation += 1;
    for (id<FIRListenerRegistration> child in self.children) [child remove];
    self.children = [NSMutableArray array];
    self.snapshots = [NSMutableDictionary dictionary];
    self.errors = [NSMutableDictionary dictionary];
}
- (void)remove {
    if (self.removed) return;
    self.removed = YES;
    [self clearQueries];
    [self.accountListener remove]; self.accountListener = nil;
    [self.profilesListener remove]; self.profilesListener = nil;
    FIRAuth *authOwner = self.authOwner ?: [PPProSessionCoordinator.shared activeAuth];
    if (self.authHandle && authOwner) [authOwner removeAuthStateDidChangeListener:self.authHandle];
    self.authHandle = nil;
    self.authOwner = nil;
    if (self.suspendObserver) {
        [[NSNotificationCenter defaultCenter] removeObserver:self.suspendObserver];
        self.suspendObserver = nil;
    }
    self.handler = nil;
}
- (void)fail:(NSError *)error {
    [self clearQueries];
    if (self.handler) self.handler(@[], error ?: PPFulfillmentManagerError(403, kLang(@"Fulfillment_LoadError")), NO);
}
- (void)rebuild {
    if (![self sessionCurrent] || !self.account || !self.profiles) return;
    [self clearQueries];
    NSDictionary *restrictions = PPSafeDict(self.account[@"restrictions"]);
    NSString *status = PPSafeString(self.account[@"status"]);
    NSString *accountStatus = PPSafeString(self.account[@"accountStatus"]);
    NSString *kind = PPSafeString(self.account[@"accountType"]);
    BOOL staffSeller = [kind isEqualToString:@"staff"] && ![self.uid isEqualToString:PPFulfillmentOfficialOwnerUID];
    BOOL active = ([kind isEqualToString:@"user"] || staffSeller) &&
        [@[@"active", @"approved"] containsObject:status.length ? status : accountStatus] &&
        (accountStatus.length == 0 || [@[@"active", @"approved"] containsObject:accountStatus]) &&
        ![restrictions[@"purchaseBlocked"] isEqual:@YES] && ![restrictions[@"withdrawalBlocked"] isEqual:@YES] &&
        ![self.account[@"isBlocked"] isEqual:@YES] && ![self.account[@"blocked"] isEqual:@YES];
    for (NSString *flag in @[@"banned", @"deactivated", @"isDeleted", @"deleted", @"isSuspended", @"suspended", @"isDisabled", @"disabled"]) {
        if ([self.account[flag] isEqual:@YES]) active = NO;
    }
    BOOL officialLane = [PPFulfillmentManager canObserveOfficialOrdersForUID:self.uid];
    if (!active && !officialLane) { [self fail:nil]; return; }
    // Drop previously authorized rows while fresh authority queries settle.
    if (self.handler) self.handler(@[], nil, YES);
    self.authorityFromCache = self.accountFromCache || self.profilesFromCache;
    if (!officialLane && self.authorityFromCache) return;
    NSUInteger generation = self.generation;
    __weak typeof(self) weakSelf = self;
    if (active) {
        NSMutableArray *documents = [NSMutableArray array];
        for (FIRDocumentSnapshot *profile in self.profiles) {
            if (profile.data) [documents addObject:profile.data];
        }
        NSDate *end = [AppManager nextProviderExpirationForUserDocument:self.account profiles:documents];
        if (end) {
            self.expiryTimer = [NSTimer scheduledTimerWithTimeInterval:MAX(0.05, end.timeIntervalSinceNow)
                repeats:NO block:^(__unused NSTimer *timer) {
                    if (generation == weakSelf.generation) [weakSelf rebuild];
                }];
        }
    }
    void (^listen)(NSString *, FIRQuery *) = ^(NSString *key, FIRQuery *query) {
        id<FIRListenerRegistration> child = [query addSnapshotListenerWithIncludeMetadataChanges:YES listener:^(FIRQuerySnapshot *snapshot, NSError *error) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self || ![self sessionCurrent] || generation != self.generation) return;
            if (error || !snapshot) {
                [self.snapshots removeObjectForKey:key];
                self.errors[key] = error ?: PPFulfillmentManagerError(503, kLang(@"Fulfillment_LoadError"));
            } else {
                self.snapshots[key] = snapshot;
                [self.errors removeObjectForKey:key];
            }
            [self emit];
        }];
        [self.children addObject:child];
    };
    if (officialLane) {
        FIRQuery *platform = [[[[[[self.db collectionWithPath:kColFulfillmentOrders]
            queryWhereField:@"ownerID" isEqualTo:PPFulfillmentOfficialOwnerUID]
            queryWhereField:@"ownerType" isEqualTo:@"platform"]
            queryWhereField:@"status" in:PPFulfillmentCanonicalStatuses()]
            queryOrderedByField:@"createdAt" descending:YES] queryLimitedTo:self.limit];
        listen(@"official-platform", platform);
    }
    for (FIRDocumentSnapshot *profile in (active ? self.profiles : @[])) {
        NSDictionary *data = profile.data;
        NSString *type = PPSafeString(data[@"providerType"]);
        if (![AppManager allowsProviderType:type forUserDocument:self.account]) continue;
        id pharmacyPermission = PPSafeDict(self.account[@"permissions"])[@"canManagePetMedicines"];
        if ([type isEqualToString:@"pharmacy"] && pharmacyPermission && ![pharmacyPermission isEqual:@YES]) continue;
        PPProviderProfile *owned = [PPProviderProfile profileFromDictionary:data documentID:profile.documentID];
        if (![owned.status isEqualToString:@"active"] || ![owned allowsOperationsForOwnerUID:self.uid providerType:type]) continue;
        NSString *canonical = [NSString stringWithFormat:@"%@_%@", self.uid, type];
        if (staffSeller && (![@[@"marketplace", @"pharmacy"] containsObject:type] ||
                            ![profile.documentID isEqualToString:canonical])) continue;
        FIRQuery *base = [[[[self.db collectionWithPath:kColFulfillmentOrders]
            queryWhereField:@"ownerID" isEqualTo:self.uid]
            queryWhereField:@"ownerType" isEqualTo:@"partner"]
            queryWhereField:@"providerType" isEqualTo:type];
        listen(profile.documentID, [[[base queryWhereField:@"providerProfileID" isEqualTo:profile.documentID]
            queryOrderedByField:@"createdAt" descending:YES] queryLimitedTo:self.limit]);
        // Pre-binding orders stored an explicit null. Rules resolve only
        // the canonical profile for this exact owner and type.
        if ([profile.documentID isEqualToString:canonical]) {
            listen([@"legacy:" stringByAppendingString:profile.documentID],
                   [[[base queryWhereField:@"providerProfileID" isEqualTo:NSNull.null]
                       queryOrderedByField:@"createdAt" descending:YES] queryLimitedTo:self.limit]);
        }
    }
    if (self.children.count == 0 && self.handler) self.handler(@[], nil, self.authorityFromCache);
}
- (void)emit {
    if (![self sessionCurrent] || !self.handler) return;
    if (self.snapshots.count + self.errors.count < self.children.count) return;
    NSMutableDictionary<NSString *, PPFulfillmentModel *> *models = [NSMutableDictionary dictionary];
    BOOL fromCache = self.authorityFromCache;
    for (FIRQuerySnapshot *snapshot in self.snapshots.allValues) {
        fromCache = fromCache || snapshot.metadata.isFromCache;
        for (FIRDocumentSnapshot *document in snapshot.documents) {
            models[document.documentID] = [PPFulfillmentModel modelFromDictionary:document.data fulfillmentID:document.documentID];
        }
    }
    NSArray *ordered = [models.allValues sortedArrayUsingComparator:^NSComparisonResult(PPFulfillmentModel *a, PPFulfillmentModel *b) {
        NSComparisonResult date = [(b.createdAt ?: NSDate.distantPast) compare:(a.createdAt ?: NSDate.distantPast)];
        return date == NSOrderedSame ? [b.fulfillmentID compare:a.fulfillmentID] : date;
    }];
    self.handler(ordered, self.errors.allValues.firstObject, fromCache);
}
- (BOOL)hasMore {
    if (self.errors.count || self.snapshots.count < self.children.count) return NO;
    for (FIRQuerySnapshot *snapshot in self.snapshots.allValues) if (snapshot.documents.count >= self.limit) return YES;
    return NO;
}
- (void)loadMore {
    if (![self hasMore] || ![self sessionCurrent]) return;
    self.limit += 50;
    [self rebuild];
}
- (void)start {
    self.limit = 50;
    [self clearQueries];
    FIRAuth *previousAuth = self.authOwner ?: [PPProSessionCoordinator.shared activeAuth];
    if (self.authHandle && previousAuth) {
        [previousAuth removeAuthStateDidChangeListener:self.authHandle];
        self.authHandle = nil;
    }
    self.authOwner = nil;
    if (self.suspendObserver) {
        [[NSNotificationCenter defaultCenter] removeObserver:self.suspendObserver];
        self.suspendObserver = nil;
    }
    __weak typeof(self) weakSelf = self;
    FIRAuth *auth = [PPProSessionCoordinator.shared activeAuth];
    self.authOwner = auth;
    if (!auth) {
        NSError *err = [NSError errorWithDomain:@"PPFulfillmentManager"
                                           code:401
                                       userInfo:@{NSLocalizedDescriptionKey: @"No active authenticated session"}];
        if (self.handler) self.handler(@[], err, NO);
        return;
    }
    self.authHandle = [auth addAuthStateDidChangeListener:^(FIRAuth *auth, FIRUser *user) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || self.removed || [self sessionCurrent]) return;
        if (self.handler) self.handler(@[], PPFulfillmentManagerError(401, kLang(@"Fulfillment_LoadError")), NO);
        [self remove];
    }];
    self.suspendObserver = [[NSNotificationCenter defaultCenter] addObserverForName:PPProSessionDidSuspendNotification
                                                                             object:nil
                                                                              queue:NSOperationQueue.mainQueue
                                                                         usingBlock:^(__unused NSNotification * _Nonnull note) {
        __strong typeof(weakSelf) self = weakSelf;
        [self remove];
    }];
    self.accountListener = [[[self.db collectionWithPath:@"UsersCol"] documentWithPath:self.uid]
        addSnapshotListenerWithIncludeMetadataChanges:YES listener:^(FIRDocumentSnapshot *snapshot, NSError *error) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self || ![self sessionCurrent]) return;
            if (error || !snapshot.exists) { self.account = nil; [self fail:error]; return; }
            self.account = snapshot.data;
            self.accountFromCache = snapshot.metadata.isFromCache || snapshot.metadata.hasPendingWrites;
            [self rebuild];
        }];
    FIRQuery *profiles = [[[[self.db collectionWithPath:@"providerProfiles"]
        queryWhereField:@"userId" isEqualTo:self.uid] queryWhereField:@"status" isEqualTo:@"active"]
        queryWhereField:@"providerType" in:@[@"marketplace", @"production", @"pharmacy"]];
    self.profilesListener = [profiles addSnapshotListenerWithIncludeMetadataChanges:YES listener:^(FIRQuerySnapshot *snapshot, NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || ![self sessionCurrent]) return;
        if (error || !snapshot) { self.profiles = nil; [self fail:error]; return; }
        self.profiles = snapshot.documents;
        self.profilesFromCache = snapshot.metadata.isFromCache || snapshot.metadata.hasPendingWrites;
        [self rebuild];
    }];
}
- (void)dealloc { [self remove]; }
@end

@interface PPFulfillmentManager ()
@property (nonatomic, strong) FIRFirestore *db;
@end

@implementation PPFulfillmentManager

+ (instancetype)sharedManager {
    static PPFulfillmentManager *shared = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ shared = [[PPFulfillmentManager alloc] initPrivate]; });
    return shared;
}

- (instancetype)initPrivate {
    if (self = [super init]) {
    }
    return self;
}

- (FIRFirestore *)db {
    return [PPProSessionCoordinator.shared activeFirestore];
}

- (FIRCollectionReference *)collection {
    FIRFirestore *db = self.db;
    if (!db) return nil;
    return [db collectionWithPath:kColFulfillmentOrders];
}

- (FIRDocumentReference *)documentForID:(NSString *)fulfillmentID {
    return [[self collection] documentWithPath:fulfillmentID ?: @""];
}

- (id<FIRListenerRegistration>)observeFulfillmentsForOwnerID:(NSString *)ownerID
                                                    onChange:(void (^)(NSArray<PPFulfillmentModel *> *fulfillments, NSError *error))onChange {
    return [self observeFulfillmentsForOwnerID:ownerID stateHandler:^(NSArray<PPFulfillmentModel *> *fulfillments,
                                                                      NSError *error,
                                                                      __unused BOOL fromCache) {
        if (onChange) onChange(fulfillments, error);
    }];
}

- (id<FIRListenerRegistration>)observeFulfillmentsForOwnerID:(NSString *)ownerID
                                                stateHandler:(void (^)(NSArray<PPFulfillmentModel *> *fulfillments,
                                                                         NSError *error,
                                                                         BOOL fromCache))stateHandler {
    NSString *uid = PPFulfillmentTrimmedString(ownerID);
    NSString *authenticatedUID = PPFulfillmentTrimmedString([PPProSessionCoordinator.shared activeUID]);
    if (uid.length == 0 || ![authenticatedUID isEqualToString:uid]) {
        if (stateHandler) stateHandler(nil, PPFulfillmentManagerError(401, kLang(@"DeliveryOrderUnavailable")), NO);
        return nil;
    }
    PPProviderFulfillmentQueue *queue = [PPProviderFulfillmentQueue new];
    queue.uid = uid;
    queue.db = self.db;
    queue.handler = stateHandler;
    [queue start];
    return queue;
}

- (BOOL)canLoadMoreFulfillmentsForListener:(id<FIRListenerRegistration>)listener {
    return [listener isKindOfClass:PPProviderFulfillmentQueue.class] && [(PPProviderFulfillmentQueue *)listener hasMore];
}

- (void)loadMoreFulfillmentsForListener:(id<FIRListenerRegistration>)listener {
    if ([listener isKindOfClass:PPProviderFulfillmentQueue.class]) [(PPProviderFulfillmentQueue *)listener loadMore];
}

- (id<FIRListenerRegistration>)observeEventsForFulfillmentID:(NSString *)fulfillmentID
                                                     onChange:(void (^)(NSArray<NSDictionary *> *events))onChange {
    if (!onChange) return nil;
    return [self observeEventsForFulfillmentID:fulfillmentID stateHandler:^(NSArray<NSDictionary *> *events, NSError *error, BOOL fromCache) {
        onChange(events ?: @[]);
    }];
}

- (id<FIRListenerRegistration>)observeEventsForFulfillmentID:(NSString *)fulfillmentID
                                              stateHandler:(void (^)(NSArray<NSDictionary *> *events, NSError *error, BOOL fromCache))stateHandler {
    if (!stateHandler) return nil;
    NSString *uid = PPFulfillmentTrimmedString([PPProSessionCoordinator.shared activeUID]);
    if (!uid.length || !fulfillmentID.length) { stateHandler(@[], PPFulfillmentManagerError(401, nil), NO); return nil; }
    FIRQuery *query = [[[[self documentForID:fulfillmentID] collectionWithPath:@"events"] queryOrderedByField:@"createdAt" descending:YES] queryLimitedTo:50];
    return [query addSnapshotListenerWithIncludeMetadataChanges:YES listener:^(FIRQuerySnapshot *snapshot, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (![[PPProSessionCoordinator.shared activeUID] ?: @"" isEqualToString:uid]) return;
            if (error || !snapshot) { stateHandler(@[], error ?: PPFulfillmentManagerError(503, nil), NO); return; }
            NSMutableArray<NSDictionary *> *events = [NSMutableArray array];
            for (FIRDocumentSnapshot *doc in snapshot.documents) {
                NSMutableDictionary *entry = [PPSafeDict(doc.data) mutableCopy];
                entry[@"eventId"] = doc.documentID;
                [events addObject:entry.copy];
            }
            stateHandler(events.copy, nil, snapshot.metadata.isFromCache || snapshot.metadata.hasPendingWrites);
        });
    }];
}

- (id<FIRListenerRegistration>)observeFulfillmentWithID:(NSString *)fulfillmentID
                                                onChange:(void (^)(PPFulfillmentModel * _Nullable fulfillment,
                                                                     NSError * _Nullable error))onChange {
    return [self observeFulfillmentWithID:fulfillmentID
                             stateHandler:^(PPFulfillmentModel * _Nullable fulfillment,
                                            NSError * _Nullable error,
                                            __unused BOOL fromCache) {
        if (onChange) onChange(fulfillment, error);
    }];
}

- (id<FIRListenerRegistration>)observeFulfillmentWithID:(NSString *)fulfillmentID
                                            stateHandler:(void (^)(PPFulfillmentModel * _Nullable fulfillment,
                                                                     NSError * _Nullable error,
                                                                     BOOL fromCache))stateHandler {
    NSString *resolvedFulfillmentID = [fulfillmentID stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *listenerUID = PPFulfillmentTrimmedString([PPProSessionCoordinator.shared activeUID]);
    if (resolvedFulfillmentID.length == 0) {
        if (stateHandler) stateHandler(nil, PPFulfillmentManagerError(400, nil), NO);
        return nil;
    }
    if (listenerUID.length == 0) {
        if (stateHandler) stateHandler(nil, PPFulfillmentManagerError(401, kLang(@"DeliveryOrderUnavailable")), NO);
        return nil;
    }

    return [[self documentForID:resolvedFulfillmentID] addSnapshotListenerWithIncludeMetadataChanges:YES listener:^(FIRDocumentSnapshot * _Nullable snapshot, NSError * _Nullable error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (![[PPProSessionCoordinator.shared activeUID] ?: @"" isEqualToString:listenerUID]) return;
            if (error || !snapshot.exists || ![snapshot.data isKindOfClass:NSDictionary.class]) {
                if (stateHandler) stateHandler(nil, error ?: PPFulfillmentManagerError(404, kLang(@"DeliveryOrderUnavailable")), NO);
                return;
            }
            PPFulfillmentModel *model = [PPFulfillmentModel modelFromDictionary:snapshot.data fulfillmentID:snapshot.documentID];
            if (stateHandler) stateHandler(model, nil, snapshot.metadata.isFromCache || snapshot.metadata.hasPendingWrites);
        });
    }];
}

- (void)fetchFulfillmentWithID:(NSString *)fulfillmentID
                     completion:(void (^)(PPFulfillmentModel * _Nullable fulfillment, NSError * _Nullable error))completion {
    NSString *resolvedFulfillmentID = [fulfillmentID stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *requestUID = PPFulfillmentTrimmedString([PPProSessionCoordinator.shared activeUID]);
    if (resolvedFulfillmentID.length == 0) {
        if (completion) {
            completion(nil, [NSError errorWithDomain:@"PPFulfillmentManager" code:400 userInfo:nil]);
        }
        return;
    }
    if (requestUID.length == 0) {
        if (completion) completion(nil, PPFulfillmentManagerError(401, kLang(@"DeliveryOrderUnavailable")));
        return;
    }

    [[self documentForID:resolvedFulfillmentID] getDocumentWithSource:FIRFirestoreSourceServer completion:^(FIRDocumentSnapshot * _Nullable snapshot, NSError * _Nullable error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (![[PPProSessionCoordinator.shared activeUID] ?: @"" isEqualToString:requestUID]) return;
            if (error || !snapshot.exists || ![snapshot.data isKindOfClass:NSDictionary.class] || snapshot.metadata.isFromCache || snapshot.metadata.hasPendingWrites) {
                if (completion) completion(nil, error ?: PPFulfillmentManagerError(503, kLang(@"ProFulfillment_ReadbackPending")));
                return;
            }
            PPFulfillmentModel *model = [PPFulfillmentModel modelFromDictionary:snapshot.data fulfillmentID:snapshot.documentID];
            if (completion) completion(model, nil);
        });
    }];
}

- (void)performTransitionAction:(NSString *)action
                  fulfillmentID:(NSString *)fulfillmentID
                           note:(NSString *)note
                     completion:(void (^)(BOOL success, NSString *message, NSError *error))completion {
    [self fetchFulfillmentWithID:fulfillmentID completion:^(PPFulfillmentModel * _Nullable fulfillment, NSError * _Nullable error) {
        if (error || !fulfillment) {
            if (completion) completion(NO, error.localizedDescription, error);
            return;
        }
        [self performTransitionAction:action
                        fulfillmentID:fulfillment.fulfillmentID
                       expectedStatus:fulfillment.status
                            commandID:nil
                                 note:note
                           completion:completion];
    }];
}

- (void)performTransitionAction:(NSString *)action
                  fulfillmentID:(NSString *)fulfillmentID
                 expectedStatus:(NSString *)expectedStatus
                      commandID:(NSString *)commandID
                           note:(NSString *)note
                     completion:(void (^)(BOOL success, NSString *message, NSError *error))completion {
    [self performTransitionAction:action fulfillmentID:fulfillmentID expectedStatus:expectedStatus
                        commandID:commandID note:note expectedDriverUID:nil completion:completion];
}

- (void)performTransitionAction:(NSString *)action
                  fulfillmentID:(NSString *)fulfillmentID
                 expectedStatus:(NSString *)expectedStatus
                      commandID:(NSString *)commandID
                           note:(NSString *)note
              expectedDriverUID:(NSString *)expectedDriverUID
                     completion:(void (^)(BOOL success, NSString *message, NSError *error))completion {
    [self performTransitionAction:action
                    fulfillmentID:fulfillmentID
                   expectedStatus:expectedStatus
                        commandID:commandID
                             note:note
                   pickupBranchID:nil
                expectedDriverUID:expectedDriverUID
                       completion:completion];
}

- (void)performTransitionAction:(NSString *)action
                  fulfillmentID:(NSString *)fulfillmentID
                 expectedStatus:(NSString *)expectedStatus
                      commandID:(NSString *)commandID
                           note:(NSString *)note
                 pickupBranchID:(NSString *)pickupBranchID
              expectedDriverUID:(NSString *)expectedDriverUID
                     completion:(void (^)(BOOL success, NSString *message, NSError *error))completion {
    NSString *resolvedNote = PPFulfillmentTrimmedString(note);
    if (resolvedNote.length < 3) {
        resolvedNote = [PPFulfillmentModel autoGeneratedNoteForAction:action
                                                         targetStatus:[PPFulfillmentModel targetStatusForAction:action]];
    }
    NSString *resolvedCommandID = PPFulfillmentTrimmedString(commandID);
    if (pickupBranchID != nil) {
        if (!PPFulfillmentValidPickupBranch(pickupBranchID) ||
            ![PPFulfillmentTrimmedString(action).lowercaseString isEqualToString:@"request_delivery"]) {
            NSError *error = PPFulfillmentManagerError(422, kLang(@"ProPickup_SelectionInvalid"));
            if (completion) completion(NO, error.localizedDescription, error);
            return;
        }
        if (resolvedCommandID.length == 0) {
            NSString *requestUID = PPFulfillmentTrimmedString([PPProSessionCoordinator.shared activeUID]);
            resolvedCommandID = PPPartnerPickupFulfillmentCommandID(requestUID,
                                                                    PPFulfillmentTrimmedString(fulfillmentID),
                                                                    PPFulfillmentTrimmedString(expectedStatus).lowercaseString,
                                                                    PPFulfillmentTrimmedString(action).lowercaseString,
                                                                    resolvedNote,
                                                                    PPFulfillmentTrimmedString(pickupBranchID));
        }
    }
    [self pp_performTransitionWithCallable:@"providerTransitionFulfillment"
                                    action:action
                             fulfillmentID:fulfillmentID
                            expectedStatus:expectedStatus
                                 commandID:resolvedCommandID.length ? resolvedCommandID : nil
                                      note:resolvedNote
                            pickupBranchID:pickupBranchID
                            deliveryChoice:nil
                         expectedDriverUID:expectedDriverUID
                                completion:completion];
}

- (void)performOfficialPlatformTransitionAction:(NSString *)action
                                  fulfillmentID:(NSString *)fulfillmentID
                                 expectedStatus:(NSString *)expectedStatus
                                           note:(NSString *)note
                                     completion:(void (^)(BOOL success, NSString *message, NSError *error))completion {
    [self performOfficialPlatformTransitionAction:action fulfillmentID:fulfillmentID
        expectedStatus:expectedStatus note:note pickupBranchID:nil completion:completion];
}

- (void)performOfficialPlatformTransitionAction:(NSString *)action
                                  fulfillmentID:(NSString *)fulfillmentID
                                 expectedStatus:(NSString *)expectedStatus
                                           note:(NSString *)note
                                 pickupBranchID:(NSString *)pickupBranchID
                                     completion:(void (^)(BOOL success, NSString *message, NSError *error))completion {
    [self performOfficialPlatformTransitionAction:action fulfillmentID:fulfillmentID expectedStatus:expectedStatus
                                            note:note pickupBranchID:pickupBranchID expectedDriverUID:nil completion:completion];
}

- (void)performOfficialPlatformTransitionAction:(NSString *)action
                                  fulfillmentID:(NSString *)fulfillmentID
                                 expectedStatus:(NSString *)expectedStatus
                                           note:(NSString *)note
                                 pickupBranchID:(NSString *)pickupBranchID
                              expectedDriverUID:(NSString *)expectedDriverUID
                                     completion:(void (^)(BOOL success, NSString *message, NSError *error))completion {
    NSString *requestUID = PPFulfillmentTrimmedString([PPProSessionCoordinator.shared activeUID]);
    NSString *resolvedNote = PPFulfillmentTrimmedString(note);
    BOOL isOfficialPlatformOwner = [PPFulfillmentManager canObserveOfficialOrdersForUID:requestUID];
    if (!isOfficialPlatformOwner) {
        NSError *error = PPFulfillmentManagerError(403, kLang(@"DeliveryStateChangedReload"));
        if (completion) completion(NO, error.localizedDescription, error);
        return;
    }
    if (resolvedNote.length < 3) {
        resolvedNote = [PPFulfillmentModel autoGeneratedNoteForAction:action
                                                         targetStatus:[PPFulfillmentModel targetStatusForAction:action]];
    }
    NSString *commandID = PPOfficialFulfillmentCommandID(requestUID,
                                                        PPFulfillmentTrimmedString(fulfillmentID),
                                                        PPFulfillmentTrimmedString(expectedStatus).lowercaseString,
                                                        PPFulfillmentTrimmedString(action).lowercaseString,
                                                        resolvedNote);
    if (pickupBranchID != nil) {
        if (!PPFulfillmentValidPickupBranch(pickupBranchID) ||
            ![PPFulfillmentTrimmedString(action).lowercaseString isEqualToString:@"request_delivery"]) {
            NSError *error = PPFulfillmentManagerError(422, kLang(@"ProPickup_SelectionInvalid"));
            if (completion) completion(NO, error.localizedDescription, error);
            return;
        }
        commandID = PPPickupFulfillmentCommandID(requestUID, PPFulfillmentTrimmedString(fulfillmentID),
            PPFulfillmentTrimmedString(expectedStatus).lowercaseString,
            PPFulfillmentTrimmedString(action).lowercaseString, resolvedNote, PPFulfillmentTrimmedString(pickupBranchID));
    }
    [self pp_performTransitionWithCallable:@"staffTransitionOfficialFulfillment"
                                    action:action
                             fulfillmentID:fulfillmentID
                            expectedStatus:expectedStatus
                                 commandID:commandID
                                      note:resolvedNote
                            pickupBranchID:pickupBranchID
                            deliveryChoice:nil
                         expectedDriverUID:expectedDriverUID
                                completion:completion];
}

- (void)fetchPickupOptionsForFulfillment:(PPFulfillmentModel *)fulfillment
                         afterBranchID:(NSString *)afterBranchID
                            completion:(void (^)(NSDictionary *, NSError *))completion {
    NSString *uid = PPFulfillmentTrimmedString([PPProSessionCoordinator.shared activeUID]);
    NSUInteger requestSession = PPProSessionCoordinator.shared.sessionGeneration;
    NSString *fulfillmentID = PPFulfillmentTrimmedString(fulfillment.fulfillmentID);
    NSString *status = PPFulfillmentTrimmedString(fulfillment.status).lowercaseString;
    BOOL partner = [fulfillment.ownerType isEqualToString:@"partner"] && [fulfillment.ownerID isEqualToString:uid];
    if (!uid.length || !fulfillmentID.length || (partner && afterBranchID != nil) ||
        (!partner && ![PPFulfillmentManager isOfficialPlatformFulfillment:fulfillment forUID:uid]) ||
        ![status isEqualToString:@"ready_for_pickup"] ||
        (afterBranchID != nil && !PPFulfillmentValidPickupBranch(afterBranchID))) {
        if (completion) completion(nil, PPFulfillmentManagerError(403, kLang(@"ProPickup_SelectionInvalid")));
        return;
    }
    NSMutableDictionary *payload = [@{@"fulfillmentID":fulfillmentID, @"expectedStatus":status} mutableCopy];
    if (afterBranchID.length) payload[@"afterBranchId"] = PPFulfillmentTrimmedString(afterBranchID);
    FIRFunctions *functions = [PPProSessionCoordinator.shared activeFunctions];
    if (!functions) {
        if (completion) completion(nil, PPFulfillmentManagerError(401, kLang(@"ProPickup_SessionChanged")));
        return;
    }
    NSString *name = partner ? @"providerGetFulfillmentDeliveryOptions" : @"staffGetOfficialFulfillmentPickupOptions";
    FIRHTTPSCallable *callable = [functions HTTPSCallableWithName:name];
    callable.timeoutInterval = 30;
    [callable callWithObject:payload completion:^(FIRHTTPSCallableResult *result, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (requestSession != PPProSessionCoordinator.shared.sessionGeneration ||
                ![PPFulfillmentTrimmedString([PPProSessionCoordinator.shared activeUID]) isEqualToString:uid]) {
                if (completion) completion(nil, PPFulfillmentManagerError(401, kLang(@"ProPickup_SessionChanged")));
                return;
            }
            NSDictionary *data = [result.data isKindOfClass:NSDictionary.class] ? result.data : nil;
            NSError *failure = error;
            if (!failure && (![data[@"stores"] isKindOfClass:NSArray.class] ||
                ![PPFulfillmentTrimmedString(data[@"fulfillmentID"]) isEqualToString:fulfillmentID] ||
                ![PPFulfillmentTrimmedString(data[@"expectedStatus"]) isEqualToString:status])) {
                failure = PPFulfillmentManagerError(502, kLang(@"ProPickup_LoadFailed"));
            }
            if (partner && !failure) {
                NSString *route = PPFulfillmentTrimmedString(data[@"deliveryRoute"]);
                if (![@[@"partner_fleet", @"pure_pets"] containsObject:route] ||
                    !PPDeliveryRevisionIsValid(data[@"routeRevision"]) ||
                    ![data[@"availabilityCode"] isKindOfClass:NSString.class] ||
                    ![data[@"fleetNames"] isKindOfClass:NSArray.class] ||
                    ![data[@"fleetCount"] isKindOfClass:NSNumber.class]) {
                    failure = PPFulfillmentManagerError(502, kLang(@"ProPickup_LoadFailed"));
                }
            }
            if (completion) completion(failure ? nil : data, failure);
        });
    }];
}

+ (NSString *)deliveryCommandIDForUID:(NSString *)uid fulfillmentID:(NSString *)fulfillmentID
                               choice:(NSDictionary<NSString *, NSString *> *)choice note:(NSString *)note {
    if (!uid.length || !fulfillmentID.length || !PPFulfillmentValidPickupBranch(choice[@"pickupBranchId"]) ||
        ![@[@"partner_fleet", @"pure_pets"] containsObject:PPFulfillmentTrimmedString(choice[@"deliveryRoute"])] ||
        !PPDeliveryRevisionIsValid(choice[@"routeRevision"]) || !PPDeliveryRevisionIsValid(choice[@"pickupRevision"])) return nil;
    NSArray *intent = @[uid, fulfillmentID, @"ready_for_pickup", @"request_delivery", PPFulfillmentTrimmedString(note),
                        choice[@"pickupBranchId"], choice[@"deliveryRoute"], choice[@"routeRevision"], choice[@"pickupRevision"]];
    NSData *bytes = [NSJSONSerialization dataWithJSONObject:intent options:0 error:nil];
    if (!bytes) return nil;
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(bytes.bytes, (CC_LONG)bytes.length, digest);
    NSMutableString *key = [@"pro-dispatch-v2-" mutableCopy];
    for (NSUInteger i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [key appendFormat:@"%02x", digest[i]];
    return key.copy;
}

- (void)requestPartnerDeliveryForFulfillmentID:(NSString *)fulfillmentID
                                       choice:(NSDictionary<NSString *, NSString *> *)choice
                                         note:(NSString *)note
                                   completion:(void (^)(BOOL, NSString *, NSError *))completion {
    NSString *uid = PPFulfillmentTrimmedString(PPProSessionCoordinator.shared.activeUID);
    NSString *commandID = [PPFulfillmentManager deliveryCommandIDForUID:uid fulfillmentID:fulfillmentID choice:choice note:note];
    if (!commandID.length) {
        NSError *error = PPFulfillmentManagerError(422, kLang(@"ProPickup_SelectionInvalid"));
        if (completion) completion(NO, error.localizedDescription, error);
        return;
    }
    [self pp_performTransitionWithCallable:@"providerTransitionFulfillment" action:@"request_delivery"
                             fulfillmentID:fulfillmentID expectedStatus:@"ready_for_pickup" commandID:commandID note:note
                            pickupBranchID:choice[@"pickupBranchId"] deliveryChoice:choice.copy
                         expectedDriverUID:nil completion:completion];
}

+ (BOOL)canObserveOfficialOrdersForUID:(NSString *)uid {
    return uid.length > 0 &&
        [[PPProSessionCoordinator.shared activeUID] isEqualToString:uid] &&
        [uid isEqualToString:PPFulfillmentOfficialOwnerUID];
}

+ (BOOL)isOfficialPlatformFulfillment:(PPFulfillmentModel *)fulfillment forUID:(NSString *)uid {
    return [fulfillment.ownerType isEqualToString:@"platform"] &&
           [fulfillment.ownerID isEqualToString:PPFulfillmentOfficialOwnerUID] &&
           [self canObserveOfficialOrdersForUID:uid];
}

- (void)pp_performTransitionWithCallable:(NSString *)callableName
                                 action:(NSString *)action
                          fulfillmentID:(NSString *)fulfillmentID
                         expectedStatus:(NSString *)expectedStatus
                              commandID:(NSString *)commandID
                                   note:(NSString *)note
                         pickupBranchID:(NSString *)pickupBranchID
                         deliveryChoice:(NSDictionary<NSString *, NSString *> *)deliveryChoice
                      expectedDriverUID:(NSString *)expectedDriverUID
                             completion:(void (^)(BOOL success, NSString *message, NSError *error))completion {
    NSUInteger requestSession = PPProSessionCoordinator.shared.sessionGeneration;
    NSString *requestUID = PPFulfillmentTrimmedString([PPProSessionCoordinator.shared activeUID]);
    NSString *resolvedFulfillmentID = PPFulfillmentTrimmedString(fulfillmentID);
    NSString *resolvedAction = PPFulfillmentTrimmedString(action).lowercaseString;
    NSString *resolvedExpectedStatus = PPFulfillmentTrimmedString(expectedStatus).lowercaseString;
    NSString *resolvedNote = PPFulfillmentTrimmedString(note);
    if (requestUID.length == 0 || resolvedFulfillmentID.length == 0 || resolvedAction.length == 0 || resolvedExpectedStatus.length == 0) {
        NSError *validationError = PPFulfillmentManagerError(422, kLang(@"DeliveryStateChangedReload"));
        if (completion) completion(NO, validationError.localizedDescription, validationError);
        return;
    }
    NSString *driverUID = PPFulfillmentTrimmedString(expectedDriverUID);
    BOOL confirmsReadiness = [resolvedAction isEqualToString:@"confirm_handover"];
    if (confirmsReadiness != (driverUID.length > 0) || driverUID.length > 128) {
        NSError *validationError = PPFulfillmentManagerError(422, kLang(@"DeliveryStateChangedReload"));
        if (completion) completion(NO, validationError.localizedDescription, validationError);
        return;
    }
    NSString *resolvedCommandID = PPFulfillmentTrimmedString(commandID);
    if (resolvedCommandID.length == 0) {
        resolvedCommandID = PPProviderFulfillmentCommandID(requestUID,
                                                          resolvedFulfillmentID,
                                                          resolvedExpectedStatus,
                                                          resolvedAction,
                                                          resolvedNote);
    }

    FIRFunctions *functions = [PPProSessionCoordinator.shared activeFunctions];
    if (!functions) {
        NSError *error = PPFulfillmentManagerError(401, kLang(@"DeliveryOrderUnavailable"));
        if (completion) completion(NO, error.localizedDescription, error);
        return;
    }
    FIRHTTPSCallable *callable = [functions HTTPSCallableWithName:callableName];
    callable.timeoutInterval = 30.0;

    NSMutableDictionary *payload = [NSMutableDictionary dictionary];
    payload[@"fulfillmentID"] = resolvedFulfillmentID;
    payload[@"action"] = resolvedAction;
    payload[@"expectedStatus"] = resolvedExpectedStatus;
    if (confirmsReadiness) {
        // Retries refer to the same assignment. A fresh review of a replacement driver is a new command.
        NSData *basis = [NSJSONSerialization dataWithJSONObject:@[resolvedCommandID, driverUID] options:0 error:nil];
        unsigned char digest[CC_SHA256_DIGEST_LENGTH];
        CC_SHA256(basis.bytes, (CC_LONG)basis.length, digest);
        NSMutableString *identifier = [@"pro-ready-v1-" mutableCopy];
        for (NSUInteger index = 0; index < CC_SHA256_DIGEST_LENGTH; index++) [identifier appendFormat:@"%02x", digest[index]];
        resolvedCommandID = identifier.copy;
        payload[@"expectedDriverUid"] = driverUID;
    }
    if (deliveryChoice) {
        payload[@"deliveryRoute"] = deliveryChoice[@"deliveryRoute"];
        payload[@"routeRevision"] = deliveryChoice[@"routeRevision"];
        payload[@"pickupRevision"] = deliveryChoice[@"pickupRevision"];
    }
    payload[@"commandId"] = resolvedCommandID;
    if (resolvedNote.length > 0) payload[@"note"] = resolvedNote;
    if (pickupBranchID != nil) {
        BOOL supportsPickupBranch = [callableName isEqualToString:@"staffTransitionOfficialFulfillment"] ||
            [callableName isEqualToString:@"providerTransitionFulfillment"];
        if (!supportsPickupBranch ||
            ![resolvedAction isEqualToString:@"request_delivery"] || !PPFulfillmentValidPickupBranch(pickupBranchID)) {
            NSError *error = PPFulfillmentManagerError(422, kLang(@"ProPickup_SelectionInvalid"));
            if (completion) completion(NO, error.localizedDescription, error);
            return;
        }
        payload[@"pickupBranchId"] = PPFulfillmentTrimmedString(pickupBranchID);
    }

    NSLog(@"PPLAB Pro fulfillment command submit callable=%@ fulfillmentID=%@ action=%@ expectedStatus=%@ commandId=%@",
          callableName, resolvedFulfillmentID, resolvedAction, resolvedExpectedStatus, resolvedCommandID);

    [callable callWithObject:[payload copy] completion:^(FIRHTTPSCallableResult *result, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (requestSession != PPProSessionCoordinator.shared.sessionGeneration ||
                ![[PPProSessionCoordinator.shared activeUID] ?: @"" isEqualToString:requestUID]) return;
            if (error) {
                NSString *msg = error.localizedDescription;
                NSDictionary *details = error.userInfo[FIRFunctionsErrorDetailsKey];
                if ([details isKindOfClass:[NSDictionary class]] && PPSafeString(details[@"message"]).length) {
                    msg = PPSafeString(details[@"message"]);
                }
                if (completion) completion(NO, msg, error);
                return;
            }
            NSDictionary *receipt = [result.data isKindOfClass:NSDictionary.class] ? result.data : nil;
            NSString *target = [PPFulfillmentModel targetStatusForAction:resolvedAction];
            BOOL matches = [receipt[@"ok"] isKindOfClass:NSNumber.class] && [receipt[@"ok"] boolValue]
                && [PPFulfillmentTrimmedString(receipt[@"fulfillmentID"]) isEqualToString:resolvedFulfillmentID]
                && [PPFulfillmentTrimmedString(receipt[@"action"]) isEqualToString:resolvedAction]
                && [PPFulfillmentTrimmedString(receipt[@"commandId"]) isEqualToString:resolvedCommandID]
                && [PPFulfillmentTrimmedString(receipt[@"expectedStatus"]) isEqualToString:resolvedExpectedStatus]
                && [PPFulfillmentTrimmedString(receipt[@"fromStatus"]) isEqualToString:resolvedExpectedStatus]
                && target.length && [PPFulfillmentTrimmedString(receipt[@"toStatus"]) isEqualToString:target];
            if (matches && deliveryChoice) {
                // This is the dispatch intent receipt. Device outcome and assignment
                // are separate fields on the server-owned fulfillment snapshot.
                NSDictionary *notification = [receipt[@"deliveryProviderNotification"] isKindOfClass:NSDictionary.class]
                    ? receipt[@"deliveryProviderNotification"] : nil;
                matches = [notification[@"requested"] isKindOfClass:NSNumber.class] && [notification[@"requested"] boolValue] &&
                    [PPFulfillmentTrimmedString(notification[@"status"]) isEqualToString:@"queued"];
                for (NSString *key in @[@"pickupBranchId", @"deliveryRoute", @"routeRevision", @"pickupRevision"]) {
                    if (![PPFulfillmentTrimmedString(receipt[key]) isEqualToString:deliveryChoice[key]]) {
                        matches = NO;
                        break;
                    }
                }
            }
            if (!matches) {
                NSError *receiptError = PPFulfillmentManagerError(502, kLang(@"ProFulfillment_InvalidReceipt"));
                if (completion) completion(NO, receiptError.localizedDescription, receiptError);
                return;
            }
            NSLog(@"PPLAB Pro fulfillment receipt verified fulfillmentID=%@ action=%@ commandId=%@",
                  resolvedFulfillmentID, resolvedAction, resolvedCommandID);
            if (completion) completion(YES, nil, nil);
        });
    }];
}

@end
