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

    NSString *rawOwnerType = PPSafeString(dictionary[@"ownerType"]).lowercaseString;
    NSString *rawProviderID = PPSafeString(dictionary[@"providerId"]);
    if (rawProviderID.length == 0) rawProviderID = PPSafeString(dictionary[@"ownerId"]);
    if (rawProviderID.length == 0) rawProviderID = PPSafeString(dictionary[@"ownerID"]);
    NSString *rawBranchScope = PPSafeString(dictionary[@"branchScope"]);
    BOOL isPartner = [rawOwnerType isEqualToString:@"partner"] ||
                     [rawBranchScope isEqualToString:@"marketplace_provider"] ||
                     (rawProviderID.length > 0 &&
                      ![rawProviderID isEqualToString:@"platform"] &&
                      ![rawProviderID isEqualToString:@"PUIDPOFFICILAL20262214"]);
    branch.ownerType = isPartner ? @"partner" : @"platform";
    branch.providerID = rawProviderID.length > 0 ? rawProviderID : (isPartner ? @"" : @"PUIDPOFFICILAL20262214");
    branch.ownerID = branch.providerID;
    branch.branchScope = isPartner ? @"marketplace_provider" : @"platform_official";

    NSString *flatAr = PPSafeString(dictionary[@"nameAr"]);
    NSString *flatEn = PPSafeString(dictionary[@"nameEn"]);
    NSString *plainName = [dictionary[@"name"] isKindOfClass:NSString.class]
        ? PPSafeString(dictionary[@"name"])
        : PPSafeString(dictionary[@"displayName"]);
    branch.nameAr = flatAr.length > 0 ? flatAr : (PPSafeString(name[@"ar"]).length > 0 ? PPSafeString(name[@"ar"]) : plainName);
    branch.nameEn = flatEn.length > 0 ? flatEn : (PPSafeString(name[@"en"]).length > 0 ? PPSafeString(name[@"en"]) : plainName);
    branch.address = PPSafeString(dictionary[@"address"]);
    branch.city = PPSafeString(dictionary[@"city"]);
    branch.zoneNumber = PPSafeString(dictionary[@"zoneNumber"]);
    branch.streetNumber = PPSafeString(dictionary[@"streetNumber"]);
    branch.buildingNumber = PPSafeString(dictionary[@"buildingNumber"]);
    NSString *cc = PPSafeString(dictionary[@"countryCode"]);
    branch.countryCode = cc.length > 0 ? cc : @"QA";
    NSString *tz = PPSafeString(dictionary[@"timezone"]);
    branch.timezone = tz.length > 0 ? tz : @"Asia/Qatar";
    NSString *curr = PPSafeString(dictionary[@"currency"]);
    branch.currency = curr.length > 0 ? curr : @"QAR";
    branch.phone = PPSafeString(dictionary[@"phone"]);
    branch.whatsapp = PPSafeString(dictionary[@"whatsapp"]);
    branch.email = PPSafeString(dictionary[@"email"]);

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
    branch.locationPoints = hasCoords ? [NSString stringWithFormat:@"%.6f,%.6f", lat, lng] : nil;

    NSString *rawStockMode = PPSafeString(dictionary[@"stockMode"]);
    if ([rawStockMode.lowercaseString isEqualToString:@"shared"]) rawStockMode = @"branch";
    else if ([rawStockMode.lowercaseString isEqualToString:@"separate"] ||
             [rawStockMode.lowercaseString isEqualToString:@"per_agent"]) rawStockMode = @"perAgent";
    branch.stockMode = rawStockMode.length > 0 ? rawStockMode : @"branch";
    branch.operatingHours = PPSafeString(dictionary[@"operatingHours"]);
    branch.operatingSchedule = [dictionary[@"operatingSchedule"] isKindOfClass:NSDictionary.class] ? dictionary[@"operatingSchedule"] : nil;
    branch.capabilities = [dictionary[@"capabilities"] isKindOfClass:NSDictionary.class] ? dictionary[@"capabilities"] : nil;
    branch.crNumber = PPSafeString(dictionary[@"crNumber"]);
    branch.taxNumber = PPSafeString(dictionary[@"taxNumber"]);

    branch.active = PPMarketplaceBranchFlag(dictionary[@"isActive"], YES);
    branch.defaultBranch = PPMarketplaceBranchFlag(dictionary[@"isDefault"], NO);
    branch.consumerAppStock = PPMarketplaceBranchFlag(dictionary[@"isConsumerAppStock"], NO);
    branch.deletedBranch = PPMarketplaceBranchFlag(dictionary[@"isDeleted"], NO);
    branch.schemaVersion = [PPSafeNumber(dictionary[@"schemaVersion"]) integerValue] ?: 2;
    branch.revision = [PPSafeNumber(dictionary[@"revision"]) integerValue];
    return branch;
}

