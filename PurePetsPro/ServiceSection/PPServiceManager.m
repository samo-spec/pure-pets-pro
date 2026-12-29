//
//  PPServiceManager.m
//  PurePetsPro
//
//  Provider-scoped service operations against "serviceOffers" Firestore collection.
//

#import "PPServiceManager.h"
#import <CommonCrypto/CommonDigest.h>
@import FirebaseFunctions;
#import "PPServiceModel.h"
#import "PPFirebaseCompat.h"
#import "Language.h"

static NSString * const kColServices = @"serviceOffers";

static NSError *PPServiceError(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:@"pp.service.manager"
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey: message ?: @"Service operation failed"}];
}

@interface PPServiceManager ()
@property (nonatomic, strong) FIRFirestore *db;
@end

@implementation PPServiceManager

+ (instancetype)sharedManager {
    static PPServiceManager *shared;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[PPServiceManager alloc] init];
    });
    return shared;
}

- (instancetype)init {
    if (self = [super init]) {
    }
    return self;
}

- (FIRFirestore *)db {
    return [PPProSessionCoordinator.shared activeFirestore];
}

- (FIRCollectionReference *)col {
    FIRFirestore *db = self.db;
    if (!db) return nil;
    return [db collectionWithPath:kColServices];
}

#pragma mark - Mapping

- (PPServiceModel *)_mapDoc:(FIRDocumentSnapshot *)doc {
    return [PPServiceModel fromDictionary:doc.data ?: @{} withID:doc.documentID];
}

- (NSArray<PPServiceModel *> *)_mapDocs:(NSArray<FIRDocumentSnapshot *> *)docs {
    NSMutableArray<PPServiceModel *> *arr = [NSMutableArray arrayWithCapacity:docs.count];
    for (FIRDocumentSnapshot *doc in docs) {
        [arr addObject:[self _mapDoc:doc]];
    }
    return arr;
}

#pragma mark - READ (Provider-Scoped)

- (id<FIRListenerRegistration>)observeServicesForOwnerID:(NSString *)ownerID onChange:(PPServiceArrayBlock)onChange {
    NSString *safeOwnerID = [ownerID copy] ?: @"";
    PPProSessionCoordinator *session = PPProSessionCoordinator.shared;
    FIRCollectionReference *services = [self col];
    if (safeOwnerID.length == 0 || ![session.activeUID isEqualToString:safeOwnerID] ||
        session.isTransitionInProgress || session.isSuspendedOrLocked || !services) {
        if (onChange) {
            dispatch_async(dispatch_get_main_queue(), ^{ onChange(@[], nil); });
        }
        return nil;
    }
    NSUInteger generation = session.sessionGeneration;
    FIRQuery *q = [[services queryWhereField:@"serviceOwnerID" isEqualTo:safeOwnerID] queryLimitedTo:100];
    return [q addSnapshotListener:^(FIRQuerySnapshot * _Nullable snap, NSError * _Nullable error) {
        if (!onChange) return;
        if (generation != session.sessionGeneration || ![session.activeUID isEqualToString:safeOwnerID]) return;
        if (error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                onChange(nil, error);
            });
            return;
        }
        NSArray<FIRDocumentSnapshot *> *docs = snap.documents ?: @[];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSMutableArray<PPServiceModel *> *activeServices = [NSMutableArray arrayWithCapacity:docs.count];
            for (FIRDocumentSnapshot *doc in docs) {
                NSDictionary *data = doc.data ?: @{};
                if ([data[@"isDeleted"] isEqual:@YES]) continue;
                PPServiceModel *model = [self _mapDoc:doc];
                if ([model.serviceOwnerID isEqualToString:safeOwnerID]) {
                    [activeServices addObject:model];
                }
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                onChange(activeServices.copy, nil);
            });
        });
    }];
}

static void PPServiceRunOnMain(dispatch_block_t block) {
    if (!block) return;
    if ([NSThread isMainThread]) {
        block();
    } else {
        dispatch_async(dispatch_get_main_queue(), block);
    }
}

