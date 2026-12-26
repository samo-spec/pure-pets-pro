#import <Foundation/Foundation.h>

@class PPProviderMarketItem;
@protocol FIRListenerRegistration;
@class UIImage;

NS_ASSUME_NONNULL_BEGIN

@interface PPMarketplaceBranch : NSObject
@property (nonatomic, copy, nullable) NSString *branchID;
@property (nonatomic, copy, nullable) NSString *code;
@property (nonatomic, copy, nullable) NSString *ownerType;
@property (nonatomic, copy, nullable) NSString *providerID;
@property (nonatomic, copy, nullable) NSString *ownerID;
@property (nonatomic, copy, nullable) NSString *branchScope;
@property (nonatomic, copy, nullable) NSString *nameAr;
@property (nonatomic, copy, nullable) NSString *nameEn;
@property (nonatomic, copy, nullable) NSString *address;
@property (nonatomic, copy, nullable) NSString *city;
@property (nonatomic, copy, nullable) NSString *zoneNumber;
@property (nonatomic, copy, nullable) NSString *streetNumber;
@property (nonatomic, copy, nullable) NSString *buildingNumber;
@property (nonatomic, copy, nullable) NSString *countryCode;
@property (nonatomic, copy, nullable) NSString *timezone;
@property (nonatomic, copy, nullable) NSString *currency;
@property (nonatomic, copy, nullable) NSString *phone;
@property (nonatomic, copy, nullable) NSString *whatsapp;
@property (nonatomic, copy, nullable) NSString *email;
@property (nonatomic, assign) double latitude;
@property (nonatomic, assign) double longitude;
@property (nonatomic, copy, nullable) NSString *locationPoints;
@property (nonatomic, assign) BOOL hasCoordinates;
@property (nonatomic, copy, nullable) NSString *stockMode;
@property (nonatomic, copy, nullable) NSString *operatingHours;
@property (nonatomic, copy, nullable) NSDictionary<NSString *, NSDictionary<NSString *, id> *> *operatingSchedule;
@property (nonatomic, copy, nullable) NSDictionary<NSString *, NSNumber *> *capabilities;
@property (nonatomic, copy, nullable) NSString *crNumber;
@property (nonatomic, copy, nullable) NSString *taxNumber;
@property (nonatomic, assign) BOOL active;
@property (nonatomic, assign) BOOL defaultBranch;
@property (nonatomic, assign) BOOL consumerAppStock;
@property (nonatomic, assign) BOOL deletedBranch;
@property (nonatomic, assign) NSInteger schemaVersion;
@property (nonatomic, assign) NSInteger revision;
+ (instancetype)branchFromDictionary:(nullable NSDictionary *)dictionary;
- (NSString *)displayName;
- (NSDictionary *)pickupAddressPayload;
@end

@interface PPProviderMarketplaceManager : NSObject

+ (instancetype)sharedManager;

@property (nonatomic, copy, nullable) NSString *activeOfficialBranchID;
@property (nonatomic, copy, nullable) NSString *activeInventoryBranchID;
- (void)transferStock:(NSString *)itemID
             branchID:(NSString *)branchID
          destination:(NSString *)destination
             quantity:(NSInteger)quantity
     expectedRevision:(NSInteger)revision
            commandID:(NSString *)commandID
           completion:(void (^)(BOOL, NSString * _Nullable, NSError * _Nullable))completion;
- (BOOL)isOfficialSuperAdminSession;

- (void)fetchInventoryForOwnerID:(NSString *)ownerID
                         branchID:(nullable NSString *)branchID
                        onChange:(nullable void (^)(NSArray<PPProviderMarketItem *> * _Nullable items, NSError * _Nullable error))onChange;

- (void)fetchInventoryForOwnerID:(NSString *)ownerID
                         branchID:(nullable NSString *)branchID
                       kindFilter:(nullable NSString *)kindFilter
                        onChange:(nullable void (^)(NSArray<PPProviderMarketItem *> * _Nullable items, NSError * _Nullable error))onChange;

- (void)fetchRawInventoryForOwnerID:(NSString *)ownerID
                           branchID:(nullable NSString *)branchID
                         kindFilter:(nullable NSString *)kindFilter
                         completion:(nullable void (^)(NSArray<NSDictionary<NSString *, id> *> * _Nullable items, NSError * _Nullable error))completion;

- (void)createMarketItem:(NSDictionary *)fields
              completion:(nullable void (^)(BOOL success, NSString * _Nullable itemID, NSString * _Nullable message, NSError * _Nullable error))completion;