- (NSString *)displayName {
    NSString *localized = Language.isRTL ? self.nameAr : self.nameEn;
    NSString *fallback = Language.isRTL ? self.nameEn : self.nameAr;
    if (localized.length > 0) return localized;
    if (fallback.length > 0) return fallback;
    NSString *raw = self.code.length > 0 ? self.code : (self.branchID ?: @"");
    if (!raw.length) return @"";
    if ([raw containsString:@"-"] || [raw containsString:@"_"]) {
        NSCharacterSet *separators = [NSCharacterSet characterSetWithCharactersInString:@"-_"];
        NSArray<NSString *> *parts = [raw componentsSeparatedByCharactersInSet:separators];
        NSMutableArray<NSString *> *words = [NSMutableArray arrayWithCapacity:parts.count];
        for (NSString *part in parts) {
            NSString *trimmed = [part stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (!trimmed.length) continue;
            [words addObject:trimmed.capitalizedString];
        }
        if (words.count > 0) return [words componentsJoinedByString:@" "];
    }
    return raw;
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

@interface PPProviderMarketplaceManager ()
@property (nonatomic, copy) NSString *selectedBranch;
@property (nonatomic, copy) NSString *branchOwner;
@property (nonatomic) NSUInteger branchGeneration;
@end

@implementation PPProviderMarketplaceManager

- (void)setActiveInventoryBranchID:(NSString *)branchID {
    PPProSessionCoordinator *session = PPProSessionCoordinator.shared;
    self.branchOwner = session.activeUID;
    self.branchGeneration = session.sessionGeneration;
    self.selectedBranch = branchID;
    self.activeOfficialBranchID = self.isOfficialSuperAdminSession ? branchID : nil;
}

- (NSString *)activeInventoryBranchID {
    PPProSessionCoordinator *session = PPProSessionCoordinator.shared;
    if (session.isTransitionInProgress || session.isSuspendedOrLocked ||
        self.branchGeneration != session.sessionGeneration || ![self.branchOwner isEqualToString:session.activeUID]) return nil;
    return self.selectedBranch;
}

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
                BOOL recoverableUnavailable = ([name isEqualToString:@"providerListMarketplaceBranches"] ||
                                               [name isEqualToString:@"providerBranchCommand"]) &&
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
          

static NSString * const PPOfficialSuperAdminUID = @"PUIDPOFFICILAL20262214";

- (BOOL)isOfficialSuperAdminSession {
    return [PPProSessionCoordinator.shared.activeUID isEqualToString:PPOfficialSuperAdminUID];
}

- (NSDictionary *)adminSanitizedPayloadFromFields:(NSDictionary *)fields isCreate:(BOOL)isCreate {
    static NSSet<NSString *> *createAllowedKeys = nil;
    static NSSet<NSString *> *updateAllowedKeys = nil;
    static NSISO8601DateFormatter *isoFormatter = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        createAllowedKeys = [NSSet setWithArray:@[
            @"name", @"nameEn", @"desc", @"descEn", @"sku", @"barcode", @"quantity",
            @"product_type", @"productType", @"accessKindType", @"category", @"price",
            @"sellPrice", @"finalPrice", @"discountPercent", @"discountAmount",
            @"wholesalePrice", @"petMainCategoryID", @"petSubCategoryID",
            @"petMainCategoryIDs", @"petSubCategoryIDs", @"isAllCategories", @"isAllSubCategories",
            @"AccessoryCategoryID", @"accessoryCategoryID", @"condition",
            @"weight", @"weightUnit", @"size", @"imageURLsArray", @"imageMeta", @"isNew",
            @"hasOffer", @"showInAppMarket", @"active", @"storeID", @"branchID", @"branchId",
            @"inventoryTrackingPolicy", @"expiryDate", @"reorderLevel", @"keywords",
            @"relatedAccessories", @"shelfLifeDays", @"guaranteedShelfLifeDays", @"expiryCutoffDays"
        ]];
        updateAllowedKeys = [NSSet setWithArray:@[
            @"name", @"nameEn", @"desc", @"descEn", @"sku", @"barcode", @"quantity", @"category", @"price",
            @"sellPrice", @"finalPrice", @"discountPercent", @"discountAmount",
            @"wholesalePrice", @"petMainCategoryID", @"petSubCategoryID",
            @"petMainCategoryIDs", @"petSubCategoryIDs", @"isAllCategories", @"isAllSubCategories",
            @"AccessoryCategoryID", @"accessoryCategoryID", @"condition", @"accessKindType",
            @"weight", @"weightUnit", @"size", @"imageURLsArray", @"imageMeta", @"isNew",
            @"hasOffer", @"showInAppMarket", @"active", @"storeID", @"branchID", @"branchId",
            @"inventoryTrackingPolicy", @"expiryDate", @"reorderLevel", @"keywords",
            @"relatedAccessories", @"shelfLifeDays", @"guaranteedShelfLifeDays", @"expiryCutoffDays"
        ]];
        isoFormatter = [[NSISO8601DateFormatter alloc] init];
        isoFormatter.formatOptions = NSISO8601DateFormatWithInternetDateTime | NSISO8601DateFormatWithFractionalSeconds;
    });

    NSSet<NSString *> *allowed = isCreate ? createAllowedKeys : updateAllowedKeys;
    NSMutableDictionary *sanitized = [NSMutableDictionary dictionary];
    for (NSString *key in fields) {
        if (![allowed containsObject:key]) continue;
        id value = fields[key];
        if (!value) continue;
        if ([key isEqualToString:@"expiryDate"]) {
            if (value == NSNull.null) {
                sanitized[key] = NSNull.null;
            } else if ([value isKindOfClass:NSDate.class]) {
                sanitized[key] = [isoFormatter stringFromDate:(NSDate *)value];
            } else if ([value isKindOfClass:NSNumber.class]) {
                double ts = [(NSNumber *)value doubleValue];
                if (ts > 1e11) ts /= 1000.0;
                sanitized[key] = [isoFormatter stringFromDate:[NSDate dateWithTimeIntervalSince1970:ts]];
            } else if ([value isKindOfClass:NSString.class] && [(NSString *)value length] > 0) {
                sanitized[key] = value;
            }
            continue;
        }
        if (value == NSNull.null) continue;
        sanitized[key] = value;
    }

    if (isCreate) {
        if (!sanitized[@"product_type"]) sanitized[@"product_type"] = @"normal";
        if (!sanitized[@"condition"]) sanitized[@"condition"] = @1;
        if (!sanitized[@"isNew"]) sanitized[@"isNew"] = @([sanitized[@"condition"] integerValue] != 2);
        if (!sanitized[@"active"]) sanitized[@"active"] = @YES;
        NSString *branchID = self.activeOfficialBranchID;
        if (branchID.length > 0 && !sanitized[@"storeID"] && !sanitized[@"branchID"] && !sanitized[@"branchId"]) {
            sanitized[@"storeID"] = branchID;
            sanitized[@"branchId"] = branchID;
        }
    }
    return sanitized.copy;
}

