#import "PPProviderMarketplaceManager.h"
#import "PPProviderMarketItem.h"
#import "PPFirebaseCompat.h"

static NSString * const PPMarketplaceErrorRecoverableUnavailableKey = @"PPMarketplaceErrorRecoverableUnavailable";

static NSString *PPMarketplaceMessageFromDetails(id details) {
    if ([details isKindOfClass:NSString.class]) {
        return PPSafeString(details);
    }
    if (![details isKindOfClass:NSDictionary.class]) {
        return @"";
    }
    NSDictionary *dictionary = (NSDictionary *)details;
    NSArray *candidateKeys = @[@"message", @"errorMessage", @"description", NSLocalizedDescriptionKey];
    for (NSString *key in candidateKeys) {
        NSString *value = PPSafeString(dictionary[key]);
        if (value.length > 0) {
            return value;
        }
    }
    id nested = dictionary[@"details"] ?: dictionary[@"error"];
    NSString *nestedMessage = PPMarketplaceMessageFromDetails(nested);
    return nestedMessage ?: @"";
}

static BOOL PPMarketplaceErrorLooksUnavailable(NSError *error, NSString *message) {
    NSString *lowercaseMessage = PPSafeString(message).lowercaseString;
    NSString *lowercaseLocalized = PPSafeString(error.localizedDescription).lowercaseString;
    if ([lowercaseMessage isEqualToString:@"not found"] ||
        [lowercaseMessage isEqualToString:@"not found."] ||
        [lowercaseLocalized isEqualToString:@"not found"] ||
        [lowercaseLocalized isEqualToString:@"not found."] ||
        [lowercaseMessage containsString:@"not_found"] ||
        [lowercaseLocalized containsString:@"not_found"] ||
        [lowercaseMessage containsString:@"not found"] ||
        [lowercaseLocalized containsString:@"not found"] ||
        [lowercaseMessage containsString:@"function"] && [lowercaseMessage containsString:@"not found"] ||
        [lowercaseLocalized containsString:@"function"] && [lowercaseLocalized containsString:@"not found"]) {
        return YES;
    }
    return [lowercaseMessage isEqualToString:@"user not found."] ||
           [lowercaseLocalized isEqualToString:@"user not found."];
}

// Callable data can include NSNull or unexpected types. Never message a raw field.
static BOOL PPMarketplaceBranchCoordinate(id value, double limit, double *output) {
    double number = 0;
    if ([value isKindOfClass:NSNumber.class]) {
        number = [value doubleValue];
    } else if ([value isKindOfClass:NSString.class]) {
        NSScanner *scanner = [NSScanner scannerWithString:value];
        if (![scanner scanDouble:&number] || !scanner.isAtEnd) return NO;
    } else {
        return NO;
    }
    if (!isfinite(number) || fabs(number) > limit) return NO;
    *output = number;
    return YES;
}