- (void)fetchServiceByID:(NSString *)serviceID completion:(void (^ NS_SWIFT_UI_ACTOR)(PPServiceModel * _Nullable, NSError * _Nullable))completion {
    void (^deliver)(PPServiceModel * _Nullable, NSError * _Nullable) = ^(PPServiceModel * _Nullable model, NSError * _Nullable err) {
        if (!completion) return;
        PPServiceRunOnMain(^{
            completion(model, err);
        });
    };
    if (serviceID.length == 0) {
        deliver(nil, PPServiceError(400, @"Service ID is required."));
        return;
    }
    NSString *activeUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    FIRCollectionReference *services = [self col];
    if (activeUID.length == 0 || [PPProSessionCoordinator.shared isSuspendedOrLocked] || !services) {
        deliver(nil, PPServiceError(401, @"An active provider session is required."));
        return;
    }
    [[services documentWithPath:serviceID] getDocumentWithCompletion:^(FIRDocumentSnapshot * _Nullable snap, NSError * _Nullable error) {
        if (!completion) return;
        if (error) { deliver(nil, error); return; }
        if (!snap.exists || [snap.data[@"isDeleted"] isEqual:@YES]) { deliver(nil, PPServiceError(404, @"Service not found.")); return; }
        PPServiceModel *model = [self _mapDoc:snap];
        if (![model.serviceOwnerID isEqualToString:activeUID]) {
            deliver(nil, PPServiceError(403, @"This service is not owned by the active provider account."));
            return;
        }
        deliver(model, nil);
    }];
}

#pragma mark - WRITE (Provider-Owned Only)

- (void)addService:(PPServiceModel *)service image:(UIImage *)image completion:(PPServiceVoidBlock)completion {
    if (!service) {
        if (completion) completion(PPServiceError(400, @"Service model is required."));
        return;
    }

    NSString *ownerID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    FIRCollectionReference *services = [self col];
    if (ownerID.length == 0 || [PPProSessionCoordinator.shared isSuspendedOrLocked] || !services) {
        if (completion) completion(PPServiceError(401, @"An active provider session is required to publish a service."));
        return;
    }

    // Ownership is derived from the active authenticated Pro session, never from
    // a form/template model supplied by the screen.
    service.serviceOwnerID = ownerID;

    NSString *docID = [[NSUUID UUID] UUIDString];
    service.serviceID = docID;

    if (!service.createdAt) {
        service.createdAt = [NSDate date];
    }

    // Build the provider fields dict + creation-time extras
    NSMutableDictionary *data = [[service providerToDictionary] mutableCopy];
    data[@"createdAt"]          = service.createdAt;
    data[@"timestamp"]          = service.createdAt;
    data[@"isDeleted"]          = @NO;
    data[@"verificationStatus"] = @"";

    [self writeOffer:service fields:data document:[services documentWithPath:docID]
            creating:YES image:image completion:completion];
}

- (void)updateService:(PPServiceModel *)service image:(UIImage *)image completion:(PPServiceVoidBlock)completion {
    if (!service || service.serviceID.length == 0) {
        if (completion) completion(PPServiceError(400, @"Valid service model with ID is required."));
        return;
    }

    NSString *activeUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    FIRCollectionReference *services = [self col];
    if (activeUID.length == 0 || [PPProSessionCoordinator.shared isSuspendedOrLocked] || !services) {
        if (completion) completion(PPServiceError(401, @"An active provider session is required to update a service."));
        return;
    }
    if (service.serviceOwnerID.length == 0 || ![service.serviceOwnerID isEqualToString:activeUID]) {
        if (completion) completion(PPServiceError(403, @"This service is not owned by the active provider account."));
        return;
    }

    // Only write provider-controlled fields (never overwrites admin/subscription fields)
    NSMutableDictionary *data = [[service providerToDictionary] mutableCopy];

    [self writeOffer:service fields:data document:[services documentWithPath:service.serviceID]
            creating:NO image:image completion:completion];
}

