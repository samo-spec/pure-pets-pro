//
//  PPVetManager.m
//  PurePetsAdmin
//

#import "PPVetManager.h"
#import "PPVetModel.h"
#import "MainKindsArrayManager.h"
#import "AppManager.h"
#import "MainKindsModel.h"
#import "SubKindModel.h"
#import "Language.h"
#import "PPFirebaseCompat.h"
#import "PetAccessory.h"
#import "PPProviderMarketplaceManager.h"
#import "PPProviderMarketItem.h"

static NSString * const kColVets = @"veterinarians";
static NSString * const kColPetAccessories = @"petAccessories";
static NSInteger const PPVetMedicineAccessKindType = 4;

static NSString *PPVetManagerSafeString(id value) {
    if ([value isKindOfClass:NSString.class]) {
        return [(NSString *)value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    }
    if ([value respondsToSelector:@selector(stringValue)]) {
        return [[[value stringValue] ?: @"" stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] copy];
    }
    return @"";
}

static NSArray<NSString *> *PPVetManagerStringArray(id value) {
    if (![value isKindOfClass:NSArray.class]) {
        return @[];
    }
    NSMutableArray<NSString *> *items = [NSMutableArray array];
    for (id entry in (NSArray *)value) {
        NSString *safeEntry = PPVetManagerSafeString(entry);
        if (safeEntry.length > 0) {
            [items addObject:safeEntry];
        }
    }
    return items.copy;
}

static NSArray<NSDictionary *> *PPVetManagerDictionaryArray(id value) {
    if (![value isKindOfClass:NSArray.class]) return @[];
    return [value filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id entry, NSDictionary *bindings) {
        return [entry isKindOfClass:NSDictionary.class];
    }]];
}

static NSDate * _Nullable PPVetManagerDateFromValue(id value) {
    if ([value isKindOfClass:[NSDate class]]) {
        return value;
    }
    if ([value isKindOfClass:FIRTimestamp.class]) {
        return [(FIRTimestamp *)value dateValue];
    }
    return nil;
}

static BOOL PPVetManagerBoolFromValue(id value) {
    if ([value respondsToSelector:@selector(boolValue)]) {
        return [value boolValue];
    }
    if ([value isKindOfClass:NSString.class]) {
        NSString *normalized = [[(NSString *)value lowercaseString] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        return [normalized isEqualToString:@"true"] || [normalized isEqualToString:@"yes"] || [normalized isEqualToString:@"1"];
    }
    return NO;
}

static NSString *PPVetManagerFirstImageURL(id value) {
    if ([value isKindOfClass:NSString.class]) {
        return PPVetManagerSafeString(value);
    }
    if ([value isKindOfClass:NSArray.class]) {
        for (id entry in (NSArray *)value) {
            NSString *url = PPVetManagerFirstImageURL(entry);
            if (url.length > 0) {
                return url;
            }
        }
    }
    if ([value isKindOfClass:NSDictionary.class]) {
        return PPVetManagerFirstImageURL(((NSDictionary *)value)[@"url"]);
    }
    return @"";
}

static BOOL PPVetManagerIsMedicineDocument(NSDictionary *dict) {
    NSInteger accessKindType = [dict[@"accessKindType"] respondsToSelector:@selector(integerValue)] ? [dict[@"accessKindType"] integerValue] : 0;
    NSInteger legacyType = [dict[@"type"] respondsToSelector:@selector(integerValue)] ? [dict[@"type"] integerValue] : 0;
    return accessKindType == PPVetMedicineAccessKindType || legacyType == PPVetMedicineAccessKindType;
}

static NSString *PPVetManagerOwnerIdentifierForDocument(NSDictionary *dict) {
    for (NSString *key in @[@"ownerID", @"ownerId", @"userId", @"userID", @"providerId", @"providerID"]) {
        NSString *candidate = PPVetManagerSafeString(dict[key]);
        if (candidate.length > 0) {
            return candidate;
        }
    }
    return @"";
}

static NSError *PPVetError(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:@"pp.vet.manager"
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey: message ?: @"Vet operation failed"}];
}

// Shared by the editor's working copy and its save attempts.
@interface PPPharmacyPhotoUpload : NSObject
@property (nonatomic, strong) UIImage *image;
@property (nonatomic, copy) NSString *url;
@end

@implementation PPPharmacyPhotoUpload
@end

@interface PPVetMedicineModel ()
// Bound only by the pharmacy list or a freshly opened create editor. These
// properties are local provenance and never form part of the write payload.
@property (nonatomic, copy) NSString *inventoryOwner;
@property (nonatomic, copy) NSString *inventoryItemID;
@property (nonatomic, copy, readwrite) NSString *inventoryBranch;
@property (nonatomic) NSUInteger inventoryGeneration;
@property (nonatomic, readwrite) BOOL usesTrackedStock;
@property (nonatomic, readwrite) BOOL targetsAllSpecies;

@property (nonatomic, copy) NSString *creationCommandID;
@property (nonatomic, strong) PPPharmacyPhotoUpload *photoUpload;
@end

@implementation PPVetMedicineModel

+ (instancetype)pharmacyDraft {
    PPProSessionCoordinator *session = PPProSessionCoordinator.shared;
    PPProviderMarketplaceManager *market = PPProviderMarketplaceManager.sharedManager;
    PPVetMedicineModel *draft = [[self alloc] init];
    draft.userId = session.activeUID ?: @"";
    draft.vetId = draft.userId;
    draft.inventoryOwner = draft.userId;
    draft.inventoryItemID = @"";
    draft.inventoryGeneration = session.sessionGeneration;
    draft.inventoryBranch = market.activeInventoryBranchID ?: @"";
    draft.creationCommandID = NSUUID.UUID.UUIDString;
    return draft.pharmacyScopeIsCurrent ? draft : nil;
}

- (BOOL)pharmacyScopeIsCurrent {
    PPProSessionCoordinator *session = PPProSessionCoordinator.shared;
    if (session.isTransitionInProgress || session.isSuspendedOrLocked ||
        self.inventoryGeneration != session.sessionGeneration ||
        !self.inventoryOwner.length || ![self.inventoryOwner isEqualToString:session.activeUID] ||
        ![self.inventoryOwner isEqualToString:self.userId] ||
        ![self.inventoryItemID isEqualToString:self.medicineID]) return NO;
    PPProviderMarketplaceManager *market = PPProviderMarketplaceManager.sharedManager;
    return self.inventoryBranch.length > 0 && [self.inventoryBranch isEqualToString:market.activeInventoryBranchID];
}

- (BOOL)usesOfficialCatalog {
    return [self.inventoryOwner isEqualToString:@"PUIDPOFFICILAL20262214"];
}

- (BOOL)usesBranchStock {
    return self.inventoryBranch.length != 0;
}

// Existing taxonomy is the only source of species and breed choices.
+ (NSArray<NSDictionary<NSString *, id> *> *)taxonomySnapshotFromKinds:(NSArray<MainKindsModel *> *)kinds {
    NSMutableArray *result = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (MainKindsModel *kind in kinds) {
        if (kind.ID <= 0 || !kind.isVisibleInUserApp) continue;
        NSString *identifier = [NSString stringWithFormat:@"%ld", (long)kind.ID];
        if ([seen containsObject:identifier]) continue;
        [seen addObject:identifier];
        NSMutableArray *breeds = [NSMutableArray array];
        NSMutableSet *breedIDs = [NSMutableSet set];
        for (SubKindModel *breed in [kind.SubKindsArray copy]) {
            if (breed.ID <= 0 || (breed.MainKindID > 0 && breed.MainKindID != kind.ID)) continue;
            NSString *breedID = [NSString stringWithFormat:@"%ld", (long)breed.ID];
            if ([breedIDs containsObject:breedID]) continue;
            [breedIDs addObject:breedID];
            [breeds addObject:@{@"id":breedID, @"ar":breed.SubKindNameAr ?: @"", @"en":breed.SubKindNameEn ?: @""}];
        }
        [result addObject:@{@"id":identifier, @"ar":kind.KindNameAr ?: @"", @"en":kind.KindNameEn ?: @"", @"breeds":breeds.copy}];
    }
    return result.copy;
}