// Server-authorized paginated operational read; no direct public catalog fallback.
- (void)fetchInventoryForOwnerID:(NSString *)ownerID
                         branchID:(NSString * _Nullable)branchID
                        onChange:(void (^)(NSArray<PPProviderMarketItem *> *, NSError *))onChange {
    [self fetchInventoryForOwnerID:ownerID branchID:branchID kindFilter:nil onChange:onChange];
}

- (void)fetchInventoryForOwnerID:(NSString *)ownerID
                         branchID:(NSString * _Nullable)branchID
                       kindFilter:(NSString * _Nullable)kindFilter
                        onChange:(void (^)(NSArray<PPProviderMarketItem *> *, NSError *))onChange {
    [self fetchRawInventoryForOwnerID:ownerID branchID:branchID kindFilter:kindFilter completion:^(NSArray<NSDictionary<NSString *, id> *> *rawItems, NSError *error) {
        if (error || !rawItems) {
            if (onChange) onChange(nil, error);
            return;
        }
        NSMutableArray<PPProviderMarketItem *> *mapped = [NSMutableArray arrayWithCapacity:rawItems.count];
        for (NSDictionary *data in rawItems) {
            NSString *itemID = PPSafeString(data[@"itemID"]);
            if (!itemID.length) continue;
            PPProviderMarketItem *item = [PPProviderMarketItem fromDictionary:data itemID:itemID];
            if (item) [mapped addObject:item];
        }
        [mapped sortUsingComparator:^NSComparisonResult(PPProviderMarketItem *a, PPProviderMarketItem *b) {
            return [(b.updatedAt ?: NSDate.distantPast) compare:(a.updatedAt ?: NSDate.distantPast)];
        }];
        if (onChange) onChange(mapped.copy, nil);
    }];
}

- (void)fetchRawInventoryForOwnerID:(NSString *)ownerID
                           branchID:(NSString * _Nullable)branchID
                         kindFilter:(NSString * _Nullable)kindFilter
                         completion:(void (^)(NSArray<NSDictionary<NSString *, id> *> *, NSError *))completion {
    PPProSessionCoordinator *session = PPProSessionCoordinator.shared;
    NSString *uid = [ownerID copy];
    NSString *branch = [branchID copy] ?: @"";
    NSString *cleanKindFilter = [kindFilter copy] ?: @"";
    if (!uid.length || ![session.activeUID isEqualToString:uid] ||
        session.isTransitionInProgress || session.isSuspendedOrLocked) {
        if (completion) completion(nil, [NSError errorWithDomain:@"PurePetsPro.Inventory" code:401 userInfo:@{NSLocalizedDescriptionKey:kLang(@"Market_LoadError")}]);
        return;
    }
    if ([uid isEqualToString:PPOfficialSuperAdminUID] && branch.length > 0) {
        self.activeOfficialBranchID = branch;
    }
    [self fetchRawInventoryPageForUID:uid branchID:branch kindFilter:cleanKindFilter generation:session.sessionGeneration cursor:nil page:0
        records:[NSMutableDictionary dictionary] completion:completion];
}