// Both editor paths wait for the selected photo, then re-check the same session.
// Keep the confirmed model in sync for callers that don't have a live listener.
- (void)writeOffer:(PPServiceModel *)service fields:(NSMutableDictionary *)data
          document:(FIRDocumentReference *)document creating:(BOOL)creating
             image:(UIImage *)image completion:(PPServiceVoidBlock)completion {
    PPProSessionCoordinator *session = PPProSessionCoordinator.shared;
    NSUInteger generation = session.sessionGeneration;
    NSString *owner = service.serviceOwnerID;
    BOOL requiresPhoto = image != nil;
    BOOL (^isCurrent)(void) = ^BOOL{
        return session.sessionGeneration == generation && !session.isSuspendedOrLocked &&
            !session.isTransitionInProgress && [session.activeUID isEqualToString:owner];
    };
    void (^write)(NSString *) = ^(NSString *url) {
        if (!isCurrent()) {
            if (completion) completion(PPServiceError(403, kLang(@"svc_signin")));
            return;
        }
        if (requiresPhoto && !url.length) {
            if (completion) completion(PPServiceError(422, kLang(@"pro_services_photo_error")));
            return;
        }
        if (url.length) data[@"imageURL"] = url;
        PPServiceVoidBlock finished = ^(NSError *error) {
            if (!isCurrent()) {
                if (completion) completion(PPServiceError(403, kLang(@"svc_signin")));
                return;
            }
            if (!error) {
                if (url.length) service.imageURL = url;
                service.updatedAt = data[@"updatedAt"];
            }
            if (completion) completion(error);
        };
        if (creating) [document setData:data completion:finished];
        else [document updateData:data completion:finished];
    };
    if (image && isCurrent()) [self uploadImage:image serviceID:document.documentID completion:write];
    else write(@"");
}

- (void)toggleAvailability:(BOOL)available forServiceID:(NSString *)serviceID completion:(PPServiceVoidBlock)completion {
    if (serviceID.length == 0) {
        if (completion) completion(PPServiceError(400, @"Service ID is missing."));
        return;
    }
    NSString *activeUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    FIRCollectionReference *services = [self col];
    if (activeUID.length == 0 || [PPProSessionCoordinator.shared isSuspendedOrLocked] || !services) {
        if (completion) completion(PPServiceError(401, @"An active provider session is required."));
        return;
    }
    FIRDocumentReference *docRef = [services documentWithPath:serviceID];
    [docRef getDocumentWithCompletion:^(FIRDocumentSnapshot * _Nullable snap, NSError * _Nullable error) {
        if (error) { if (completion) completion(error); return; }
        if (!snap.exists) { if (completion) completion(PPServiceError(404, @"Service not found.")); return; }
        PPServiceModel *existing = [self _mapDoc:snap];
        if (![existing.serviceOwnerID isEqualToString:activeUID]) {
            if (completion) completion(PPServiceError(403, @"This service is not owned by the active provider account."));
            return;
        }
        [docRef updateData:@{
            @"isAvailable": @(available),
            @"updatedAt": [FIRTimestamp timestamp]
        } completion:completion];
    }];
}

