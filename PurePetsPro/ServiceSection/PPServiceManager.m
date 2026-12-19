//
//  PPServiceManager.m
//  PurePetsPro
//
//  Provider-scoped service operations against "serviceOffers" Firestore collection.
//

#import "PPServiceManager.h"
#import "PPServiceModel.h"
#import "PPFirebaseCompat.h"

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

- (void)fetchServiceByID:(NSString *)serviceID completion:(void (^)(PPServiceModel * _Nullable, NSError * _Nullable))completion {
    if (serviceID.length == 0) {
        if (completion) completion(nil, PPServiceError(400, @"Service ID is required."));
        return;
    }
    NSString *activeUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    FIRCollectionReference *services = [self col];
    if (activeUID.length == 0 || [PPProSessionCoordinator.shared isSuspendedOrLocked] || !services) {
        if (completion) completion(nil, PPServiceError(401, @"An active provider session is required."));
        return;
    }
    [[services documentWithPath:serviceID] getDocumentWithCompletion:^(FIRDocumentSnapshot * _Nullable snap, NSError * _Nullable error) {
        if (!completion) return;
        if (error) { completion(nil, error); return; }
        if (!snap.exists || [snap.data[@"isDeleted"] isEqual:@YES]) { completion(nil, PPServiceError(404, @"Service not found.")); return; }
        PPServiceModel *model = [self _mapDoc:snap];
        if (![model.serviceOwnerID isEqualToString:activeUID]) {
            completion(nil, PPServiceError(403, @"This service is not owned by the active provider account."));
            return;
        }
        completion(model, nil);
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

    void (^saveBlock)(NSString *) = ^(NSString *logoURL) {
        if (logoURL.length) data[@"imageURL"] = logoURL;
        [[services documentWithPath:docID] setData:data completion:completion];
    };

    if (image) {
        [self uploadImage:image serviceID:docID completion:saveBlock];
    } else {
        saveBlock(@"");
    }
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

    void (^updateBlock)(NSString *) = ^(NSString *logoURL) {
        if (logoURL.length) data[@"imageURL"] = logoURL;
        [[services documentWithPath:service.serviceID] updateData:data completion:completion];
    };

    if (image) {
        [self uploadImage:image serviceID:service.serviceID completion:updateBlock];
    } else {
        updateBlock(@"");
    }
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

- (id<FIRListenerRegistration>)observeBookingsForOwnerID:(NSString *)ownerID onChange:(PPBookingArrayBlock)onChange {
    if (!onChange) return nil;

    // Immediately emit cached/persisted items
    NSArray<PPServiceBookingItem *> *cached = [self _loadCachedBookingsForOwner:ownerID];
    dispatch_async(dispatch_get_main_queue(), ^{
        onChange(cached, nil);
    });

    // Also observe serviceOffers for this owner to ensure service titles and active pricing stay synced
    FIRQuery *servicesQ = [[self col] queryWhereField:@"serviceOwnerID" isEqualTo:ownerID ?: @""];
    return [servicesQ addSnapshotListener:^(FIRQuerySnapshot * _Nullable snap, NSError * _Nullable error) {
        // Read fresh cached bookings
        NSArray<PPServiceBookingItem *> *current = [self _loadCachedBookingsForOwner:ownerID];
        if (snap.documents.count > 0 && current.count > 0) {
            NSMutableDictionary *mMap = [NSMutableDictionary dictionary];
            for (FIRDocumentSnapshot *d in snap.documents) {
                PPServiceModel *sm = [self _mapDoc:d];
                if (sm.serviceID.length > 0) {
                    mMap[sm.serviceID] = sm;
                }
            }
            NSDictionary<NSString *, PPServiceModel *> *serviceMap = [mMap copy];

            BOOL modified = NO;
            for (PPServiceBookingItem *b in current) {
                if (b.serviceID.length > 0 && serviceMap[b.serviceID]) {
                    PPServiceModel *sm = serviceMap[b.serviceID];
                    if (![b.serviceTitle isEqualToString:sm.title] && sm.title.length > 0) {
                        b.serviceTitle = sm.title;
                        modified = YES;
                    }
                }
            }
            if (modified) {
                [self _saveBookingsToCache:current forOwner:ownerID];
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            onChange(current, nil);
        });
    }];
}

- (void)updateBookingStatus:(NSString *)requestID status:(NSString *)status completion:(PPServiceVoidBlock)completion {
    if (requestID.length == 0 || status.length == 0) {
        if (completion) completion(PPServiceError(400, @"Request ID and status are required."));
        return;
    }

    NSString *ownerID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    NSArray<PPServiceBookingItem *> *items = [self _loadCachedBookingsForOwner:ownerID];
    BOOL found = NO;
    for (PPServiceBookingItem *item in items) {
        if ([item.requestID isEqualToString:requestID]) {
            item.status = status;
            item.updatedAt = [NSDate date];
            found = YES;
            break;
        }
    }

    if (found) {
        [self _saveBookingsToCache:items forOwner:ownerID];
        if (completion) completion(nil);
    } else {
        if (completion) completion(PPServiceError(404, @"Booking request not found."));
    }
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