- (void)fetchRawInventoryPageForUID:(NSString *)uid branchID:(NSString *)branchID kindFilter:(NSString *)kindFilter generation:(NSUInteger)generation cursor:(NSString *)cursor
                               page:(NSUInteger)page records:(NSMutableDictionary<NSString *, NSDictionary<NSString *, id> *> *)records
                         completion:(void (^)(NSArray<NSDictionary<NSString *, id> *> *, NSError *))completion {
    PPProSessionCoordinator *session = PPProSessionCoordinator.shared;
    if (generation != session.sessionGeneration || ![session.activeUID isEqualToString:uid] ||
        session.isTransitionInProgress || session.isSuspendedOrLocked) return;
    NSMutableDictionary *payload = [@{@"pageSize":@100} mutableCopy];
    if (branchID.length) payload[@"branchId"] = branchID;
    if (kindFilter.length) payload[@"kindFilter"] = kindFilter;
    if (cursor.length) payload[@"cursor"] = cursor;
    [self callFunctionResult:@"providerListInventoryV1" payload:payload completion:^(NSDictionary *result, NSError *error) {
        if (generation != session.sessionGeneration || ![session.activeUID isEqualToString:uid] ||
            session.isTransitionInProgress || session.isSuspendedOrLocked) return;
        void (^fail)(void) = ^{
            if (completion) completion(nil, error ?: [NSError errorWithDomain:@"PurePetsPro.Inventory" code:502 userInfo:@{NSLocalizedDescriptionKey:kLang(@"Market_LoadError")}]);
        };
        if (error || ![result[@"schemaVersion"] isEqual:@1] || ![result[@"items"] isKindOfClass:NSArray.class]) { fail(); return; }
        if (branchID.length && ![uid isEqualToString:PPOfficialSuperAdminUID] &&
            (![result[@"branchStockVersion"] isEqual:@1] || ![result[@"branchId"] isEqual:branchID])) {
            fail(); return;
        }
        for (id raw in result[@"items"]) {
            if (![raw isKindOfClass:NSDictionary.class]) { fail(); return; }
            NSMutableDictionary *data = [raw mutableCopy];
            NSString *itemID = PPSafeString(data[@"itemID"]);
            NSInteger kind = [PPSafeNumber(data[@"accessKindType"]) integerValue];
            if (!itemID.length || ![PPSafeString(data[@"ownerID"]) isEqualToString:uid] ||
                (kind != 1 && kind != 2 && kind != 4)) { fail(); return; }
            if (branchID.length && (![data[@"branchStockConfirmed"] isEqual:@YES] ||
                ![data[@"branchId"] isEqual:branchID] || ![data[@"quantity"] isKindOfClass:NSNumber.class] ||
                [data[@"quantity"] integerValue] < 0)) { fail(); return; }
            for (NSString *key in @[@"createdAt",@"updatedAt",@"expiryDate"]) {
                id millis = data[[key stringByAppendingString:@"Millis"]];
                if ([millis isKindOfClass:NSNumber.class]) data[key] = [NSDate dateWithTimeIntervalSince1970:[millis doubleValue]/1000.0];
            }
            records[itemID] = data.copy;
        }
        id next = result[@"nextCursor"];
        if ([next isKindOfClass:NSString.class] && [next length]) {
            if ([next isEqual:cursor] || page >= 249) { fail(); return; }
            [self fetchRawInventoryPageForUID:uid branchID:branchID kindFilter:kindFilter generation:generation cursor:next page:page+1 records:records completion:completion];
            return;
        }
        if (next && next != NSNull.null) { fail(); return; }
        if (completion) completion(records.allValues, nil);
    }];
}

