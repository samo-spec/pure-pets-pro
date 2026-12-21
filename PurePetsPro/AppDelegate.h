//
//  AppDelegate.h
//  PurePetsAdmin
//
//  Created by Mohammed Ahmed on 20/08/2025.
//

#import <UIKit/UIKit.h>
#import <UserNotifications/UserNotifications.h>
#import <FirebaseMessaging/FirebaseMessaging.h>

@class SceneDelegate;

@interface AppDelegate : UIResponder <UIApplicationDelegate, FIRMessagingDelegate, UNUserNotificationCenterDelegate>

@property (strong, nonatomic) UIWindow *window;
@property (strong, nonatomic) NSString *fcmToken;

+ (BOOL)pp_isNotificationPayloadRoutable:(NSDictionary *)payload;

/// Validate V2 addressing without requiring a restored session. Returned IDs
/// can locate an authenticated inbox row but cannot authorize navigation.
+ (nullable NSDictionary<NSString *, NSString *> *)pp_orderReferenceForPayload:(NSDictionary *)payload;

/// App and scene callbacks for the same tap share one main-thread owner.
- (void)pp_routeNotificationResponse:(nullable UNNotificationResponse *)response
                             inScene:(nullable SceneDelegate *)scene;

/// YES when the payload is addressed to the account `uid`. Notifications V2
/// stamps `targetUid` on every push and inbox items carry `targetUserID`.
/// With `requiresRecipient`, a payload that names no account is treated as
/// belonging to nobody.
+ (BOOL)pp_notificationPayload:(NSDictionary *)payload
              isAddressedToUID:(NSString *)uid
             requiresRecipient:(BOOL)requiresRecipient;

@end
