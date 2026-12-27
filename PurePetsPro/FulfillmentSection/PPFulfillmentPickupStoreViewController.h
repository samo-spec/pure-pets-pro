#import <UIKit/UIKit.h>
@class PPFulfillmentModel;

NS_ASSUME_NONNULL_BEGIN

/// Ephemeral review of Infra's authorized pickup projection. Does not dispatch.
@interface PPFulfillmentPickupStoreViewController : UIViewController
- (instancetype)initWithFulfillment:(PPFulfillmentModel *)fulfillment
                        completion:(void (^ _Nullable)(NSString * _Nullable branchID))completion;
- (instancetype)initWithPartnerFulfillment:(PPFulfillmentModel *)fulfillment
                                completion:(void (^)(NSDictionary<NSString *, NSString *> *choice))completion;
/// Both blocks are owned by the presenting detail and must recheck the session.
@property (nonatomic, copy, nullable) BOOL (^canOpenSetup)(NSString *route);
@property (nonatomic, copy, nullable) void (^openSetup)(NSString *route);
@end

NS_ASSUME_NONNULL_END