- (void)createMarketItem:(NSDictionary *)fields completion:(void (^)(BOOL, NSString *, NSString *, NSError *))completion {
    if ([self isOfficialSuperAdminSession]) {
        NSString *cmdID = PPSafeString(fields[@"commandId"]);
        if (!cmdID.length) {
            cmdID = [NSString stringWithFormat:@"cmd_create_%@", [[NSUUID.UUID.UUIDString substringToIndex:8] lowercaseString]];
        }
        NSDictionary *envelope = @{
            @"contractVersion": @2,
            @"action": @"create",
            @"commandId": cmdID,
            @"payload": [self adminSanitizedPayloadFromFields:fields ?: @{} isCreate:YES]
        };
        [self callFunctionResult:@"validateInventoryChange" payload:envelope completion:^(NSDictionary *result, NSError *err) {
            if (err) {
                if (completion) completion(NO, nil, err.localizedDescription, err);
                return;
            }
            BOOL ok = result[@"ok"] ? [result[@"ok"] boolValue] : YES;
            NSString *itemID = PPSafeString(result[@"productId"]);
            if (!itemID.length) itemID = PPSafeString(result[@"itemID"]);
            NSString *msg = [result[@"message"] isKindOfClass:NSString.class] ? result[@"message"] : nil;
            if (completion) completion(ok, itemID.length ? itemID : nil, msg, nil);
        }];
        return;
    }
    NSString *branch = self.activeInventoryBranchID;
    if (!branch.length || ![fields[@"branchId"] isEqual:branch] || !PPSafeString(fields[@"commandId"]).length) {
        NSError *error = [NSError errorWithDomain:@"PurePetsPro.Inventory" code:409 userInfo:@{NSLocalizedDescriptionKey:kLang(@"Rx_ScopeChanged")}];
        if (completion) completion(NO, nil, error.localizedDescription, error);
        return;
    }
    [self callFunctionResult:@"providerCreateMarketItem" payload:fields completion:^(NSDictionary *result, NSError *err) {
        if (err) {
            if (completion) completion(NO, nil, err.localizedDescription, err);
            return;
        }
        BOOL ok = [result[@"ok"] isEqual:@YES] && [result[@"branchStockVersion"] isEqual:@1] &&
            [result[@"branchId"] isEqual:branch] && [branch isEqualToString:self.activeInventoryBranchID];
        NSString *itemID = ok && [result[@"itemID"] isKindOfClass:NSString.class] ? result[@"itemID"] : nil;
        NSString *msg = [result[@"message"] isKindOfClass:NSString.class] ? result[@"message"] : nil;
        if (completion) completion(ok, itemID, msg, nil);
    }];
}

- (void)updateMarketItem:(NSString *)itemID fields:(NSDictionary *)fields completion:(void (^)(BOOL, NSString *, NSError *))completion {
    if ([self isOfficialSuperAdminSession]) {
        NSString *safeID = itemID ?: @"";
        NSString *cmdID = PPSafeString(fields[@"commandId"]);
        if (!cmdID.length) {
            cmdID = [NSString stringWithFormat:@"cmd_update_%@_%@", safeID, [[NSUUID.UUID.UUIDString substringToIndex:8] lowercaseString]];
        }
        NSMutableDictionary *envelope = [@{
            @"contractVersion": @2,
            @"action": @"update",
            @"productId": safeID,
            @"commandId": cmdID,
            @"payload": [self adminSanitizedPayloadFromFields:fields ?: @{} isCreate:NO]
        } mutableCopy];
        NSNumber *rev = PPSafeNumber(fields[@"expectedRevision"]);
        if (rev && rev.integerValue > 0) {
            envelope[@"expectedRevision"] = @(rev.integerValue);
        }
        [self callFunction:@"validateInventoryChange" payload:envelope completion:completion];
        return;
    }
    NSMutableDictionary *p = [NSMutableDictionary dictionaryWithDictionary:fields];
    [p removeObjectsForKeys:@[@"accessKindType", @"quantity", @"noStock", @"branchID", @"branchId", @"storeID"]];
    if (p[@"showInAppMarket"]) {
        p[@"isPublished"] = p[@"showInAppMarket"];
        [p removeObjectForKey:@"showInAppMarket"];
    }
    p[@"itemID"] = itemID ?: @"";
    [self callFunction:@"providerUpdateMarketItem" payload:p completion:completion];
}