static BOOL PPMarketplaceBranchFlag(id value, BOOL missingDefault) {
    if (value == nil) return missingDefault;
    if ([value isKindOfClass:NSNumber.class]) return [value boolValue];
    if ([value isKindOfClass:NSString.class]) {
        NSString *normalized = [[value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString];
        return [@[@"true", @"yes", @"1"] containsObject:normalized];
    }
    return NO;
}

@implementation PPMarketplaceBranch

+ (instancetype)branchFromDictionary:(NSDictionary *)dictionary {
    PPMarketplaceBranch *branch = [[self alloc] init];
    NSDictionary *name = [dictionary[@"name"] isKindOfClass:NSDictionary.class] ? dictionary[@"name"] : @{};
    branch.branchID = PPSafeString(dictionary[@"id"]);
    branch.code = PPSafeString(dictionary[@"code"]);
    branch.nameAr = PPSafeString(name[@"ar"]);
    branch.nameEn = PPSafeString(name[@"en"]);
    branch.address = PPSafeString(dictionary[@"address"]);
    branch.phone = PPSafeString(dictionary[@"phone"]);

    // Coordinates & Pickup Telemetry
    double lat = 0.0;
    double lng = 0.0;
    BOOL hasCoords = NO;
    hasCoords = PPMarketplaceBranchCoordinate(dictionary[@"latitude"], 90, &lat) &&
                PPMarketplaceBranchCoordinate(dictionary[@"longitude"], 180, &lng);
    if (!hasCoords) {
        hasCoords = PPMarketplaceBranchCoordinate(dictionary[@"lat"], 90, &lat) &&
                    PPMarketplaceBranchCoordinate(dictionary[@"lng"], 180, &lng);
    }
    NSString *locPoints = PPSafeString(dictionary[@"locationPoints"]);
    if (!hasCoords && locPoints.length > 0) {
        NSArray *parts = [locPoints componentsSeparatedByString:@","];
        if (parts.count == 2) {
            hasCoords = PPMarketplaceBranchCoordinate(parts[0], 90, &lat) &&
                        PPMarketplaceBranchCoordinate(parts[1], 180, &lng);
        }
    }
    hasCoords = hasCoords && (fabs(lat) > 0.0001 || fabs(lng) > 0.0001);
    if (!hasCoords) { lat = 0; lng = 0; }
    branch.latitude = lat;
    branch.longitude = lng;
    branch.hasCoordinates = hasCoords;
    branch.locationPoints = hasCoords ? [NSString stringWithFormat:@"%f,%f", lat, lng] : nil;

    branch.stockMode = PPSafeString(dictionary[@"stockMode"]);
    branch.operatingHours = PPSafeString(dictionary[@"operatingHours"]);
    branch.crNumber = PPSafeString(dictionary[@"crNumber"]);
    branch.taxNumber = PPSafeString(dictionary[@"taxNumber"]);

    branch.active = PPMarketplaceBranchFlag(dictionary[@"isActive"], YES);
    branch.defaultBranch = PPMarketplaceBranchFlag(dictionary[@"isDefault"], NO);
    return branch;
}

- (NSString *)displayName {
    NSString *localized = Language.isRTL ? self.nameAr : self.nameEn;
    NSString *fallback = Language.isRTL ? self.nameEn : self.nameAr;
    if (localized.length > 0) return localized;
    if (fallback.length > 0) return fallback;
    return self.code.length > 0 ? self.code : (self.branchID ?: @"");
}

- (NSDictionary *)pickupAddressPayload {
    NSMutableDictionary *payload = [@{
        @"branchId": self.branchID ?: @"",
        @"branchCode": self.code ?: @"",
        @"branchName": @{@"ar": self.nameAr ?: @"", @"en": self.nameEn ?: @""},
        @"displayName": self.address ?: @"",
        @"address": self.address ?: @"",
        @"phone": self.phone ?: @"",
    } mutableCopy];
    if (self.hasCoordinates) {
        payload[@"latitude"] = @(self.latitude);
        payload[@"longitude"] = @(self.longitude);
        payload[@"locationPoints"] = self.locationPoints ?: [NSString stringWithFormat:@"%f,%f", self.latitude, self.longitude];
    }
    return [payload copy];
}

@end

@implementation PPProviderMarketplaceManager

+ (instancetype)sharedManager {
    static PPProviderMarketplaceManager *shared = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ shared = [[PPProviderMarketplaceManager alloc] initPrivate]; });
    return shared;
}

- (instancetype)initPrivate {
    if (self = [super init]) { }
    return self;
}

