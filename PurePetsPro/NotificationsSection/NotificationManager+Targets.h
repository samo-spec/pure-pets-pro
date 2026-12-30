//
//  NotificationManager 2.h
//  PurePetsAdmin
//
//  Created by Mohammed Ahmed on 24/08/2025.
//


// NotificationManager+Targets.h
#import <UIKit/UIKit.h>
#import "NotificationManager.h"

typedef NS_ENUM(NSInteger, PPProNotificationTargetKind) {
    PPProNotificationTargetKindUnknown = 0,
    PPProNotificationTargetKindCompanyDelivery,
    PPProNotificationTargetKindFulfillment,
    PPProNotificationTargetKindDeliveryOrder,
    PPProNotificationTargetKindChat,
    PPProNotificationTargetKindAdoptionApplication,
    PPProNotificationTargetKindPartnerLifecycle,
};

FOUNDATION_EXPORT NSString * _Nonnull const PPPartnerLifecycleRouteNotification;

@interface NotificationManager (Targets)

/// Validates a managed adoption V2 envelope. Access to the case is checked again by the server.
+ (BOOL)isOrganizationCasePayload:(NSDictionary * _Nullable)payload forUID:(NSString * _Nullable)uid;

+ (NSDictionary * _Nullable)routingPayloadForNotificationModel:(NotificationModel *_Nullable)model;
+ (PPProNotificationTargetKind)targetKindForPayload:(NSDictionary * _Nullable)payload;
+ (BOOL)payloadHasDirectTarget:(NSDictionary * _Nullable)payload;
+ (NSString *)callToActionTitleForPayload:(NSDictionary * _Nullable)payload;
+ (void)routePayload:(NSDictionary * _Nullable)payload
fromNavigationController:(UINavigationController * _Nullable)navigationController
           presenter:(UIViewController * _Nullable)presenter
          completion:(void (^ _Nullable)(BOOL handled))completion;

@end