// The pharmacy UI edits available units. The product revision belongs to the
// catalog and the absolute branch quantity also contains unavailable units.
- (void)adjustOfficialPharmacyStock:(NSString *)itemID
                          branchID:(NSString *)branchID
                     fromAvailable:(NSInteger)previous
                       toAvailable:(NSInteger)target
                        completion:(void (^)(BOOL, NSString *, NSError *))completion {
    PPProSessionCoordinator *session = PPProSessionCoordinator.shared;
    NSUInteger generation = session.sessionGeneration;
    FIRFirestore *db = session.activeFirestore;
    if (!db || !self.isOfficialSuperAdminSession || session.isSuspendedOrLocked || session.isTransitionInProgress ||
        !branchID.length || ![branchID isEqualToString:self.activeOfficialBranchID] ||
        !itemID.length || [branchID containsString:@"/"] || [itemID containsString:@"/"] || previous < 0 || target < 0) {
        completion(NO, kLang(@"Rx_ScopeChanged"), nil);
        return;
    }
    NSString *key = [NSString stringWithFormat:@"%@_%@", branchID, itemID];
    FIRDocumentReference *ref = [[db collectionWithPath:@"branchInventory"] documentWithPath:key];
    [ref getDocumentWithSource:FIRFirestoreSourceServer completion:^(FIRDocumentSnapshot *snapshot, NSError *error) {
        if (session.sessionGeneration != generation || !self.isOfficialSuperAdminSession ||
            ![branchID isEqualToString:self.activeOfficialBranchID] || session.isTransitionInProgress || session.isSuspendedOrLocked) {
            completion(NO, kLang(@"Rx_ScopeChanged"), nil);
            return;
        }
        NSDictionary *record = snapshot.data;
        NSNumber *revision = record[@"projectionRevision"];
        NSNumber *balance = record[@"availableQuantity"];
        if (error || !snapshot || snapshot.metadata.isFromCache || snapshot.metadata.hasPendingWrites ||
            (snapshot.exists && (![record[@"branchId"] isEqual:branchID] || ![record[@"productId"] isEqual:itemID] ||
             ![balance isKindOfClass:NSNumber.class] || balance.integerValue != previous ||
             (revision && (![revision isKindOfClass:NSNumber.class] || revision.integerValue < 0)))) ||
            (!snapshot.exists && previous != 0)) {
            completion(NO, error.localizedDescription ?: kLang(@"Rx_BalanceChanged"), error);
            return;
        }
        NSDictionary *payload = @{@"productId":itemID, @"branchId":branchID, @"delta":@(target - previous),
            @"reason":@"manual_adjustment", @"commandId":NSUUID.UUID.UUIDString, @"expectedRevision":revision ?: @0};
        [self callFunction:@"adjustBranchStock" payload:@{@"contractVersion":@2, @"payload":payload} completion:completion];
    }];
}

- (void)listOfficialPharmacyLots:(NSString *)itemID
                        branchID:(NSString *)branchID
                      completion:(void (^)(NSArray<NSDictionary *> *, NSError *))completion {
    void (^fail)(void) = ^{
        completion(nil, [NSError errorWithDomain:@"PurePetsPro.Inventory" code:409
            userInfo:@{NSLocalizedDescriptionKey:kLang(@"Rx_ScopeChanged")}]);
    };
    if (!self.isOfficialSuperAdminSession || !branchID.length || !itemID.length ||
        ![branchID isEqualToString:self.activeOfficialBranchID]) { fail(); return; }
    NSDictionary *query = @{@"productId":itemID, @"branchId":branchID, @"includeExpired":@YES, @"includeDepleted":@YES};
    [self callFunctionResult:@"listBranchInventoryLots" payload:query completion:^(NSDictionary *result, NSError *error) {
        if (error) { completion(nil, error); return; }
        if (![branchID isEqualToString:self.activeOfficialBranchID] ||
            ![result[@"ok"] isEqual:@YES] || ![result[@"lots"] isKindOfClass:NSArray.class]) { fail(); return; }
        for (id row in result[@"lots"]) {
            if (![row isKindOfClass:NSDictionary.class] || ![row[@"branchId"] isEqual:branchID] ||
                ![row[@"productId"] isEqual:itemID]) { fail(); return; }
        }
        completion(result[@"lots"], nil);
    }];
}


- (void)updateMarketStock:(NSString *)itemID
                 branchID:(NSString *)branchID
         previousQuantity:(NSInteger)previousQuantity
                 quantity:(NSInteger)quantity
         expectedRevision:(NSInteger)expectedRevision
                commandID:(NSString *)commandID
               completion:(void (^)(BOOL, NSString *, NSError *))completion {
    if (!branchID.length || ![branchID isEqualToString:self.activeInventoryBranchID] ||
        !itemID.length || !commandID.length || quantity < 0 || previousQuantity < 0 || expectedRevision < 0) {
        if (completion) completion(NO, kLang(@"Rx_ScopeChanged"), nil);
        return;
    }
    if (self.isOfficialSuperAdminSession) {
        [self adjustOfficialPharmacyStock:itemID branchID:branchID fromAvailable:previousQuantity
                             toAvailable:quantity completion:completion];
        return;
    }
    // A pre-upgrade server rejects this envelope because it has no global quantity.
    [self callFunction:@"providerUpdateMarketStock" payload:@{
        @"itemID":itemID, @"branchId":branchID, @"branchQuantity":@(quantity),
        @"expectedRevision":@(expectedRevision), @"commandId":commandID
    } completion:completion];
}

- (void)transferStock:(NSString *)itemID branchID:(NSString *)branchID destination:(NSString *)destination
             quantity:(NSInteger)quantity expectedRevision:(NSInteger)revision commandID:(NSString *)commandID
           completion:(void (^)(BOOL, NSString *, NSError *))completion {
    if (self.isOfficialSuperAdminSession || !branchID.length || ![branchID isEqualToString:self.activeInventoryBranchID] ||
        !itemID.length || !destination.length || [destination isEqualToString:branchID] ||
        !commandID.length || quantity <= 0 || revision < 0) {
        completion(NO, kLang(@"Rx_ScopeChanged"), nil);
        return;
    }
    [self callFunction:@"providerUpdateMarketStock" payload:@{
        @"itemID":itemID, @"branchId":branchID, @"destinationBranchId":destination,
        @"transferQuantity":@(quantity), @"expectedRevision":@(revision), @"commandId":commandID
    } completion:completion];
}