+ (NSArray<NSDictionary<NSString *, id> *> *)taxonomySnapshot {
    NSArray *marketplace = [self taxonomySnapshotFromKinds:[AppManager.shared.MainKindsArray copy]];
    return marketplace.count ? marketplace : [self taxonomySnapshotFromKinds:[MainKindsArrayManager.shared.MainKindsArray copy]];
}

+ (void)refreshTaxonomyWithCompletion:(void (^)(NSArray<NSDictionary<NSString *, id> *> * _Nullable, NSError * _Nullable))completion {
    PPProSessionCoordinator *session = PPProSessionCoordinator.shared;
    NSString *uid = session.activeUID;
    NSUInteger generation = session.sessionGeneration;
    if (!uid.length || session.isTransitionInProgress || session.isSuspendedOrLocked) {
        completion(nil, PPVetError(401, kLang(@"Rx_ScopeChanged")));
        return;
    }
    [AppManager.shared fetchMainKindsWithCompletion:^(NSArray<MainKindsModel *> *kinds, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (session.sessionGeneration != generation || ![session.activeUID isEqualToString:uid] ||
                session.isTransitionInProgress || session.isSuspendedOrLocked) {
                completion(nil, PPVetError(401, kLang(@"Rx_ScopeChanged")));
                return;
            }
            if (error || !kinds) {
                completion(nil, error ?: PPVetError(503, kLang(@"Rx_TaxonomyUnavailable")));
                return;
            }
            completion([self taxonomySnapshotFromKinds:kinds], nil);
        });
    }];
}

+ (NSString *)localizedAnimalTarget:(NSString *)target {
    for (NSDictionary *kind in [self taxonomySnapshot]) {
        if ([target isEqualToString:kind[@"id"]] ||
            [target caseInsensitiveCompare:kind[@"ar"]] == NSOrderedSame ||
            [target caseInsensitiveCompare:kind[@"en"]] == NSOrderedSame) {
            NSString *name = [Language isRTL] ? kind[@"ar"] : kind[@"en"];
            NSString *fallback = [Language isRTL] ? kind[@"en"] : kind[@"ar"];
            return name.length ? name : (fallback.length ? fallback : target);
        }
    }
    return target;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _medicineID = @"";
        _title = @"";
        _medicineDescription = @"";
        _imageUrl = @"";
        _imageURLsArray = @[];
        _blurHash = @"";
        _vetId = @"";
        _userId = @"";
        _animalTypes = @[];
        _targetBreedIDs = @[];
        _category = @"";
        _catalogCategoryID = @"";
        _currency = @"QAR";
        _isAvailable = YES;
        _isPublished = YES;
    }
    return self;
}

- (NSString *)title_lowercase {
    return self.title.lowercaseString ?: @"";
}

- (NSDictionary *)toDictionary {
    NSString *title = self.title ?: @"";
    NSString *desc = self.medicineDescription ?: @"";
    NSString *ownerID = self.userId ?: @"";
    NSInteger quantity = MAX(0, self.stockQuantity);
    BOOL active = self.isPublished && !self.isDisabled;
    BOOL visibleInUserApp = active && self.isAvailable && quantity > 0;
    NSMutableArray<NSString *> *imageURLs = [PPVetManagerStringArray(self.imageURLsArray) mutableCopy];
    if (self.imageUrl.length > 0 && ![imageURLs containsObject:self.imageUrl]) [imageURLs insertObject:self.imageUrl atIndex:0];
    NSMutableDictionary *dict = [@{
        @"medicineID": self.medicineID ?: @"",
        @"itemID": self.medicineID ?: @"",
        @"accessKindType": @(PPVetMedicineAccessKindType),
        @"type": @(PPVetMedicineAccessKindType),
        @"providerType": @"pharmacy",
        @"listingType": @"medicine",
        @"name": title,
        @"nameEn": self.titleEn ?: @"",
        @"title": title,
        @"title_lowercase": self.title_lowercase,
        @"searchTitle": self.title_lowercase,
        @"desc": desc,
        @"descEn": self.medicineDescriptionEn ?: @"",
        @"description": desc,
        @"imageUrl": self.imageUrl ?: @"",
        @"imageURLsArray": imageURLs.copy,
        @"blurHash": self.blurHash ?: @"",
        @"vetId": self.vetId ?: @"",
        @"userId": ownerID,
        @"userID": ownerID,
        @"ownerID": ownerID,
        @"ownerId": ownerID,
        @"providerId": ownerID,
        @"providerID": ownerID,
        @"animalTypes": self.animalTypes ?: @[],
        @"category": self.category ?: @"",
        @"price": @(self.price),
        @"finalPrice": @(self.price),
        @"currency": self.currency.length > 0 ? self.currency : @"QAR",
        @"stockQuantity": @(quantity),
        @"quantity": @(quantity),
        @"noStock": @(quantity <= 0),
        @"isAvailable": @(visibleInUserApp),
        @"showInAppMarket": @(active),
        @"active": @(active),
        @"isPublished": @(self.isPublished),
        @"isDisabled": @(self.isDisabled),
        @"isArchived": @(self.isDisabled),
        @"condition": @(AccessConditionsNew),
        @"isNew": @YES,
    } mutableCopy];
    if (self.createdAt) dict[@"createdAt"] = self.createdAt;
    if (self.updatedAt) dict[@"updatedAt"] = self.updatedAt;
    if (self.imageMeta) dict[@"imageMeta"] = self.imageMeta;
    if (self.revision > 0) dict[@"revision"] = @(self.revision);
    if (self.variantColorDictionary) dict[@"variantAttributes"] = @{@"color": self.variantColorDictionary};

    if (self.productFamilyId.length > 0) dict[@"productFamilyId"] = self.productFamilyId;
    if (self.variantSchemaVersion > 0) dict[@"variantSchemaVersion"] = @(self.variantSchemaVersion);
    dict[@"isVariant"] = @(self.isVariant);
    dict[@"isDefaultVariant"] = @(self.isDefaultVariant);
    if (self.variantSortOrder > 0) dict[@"variantSortOrder"] = @(self.variantSortOrder);
    if (self.selectedOptions.count > 0) dict[@"selectedOptions"] = self.selectedOptions;
    if (self.selectedOptionsSnapshot.count > 0) dict[@"selectedOptionsSnapshot"] = self.selectedOptionsSnapshot;
    if (self.variantCombinationKey.length > 0) dict[@"variantCombinationKey"] = self.variantCombinationKey;
    if (self.variantAxis.length > 0) dict[@"variantAxis"] = self.variantAxis;
    if (self.sku.length > 0) dict[@"sku"] = self.sku;
    if (self.barcode.length > 0) dict[@"barcode"] = self.barcode;
    if (self.wholesalePrice != nil && self.wholesalePrice.doubleValue > 0) dict[@"wholesalePrice"] = self.wholesalePrice;
    if (self.dosageForm.length > 0) dict[@"dosageForm"] = self.dosageForm;
    if (self.strength.length > 0) dict[@"strength"] = self.strength;
    if (self.packSize.length > 0) dict[@"packSize"] = self.packSize;
    if (self.volume.length > 0) dict[@"volume"] = self.volume;
    if (self.batchNumber.length > 0) dict[@"batchNumber"] = self.batchNumber;
    if (self.expiryDate) dict[@"expiryDate"] = self.expiryDate;

    return dict.copy;
}

