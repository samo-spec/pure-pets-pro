#import <Foundation/Foundation.h>

@class PPProviderMarketItem;
@protocol FIRListenerRegistration;
@class UIImage;

NS_ASSUME_NONNULL_BEGIN

@interface PPMarketplaceBranch : NSObject
@property (nonatomic, copy, nullable) NSString *branchID;
@property (nonatomic, copy, nullable) NSString *code;
@property (nonatomic, copy, nullable) NSString *nameAr;
@property (nonatomic, copy, nullable) NSString *nameEn;
@property (nonatomic, copy, nullable) NSString *address;
@property (nonatomic, copy, nullable) NSString *phone;
@property (nonatomic, assign) double latitude;
@property (nonatomic, assign) double longitude;
@property (nonatomic, copy, nullable) NSString *locationPoints;
@property (nonatomic, assign) BOOL hasCoordinates;
@property (nonatomic, copy, nullable) NSString *stockMode;
@property (nonatomic, copy, nullable) NSString *operatingHours;
@property (nonatomic, copy, nullable) NSString *crNumber;
@property (nonatomic, copy, nullable) NSString *taxNumber;
@property (nonatomic, assign) BOOL active;
@property (nonatomic, assign) BOOL defaultBranch;
+ (instancetype)branchFromDictionary:(nullable NSDictionary *)dictionary;
- (NSString *)displayName;
- (NSDictionary *)pickupAddressPayload;
@end

@interface PPProviderMarketplaceManager : NSObject

+ (instancetype)sharedManager;

- (void)fetchInventoryForOwnerID:(NSString *)ownerID
                         branchID:(nullable NSString *)branchID
                        onChange:(nullable void (^)(NSArray<PPProviderMarketItem *> * _Nullable items, NSError * _Nullable error))onChange;

- (void)createMarketItem:(NSDictionary *)fields
              completion:(nullable void (^)(BOOL success, NSString * _Nullable itemID, NSString * _Nullable message, NSError * _Nullable error))completion;

- (void)updateMarketItem:(NSString *)itemID
                  fields:(NSDictionary *)fields
              completion:(nullable void (^)(BOOL success, NSString * _Nullable message, NSError * _Nullable error))completion;

- (void)updateMarketStock:(NSString *)itemID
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