- (void)deleteService:(PPServiceModel *)service completion:(PPServiceVoidBlock)completion {
    if (!service || service.serviceID.length == 0) {
        if (completion) completion(PPServiceError(400, @"Service ID is required for deletion."));
        return;
    }
    NSString *activeUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    FIRCollectionReference *services = [self col];
    if (activeUID.length == 0 || [PPProSessionCoordinator.shared isSuspendedOrLocked] || !services) {
        if (completion) completion(PPServiceError(401, @"An active provider session is required."));
        return;
    }
    if (service.serviceOwnerID.length > 0 && ![service.serviceOwnerID isEqualToString:activeUID]) {
        if (completion) completion(PPServiceError(403, @"This service is not owned by the active provider account."));
        return;
    }
    FIRDocumentReference *docRef = [services documentWithPath:service.serviceID];
    [docRef getDocumentWithCompletion:^(FIRDocumentSnapshot * _Nullable snap, NSError * _Nullable error) {
        if (error) { if (completion) completion(error); return; }
        if (!snap.exists) { if (completion) completion(nil); return; }
        PPServiceModel *existing = [self _mapDoc:snap];
        if (![existing.serviceOwnerID isEqualToString:activeUID]) {
            if (completion) completion(PPServiceError(403, @"This service is not owned by the active provider account."));
            return;
        }
        // Align with firestore.rules `serviceOffers` allow delete for owners.
        [docRef deleteDocumentWithCompletion:completion];
    }];
}

#pragma mark - Image Upload

- (void)uploadImage:(UIImage *)image serviceID:(NSString *)serviceID completion:(void (^)(NSString *))completion {
    NSData *imageData = UIImageJPEGRepresentation(image, 0.85);
    if (!imageData) {
        if (completion) completion(@"");
        return;
    }
    FIRStorage *storage = [PPProSessionCoordinator.shared activeStorage];
    if (!storage) {
        if (completion) completion(@"");
        return;
    }
    NSString *path = [NSString stringWithFormat:@"services/%@.jpg", serviceID];
    FIRStorageReference *ref = [[storage reference] child:path];

    NSString *uploadUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    if (uploadUID.length == 0 || [PPProSessionCoordinator.shared isSuspendedOrLocked]) {
        if (completion) completion(@"");
        return;
    }

    // Explicit JPEG contentType for Storage security rules
    FIRStorageMetadata *meta = [[FIRStorageMetadata alloc] init];
    meta.contentType = @"image/jpeg";
    meta.customMetadata = @{
        @"uploaded_by": uploadUID,
        @"entity_type": @"service",
        @"entity_id": serviceID ?: @""
    };

    __block BOOL didComplete = NO;
    __block id suspendObserver = nil;
    FIRStorageUploadTask *task = [ref putData:imageData metadata:meta];
    suspendObserver = [[NSNotificationCenter defaultCenter] addObserverForName:PPProSessionDidSuspendNotification
                                                                        object:nil
                                                                         queue:[NSOperationQueue mainQueue]
                                                                    usingBlock:^(__unused NSNotification *note) {
        [task cancel];
    }];
    void (^finishWithURL)(NSString *) = ^(NSString *urlString) {
        if (didComplete) return;
        didComplete = YES;
        if (suspendObserver) {
            [[NSNotificationCenter defaultCenter] removeObserver:suspendObserver];
            suspendObserver = nil;
        }
        if (completion) completion(urlString ?: @"");
    };
    [task observeStatus:FIRStorageTaskStatusFailure handler:^(FIRStorageTaskSnapshot *snapshot) {
        DLog(@"[PPServiceManager] image upload error: %@", snapshot.error.localizedDescription);
        finishWithURL(@"");
    }];
    [task observeStatus:FIRStorageTaskStatusSuccess handler:^(__unused FIRStorageTaskSnapshot *snapshot) {
        if (![[PPProSessionCoordinator.shared activeUID] isEqualToString:uploadUID] ||
            [PPProSessionCoordinator.shared isSuspendedOrLocked]) {
            finishWithURL(@"");
            return;
        }
        [ref downloadURLWithCompletion:^(NSURL * _Nullable URL, NSError * _Nullable error) {
            (void)error;
            if (![[PPProSessionCoordinator.shared activeUID] isEqualToString:uploadUID] ||
                [PPProSessionCoordinator.shared isSuspendedOrLocked]) {
                finishWithURL(@"");
                return;
            }
            finishWithURL(URL.absoluteString ?: @"");
        }];
    }];
}

#pragma mark - BOOKINGS & PIPELINE (Provider-Scoped)

static NSString * const kBookingsStoragePrefix = @"pp_provider_service_bookings_v1_";