+ (instancetype)fromDictionary:(NSDictionary *)dict withID:(NSString *)medicineID {
    PPVetMedicineModel *model = [[PPVetMedicineModel alloc] init];
    model.medicineID = medicineID ?: @"";
    NSString *name = PPVetManagerSafeString(dict[@"name"]);
    NSString *nameEn = PPVetManagerSafeString(dict[@"nameEn"]);
    NSString *title = PPVetManagerSafeString(dict[@"title"]);
    model.title = title.length > 0 ? title : (name.length > 0 ? name : nameEn);
    model.titleEn = nameEn;
    NSString *desc = PPVetManagerSafeString(dict[@"desc"]);
    NSString *descEn = PPVetManagerSafeString(dict[@"descEn"]);
    NSString *legacyDescription = PPVetManagerSafeString(dict[@"description"]);
    model.medicineDescription = legacyDescription.length > 0 ? legacyDescription : (desc.length > 0 ? desc : descEn);
    model.medicineDescriptionEn = descEn;
    model.imageURLsArray = PPVetManagerStringArray(dict[@"imageURLsArray"]);
    model.imageMeta = PPVetManagerDictionaryArray(dict[@"imageMeta"]);
    NSString *imageUrl = PPVetManagerFirstImageURL(dict[@"imageUrl"]);
    if (imageUrl.length == 0) {
        imageUrl = PPVetManagerFirstImageURL(dict[@"imageURLsArray"]);
    }
    model.imageUrl = imageUrl;
    model.blurHash = PPVetManagerSafeString(dict[@"blurHash"]);
    model.vetId = PPVetManagerSafeString(dict[@"vetId"]);
    NSString *ownerID = PPVetManagerOwnerIdentifierForDocument(dict);
    NSString *userId = PPVetManagerSafeString(dict[@"userId"]);
    model.userId = userId.length > 0 ? userId : ownerID;
    model.animalTypes = PPVetManagerStringArray(dict[@"animalTypes"]);
    model.category = PPVetManagerSafeString(dict[@"category"]);
    model.catalogCategoryID = PPVetManagerSafeString(dict[@"AccessoryCategoryID"]);
    model.price = [dict[@"price"] respondsToSelector:@selector(doubleValue)] ? [dict[@"price"] doubleValue] : ([dict[@"finalPrice"] respondsToSelector:@selector(doubleValue)] ? [dict[@"finalPrice"] doubleValue] : 0.0);
    model.currency = PPVetManagerSafeString(dict[@"currency"]).length > 0 ? PPVetManagerSafeString(dict[@"currency"]) : @"QAR";
    model.stockQuantity = [dict[@"quantity"] respondsToSelector:@selector(integerValue)] ? [dict[@"quantity"] integerValue] : ([dict[@"stockQuantity"] respondsToSelector:@selector(integerValue)] ? [dict[@"stockQuantity"] integerValue] : 0);
    BOOL noStock = PPVetManagerBoolFromValue(dict[@"noStock"]);
    model.stockPaused = noStock && model.stockQuantity > 0;
    model.isAvailable = dict[@"isAvailable"] == nil ? (model.stockQuantity > 0 && !noStock) : [dict[@"isAvailable"] boolValue];
    BOOL blocked = PPVetManagerBoolFromValue(dict[@"isBlocked"]);
    BOOL deleted = PPVetManagerBoolFromValue(dict[@"isDeleted"]);
    BOOL archived = PPVetManagerBoolFromValue(dict[@"isArchived"]);
    BOOL active = dict[@"active"] == nil ? YES : PPVetManagerBoolFromValue(dict[@"active"]);
    model.isPublished = dict[@"isPublished"] == nil ? (active && !(blocked || deleted || archived)) : [dict[@"isPublished"] boolValue];
    model.isDisabled = [dict[@"isDisabled"] boolValue] || blocked || deleted || archived;
    model.createdAt = PPVetManagerDateFromValue(dict[@"createdAt"]);
    model.updatedAt = PPVetManagerDateFromValue(dict[@"updatedAt"]);

    model.productFamilyId = PPVetManagerSafeString(dict[@"productFamilyId"]);
    model.variantSchemaVersion = [dict[@"variantSchemaVersion"] respondsToSelector:@selector(integerValue)] ? [dict[@"variantSchemaVersion"] integerValue] : 0;
    model.isVariant = PPVetManagerBoolFromValue(dict[@"isVariant"]);
    model.isDefaultVariant = PPVetManagerBoolFromValue(dict[@"isDefaultVariant"]);
    model.variantSortOrder = [dict[@"variantSortOrder"] respondsToSelector:@selector(integerValue)] ? [dict[@"variantSortOrder"] integerValue] : 0;
    model.revision = [dict[@"revision"] respondsToSelector:@selector(integerValue)] ? [dict[@"revision"] integerValue] : 0;
    NSDictionary *attributes = [dict[@"variantAttributes"] isKindOfClass:NSDictionary.class] ? dict[@"variantAttributes"] : @{};
    model.variantColorDictionary = [attributes[@"color"] isKindOfClass:NSDictionary.class] ? attributes[@"color"] : nil;
    if ([dict[@"selectedOptions"] isKindOfClass:[NSDictionary class]]) {
        model.selectedOptions = dict[@"selectedOptions"];
    }
    if ([dict[@"selectedOptionsSnapshot"] isKindOfClass:[NSArray class]]) {
        model.selectedOptionsSnapshot = PPVetManagerDictionaryArray(dict[@"selectedOptionsSnapshot"]);
    }
    model.variantCombinationKey = PPVetManagerSafeString(dict[@"variantCombinationKey"]);
    model.variantAxis = PPVetManagerSafeString(dict[@"variantAxis"]);
    model.sku = PPVetManagerSafeString(dict[@"sku"]);
    model.barcode = PPVetManagerSafeString(dict[@"barcode"]);
    if ([dict[@"wholesalePrice"] respondsToSelector:@selector(doubleValue)]) {
        model.wholesalePrice = dict[@"wholesalePrice"];
    }
    model.dosageForm = PPVetManagerSafeString(dict[@"dosageForm"]);
    model.strength = PPVetManagerSafeString(dict[@"strength"]);
    model.packSize = PPVetManagerSafeString(dict[@"packSize"]);
    model.volume = PPVetManagerSafeString(dict[@"volume"]);
    model.batchNumber = PPVetManagerSafeString(dict[@"batchNumber"]);
    model.expiryDate = PPVetManagerDateFromValue(dict[@"expiryDate"]);

    return model;
}

- (id)copyWithZone:(NSZone *)zone {
    PPVetMedicineModel *copy = [[PPVetMedicineModel allocWithZone:zone] init];
    copy.medicineID = self.medicineID;
    copy.title = self.title;
    copy.titleEn = self.titleEn;
    copy.medicineDescription = self.medicineDescription;
    copy.medicineDescriptionEn = self.medicineDescriptionEn;
    copy.imageUrl = self.imageUrl;
    copy.imageURLsArray = self.imageURLsArray;
    copy.imageMeta = self.imageMeta;
    copy.revision = self.revision;
    copy.variantColorDictionary = self.variantColorDictionary;
    copy.blurHash = self.blurHash;
    copy.vetId = self.vetId;
    copy.userId = self.userId;
    copy.inventoryOwner = self.inventoryOwner;
    copy.inventoryItemID = self.inventoryItemID;
    copy.inventoryBranch = self.inventoryBranch;
    copy.inventoryGeneration = self.inventoryGeneration;
    copy.creationCommandID = self.creationCommandID;
    copy.photoUpload = self.photoUpload ?: [PPPharmacyPhotoUpload new];
    copy.usesTrackedStock = self.usesTrackedStock;
    copy.stockPaused = self.stockPaused;
    copy.targetsAllSpecies = self.targetsAllSpecies;
    copy.targetBreedIDs = self.targetBreedIDs;
    copy.targetingChanged = self.targetingChanged;
    copy.animalTypes = self.animalTypes;
    copy.category = self.category;
    copy.catalogCategoryID = self.catalogCategoryID;
    copy.price = self.price;
    copy.currency = self.currency;
    copy.stockQuantity = self.stockQuantity;
    copy.isAvailable = self.isAvailable;
    copy.isPublished = self.isPublished;
    copy.isDisabled = self.isDisabled;
    copy.createdAt = self.createdAt;
    copy.updatedAt = self.updatedAt;

    copy.productFamilyId = self.productFamilyId;
    copy.variantSchemaVersion = self.variantSchemaVersion;
    copy.isVariant = self.isVariant;
    copy.isDefaultVariant = self.isDefaultVariant;
    copy.variantSortOrder = self.variantSortOrder;
    copy.selectedOptions = [self.selectedOptions copy];
    copy.selectedOptionsSnapshot = [self.selectedOptionsSnapshot copy];
    copy.variantCombinationKey = self.variantCombinationKey;
    copy.variantAxis = self.variantAxis;
    copy.sku = self.sku;
    copy.barcode = self.barcode;
    copy.wholesalePrice = self.wholesalePrice;
    copy.dosageForm = self.dosageForm;
    copy.strength = self.strength;
    copy.packSize = self.packSize;
    copy.volume = self.volume;
    copy.batchNumber = self.batchNumber;
    copy.expiryDate = self.expiryDate;

    return copy;
}