- (void)updateMarketOffer:(NSString *)itemID discountPercent:(double)dp discountAmount:(double)da hasOffer:(BOOL)ho completion:(void (^)(BOOL, NSString *, NSError *))completion {
    if ([self isOfficialSuperAdminSession]) {
        NSString *safeID = itemID ?: @"";
        NSString *cmdID = [NSString stringWithFormat:@"cmd_offer_%@_%@", safeID, [[NSUUID.UUID.UUIDString substringToIndex:8] lowercaseString]];
        NSDictionary *envelope = @{
            @"contractVersion": @2,
            @"action": @"update",
            @"productId": safeID,
            @"commandId": cmdID,
            @"payload": @{
                @"discountPercent": @(ho ? dp : 0.0),
                @"discountAmount": @(ho ? da : 0.0),
                @"hasOffer": @(ho)
            }
        };
        [self callFunction:@"validateInventoryChange" payload:envelope completion:completion];
        return;
    }
    [self callFunction:@"providerUpdateMarketOffer" payload:@{@"itemID": itemID ?: @"", @"discountPercent": @(dp), @"discountAmount": @(da), @"hasOffer": @(ho)} completion:completion];
}

- (void)archiveMarketItemWithID:(NSString *)itemID completion:(void (^)(BOOL, NSString *, NSError *))completion {
    if ([self isOfficialSuperAdminSession]) {
        NSString *safeID = itemID ?: @"";
        NSString *cmdID = [NSString stringWithFormat:@"cmd_hide_%@_%@", safeID, [[NSUUID.UUID.UUIDString substringToIndex:8] lowercaseString]];
        NSDictionary *envelope = @{
            @"contractVersion": @2,
            @"action": @"update",
            @"productId": safeID,
            @"commandId": cmdID,
            @"payload": @{
                @"showInAppMarket": @NO,
                @"active": @NO
            }
        };
        [self callFunction:@"validateInventoryChange" payload:envelope completion:completion];
        return;
    }
    [self callFunction:@"providerArchiveMarketItem" payload:@{@"itemID": itemID ?: @""} completion:completion];
}

- (void)publishMarketItemWithID:(NSString *)itemID completion:(void (^)(BOOL, NSString *, NSError *))completion {
    if ([self isOfficialSuperAdminSession]) {
        NSString *safeID = itemID ?: @"";
        NSString *cmdID = [NSString stringWithFormat:@"cmd_show_%@_%@", safeID, [[NSUUID.UUID.UUIDString substringToIndex:8] lowercaseString]];
        NSDictionary *envelope = @{
            @"contractVersion": @2,
            @"action": @"update",
            @"productId": safeID,
            @"commandId": cmdID,
            @"payload": @{
                @"showInAppMarket": @YES,
                @"active": @YES
            }
        };
        [self callFunction:@"validateInventoryChange" payload:envelope completion:completion];
        return;
    }
    [self callFunction:@"providerPublishMarketItem" payload:@{@"itemID": itemID ?: @""} completion:completion];
}

- (void)listBranchesIncludingInactive:(BOOL)includeInactive
                           completion:(void (^)(NSArray<PPMarketplaceBranch *> *, BOOL, NSError *))completion {
    NSString *activeUID = [PPProSessionCoordinator.shared.activeUID copy] ?: @"";
    BOOL isOfficial = [activeUID isEqualToString:@"PUIDPOFFICILAL20262214"];
    NSDictionary *payload = @{
        @"action": @"list",
        @"includeInactive": @(includeInactive),
    };
    [self callFunctionResult:@"providerBranchCommand" payload:payload completion:^(NSDictionary *result, NSError *error) {
        if (error) {
            if (completion) completion(nil, isOfficial, error);
            return;
        }
        NSMutableArray<PPMarketplaceBranch *> *branches = [NSMutableArray array];
        NSMutableSet<NSString *> *seen = [NSMutableSet set];
        id raw = result[@"branches"];
        BOOL readOnly = isOfficial || PPMarketplaceBranchFlag(result[@"readOnly"], NO);
        NSError *invalid = [NSError errorWithDomain:@"PurePetsPro.MarketplaceBranches" code:502
                                           userInfo:@{NSLocalizedDescriptionKey: kLang(@"Market_LoadError") ?: @"Invalid branch response"}];
        if (![raw isKindOfClass:NSArray.class]) {
            if (completion) completion(nil, readOnly, invalid);
            return;
        }
        for (id item in raw) {
            if (![item isKindOfClass:NSDictionary.class]) {
                if (completion) completion(nil, readOnly, invalid);
                return;
            }
            PPMarketplaceBranch *branch = [PPMarketplaceBranch branchFromDictionary:item];
            if (!branch.branchID.length || [seen containsObject:branch.branchID]) {
                if (completion) completion(nil, readOnly, invalid);
                return;
            }
            // Fail closed if any branch violates strict tenant ownership isolation.
            if (isOfficial) {
                if (![branch.ownerType isEqualToString:@"platform"]) {
                    if (completion) completion(nil, readOnly, invalid);
                    return;
                }
            } else {
                if (![branch.ownerType isEqualToString:@"partner"] ||
                    ![branch.providerID isEqualToString:activeUID]) {
                    if (completion) completion(nil, readOnly, invalid);
                    return;
                }
            }
            [seen addObject:branch.branchID];
            [branches addObject:branch];
        }
        if (completion) completion(branches.copy, readOnly, nil);
    }];
}