- (nullable NSString *)_bookingsStorageKeyForOwner:(NSString *)ownerID {
    NSString *trimmed = [ownerID stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) return nil;
    return [NSString stringWithFormat:@"%@%@", kBookingsStoragePrefix, trimmed];
}

- (NSArray<PPServiceBookingItem *> *)_loadCachedBookingsForOwner:(NSString *)ownerID {
    if ([PPProSessionCoordinator.shared isSuspendedOrLocked]) return @[];
    NSString *key = [self _bookingsStorageKeyForOwner:ownerID];
    if (key.length == 0) return @[];
    NSArray *raw = [[NSUserDefaults standardUserDefaults] objectForKey:key];
    if ([raw isKindOfClass:[NSArray class]] && raw.count > 0) {
        NSMutableArray<PPServiceBookingItem *> *items = [NSMutableArray arrayWithCapacity:raw.count];
        for (NSDictionary *d in raw) {
            if ([d isKindOfClass:[NSDictionary class]]) {
                PPServiceBookingItem *item = [PPServiceBookingItem fromDictionary:d withID:d[@"requestID"]];
                if (item.serviceOwnerID.length == 0 || [item.serviceOwnerID isEqualToString:ownerID]) {
                    [items addObject:item];
                }
            }
        }
        return [items copy];
    }
    return @[];
}

- (void)_saveBookingsToCache:(NSArray<PPServiceBookingItem *> *)bookings forOwner:(NSString *)ownerID {
    if ([PPProSessionCoordinator.shared isSuspendedOrLocked]) return;
    NSString *key = [self _bookingsStorageKeyForOwner:ownerID];
    if (key.length == 0) return;
    NSMutableArray *raw = [NSMutableArray arrayWithCapacity:bookings.count];
    for (PPServiceBookingItem *item in bookings) {
        [raw addObject:[item toDictionary]];
    }
    [[NSUserDefaults standardUserDefaults] setObject:[raw copy] forKey:key];
}

// The legacy local archive is deliberately isolated. Never promote cached
// changes to remote commands or replace historical quotes with catalog data.
- (nullable PPServiceBookingItem *)providerBookingFromSnapshot:(FIRDocumentSnapshot *)doc owner:(NSString *)ownerID {
    NSDictionary *d = doc.data;
    if (![d[@"providerUid"] isEqual:ownerID] || ![d[@"revision"] isKindOfClass:NSNumber.class]) return nil;
    NSString *(^string)(NSString *) = ^NSString *(NSString *key) {
        return [d[key] isKindOfClass:NSString.class] ? d[key] : @"";
    };
    PPServiceBookingItem *item = [PPServiceBookingItem new];
    item.requestID = doc.documentID;
    item.revision = [d[@"revision"] integerValue];
    item.serviceOwnerID = ownerID;
    item.serviceID = string(@"serviceId");
    item.serviceTitle = string(@"serviceTitle");
    item.customerID = string(@"customerUid");
    item.customerName = string(@"customerName");
    item.customerPhone = @"";
    item.petName = string(@"petName");
    item.petNotes = string(@"notes");
    item.inclusionsText = string(@"resolutionNote");
    if (!item.inclusionsText.length) item.inclusionsText = string(@"disputeReason");
    if (!item.inclusionsText.length) item.inclusionsText = string(@"statusReason");
    item.locationText = string(@"locationText");
    item.petBreed = item.petPhotoURL = item.petAge = @"";
    item.price = [d[@"quotedPrice"] isKindOfClass:NSNumber.class] ? [d[@"quotedPrice"] doubleValue] : 0;
    item.currency = string(@"currency").length ? string(@"currency") : @"QAR";
    item.bookingDateText = @"";
    if ([d[@"preferredDateMs"] isKindOfClass:NSNumber.class]) {
        item.bookingDate = [NSDate dateWithTimeIntervalSince1970:[d[@"preferredDateMs"] doubleValue] / 1000.0];
        item.bookingDateText = [NSDateFormatter localizedStringFromDate:item.bookingDate
            dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterShortStyle];
    }
    if ([d[@"createdAt"] isKindOfClass:FIRTimestamp.class]) item.createdAt = [d[@"createdAt"] dateValue];
    if ([d[@"updatedAt"] isKindOfClass:FIRTimestamp.class]) item.updatedAt = [d[@"updatedAt"] dateValue];
    NSString *status = string(@"status");
    // Only the legacy view adapter uses these aliases.
    item.status = @{@"requested":@"new", @"accepted":@"scheduled"}[status] ?: status;
    return item;
}