- (PetAccessory *)asPetAccessory {
    PetAccessory *acc = [[PetAccessory alloc] init];
    acc.accessoryID = self.medicineID ?: @"";
    acc.name = self.title ?: @"";
    acc.nameEn = self.titleEn;
    acc.desc = self.medicineDescription ?: @"";
    acc.descEn = self.medicineDescriptionEn;
    acc.imageURLsArray = [self toDictionary][@"imageURLsArray"];
    acc.imageMeta = self.imageMeta;
    acc.revision = self.revision;
    acc.branchID = self.inventoryBranch;
    acc.variantColorDictionary = self.variantColorDictionary;
    acc.price = @(self.price);
    acc.quantity = self.stockQuantity;
    acc.noStock = self.stockQuantity <= 0;
    acc.accessKindType = AccessTypePetMedicine;
    acc.condition = AccessConditionsNew;
    acc.isNew = YES;
    acc.ownerID = self.userId ?: (self.vetId ?: @"");
    acc.ownerType = [acc.ownerID isEqualToString:@"PUIDPOFFICILAL20262214"] ? @"official" : @"partner";
    acc.showInAppMarket = self.isPublished && !self.isDisabled;
    acc.active = self.isPublished && !self.isDisabled;
    acc.createdAt = self.createdAt;

    acc.productFamilyId = self.productFamilyId;
    acc.variantSchemaVersion = self.variantSchemaVersion;
    acc.isVariant = self.isVariant;
    acc.isDefaultVariant = self.isDefaultVariant;
    acc.variantSortOrder = self.variantSortOrder;
    acc.selectedOptions = self.selectedOptions;
    acc.selectedOptionsSnapshot = self.selectedOptionsSnapshot;
    acc.variantCombinationKey = self.variantCombinationKey;
    acc.variantAxis = self.variantAxis;

    acc.sku = self.sku;
    acc.barcode = self.barcode;
    acc.wholesalePrice = self.wholesalePrice;
    [acc normalizeInventoryState];
    return acc;
}

- (void)applyVariantAccessory:(PetAccessory *)accessory {
    if (!self.pharmacyScopeIsCurrent || ![accessory.ownerID isEqualToString:self.userId] ||
        ![accessory.accessoryID isEqualToString:self.medicineID]) return;
    self.productFamilyId = accessory.productFamilyId;
    self.variantSchemaVersion = accessory.variantSchemaVersion;
    self.isVariant = accessory.isVariant;
    self.isDefaultVariant = accessory.isDefaultVariant;
    self.variantSortOrder = accessory.variantSortOrder;
    self.revision = accessory.revision;
    self.variantColorDictionary = accessory.variantColorDictionary;
    self.selectedOptions = accessory.selectedOptions;
    self.selectedOptionsSnapshot = accessory.selectedOptionsSnapshot;
    self.variantCombinationKey = accessory.variantCombinationKey;
    self.variantAxis = accessory.variantAxis;
    self.sku = accessory.sku;
    self.barcode = accessory.barcode;
    self.price = accessory.price.doubleValue;
    self.wholesalePrice = accessory.wholesalePrice;
    if (!self.usesBranchStock && !self.usesTrackedStock) self.stockQuantity = accessory.quantity;
    self.imageURLsArray = PPVetManagerStringArray(accessory.imageURLsArray);
    self.imageUrl = self.imageURLsArray.firstObject ?: @"";
    self.imageMeta = accessory.imageMeta;
}

- (NSString *)variantOptionDescription {
    PPProviderMarketItem *item = [PPProviderMarketItem fromDictionary:[self toDictionary] itemID:self.medicineID];
    return item.variantOptionLabel;
}

@end

@interface PPVetCompositeListenerRegistration : NSObject <FIRListenerRegistration>
@property (nonatomic, copy) NSArray *registrations;
+ (instancetype)registrationWithRegistrations:(NSArray *)registrations;
@end

@implementation PPVetCompositeListenerRegistration
+ (instancetype)registrationWithRegistrations:(NSArray *)registrations {
    PPVetCompositeListenerRegistration *reg = [[self alloc] init];
    reg.registrations = registrations ?: @[];
    return reg;
}
- (void)remove {
    for (id item in self.registrations) {
        if ([item conformsToProtocol:@protocol(FIRListenerRegistration)]) {
            [(id<FIRListenerRegistration>)item remove];
        }
    }
    self.registrations = @[];
}
@end

@interface PPVetManager ()
@property (nonatomic, strong) FIRFirestore *db;
- (NSDictionary *)marketFieldsForMedicine:(PPVetMedicineModel *)medicine;
@end

@implementation PPVetManager

+ (instancetype)sharedManager {
    static PPVetManager *shared;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[PPVetManager alloc] init];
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
    return [db collectionWithPath:kColVets];
}

- (FIRCollectionReference *)medicineCol {
    FIRFirestore *db = self.db;
    if (!db) return nil;
    return [db collectionWithPath:kColPetAccessories];
}

#pragma mark - Mapping

- (PPVetModel *)_mapDoc:(FIRDocumentSnapshot *)doc {
    return [PPVetModel fromDictionary:doc.data ?: @{} withID:doc.documentID];
}

- (NSArray<PPVetModel *> *)_mapDocs:(NSArray<FIRDocumentSnapshot *> *)docs {
    NSMutableArray<PPVetModel *> *arr = [NSMutableArray arrayWithCapacity:docs.count];
    for (FIRDocumentSnapshot *doc in docs) {
        [arr addObject:[self _mapDoc:doc]];
    }
    return arr;
}

#pragma mark - READ (Strictly Owner-Scoped)

- (NSArray<PPVetModel *> *)_mergedOwnedVetsFromCanonical:(NSArray<FIRDocumentSnapshot *> *)canonicalDocs
                                                  legacy:(NSArray<FIRDocumentSnapshot *> *)legacyDocs
                                                 ownerID:(NSString *)ownerID {
    NSMutableDictionary<NSString *, PPVetModel *> *byID = [NSMutableDictionary dictionary];
    for (FIRDocumentSnapshot *doc in legacyDocs ?: @[]) {
        PPVetModel *vet = [self _mapDoc:doc];
        if ([vet.userID isEqualToString:ownerID]) {
            byID[doc.documentID] = vet;
        }
    }
    for (FIRDocumentSnapshot *doc in canonicalDocs ?: @[]) {
        PPVetModel *vet = [self _mapDoc:doc];
        if ([vet.userID isEqualToString:ownerID]) {
            byID[doc.documentID] = vet;
        }
    }
    return [byID.allValues sortedArrayUsingComparator:^NSComparisonResult(PPVetModel *a, PPVetModel *b) {
        return [(b.createdAt ?: NSDate.distantPast) compare:(a.createdAt ?: NSDate.distantPast)];
    }];
}

- (void)fetchAllVetsWithCompletion:(PPVetArrayBlock)completion {
    NSString *activeUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    if (activeUID.length == 0 || [PPProSessionCoordinator.shared isSuspendedOrLocked]) {
        if (completion) completion(@[], nil);
        return;
    }
    [self fetchVetsForUserID:activeUID completion:completion];
}

- (id<FIRListenerRegistration>)observeAllVets:(PPVetArrayBlock)onChange {
    NSString *activeUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    return [self observeVetsForOwnerID:activeUID onChange:onChange];
}

