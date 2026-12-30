//
//  AppManager.h
//  PurePetsAdmin
//

#import "AppManager.h"
#import "MainKindsModel.h"
#import "RPManager.h"

@class FIRUser;
@protocol FIRListenerRegistration;


typedef NS_ENUM(NSInteger, DataSource)
{
    DataSourceServer = 1,
    DataSourceCache = 2
};

NS_ASSUME_NONNULL_BEGIN

@interface AppManager : NSObject
  
/// Singleton
+ (instancetype)shared;

/// Firebase setup
- (void)configureFirebase;
/// Completes on the main queue; coalesces App Check setup and permits retry on failure.
- (void)prepareGoogleSignInWithCompletion:(void (^ _Nullable)(NSError * _Nullable error))completion;

/// Account-side grant and subscription checks. Workspace access also requires its owned profile.
+ (BOOL)allowsProviderType:(NSString *)type forUserDocument:(NSDictionary *)root;
/// Commercial operations require the same agreement in the account and owned profile.
+ (BOOL)allowsProviderType:(NSString *)type forUserDocument:(NSDictionary *)root
                   profile:(nullable NSDictionary *)profile ownerUID:(NSString *)uid;
+ (BOOL)allowsMarketplaceForUserDocument:(NSDictionary *)root;
+ (BOOL)allowsPharmacyForUserDocument:(NSDictionary *)root;
/// Re-evaluate live grants when a term ends, even without a Firestore write.
+ (nullable NSDate *)nextProviderExpirationForUserDocument:(NSDictionary *)root profiles:(NSArray<NSDictionary *> *)profiles;

/// Current user
@property (nonatomic, strong, nullable) FIRUser *currentUser;

/// Check if current user is admin
- (void)checkIfAdmin:(void(^)(BOOL isAdmin))completion;

/// Check if a signed-in user may access Pure Pets Pro.
/// Uses the authenticated UID's UsersCol provider features and account status.
/// Staff/admin access is separate from provider access.
- (void)checkIfCurrentUserCanAccessPro:(void(^)(BOOL allowed))completion;
- (void)checkIfUserWithUID:(NSString *)uid
              canAccessPro:(void(^)(BOOL allowed, NSDictionary * _Nullable userDoc, NSError * _Nullable error))completion;

/// Session-bound presentation hints from the authenticated Community projection.
/// No member grant is persisted to the account or used as a provider feature.
@property (nonatomic, readonly) BOOL hasOrganizationWorkspace;
@property (nonatomic, readonly) BOOL ownsActiveOrganization;
@property (nonatomic, readonly) BOOL organizationWorkspaceOnly;
@property (nonatomic, readonly) BOOL hasOrganizationOnboarding;
@property (nonatomic, readonly) BOOL canApplyForOrganization;
- (void)resolveOrganizationAccessForUID:(NSString *)uid
                            completion:(void (^)(NSDictionary * _Nullable access, NSError * _Nullable error))completion;

/// Shared restriction check for interactive login and restored-session routing.
+ (BOOL)isProAccountBlocked:(NSDictionary *)userDoc;

/// App version string
@property (nonatomic, copy, readonly) NSString *appVersion;


// Arrays
@property (strong, nonatomic) NSMutableArray<MainKindsModel *> *MainKindsArray;


- (void)fetchMainKindsWithCompletion:(void(^)(NSArray<MainKindsModel *> * _Nullable kinds, NSError * _Nullable error))completion;
@end

NS_ASSUME_NONNULL_END


// ✅ Shortcut macro for easy access
#define AppMgr [AppManager shared]
#define UsrMgr [UserManager shared]
#define UsrMgrCls [UserManager class]
#define RPM [RPManager shared]
#define PPNotifications [PPNotificationsManager sharedManager]
#define PPNotificationsClass [PPNotificationsManager class]
#define PPFIRInstallation [FIRInstallations installations]