- (void)checkBooking:(NSString *)requestID owner:(NSString *)owner
          completion:(void(^ NS_SWIFT_UI_ACTOR)(PPServiceBookingItem * _Nullable, NSError * _Nullable))completion {
    if (!completion) return;
    PPProSessionCoordinator *session = PPProSessionCoordinator.shared;
    NSUInteger generation = session.sessionGeneration;
    FIRFirestore *db = self.db;
    if (!db || !owner.length || !requestID.length || [requestID containsString:@"/"] ||
        session.isSuspendedOrLocked || session.isTransitionInProgress || ![owner isEqualToString:session.activeUID]) {
        PPServiceRunOnMain(^{
            completion(nil, PPServiceError(403, kLang(@"svc_signin")));
        });
        return;
    }
    FIRDocumentReference *request = [[db collectionWithPath:@"serviceRequests"] documentWithPath:requestID];
    [request getDocumentWithSource:FIRFirestoreSourceServer completion:^(FIRDocumentSnapshot *snap, NSError *error) {
        // Recheck the session after any queue hop and create the mutable booking on main.
        PPServiceRunOnMain(^{
            if (generation != session.sessionGeneration || session.isTransitionInProgress ||
                session.isSuspendedOrLocked || ![owner isEqualToString:session.activeUID]) {
                completion(nil, PPServiceError(403, kLang(@"svc_signin")));
                return;
            }
            PPServiceBookingItem *item = nil;
            if (!error && snap.exists && !snap.metadata.isFromCache && !snap.metadata.hasPendingWrites &&
                [snap.documentID isEqualToString:requestID]) {
                item = [self providerBookingFromSnapshot:snap owner:owner];
            }
            if (!item || item.revision < 1 || !item.status.length) {
                completion(nil, error ?: PPServiceError(409, kLang(@"svc_unavailable")));
                return;
            }
            completion(item, nil);
        });
    }];
}

- (id<FIRListenerRegistration>)observeBookingsForOwnerID:(NSString *)ownerID onChange:(PPBookingArrayBlock)onChange {
    FIRFirestore *db = self.db;
    PPProSessionCoordinator *session = PPProSessionCoordinator.shared;
    NSUInteger generation = session.sessionGeneration;
    if (!db || !ownerID.length || session.isTransitionInProgress || session.isSuspendedOrLocked ||
        ![ownerID isEqualToString:session.activeUID]) {
        if (onChange) onChange(nil, PPServiceError(403, kLang(@"svc_signin")));
        return nil;
    }
    FIRQuery *query = [[[db collectionWithPath:@"serviceRequests"] queryWhereField:@"providerUid" isEqualTo:ownerID]
                       queryOrderedByField:@"updatedAt" descending:YES];
    return [query addSnapshotListener:^(FIRQuerySnapshot *snap, NSError *error) {
        if (!onChange) return;
        if (generation != session.sessionGeneration || session.isTransitionInProgress ||
            ![ownerID isEqualToString:session.activeUID] ||
            [PPProSessionCoordinator.shared isSuspendedOrLocked]) {
            onChange(nil, PPServiceError(403, kLang(@"svc_unavailable")));
            return;
        }
        if (error || !snap) {
            onChange(nil, error ?: PPServiceError(503, kLang(@"svc_unavailable")));
            return;
        }
        NSMutableArray *items = [NSMutableArray array];
        for (FIRDocumentSnapshot *doc in snap.documents) {
            PPServiceBookingItem *item = [self providerBookingFromSnapshot:doc owner:ownerID];
            if (item) [items addObject:item];
        }
        onChange([items copy], nil);
    }];
}