- (id<FIRListenerRegistration>)observeVetsForOwnerID:(NSString *)ownerID onChange:(PPVetArrayBlock)onChange {
    NSString *safeOwnerID = [ownerID copy] ?: @"";
    PPProSessionCoordinator *session = PPProSessionCoordinator.shared;
    FIRCollectionReference *col = [self col];
    if (safeOwnerID.length == 0 || ![session.activeUID isEqualToString:safeOwnerID] ||
        session.isTransitionInProgress || session.isSuspendedOrLocked || !col) {
        if (onChange) {
            dispatch_async(dispatch_get_main_queue(), ^{ onChange(@[], nil); });
        }
        return nil;
    }

    NSUInteger generation = session.sessionGeneration;
    __block NSArray<FIRDocumentSnapshot *> *canonicalDocs = @[];
    __block NSArray<FIRDocumentSnapshot *> *legacyDocs = @[];
    __block BOOL canonicalReady = NO;
    __block BOOL legacyReady = NO;

    void (^emitMerged)(void) = ^{
        if (!onChange || !canonicalReady || !legacyReady) return;
        if (generation != session.sessionGeneration || ![session.activeUID isEqualToString:safeOwnerID]) return;
        NSArray<PPVetModel *> *merged = [self _mergedOwnedVetsFromCanonical:canonicalDocs legacy:legacyDocs ownerID:safeOwnerID];
        dispatch_async(dispatch_get_main_queue(), ^{
            onChange(merged, nil);
        });
    };

    id<FIRListenerRegistration> canonicalReg = [[col queryWhereField:@"userID" isEqualTo:safeOwnerID]
        addSnapshotListener:^(FIRQuerySnapshot * _Nullable snap, NSError * _Nullable error) {
            if (generation != session.sessionGeneration || ![session.activeUID isEqualToString:safeOwnerID]) return;
            if (error) {
                if (onChange) dispatch_async(dispatch_get_main_queue(), ^{ onChange(nil, error); });
                return;
            }
            canonicalDocs = snap.documents ?: @[];
            canonicalReady = YES;
            emitMerged();
        }];

    id<FIRListenerRegistration> legacyReg = [[col queryWhereField:@"userId" isEqualTo:safeOwnerID]
        addSnapshotListener:^(FIRQuerySnapshot * _Nullable snap, NSError * _Nullable error) {
            if (generation != session.sessionGeneration || ![session.activeUID isEqualToString:safeOwnerID]) return;
            if (error) {
                if (onChange) dispatch_async(dispatch_get_main_queue(), ^{ onChange(nil, error); });
                return;
            }
            legacyDocs = snap.documents ?: @[];
            legacyReady = YES;
            emitMerged();
        }];

    // Composite registration so removing cancels both owner-scoped listeners cleanly.
    return [PPVetCompositeListenerRegistration registrationWithRegistrations:@[
        canonicalReg ?: NSNull.null,
        legacyReg ?: NSNull.null
    ]];
}

- (void)fetchVetsForUserID:(NSString *)userID completion:(PPVetArrayBlock)completion {
    NSString *safeUserID = [userID copy] ?: @"";
    PPProSessionCoordinator *session = PPProSessionCoordinator.shared;
    FIRCollectionReference *col = [self col];
    if (safeUserID.length == 0 || ![session.activeUID isEqualToString:safeUserID] ||
        session.isTransitionInProgress || session.isSuspendedOrLocked || !col) {
        if (completion) completion(@[], nil);
        return;
    }

    dispatch_group_t group = dispatch_group_create();
    __block NSArray<FIRDocumentSnapshot *> *canonicalDocs = @[];
    __block NSArray<FIRDocumentSnapshot *> *legacyDocs = @[];
    __block NSError *firstError = nil;

    dispatch_group_enter(group);
    [[col queryWhereField:@"userID" isEqualTo:safeUserID]
     getDocumentsWithCompletion:^(FIRQuerySnapshot * _Nullable snap, NSError * _Nullable error) {
        if (error && !firstError) firstError = error;
        canonicalDocs = snap.documents ?: @[];
        dispatch_group_leave(group);
    }];

    dispatch_group_enter(group);
    [[col queryWhereField:@"userId" isEqualTo:safeUserID]
     getDocumentsWithCompletion:^(FIRQuerySnapshot * _Nullable snap, NSError * _Nullable error) {
        if (error && !firstError) firstError = error;
        legacyDocs = snap.documents ?: @[];
        dispatch_group_leave(group);
    }];

    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        if (!completion) return;
        if (firstError) {
            completion(nil, firstError);
            return;
        }
        completion([self _mergedOwnedVetsFromCanonical:canonicalDocs legacy:legacyDocs ownerID:safeUserID], nil);
    });
}

- (void)fetchVetByID:(NSString *)vetID completion:(void (^)(PPVetModel * _Nullable, NSError * _Nullable))completion {
    if (vetID.length == 0) {
        if (completion) completion(nil, PPVetError(400, @"Vet ID is required."));
        return;
    }
    NSString *activeUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    if (activeUID.length == 0 || [PPProSessionCoordinator.shared isSuspendedOrLocked]) {
        if (completion) completion(nil, PPVetError(401, @"An active provider session is required."));
        return;
    }
    [[[self col] documentWithPath:vetID] getDocumentWithCompletion:^(FIRDocumentSnapshot * _Nullable snap, NSError * _Nullable error) {
        if (!completion) return;
        if (error) { completion(nil, error); return; }
        if (!snap.exists) { completion(nil, PPVetError(404, @"Vet not found.")); return; }
        PPVetModel *vet = [self _mapDoc:snap];
        if (![vet.userID isEqualToString:activeUID]) {
            completion(nil, PPVetError(403, @"This veterinarian profile is not owned by the active account."));
            return;
        }
        completion(vet, nil);
    }];
}

#pragma mark - WRITE (Strictly Owner-Scoped)

- (void)addVet:(PPVetModel *)vet image:(UIImage *)image completion:(PPVetVoidBlock)completion {
    if (!vet) {
        if (completion) completion(PPVetError(400, @"Vet model is required."));
        return;
    }

    NSString *activeUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    FIRCollectionReference *col = [self col];
    if (activeUID.length == 0 || [PPProSessionCoordinator.shared isSuspendedOrLocked] || !col) {
        if (completion) completion(PPVetError(401, @"An active provider session is required."));
        return;
    }

    NSString *docID = [[NSUUID UUID] UUIDString];
    vet.vetID = docID;
    // Always bind ownership strictly to the authenticated Pro session UID.
    vet.userID = activeUID;

    if (!vet.createdAt) {
        vet.createdAt = [NSDate date];
    }
    vet.updatedAt = [NSDate date];
    vet.readyToContact = vet.readyToContact || vet.phone.length > 0 || vet.whatsapp.length > 0;
    if (vet.verificationStatus.length == 0) {
        vet.verificationStatus = @"pending";
    }
    if (!vet.canEditProfile) {
        vet.canEditProfile = YES;
    }
    if (!vet.canPostServices) {
        vet.canPostServices = YES;
    }

    void (^saveBlock)(NSString *) = ^(NSString *logoURL) {
        vet.logoURL = logoURL.length ? logoURL : vet.logoURL;
        [[col documentWithPath:docID] setData:[vet toDictionary] completion:completion];
    };

    if (image) {
        [self uploadImage:image vetID:docID completion:saveBlock];
    } else {
        saveBlock(@"");
    }
}

