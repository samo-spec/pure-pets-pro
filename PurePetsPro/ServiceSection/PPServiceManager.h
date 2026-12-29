//
//  PPServiceManager.h
//  PurePetsPro
//
//  Provider-scoped service manager.
//  All reads/writes are for the current logged-in provider only.
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@class PPServiceModel;
@class PPServiceBookingItem;
@protocol FIRListenerRegistration;

typedef void(^PPServiceArrayBlock)(NSArray<PPServiceModel *> * _Nullable services, NSError * _Nullable error);
typedef void(^PPServiceVoidBlock)(NSError * _Nullable error);
typedef void(^PPBookingArrayBlock)(NSArray<PPServiceBookingItem *> * _Nullable bookings, NSError * _Nullable error);

@interface PPServiceManager : NSObject

+ (instancetype)sharedManager;

// ── READ (provider-scoped) ──
- (id<FIRListenerRegistration>)observeServicesForOwnerID:(NSString *)ownerID
                                                 onChange:(PPServiceArrayBlock)onChange;
- (void)fetchServiceByID:(NSString *)serviceID
              completion:(void(^ NS_SWIFT_UI_ACTOR)(PPServiceModel * _Nullable service, NSError * _Nullable error))completion;

// ── Bookings & Requests Pipeline (Provider Follow-Up) ──
- (id<FIRListenerRegistration>)observeBookingsForOwnerID:(NSString *)ownerID
                                                onChange:(PPBookingArrayBlock)onChange;
/// Reads only the named provider request from the server. Never submits a transition.
- (void)checkBooking:(NSString *)requestID owner:(NSString *)owner
          completion:(void(^ NS_SWIFT_UI_ACTOR)(PPServiceBookingItem * _Nullable booking, NSError * _Nullable error))completion
    NS_SWIFT_NAME(checkBooking(_:owner:completion:));
- (void)transitionBooking:(NSString *)requestID owner:(NSString *)owner
                operation:(NSString *)operation revision:(NSInteger)revision reason:(NSString *)reason
               completion:(void(^ NS_SWIFT_UI_ACTOR)(NSError * _Nullable error))completion
    NS_SWIFT_NAME(transitionBooking(_:owner:operation:revision:reason:completion:));
- (void)saveBooking:(PPServiceBookingItem *)booking
         completion:(nullable PPServiceVoidBlock)completion;

// ── WRITE (provider-owned only) ──
- (void)addService:(PPServiceModel *)service
             image:(UIImage * _Nullable)image
        completion:(nullable PPServiceVoidBlock)completion;

/// Updates only provider-controlled fields. Optionally uploads a new image.
- (void)updateService:(PPServiceModel *)service
                image:(UIImage * _Nullable)image
           completion:(nullable PPServiceVoidBlock)completion;

/// Toggle provider availability (isAvailable field).
- (void)toggleAvailability:(BOOL)available
              forServiceID:(NSString *)serviceID
                completion:(nullable PPServiceVoidBlock)completion;

- (void)deleteService:(PPServiceModel *)service
           completion:(nullable PPServiceVoidBlock)completion;

// ── Image ──
- (void)uploadImage:(UIImage *)image
          serviceID:(NSString *)serviceID
         completion:(void(^)(NSString *imageURL))completion;

@end

NS_ASSUME_NONNULL_END