- (void)transitionBooking:(NSString *)requestID owner:(NSString *)owner
                operation:(NSString *)operation revision:(NSInteger)revision reason:(NSString *)reason
               completion:(void(^ NS_SWIFT_UI_ACTOR)(NSError * _Nullable))completion {
    void (^deliver)(NSError * _Nullable) = ^(NSError * _Nullable err) {
        if (!completion) return;
        PPServiceRunOnMain(^{
            completion(err);
        });
    };
    PPProSessionCoordinator *session = PPProSessionCoordinator.shared;
    NSUInteger generation = session.sessionGeneration;
    FIRFunctions *functions = [session activeFunctions];
    if (!functions || session.isTransitionInProgress || !owner.length || ![owner isEqualToString:[PPProSessionCoordinator.shared activeUID]] ||
        [PPProSessionCoordinator.shared isSuspendedOrLocked] || revision < 1 || !requestID.length) {
        deliver(PPServiceError(403, kLang(@"svc_signin")));
        return;
    }
    NSArray *identity = @[owner, requestID, operation, @(revision), reason ?: @""];
    NSData *bytes = [NSJSONSerialization dataWithJSONObject:identity options:0 error:nil];
    if (!bytes) { deliver(PPServiceError(400, kLang(@"svc_failed"))); return; }
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(bytes.bytes, (CC_LONG)bytes.length, digest);
    NSMutableString *key = [NSMutableString string];
    for (NSUInteger i = 0; i < sizeof(digest); i++) [key appendFormat:@"%02x", digest[i]];
    NSDictionary *envelope = @{@"requestId":requestID, @"operation":operation, @"expectedRevision":@(revision),
        @"commandID":key, @"payload":@{@"reason":reason ?: @""}};
    [[functions HTTPSCallableWithName:@"serviceRequestCommand"] callWithObject:envelope completion:^(FIRHTTPSCallableResult *result, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSDictionary *data = [result.data isKindOfClass:NSDictionary.class] ? result.data : nil;
            BOOL confirmed = !error && session.sessionGeneration == generation && !session.isTransitionInProgress &&
                !session.isSuspendedOrLocked && [owner isEqualToString:[PPProSessionCoordinator.shared activeUID]] &&
                [data[@"ok"] isEqual:@YES] && [data[@"requestId"] isEqual:requestID] &&
                [data[@"revision"] isEqual:@(revision + 1)];
            deliver(confirmed ? nil : PPServiceError(409, kLang(error.code == 10 ? @"svc_stale" : @"svc_failed")));
        });
    }];
}

- (void)saveBooking:(PPServiceBookingItem *)booking completion:(PPServiceVoidBlock)completion {
    if (!booking || booking.requestID.length == 0) {
        if (completion) completion(PPServiceError(400, @"Booking request is required."));
        return;
    }

    NSString *ownerID = booking.serviceOwnerID.length > 0 ? booking.serviceOwnerID : ([PPProSessionCoordinator.shared activeUID] ?: @"");
    NSMutableArray<PPServiceBookingItem *> *items = [[self _loadCachedBookingsForOwner:ownerID] mutableCopy];
    NSInteger idx = NSNotFound;
    for (NSInteger i = 0; i < items.count; i++) {
        if ([items[i].requestID isEqualToString:booking.requestID]) {
            idx = i;
            break;
        }
    }

    booking.updatedAt = [NSDate date];
    if (idx != NSNotFound) {
        items[idx] = booking;
    } else {
        [items insertObject:booking atIndex:0];
    }

    [self _saveBookingsToCache:[items copy] forOwner:ownerID];
    if (completion) completion(nil);
}

@end