- (void)updateVet:(PPVetModel *)vet image:(UIImage *)image completion:(PPVetVoidBlock)completion {
    if (!vet || vet.vetID.length == 0) {
        if (completion) completion(PPVetError(400, @"Valid vet model with ID is required."));
        return;
    }

    NSString *activeUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    FIRCollectionReference *col = [self col];
    if (activeUID.length == 0 || [PPProSessionCoordinator.shared isSuspendedOrLocked] || !col) {
        if (completion) completion(PPVetError(401, @"An active provider session is required."));
        return;
    }
    if (vet.userID.length == 0 || ![vet.userID isEqualToString:activeUID]) {
        if (completion) completion(PPVetError(403, @"This veterinarian profile is not owned by the active account."));
        return;
    }

    vet.updatedAt = [NSDate date];
    vet.readyToContact = vet.readyToContact || vet.phone.length > 0 || vet.whatsapp.length > 0;
    if (vet.verificationStatus.length == 0) {
        vet.verificationStatus = @"pending";
    }

    void (^updateBlock)(NSString *) = ^(NSString *logoURL) {
        vet.logoURL = logoURL.length ? logoURL : vet.logoURL;
        NSMutableDictionary *payload = [[vet toDictionary] mutableCopy];
        // Never allow non-staff partner updates to mutate locked subscription/verification fields.
        if (![activeUID isEqualToString:@"PUIDPOFFICILAL20262214"]) {
            [payload removeObjectsForKeys:@[
                @"subscriptionTier", @"subscriptionActive", @"subscriptionStartDate", @"subscriptionEndDate",
                @"verificationStatus", @"isDisabled", @"canEditProfile", @"canPostServices", @"canPostMedicines"
            ]];
        }
        [[col documentWithPath:vet.vetID] setData:payload merge:YES completion:completion];
    };

    if (image) {
        [self uploadImage:image vetID:vet.vetID completion:updateBlock];
    } else {
        updateBlock(@"");
    }
}

- (void)deleteVet:(PPVetModel *)vet completion:(PPVetVoidBlock)completion {
    if (!vet || vet.vetID.length == 0) {
        if (completion) completion(PPVetError(400, @"Vet ID is required for deletion."));
        return;
    }
    NSString *activeUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    FIRCollectionReference *col = [self col];
    if (activeUID.length == 0 || [PPProSessionCoordinator.shared isSuspendedOrLocked] || !col) {
        if (completion) completion(PPVetError(401, @"An active provider session is required."));
        return;
    }
    if (vet.userID.length == 0 || ![vet.userID isEqualToString:activeUID]) {
        if (completion) completion(PPVetError(403, @"This veterinarian profile is not owned by the active account."));
        return;
    }
    [[col documentWithPath:vet.vetID] deleteDocumentWithCompletion:completion];
}

#pragma mark - Admin Toggles (Owner-Verified)

- (void)setDisabled:(BOOL)disabled forVetID:(NSString *)vetID completion:(PPVetVoidBlock)completion {
    if (vetID.length == 0) {
        if (completion) completion(PPVetError(400, @"Vet ID is missing."));
        return;
    }
    NSString *activeUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    FIRCollectionReference *col = [self col];
    if (activeUID.length == 0 || [PPProSessionCoordinator.shared isSuspendedOrLocked] || !col) {
        if (completion) completion(PPVetError(401, @"An active provider session is required."));
        return;
    }
    FIRDocumentReference *docRef = [col documentWithPath:vetID];
    [docRef getDocumentWithCompletion:^(FIRDocumentSnapshot * _Nullable snap, NSError * _Nullable error) {
        if (error) { if (completion) completion(error); return; }
        if (!snap.exists) { if (completion) completion(PPVetError(404, @"Vet not found.")); return; }
        PPVetModel *existing = [self _mapDoc:snap];
        if (![existing.userID isEqualToString:activeUID]) {
            if (completion) completion(PPVetError(403, @"This veterinarian profile is not owned by the active account."));
            return;
        }
        [docRef updateData:@{
            @"isDisabled": @(disabled),
            @"updatedAt": [FIRTimestamp timestamp]
        } completion:completion];
    }];
}

- (void)updateSubscriptionForVetID:(NSString *)vetID
                              tier:(NSInteger)tier
                            active:(BOOL)active
                         startDate:(NSDate *)startDate
                           endDate:(NSDate *)endDate
                        completion:(PPVetVoidBlock)completion {
    if (vetID.length == 0) {
        if (completion) completion(PPVetError(400, @"Vet ID is missing."));
        return;
    }
    NSString *activeUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    FIRCollectionReference *col = [self col];
    if (activeUID.length == 0 || [PPProSessionCoordinator.shared isSuspendedOrLocked] || !col) {
        if (completion) completion(PPVetError(401, @"An active provider session is required."));
        return;
    }
    FIRDocumentReference *docRef = [col documentWithPath:vetID];
    [docRef getDocumentWithCompletion:^(FIRDocumentSnapshot * _Nullable snap, NSError * _Nullable error) {
        if (error) { if (completion) completion(error); return; }
        if (!snap.exists) { if (completion) completion(PPVetError(404, @"Vet not found.")); return; }
        PPVetModel *existing = [self _mapDoc:snap];
        if (![existing.userID isEqualToString:activeUID]) {
            if (completion) completion(PPVetError(403, @"This veterinarian profile is not owned by the active account."));
            return;
        }
        NSMutableDictionary *data = [@{
            @"subscriptionTier":   @(tier),
            @"subscriptionActive": @(active),
            @"updatedAt":          [FIRTimestamp timestamp]
        } mutableCopy];
        if (startDate) data[@"subscriptionStartDate"] = startDate;
        if (endDate) data[@"subscriptionEndDate"] = endDate;
        [docRef updateData:data completion:completion];
    }];
}

#pragma mark - Image Upload

- (void)uploadImage:(UIImage *)image vetID:(NSString *)vetID completion:(void (^)(NSString *))completion {
    NSData *imageData = UIImagePNGRepresentation(image);
    if (!imageData) {
        if (completion) completion(@"");
        return;
    }
    FIRStorage *storage = [PPProSessionCoordinator.shared activeStorage];
    if (!storage) {
        if (completion) completion(@"");
        return;
    }
    NSString *path = [NSString stringWithFormat:@"vets/%@.png", vetID];
    FIRStorageReference *ref = [[storage reference] child:path];
    FIRStorageMetadata *meta = [[FIRStorageMetadata alloc] init];
    meta.contentType = @"image/png";
    meta.customMetadata = @{
        @"uploaded_by": [PPProSessionCoordinator.shared activeUID] ?: @"",
        @"entity_type": @"veterinarian",
        @"entity_id": vetID ?: @""
    };

    [ref putData:imageData metadata:meta completion:^(FIRStorageMetadata * _Nullable metadata, NSError * _Nullable error) {
        if (error) {
            DLog(@"[PPVetManager] image upload error: %@", error.localizedDescription);
            if (completion) completion(@"");
            return;
        }
        [ref downloadURLWithCompletion:^(NSURL * _Nullable URL, NSError * _Nullable error) {
            if (completion) completion(URL.absoluteString ?: @"");
        }];
    }];
}

