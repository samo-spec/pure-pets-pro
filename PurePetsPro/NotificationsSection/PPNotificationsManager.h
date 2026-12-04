//
//  PPDeviceTokenManager.h
//  PurePetsAdmin
//
//  Created by Mohammed Ahmed on 14/09/2025.
//


#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSString * const kPPNotificationDeactivationReasonLogout;
FOUNDATION_EXPORT NSString * const kPPNotificationDeactivationReasonAccountSwitch;

@interface PPNotificationsManager : NSObject

+ (instancetype)sharedManager;

@property (nonatomic, strong) NSString *deviceToken;
@property (nonatomic, assign, readonly) BOOL isTokenAvailable;

// Get current token (async)
- (void)getDeviceTokenWithCompletion:(void (^)(NSString * _Nullable token, NSError * _Nullable error))completion;

// Refresh token if needed
- (void)refreshTokenWithCompletion:(void (^)(NSString * _Nullable token, NSError * _Nullable error))completion;

/// Deactivates this installation from Notification V2 while the user is still authenticated.
- (void)deactivateNotificationDeviceV2WithReason:(NSString *)reason
                                      completion:(void (^)(NSError * _Nullable error))completion;

/// Removes the locally cached token and invalidates the Firebase Messaging token.
- (void)invalidateLocalDeviceTokenWithCompletion:(void (^)(NSError * _Nullable error))completion;

// Check notification permissions
- (void)checkNotificationPermissions:(void (^)(BOOL granted, BOOL provisional))completion;

@end

NS_ASSUME_NONNULL_END