- (void)updateMarketItem:(NSString *)itemID
                  fields:(NSDictionary *)fields
              completion:(nullable void (^)(BOOL success, NSString * _Nullable message, NSError * _Nullable error))completion;

- (void)adjustOfficialPharmacyStock:(NSString *)itemID
                          branchID:(NSString *)branchID
                     fromAvailable:(NSInteger)previous
                       toAvailable:(NSInteger)target
                        completion:(void (^)(BOOL success, NSString * _Nullable message, NSError * _Nullable error))completion;

- (void)listOfficialPharmacyLots:(NSString *)itemID
                        branchID:(NSString *)branchID
                      completion:(void (^)(NSArray<NSDictionary *> * _Nullable lots, NSError * _Nullable error))completion;

- (void)updateMarketStock:(NSString *)itemID
                branchID:(nullable NSString *)branchID
        previousQuantity:(NSInteger)previousQuantity
                quantity:(NSInteger)quantity
         expectedRevision:(NSInteger)expectedRevision
               commandID:(NSString *)commandID
              completion:(nullable void (^)(BOOL success, NSString * _Nullable message, NSError * _Nullable error))completion;

- (void)updateMarketOffer:(NSString *)itemID
         discountPercent:(double)discountPercent
          discountAmount:(double)discountAmount
                hasOffer:(BOOL)hasOffer
              completion:(nullable void (^)(BOOL success, NSString * _Nullable message, NSError * _Nullable error))completion;

- (void)archiveMarketItemWithID:(NSString *)itemID
                     completion:(nullable void (^)(BOOL success, NSString * _Nullable message, NSError * _Nullable error))completion;

- (void)publishMarketItemWithID:(NSString *)itemID
                     completion:(nullable void (^)(BOOL success, NSString * _Nullable message, NSError * _Nullable error))completion;

- (void)listMarketplaceBranchesWithCompletion:(nullable void (^)(NSArray<PPMarketplaceBranch *> * _Nullable branches, NSError * _Nullable error))completion;
- (void)listBranchesIncludingInactive:(BOOL)includeInactive
                           completion:(nullable void (^)(NSArray<PPMarketplaceBranch *> * _Nullable branches, BOOL readOnly, NSError * _Nullable error))completion;
- (void)saveBranchPayload:(NSDictionary *)payload
               completion:(nullable void (^)(BOOL success, PPMarketplaceBranch * _Nullable branch, NSString * _Nullable message, NSError * _Nullable error))completion;
- (void)setDefaultBranchID:(NSString *)branchID
          expectedRevision:(NSInteger)expectedRevision
                completion:(nullable void (^)(BOOL success, NSString * _Nullable message, NSError * _Nullable error))completion;
- (void)setMarketplaceBranchID:(NSString *)branchID
                        active:(BOOL)active
              expectedRevision:(NSInteger)expectedRevision
                    completion:(nullable void (^)(BOOL success, NSString * _Nullable message, NSError * _Nullable error))completion;
- (void)archiveBranchID:(NSString *)branchID
       expectedRevision:(NSInteger)expectedRevision
             completion:(nullable void (^)(BOOL success, NSString * _Nullable message, NSError * _Nullable error))completion;
- (void)saveMarketplaceBranchWithID:(nullable NSString *)branchID
                             nameAr:(NSString *)nameAr
                             nameEn:(NSString *)nameEn
                            address:(NSString *)address
                              phone:(NSString *)phone
                          isDefault:(BOOL)isDefault
                         completion:(nullable void (^)(BOOL success, NSString * _Nullable message, NSError * _Nullable error))completion;
- (void)saveMarketplaceBranchWithID:(nullable NSString *)branchID
                             nameAr:(NSString *)nameAr
                             nameEn:(NSString *)nameEn
                            address:(NSString *)address
                              phone:(NSString *)phone
                           latitude:(double)latitude
                          longitude:(double)longitude
                     locationPoints:(nullable NSString *)locationPoints
                          stockMode:(nullable NSString *)stockMode
                     operatingHours:(nullable NSString *)operatingHours
                           crNumber:(nullable NSString *)crNumber
                          taxNumber:(nullable NSString *)taxNumber
                          isDefault:(BOOL)isDefault
                         completion:(nullable void (^)(BOOL success, NSString * _Nullable message, NSError * _Nullable error))completion;
- (void)setMarketplaceBranchID:(NSString *)branchID
                        active:(BOOL)active
                    completion:(nullable void (^)(BOOL success, NSString * _Nullable message, NSError * _Nullable error))completion;

@end

NS_ASSUME_NONNULL_END