- (void)uploadMedicineImage:(UIImage *)image forMedicine:(PPVetMedicineModel *)medicine
                 completion:(void (^)(NSString *))completion {
    if (!medicine.pharmacyScopeIsCurrent) {
        completion(@"");
        return;
    }

    // Reuse a successful upload on retry so the create command's payload stays stable.
    PPPharmacyPhotoUpload *upload = medicine.photoUpload;
    if (upload.image == image && upload.url.length) {
        completion(upload.url);
        return;
    }
    UIImage *uploadImage = image;
    CGFloat maxDim = 2048.0;
    CGSize size = image.size;
    if (size.width > maxDim || size.height > maxDim) {
        CGFloat scale = maxDim / MAX(size.width, size.height);
        CGSize targetSize = CGSizeMake(floor(size.width * scale), floor(size.height * scale));
        UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat];
        fmt.scale = 1.0;
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:targetSize format:fmt];
        uploadImage = [renderer imageWithActions:^(UIGraphicsImageRendererContext * _Nonnull ctx) {
            [image drawInRect:(CGRect){CGPointZero, targetSize}];
        }];
    }
    NSData *imageData = UIImageJPEGRepresentation(uploadImage, 0.85);
    NSString *ext = @"jpg";
    NSString *contentType = @"image/jpeg";
    if (!imageData) {
        imageData = UIImagePNGRepresentation(uploadImage);
        ext = @"png";
        contentType = @"image/png";
    }
    if (!imageData) {
        if (completion) completion(@"");
        return;
    }
    FIRStorage *storage = [PPProSessionCoordinator.shared activeStorage];
    if (!storage) {
        if (completion) completion(@"");
        return;
    }
    // Stage a separate object so a failed revision check cannot replace the live photo.
    NSString *path = [NSString stringWithFormat:@"petAccessories/%@.%@", NSUUID.UUID.UUIDString, ext];
    FIRStorageReference *ref = [[storage reference] child:path];
    FIRStorageMetadata *meta = [[FIRStorageMetadata alloc] init];
    meta.contentType = contentType;
    NSString *uploaderUID = [PPProSessionCoordinator.shared activeUID] ?: (medicine.userId ?: @"");
    meta.customMetadata = @{
        @"uploaded_by": uploaderUID,
        @"entity_type": @"medicine",
        @"entity_id": medicine.medicineID.length ? medicine.medicineID : medicine.creationCommandID
    };

    [ref putData:imageData metadata:meta completion:^(FIRStorageMetadata * _Nullable metadata, NSError * _Nullable error) {
        if (error) {
            DLog(@"[PPVetManager] medicine image upload error: %@", error.localizedDescription);
            dispatch_async(dispatch_get_main_queue(), ^{ completion(@""); });
            return;
        }
        [ref downloadURLWithCompletion:^(NSURL * _Nullable URL, NSError * _Nullable error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                NSString *url = !error && medicine.pharmacyScopeIsCurrent ? (URL.absoluteString ?: @"") : @"";
                if (url.length) {
                    upload.image = image;
                    upload.url = url;
                }
                completion(url);
            });
        }];
    }];
}

- (void)fetchMedicinesForVetID:(NSString *)vetID completion:(void (^)(NSArray<PPVetMedicineModel *> * _Nullable, NSError * _Nullable))completion {
    NSString *safeVetID = vetID ?: @"";
    NSString *activeUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    if (safeVetID.length == 0 || activeUID.length == 0) {
        if (completion) completion(@[], nil);
        return;
    }
    NSString *branchID = PPProviderMarketplaceManager.sharedManager.activeInventoryBranchID;
    [self fetchMedicinesForUserID:activeUID branchID:branchID completion:^(NSArray<PPVetMedicineModel *> * _Nullable medicines, NSError * _Nullable error) {
        if (!completion) return;
        if (error) { completion(nil, error); return; }
        NSMutableArray<PPVetMedicineModel *> *filtered = [NSMutableArray array];
        for (PPVetMedicineModel *med in medicines ?: @[]) {
            if ([med.vetId isEqualToString:safeVetID]) {
                [filtered addObject:med];
            }
        }
        completion(filtered.copy, nil);
    }];
}

- (void)fetchMedicinesForUserID:(NSString *)userID completion:(void (^)(NSArray<PPVetMedicineModel *> * _Nullable, NSError * _Nullable))completion {
    [self fetchMedicinesForUserID:userID branchID:PPProviderMarketplaceManager.sharedManager.activeInventoryBranchID completion:completion];
}

- (void)fetchMedicinesForUserID:(NSString *)userID
                       branchID:(NSString * _Nullable)branchID
                     completion:(void (^)(NSArray<PPVetMedicineModel *> * _Nullable, NSError * _Nullable))completion {
    PPProSessionCoordinator *session = PPProSessionCoordinator.shared;
    NSString *uid = [userID copy] ?: @"";
    NSUInteger generation = session.sessionGeneration;
    if (!uid.length || ![session.activeUID isEqualToString:uid] || session.isTransitionInProgress || session.isSuspendedOrLocked) {
        if (completion) completion(nil, PPVetError(401, @"Provider session unavailable."));
        return;
    }
    // Route strictly through server-authorized `providerListInventoryV1` with kindFilter="pharmacy"
    // so both partners and Official Pure Pets (branch-scoped via branchInventory) get authoritative data.
    [[PPProviderMarketplaceManager sharedManager] fetchRawInventoryForOwnerID:uid
                                                                     branchID:branchID
                                                                   kindFilter:@"pharmacy"
                                                                   completion:^(NSArray<NSDictionary<NSString *, id> *> * _Nullable rawItems, NSError * _Nullable error) {
        if (!completion) return;
        if (generation != session.sessionGeneration || ![session.activeUID isEqualToString:uid] || session.isTransitionInProgress || session.isSuspendedOrLocked) {
            completion(nil, PPVetError(401, @"Provider session changed."));
            return;
        }
        if (error) { completion(nil, error); return; }
        NSMutableArray<PPVetMedicineModel *> *items = [NSMutableArray arrayWithCapacity:rawItems.count];
        for (NSDictionary *data in rawItems ?: @[]) {
            NSString *itemID = PPVetManagerSafeString(data[@"itemID"]);
            if (!itemID.length || ![PPVetManagerSafeString(data[@"ownerID"]) isEqualToString:uid]) continue;
            if ([data[@"accessKindType"] integerValue] != PPVetMedicineAccessKindType) continue;
            if ([data[@"isBlocked"] isEqual:@YES] || [data[@"isDeleted"] isEqual:@YES]) continue;
            NSString *branch = PPVetManagerSafeString(data[@"branchId"]);
            if (![branch isEqualToString:branchID ?: @""] ||
                (branch.length && (![data[@"branchStockConfirmed"] isEqual:@YES] || ![data[@"quantity"] isKindOfClass:NSNumber.class]))) {
                completion(nil, PPVetError(409, kLang(@"Rx_ScopeChanged")));
                return;
            }
            PPVetMedicineModel *item = [PPVetMedicineModel fromDictionary:data withID:itemID];
            item.userId = uid; // Only the validated canonical ownerID is authoritative.
            item.inventoryOwner = uid;
            item.inventoryItemID = itemID;
            item.inventoryBranch = branch;
            item.inventoryGeneration = generation;
            item.usesTrackedStock = [@[@"unit", @"lot"] containsObject:data[@"inventoryTrackingPolicy"] ?: @""];
            item.targetsAllSpecies = [data[@"isAllCategories"] boolValue];
            // Official inventory uses catalog taxonomy. Older partner medicines use animalTypes.
            if (item.usesOfficialCatalog || !item.animalTypes.count) {
                NSArray *ids = PPVetManagerStringArray(data[@"petMainCategoryIDs"]);
                if (!ids.count && [data[@"petMainCategoryID"] integerValue] > 0) ids = @[PPVetManagerSafeString(data[@"petMainCategoryID"])];
                if (ids.count) item.animalTypes = ids;
            }
            if (![data[@"isAllSubCategories"] boolValue]) {
                NSArray *breeds = [data[@"petSubCategoryIDs"] isKindOfClass:NSArray.class] ? data[@"petSubCategoryIDs"] : @[];
                if (!breeds.count && [data[@"petSubCategoryID"] integerValue] > 0) breeds = @[data[@"petSubCategoryID"]];
                item.targetBreedIDs = breeds;
            }
            if ([data[@"showInAppMarket"] isKindOfClass:NSNumber.class] &&
                (item.usesOfficialCatalog || !item.productFamilyId.length || item.isDefaultVariant)) {
                item.isPublished = [data[@"showInAppMarket"] boolValue] && !item.isDisabled &&
                    (item.usesOfficialCatalog || !data[@"isPublished"] || [data[@"isPublished"] boolValue]);
            }
            if (branch.length) item.isAvailable = item.stockQuantity > 0 && item.isPublished;
            [items addObject:item];
        }
        completion(items.copy, nil);
    }];
}