- (void)callFunction:(NSString *)name payload:(NSDictionary *)payload completion:(void (^)(BOOL, NSString *, NSError *))completion {
    // Never log private inventory payloads.
    PPProSessionCoordinator *session = PPProSessionCoordinator.shared;
    NSString *uid = [session.activeUID copy];
    NSUInteger generation = session.sessionGeneration;
    FIRFunctions *functions = [session activeFunctions];
    if (!functions || !uid.length || session.isTransitionInProgress || session.isSuspendedOrLocked) {
        NSError *err = [NSError errorWithDomain:@"PurePetsPro.Marketplace" code:401 userInfo:@{NSLocalizedDescriptionKey: kLang(@"DeliveryCompany_Error_Unauthenticated")}];
        if (completion) completion(NO, err.localizedDescription, err);
        return;
    }
    FIRHTTPSCallable *callable = [functions HTTPSCallableWithName:name];
    callable.timeoutInterval = 30.0;
    [callable callWithObject:payload completion:^(FIRHTTPSCallableResult *result, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != session.sessionGeneration || ![session.activeUID isEqualToString:uid] ||
                session.isTransitionInProgress || session.isSuspendedOrLocked) return;
            if (error) { NSLog(@"[MarketPM] callFunction %@ error: %@", name, error); NSString *msg = error.localizedDescription; NSDictionary *details = error.userInfo[@"details"]; if ([details isKindOfClass:[NSDictionary class]] && details[@"message"]) msg = details[@"message"]; if (completion) completion(NO, msg, error); return; }
            NSDictionary *data = [result.data isKindOfClass:NSDictionary.class] ? result.data : @{};
            if (![data[@"ok"] isEqual:@YES]) {
                NSError *failure = [NSError errorWithDomain:@"PurePetsPro.Marketplace" code:502 userInfo:@{NSLocalizedDescriptionKey:kLang(@"Market_LoadError")}];
                if (completion) completion(NO, failure.localizedDescription, failure);
                return;
            }
            if (completion) completion(YES, nil, nil);
        });
    }];
}

- (void)callFunctionResult:(NSString *)name
                   payload:(NSDictionary *)payload
                completion:(void (^)(NSDictionary *result, NSError *error))completion {
    PPProSessionCoordinator *session = PPProSessionCoordinator.shared;
    NSString *uid = [session.activeUID copy];
    NSUInteger generation = session.sessionGeneration;
    FIRFunctions *functions = [session activeFunctions];
    if (!functions || !uid.length || session.isTransitionInProgress || session.isSuspendedOrLocked) {
        NSError *err = [NSError errorWithDomain:@"PurePetsPro.Marketplace" code:401 userInfo:@{NSLocalizedDescriptionKey: kLang(@"DeliveryCompany_Error_Unauthenticated")}];
        if (completion) completion(nil, err);
        return;
    }
    FIRHTTPSCallable *callable = [functions HTTPSCallableWithName:name];
    callable.timeoutInterval = 30.0;
    [callable callWithObject:payload ?: @{} completion:^(FIRHTTPSCallableResult *result, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != session.sessionGeneration || ![session.activeUID isEqualToString:uid] ||
                session.isTransitionInProgress || session.isSuspendedOrLocked) return;
            if (error) {
                NSString *message = error.localizedDescription ?: kLang(@"DeliveryCompany_Error_Generic");
                id details = error.userInfo[@"details"];
                NSString *detailsMessage = PPMarketplaceMessageFromDetails(details);
                if (detailsMessage.length > 0) {
                    message = detailsMessage;
                }
                BOOL recoverableUnavailable = [name isEqualToString:@"providerListMarketplaceBranches"] &&
                                               PPMarketplaceErrorLooksUnavailable(error, message);
                if (recoverableUnavailable) {
                    message = kLang(@"MarketplaceBranches_LoadUnavailableSubtitle");
                }
                NSMutableDictionary *userInfo = [@{
                    NSLocalizedDescriptionKey: message,
                    NSUnderlyingErrorKey: error,
                    PPMarketplaceErrorRecoverableUnavailableKey: @(recoverableUnavailable)
                } mutableCopy];
                NSError *normalized = [NSError errorWithDomain:@"PurePetsPro.MarketplaceBranches"
                                                           code:error.code
                                                       userInfo:userInfo.copy];
                if (completion) completion(nil, normalized);
                return;
            }
            NSDictionary *data = [result.data isKindOfClass:NSDictionary.class] ? result.data : @{};
            if (![data[@"ok"] isEqual:@YES]) {
                if (completion) completion(nil, [NSError errorWithDomain:@"PurePetsPro.Marketplace" code:502 userInfo:@{NSLocalizedDescriptionKey:kLang(@"Market_LoadError")}]);
                return;
            }
            if (completion) completion(data, nil);
        });
    }];
}
          