- (void)listMarketplaceBranchesWithCompletion:(void (^)(NSArray<PPMarketplaceBranch *> *, NSError *))completion {
    [self listBranchesIncludingInactive:NO completion:^(NSArray<PPMarketplaceBranch *> *branches, BOOL readOnly, NSError *error) {
        (void)readOnly;
        if (completion) completion(branches, error);
    }];
}

- (void)saveBranchPayload:(NSDictionary *)payload
               completion:(void (^)(BOOL, PPMarketplaceBranch *, NSString *, NSError *))completion {
    NSMutableDictionary *body = [NSMutableDictionary dictionaryWithDictionary:payload ?: @{}];
    body[@"action"] = @"save";
    [self callFunctionResult:@"providerBranchCommand" payload:body completion:^(NSDictionary *result, NSError *error) {
        if (error) {
            if (completion) completion(NO, nil, error.localizedDescription, error);
            return;
        }
        NSDictionary *branchDict = [result[@"branch"] isKindOfClass:NSDictionary.class] ? result[@"branch"] : nil;
        PPMarketplaceBranch *branch = branchDict ? [PPMarketplaceBranch branchFromDictionary:branchDict] : nil;
        if (completion) completion(YES, branch, nil, nil);
    }];
}

- (void)setDefaultBranchID:(NSString *)branchID
          expectedRevision:(NSInteger)expectedRevision
                completion:(void (^)(BOOL, NSString *, NSError *))completion {
    NSMutableDictionary *payload = [@{
        @"action": @"set_default",
        @"branchId": branchID ?: @"",
    } mutableCopy];
    if (expectedRevision >= 0) payload[@"expectedRevision"] = @(expectedRevision);
    [self callFunctionResult:@"providerBranchCommand" payload:payload completion:^(NSDictionary *result, NSError *error) {
        if (completion) completion(error == nil, error.localizedDescription, error);
    }];
}

- (void)setMarketplaceBranchID:(NSString *)branchID
                        active:(BOOL)active
              expectedRevision:(NSInteger)expectedRevision
                    completion:(void (^)(BOOL, NSString *, NSError *))completion {
    NSMutableDictionary *payload = [@{
        @"action": @"set_active",
        @"branchId": branchID ?: @"",
        @"isActive": @(active),
    } mutableCopy];
    if (expectedRevision >= 0) payload[@"expectedRevision"] = @(expectedRevision);
    [self callFunctionResult:@"providerBranchCommand" payload:payload completion:^(NSDictionary *result, NSError *error) {
        if (completion) completion(error == nil, error.localizedDescription, error);
    }];
}

- (void)archiveBranchID:(NSString *)branchID
       expectedRevision:(NSInteger)expectedRevision
             completion:(void (^)(BOOL, NSString *, NSError *))completion {
    NSMutableDictionary *payload = [@{
        @"action": @"archive",
        @"branchId": branchID ?: @"",
    } mutableCopy];
    if (expectedRevision >= 0) payload[@"expectedRevision"] = @(expectedRevision);
    [self callFunctionResult:@"providerBranchCommand" payload:payload completion:^(NSDictionary *result, NSError *error) {
        if (completion) completion(error == nil, error.localizedDescription, error);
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
        payload[@"locationPoints"] = locationPoints.length ? locationPoints : [NSString stringWithFormat:@"%.6f,%.6f", latitude, longitude];
    }
    if (stockMode.length > 0) payload[@"stockMode"] = stockMode;
    if (operatingHours.length > 0) payload[@"operatingHours"] = operatingHours;
    if (crNumber.length > 0) payload[@"crNumber"] = crNumber;
    if (taxNumber.length > 0) payload[@"taxNumber"] = taxNumber;

    [self saveBranchPayload:payload completion:^(BOOL success, PPMarketplaceBranch *branch, NSString *message, NSError *error) {
        (void)branch;
        if (completion) completion(success, message, error);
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
    [self setMarketplaceBranchID:branchID active:active expectedRevision:-1 completion:completion];
}

@end