- (void)addMedicine:(PPVetMedicineModel *)medicine image:(UIImage *)image completion:(PPVetVoidBlock)completion {
    if (!medicine) {
        if (completion) completion(PPVetError(400, @"Medicine model is required."));
        return;
    }

    // The options studio stages a real item. Final Save must update that exact
    // item instead of creating a second medicine detached from its family.
    if (medicine.medicineID.length > 0) {
        [self updateMedicine:medicine image:image completion:completion];
        return;
    }
    if (!medicine.pharmacyScopeIsCurrent || !medicine.creationCommandID.length) {
        if (completion) completion(PPVetError(403, kLang(@"Rx_ScopeChanged")));
        return;
    }
    medicine.isAvailable = medicine.isAvailable && medicine.isPublished && !medicine.isDisabled && medicine.stockQuantity > 0;
    medicine.updatedAt = [NSDate date];
    if (!medicine.createdAt) {
        medicine.createdAt = medicine.updatedAt;
    }

    void (^saveBlock)(NSString *) = ^(NSString *imageURL) {
        // Uploads can outlive the editor's account or branch.
        if (!medicine.pharmacyScopeIsCurrent || (image && !imageURL.length)) {
            if (completion) completion(PPVetError(409, medicine.pharmacyScopeIsCurrent
                ? kLang(@"Rx_UploadFailed") : kLang(@"Rx_ScopeChanged")));
            return;
        }
        if (imageURL.length > 0) {
            medicine.imageUrl = imageURL;
        }
        NSMutableDictionary *fields = [[self marketFieldsForMedicine:medicine] mutableCopy];
        fields[@"commandId"] = medicine.creationCommandID;
        fields[@"branchId"] = medicine.inventoryBranch;
        fields[@"accessKindType"] = @4;
        fields[@"showInAppMarket"] = @(medicine.isPublished && !medicine.isDisabled);
        [[PPProviderMarketplaceManager sharedManager] createMarketItem:fields completion:^(BOOL success, NSString *itemID, NSString *message, NSError *error) {
            if (success && itemID.length > 0) {
                medicine.medicineID = itemID;
                medicine.inventoryItemID = itemID;
                medicine.revision = 1;
            }
            if (completion) completion(error ?: (success && itemID.length > 0 ? nil : PPVetError(500, kLang(@"ProInventory_SaveFailed"))));
        }];
    };

    if (image) {
        [self uploadMedicineImage:image forMedicine:medicine completion:saveBlock];
    } else {
        saveBlock(@"");
    }
}

- (void)updateMedicine:(PPVetMedicineModel *)medicine image:(UIImage *)image completion:(PPVetVoidBlock)completion {
    if (!medicine || medicine.medicineID.length == 0) {
        if (completion) completion(PPVetError(400, @"Valid medicine model with ID is required."));
        return;
    }
    if (!medicine.pharmacyScopeIsCurrent) {
        if (completion) completion(PPVetError(403, kLang(@"Rx_ScopeChanged")));
        return;
    }
    medicine.isAvailable = medicine.isAvailable && medicine.isPublished && !medicine.isDisabled && medicine.stockQuantity > 0;
    medicine.updatedAt = [NSDate date];

    void (^updateBlock)(NSString *) = ^(NSString *imageURL) {
        // Uploads can outlive the editor's account or branch.
        if (!medicine.pharmacyScopeIsCurrent || (image && !imageURL.length)) {
            if (completion) completion(PPVetError(409, medicine.pharmacyScopeIsCurrent
                ? kLang(@"Rx_UploadFailed") : kLang(@"Rx_ScopeChanged")));
            return;
        }
        if (imageURL.length > 0) {
            NSMutableArray *images = [medicine.imageURLsArray mutableCopy];
            [images removeObject:medicine.imageUrl];
            medicine.imageURLsArray = images.copy;
            medicine.imageUrl = imageURL;
            medicine.blurHash = @"";
        }
        [[PPProviderMarketplaceManager sharedManager] updateMarketItem:medicine.medicineID fields:[self marketFieldsForMedicine:medicine] completion:^(BOOL success, NSString *message, NSError *error) {
            if (success) {
                medicine.revision += 1;
                if (medicine.targetingChanged) {
                    medicine.targetsAllSpecies = NO;
                    medicine.targetingChanged = NO;
                }
            }
            if (completion) completion(error ?: (success ? nil : PPVetError(500, kLang(@"ProInventory_SaveFailed"))));
        }];
    };

    if (image) {
        [self uploadMedicineImage:image forMedicine:medicine completion:updateBlock];
    } else {
        updateBlock(@"");
    }
}

- (void)deleteMedicine:(PPVetMedicineModel *)medicine completion:(PPVetVoidBlock)completion {
    if (!medicine || medicine.medicineID.length == 0) {
        if (completion) completion(PPVetError(400, @"Medicine ID is required for deletion."));
        return;
    }
    if (!medicine.pharmacyScopeIsCurrent) {
        if (completion) completion(PPVetError(403, kLang(@"Rx_ScopeChanged")));
        return;
    }
    [[PPProviderMarketplaceManager sharedManager] archiveMarketItemWithID:medicine.medicineID completion:^(BOOL success, NSString *message, NSError *error) {
        if (completion) completion(error ?: (success ? nil : PPVetError(500, kLang(@"ProInventory_SaveFailed"))));
    }];
}

- (NSDictionary *)marketFieldsForMedicine:(PPVetMedicineModel *)medicine {
    NSDictionary *model = [medicine toDictionary];
    NSMutableDictionary *fields = [NSMutableDictionary dictionary];
    for (NSString *key in @[@"name", @"nameEn", @"desc", @"descEn", @"price", @"quantity", @"imageURLsArray", @"barcode", @"sku", @"wholesalePrice", @"dosageForm", @"strength", @"packSize", @"volume", @"batchNumber", @"category", @"animalTypes", @"vetId", @"blurHash", @"isPublished", @"isAvailable", @"condition", @"isNew"]) {
        if (model[key]) fields[key] = model[key];
    }
    // Pharmacy medicines and care products are always sold as new on both create and edit.
    fields[@"condition"] = @(AccessConditionsNew);
    fields[@"isNew"] = @YES;
    for (NSString *key in @[@"barcode", @"sku", @"dosageForm", @"strength", @"packSize", @"volume", @"batchNumber"]) {
        fields[key] = model[key] ?: @"";
    }
    if (medicine.catalogCategoryID.length) fields[@"AccessoryCategoryID"] = medicine.catalogCategoryID;
    fields[@"wholesalePrice"] = medicine.wholesalePrice ?: NSNull.null;
    fields[@"expiryDate"] = medicine.expiryDate ? @(medicine.expiryDate.timeIntervalSince1970) : NSNull.null;
    if (medicine.medicineID.length > 0) {
        fields[@"expectedRevision"] = @(medicine.revision);
        [fields removeObjectForKey:@"vetId"];
        // A branch balance or a tracked lot is never a catalog quantity.
        if (medicine.usesBranchStock || medicine.usesTrackedStock || medicine.stockPaused) [fields removeObjectForKey:@"quantity"];
        if (medicine.usesBranchStock) [fields removeObjectForKey:@"isAvailable"];
    }
    if (medicine.usesOfficialCatalog) {
        fields[@"showInAppMarket"] = @(medicine.isPublished && !medicine.isDisabled);
    }
    if (!medicine.medicineID.length || medicine.targetingChanged) {
        NSMutableArray<NSNumber *> *species = [NSMutableArray array];
        for (NSString *value in medicine.animalTypes) {
            if (value.integerValue > 0) [species addObject:@(value.integerValue)];
        }
        fields[@"petMainCategoryID"] = species.firstObject ?: @0;
        fields[@"petMainCategoryIDs"] = species;
        fields[@"isAllCategories"] = @NO;
        fields[@"petSubCategoryID"] = medicine.targetBreedIDs.firstObject ?: @0;
        fields[@"petSubCategoryIDs"] = medicine.targetBreedIDs;
        fields[@"isAllSubCategories"] = @(medicine.targetBreedIDs.count == 0);
    } else {
        [fields removeObjectForKey:@"animalTypes"];
    }
    return fields.copy;
}

#pragma mark - Count

- (id<FIRListenerRegistration>)listenVetCount:(PPVetCountBlock)block {
    NSString *activeUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    return [self observeVetsForOwnerID:activeUID onChange:^(NSArray<PPVetModel *> * _Nullable vets, NSError * _Nullable error) {
        if (!block) return;
        block(error ? 0 : (NSInteger)vets.count);
    }];
}

@end