// Server-authorized paginated operational read; no direct public catalog fallback.
- (void)fetchInventoryForOwnerID:(NSString *)ownerID
                         branchID:(NSString * _Nullable)branchID
                        onChange:(void (^)(NSArray<PPProviderMarketItem *> *, NSError *))onChange {
    PPProSessionCoordinator *session = PPProSessionCoordinator.shared;
    NSString *uid = [ownerID copy];
    NSString *branch = [branchID copy] ?: @"";
    if (!uid.length || ![session.activeUID isEqualToString:uid] ||
        session.isTransitionInProgress || session.isSuspendedOrLocked) {
        if (onChange) onChange(nil, [NSError errorWithDomain:@"PurePetsPro.Inventory" code:401 userInfo:@{NSLocalizedDescriptionKey:kLang(@"Market_LoadError")}]);
        return;
    }
    [self fetchInventoryPageForUID:uid branchID:branch generation:session.sessionGeneration cursor:nil page:0
        records:[NSMutableDictionary dictionary] onChange:onChange];
}

- (void)fetchInventoryPageForUID:(NSString *)uid branchID:(NSString *)branchID generation:(NSUInteger)generation cursor:(NSString *)cursor
                            page:(NSUInteger)page records:(NSMutableDictionary<NSString *,PPProviderMarketItem *> *)records
                        onChange:(void (^)(NSArray<PPProviderMarketItem *> *, NSError *))onChange {
    PPProSessionCoordinator *session = PPProSessionCoordinator.shared;
    if (generation != session.sessionGeneration || ![session.activeUID isEqualToString:uid] ||
        session.isTransitionInProgress || session.isSuspendedOrLocked) return;
    NSMutableDictionary *payload = [@{@"pageSize":@100} mutableCopy];
    if (branchID.length) payload[@"branchId"] = branchID;
    if (cursor.length) payload[@"cursor"] = cursor;
    [self callFunctionResult:@"providerListInventoryV1" payload:payload completion:^(NSDictionary *result, NSError *error) {
        if (generation != session.sessionGeneration || ![session.activeUID isEqualToString:uid] ||
            session.isTransitionInProgress || session.isSuspendedOrLocked) return;
        void (^fail)(void) = ^{
            if (onChange) onChange(nil, error ?: [NSError errorWithDomain:@"PurePetsPro.Inventory" code:502 userInfo:@{NSLocalizedDescriptionKey:kLang(@"Market_LoadError")}]);
        };
        if (error || ![result[@"schemaVersion"] isEqual:@1] || ![result[@"items"] isKindOfClass:NSArray.class]) { fail(); return; }
        for (id raw in result[@"items"]) {
            if (![raw isKindOfClass:NSDictionary.class]) { fail(); return; }
            NSMutableDictionary *data = [raw mutableCopy];
            NSString *itemID = PPSafeString(data[@"itemID"]);
            NSInteger kind = [PPSafeNumber(data[@"accessKindType"]) integerValue];
            if (!itemID.length || ![PPSafeString(data[@"ownerID"]) isEqualToString:uid] ||
                (kind != 1 && kind != 2 && kind != 4)) { fail(); return; }
            for (NSString *key in @[@"createdAt",@"updatedAt"]) {
                id millis = data[[key stringByAppendingString:@"Millis"]];
                if ([millis isKindOfClass:NSNumber.class]) data[key] = [NSDate dateWithTimeIntervalSince1970:[millis doubleValue]/1000.0];
            }
            records[itemID] = [PPProviderMarketItem fromDictionary:data itemID:itemID];
        }
        id next = result[@"nextCursor"];
        if ([next isKindOfClass:NSString.class] && [next length]) {
            if ([next isEqual:cursor] || page >= 249) { fail(); return; }
            [self fetchInventoryPageForUID:uid branchID:branchID generation:generation cursor:next page:page+1 records:records onChange:onChange];
            return;
        }
        if (next && next != NSNull.null) { fail(); return; }
        NSArray *items = [records.allValues sortedArrayUsingComparator:^NSComparisonResult(PPProviderMarketItem *a, PPProviderMarketItem *b) {
            return [(b.updatedAt ?: NSDate.distantPast) compare:(a.updatedAt ?: NSDate.distantPast)];
        }];
        if (onChange) onChange(items,nil);
    }];
}

