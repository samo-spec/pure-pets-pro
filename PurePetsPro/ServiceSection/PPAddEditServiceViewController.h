//
//  PPAddEditServiceViewController.h
//  PurePetsPro
//
//  Service details and pricing editor with a shared customer preview.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@class PPServiceModel;

@interface PPAddEditServiceViewController : UIViewController

@property (nonatomic, strong, nullable) PPServiceModel *serviceToEdit;
/// Sends the confirmed draft back to a detail screen that does not observe the offer.
@property (nonatomic, copy, nullable) void (^onSaved)(PPServiceModel *service);

- (instancetype)initWithService:(PPServiceModel * _Nullable)service;
- (instancetype)initWithTemplate:(PPServiceModel * _Nullable)templateModel;

@end

NS_ASSUME_NONNULL_END