- (void)createMarketItem:(NSDictionary *)fields completion:(void (^)(BOOL, NSString *, NSString *, NSError *))completion {
    [self callFunctionResult:@"providerCreateMarketItem" payload:fields completion:^(NSDictionary *result, NSError *err) {
        if (err) {
            if (completion) completion(NO, nil, err.localizedDescription, err);
            return;
        }
        BOOL ok = result[@"ok"] ? [result[@"ok"] boolValue] : YES;
        NSString *itemID = [result[@"itemID"] isKindOfClass:NSString.class] ? result[@"itemID"] : nil;
        NSString *msg = [result[@"message"] isKindOfClass:NSString.class] ? result[@"message"] : nil;
        if (completion) completion(ok, itemID, msg, nil);
    }];
}

- (void)updateMarketItem:(NSString *)itemID fields:(NSDictionary *)fields completion:(void (^)(BOOL, NSString *, NSError *))completion {
    NSMutableDictionary *p = [NSMutableDictionary dictionaryWithDictionary:fields];
    [p removeObjectForKey:@"accessKindType"];
    p[@"itemID"] = itemID ?: @"";
    [self callFunction:@"providerUpdateMarketItem" payload:p completion:completion];
}

- (void)updateMarketStock:(NSString *)itemID
                  quantity:(NSInteger)quantity
           expectedRevision:(NSInteger)expectedRevision
                 commandID:(NSString *)commandID
                completion:(void (^)(BOOL, NSString *, NSError *))completion {
    NSDictionary *payload = @{
        @"itemID": itemID ?: @"",
        @"quantity": @(quantity),
        @"expectedRevision": @(MAX(0, expectedRevision)),
        @"commandId": commandID.length ? commandID : NSUUID.UUID.UUIDString,
    };
    [self callFunction:@"providerUpdateMarketStock" payload:payload completion:completion];
}

- (void)updateMarketOffer:(NSString *)itemID discountPercent:(double)dp discountAmount:(double)da hasOffer:(BOOL)ho completion:(void (^)(BOOL, NSString *, NSError *))completion {
    [self callFunction:@"providerUpdateMarketOffer" payload:@{@"itemID": itemID ?: @"", @"discountPercent": @(dp), @"discountAmount": @(da), @"hasOffer": @(ho)} completion:completion];
}

- (void)archiveMarketItemWithID:(NSString *)itemID completion:(void (^)(BOOL, NSString *, NSError *))completion {
    [self callFunction:@"providerArchiveMarketItem" payload:@{@"itemID": itemID ?: @""} completion:completion];
}

- (void)publishMarketItemWithID:(NSString *)itemID completion:(void (^)(BOOL, NSString *, NSError *))completion {
    [self callFunction:@"providerPublishMarketItem" payload:@{@"itemID": itemID ?: @""} completion:completion];
}

- (void)listMarketplaceBranchesWithCompletion:(void (^)(NSArray<PPMarketplaceBranch *> *, NSError *))completion {
    [self callFunctionResult:@"providerListMarketplaceBranches" payload:@{} completion:^(NSDictionary *result, NSError *error) {
        if (error) {
            if (completion) completion(nil, error);
            return;
        }
        NSMutableArray<PPMarketplaceBranch *> *branches = [NSMutableArray array];
        NSMutableSet<NSString *> *seen = [NSMutableSet set];
        id raw = result[@"branches"];
        NSError *invalid = [NSError errorWithDomain:@"PurePetsPro.MarketplaceBranches" code:502
                                           userInfo:@{NSLocalizedDescriptionKey: kLang(@"Market_LoadError") ?: @"Invalid branch response"}];
        if (![raw isKindOfClass:NSArray.class]) {
            if (completion) completion(nil, invalid);
            return;
        }
        for (id item in raw) {
            if (![item isKindOfClass:NSDictionary.class]) {
                if (completion) completion(nil, invalid);
                return;
            }
            PPMarketplaceBranch *branch = [PPMarketplaceBranch branchFromDictionary:item];
            if (!branch.branchID.length || [seen containsObject:branch.branchID]) {
                if (completion) completion(nil, invalid);
                return;
            }
            [seen addObject:branch.branchID];
            [branches addObject:branch];
        }
        if (completion) completion(branches.copy, nil);
    }];
}

- (void)saveMarketplaceBranchWithID:(NSString *)branchID
                             nameAr:(NSString *)nameAr
                             nameEn:(NSString *)nameEn
                            address:(NSString *)address
                              phone:(NSString *)phone
                           latitude:(double)latitude
                          longitude:(double)longitude
                     locationPoints:(NSString *)locationPoints
                          stockMode:(NSString *)stockMode
                     operatingHours:(NSString *)operatingHours
                           crNumber:(NSString *)crNumber
                          taxNumber:(NSString *)taxNumber
                          isDefault:(BOOL)isDefault
                         completion:(void (^)(BOOL, NSString *, NSError *))completion {
    NSMutableDictionary *payload = [@{
        @"nameAr": nameAr ?: @"",
        @"nameEn": nameEn ?: @"",
        @"address": address ?: @"",
        @"phone": phone ?: @"",
        @"isDefault": @(isDefault),
    } mutableCopy];
    if (branchID.length > 0) payload[@"branchId"] = branchID;
    if (fabs(latitude) > 0.0001 || fabs(longitude) > 0.0001) {
        payload[@"latitude"] = @(latitude);
        payload[@"longitude"] = @(longitude);
        payload[@"locationPoints"] = locationPoints.length ? locationPoints : [NSString stringWithFormat:@"%f,%f", latitude, longitude];
    }
    if (stockMode.length > 0) payload[@"stockMode"] = stockMode;
    if (operatingHours.length > 0) payload[@"operatingHours"] = operatingHours;
    if (crNumber.length > 0) payload[@"crNumber"] = crNumber;
    if (taxNumber.length > 0) payload[@"taxNumber"] = taxNumber;

    [self callFunctionResult:@"providerSaveMarketplaceBranch" payload:payload completion:^(NSDictionary *result, NSError *error) {
        if (completion) completion(error == nil, error.localizedDescription, error);
    }];
}

- (void)saveMarketplaceBranchWithID:(NSString *)branchID
                             nameAr:(NSString *)nameAr
                             nameEn:(NSString *)nameEn
                            address:(NSString *)address
                              phone:(NSString *)phone
                          isDefault:(BOOL)isDefault
                         completion:(void (^)(BOOL, NSString *, NSError *))completion {
    [self saveMarketplaceBranchWithID:branchID
                               nameAr:nameAr
                               nameEn:nameEn
                              address:address
                                phone:phone
                             latitude:0.0
                            longitude:0.0
                       locationPoints:nil
                            stockMode:nil
                       operatingHours:nil
                             crNumber:nil
                            taxNumber:nil
                            isDefault:isDefault
                           completion:completion];
}

- (void)setMarketplaceBranchID:(NSString *)branchID
                        active:(BOOL)active
                    completion:(void (^)(BOOL, NSString *, NSError *))completion {
    [self callFunctionResult:@"providerSetMarketplaceBranchActive"
                     payload:@{@"branchId": branchID ?: @"", @"isActive": @(active)}
                  completion:^(NSDictionary *result, NSError *error) {
        if (completion) completion(error == nil, error.localizedDescription, error);
    }];
}

@end
