//
//  AdminDashboardViewController.m
//  PurePetsAdmin
//

#ifndef PPLOG
#define PPLOG(fmt, ...) NSLog((@"[AdminHeader] " fmt), ##__VA_ARGS__)
#endif



#import "AdminDashboardViewController.h"
#import <MobileCoreServices/MobileCoreServices.h>
#import "PPFirebaseCompat.h"
#import "NotificationsListViewController.h"
#import "NotificationSettingsViewController.h"
#import "NotificationManager.h"
#import "NotificationModel.h"
#import "PPDeliveryDashboardViewController.h"
#import "PPDeliveryCompanyService.h"
#import "PPDeliveryService.h"
#import "PPDeliveryCompanySetupViewController.h"
#import "PPDeliveryCompanyDashboardViewController.h"
#import "PPDeliveryCompanyDetailViewController.h"
#import "PPDeliveryCompanyMembersViewController.h"
#import "PPDeliveryOrderModel.h"
#import "PPDeliveryOrderDetailViewController.h"
#import "PPDeliveryManager.h"
#import "PPFulfillmentManager.h"
#import "PPFulfillmentModel.h"
#import "PPFulfillmentDetailViewController.h"
#import "PPServicesListViewController.h"
#import "PPProviderApplicationManager.h"
#import "PPProviderSubscriptionManagmetVC.h"
#import "PPProviderApplicationStatusViewController.h"
#import "SceneDelegate.h"
#import "PPProRememberedAccountStore.h"
#import "PPVetsListViewController.h"
#import "PPPharmacyMedicinesViewController.h"
#import "PPMarketplaceBranchesViewController.h"
#import <TOCropViewController/TOCropViewController.h>
#import "PPProProfileSettingsViewController.h"
#import "PPProviderProfileEditorViewController.h"
#import "PPProviderSupportChatsViewController.h"
#import "PPUserMessagesViewController.h"
#import "PPPaddingLabel.h"
#import "PPAdoptPetsListViewController.h"
#import "PurePetsPro-Swift.h"


static const NSUInteger PPAdminDashboardMaxQuickActionCount = 3;
static const NSInteger PPAdminChatMessageStatusRead = 3;
static NSString * const PPAdminQuickActionSignalDelivery = @"delivery";
static NSString * const PPAdminQuickActionSignalFulfillment = @"fulfillment";

static NSError *PPProCommandCenterCacheOnlyError(NSString *source) {
    return [NSError errorWithDomain:@"PurePetsPro.CommandCenterAvailability"
                               code:1
                           userInfo:@{
        NSLocalizedDescriptionKey: @"Operational data is available from the local cache only.",
        @"source": source ?: @"unknown"
    }];
}

static NSString *PPProCommandFormattedAmount(double amount, NSString *currencyCode) {
    NSNumberFormatter *formatter = [[NSNumberFormatter alloc] init];
    formatter.numberStyle = NSNumberFormatterCurrencyStyle;
    formatter.locale = NSLocale.currentLocale;
    formatter.currencyCode = currencyCode.length > 0 ? currencyCode : @"QAR";
    formatter.maximumFractionDigits = 2;
    return [formatter stringFromNumber:@(amount)] ?: @"";
}

static PPProCommandDetailDescriptor *PPProCommandDetail(NSString *identifier,
                                                        NSString *title,
                                                        NSString *value,
                                                        NSString *symbolName) {
    PPProCommandDetailDescriptor *detail = [[PPProCommandDetailDescriptor alloc] init];
    detail.identifier = identifier ?: @"";
    detail.title = title ?: @"";
    detail.value = value ?: @"";
    detail.symbolName = symbolName ?: @"info.circle.fill";
    return detail;
}

static PPProCommandQuickActionDescriptor *PPProCommandQuickAction(NSString *identifier,
                                                                  NSString *title,
                                                                  NSString *symbolName,
                                                                  BOOL destructive) {
    PPProCommandQuickActionDescriptor *action = [[PPProCommandQuickActionDescriptor alloc] init];
    action.identifier = identifier ?: @"";
    action.title = title ?: @"";
    action.symbolName = symbolName ?: @"bolt.fill";
    action.isDestructive = destructive;
    return action;
}

typedef NS_OPTIONS(NSUInteger, PPProCommandDataSource) {
    PPProCommandDataSourceNone = 0,
    PPProCommandDataSourceFulfillment = 1 << 0,
    PPProCommandDataSourceDeliveryOpen = 1 << 1,
    PPProCommandDataSourceDeliveryAssigned = 1 << 2,
    PPProCommandDataSourceInbox = 1 << 3,
    PPProCommandDataSourceSupportThreads = 1 << 4,
    PPProCommandDataSourceSupportMessages = 1 << 5,
    PPProCommandDataSourceDeliveryCompanyRequests = 1 << 6,
    PPProCommandDataSourceDeliveryCompanyMembership = 1 << 7,
};

static BOOL PPProDashboardUserHasPartnerApplicationInReview(UserModel *user) {
    if (![user isKindOfClass:UserModel.class]) {
        return NO;
    }
    NSString *status = [PPSafeString(user.partnerApplicationStatus).lowercaseString stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return [status isEqualToString:@"pending"] ||
    [status isEqualToString:@"under_review"];
}

static NSString *PPAdminChatThreadIDFromMessage(FIRDocumentSnapshot *doc, NSDictionary *payload) {
    NSString *threadID = doc.reference.parent.parent.documentID ?: @"";
    if (threadID.length > 0) return threadID;
    threadID = PPSafeString(payload[@"threadID"]);
    if (threadID.length > 0) return threadID;
    threadID = PPSafeString(payload[@"threadId"]);
    if (threadID.length > 0) return threadID;
    threadID = PPSafeString(payload[@"chatID"]);
    if (threadID.length > 0) return threadID;
    return PPSafeString(payload[@"chatId"]);
}

@interface AdminDashboardViewController ()<TOCropViewControllerDelegate, PPProCommandCenterSurfaceControllerDelegate, PPProCommandCenterDashboardHost, UINavigationControllerDelegate>
@property (nonatomic, weak, nullable) UINavigationController *pp_activeRouteNavigationController;
@property (nonatomic, strong) UIButton *addPhotoButton;
@property (nonatomic, strong) PPProPriorityNotificationCard *priorityNotificationCard;
@property (nonatomic, strong) PPProPriorityFulfillmentCard *priorityFulfillmentCard;
@property (nonatomic, strong) PPProQuickActionsDeckView *quickActionsDeckView;
@property (nonatomic, strong) PPQuickActionsView *quickActionsView;

@property (nonatomic, strong) UIImageView *avatarIMV;
@property (nonatomic, strong) UILabel *welcomeLabel;
@property (nonatomic, strong) UILabel *adminNameLabel;
@property (nonatomic, strong) UILabel *dashboardSummaryLabel;
@property (nonatomic, strong) UILabel *dashboardAccessLabel;
@property (nonatomic, strong) UILabel *heroStatusPillLabel;
@property (nonatomic, strong) UIView *heroStatusDotView;
@property (nonatomic, strong) UILabel *heroCommandNumberLabel;
@property (nonatomic, strong) UILabel *heroFulfillmentMetricValueLabel;
@property (nonatomic, strong) UILabel *heroDeliveryMetricValueLabel;
@property (nonatomic, strong) UILabel *heroFulfillmentMetricTitleLabel;
@property (nonatomic, strong) UILabel *heroDeliveryMetricTitleLabel;
@property (nonatomic, strong) UIButton *heroPrimaryActionButton;
@property (nonatomic, strong) UIView *quickActionsRailContainer;
@property (nonatomic, strong) UIView *heroShadowView;
@property (nonatomic, strong) PPHero *heroSurfaceView;
 @property (nonatomic, strong) UIView *heroLiveLineView;
@property (nonatomic, strong) UIView *heroAvatarPulseView;
@property (nonatomic, strong) UIView *heroAvatarContainerView;
 @property (nonatomic, copy) NSArray<UIView *> *heroOrbitRingViews;

@property (nonatomic, strong) UIView *bgAmbientGlow1;
@property (nonatomic, strong) UIView *bgAmbientGlow2;
@property (nonatomic, strong) UIView *bgAmbientGlow3;
@property (nonatomic, strong) UIView *subscriptionFooterRoot;
@property (nonatomic, strong) UIView *subscriptionFooterCard;
@property (nonatomic, strong) PPPaddingLabel *subscriptionStatusPillLabel;
@property (nonatomic, strong) UILabel *subscriptionTitleLabel;
@property (nonatomic, strong) UILabel *subscriptionSubtitleLabel;
@property (nonatomic, strong) UILabel *subscriptionStatusValueLabel;
@property (nonatomic, strong) UILabel *subscriptionRenewalValueLabel;
@property (nonatomic, strong) UILabel *subscriptionPendingValueLabel;
@property (nonatomic, strong) UIImageView *subscriptionChevronView;

@property (nonatomic, strong) JGProgressHUD *hud;

@property (nonatomic, assign) BOOL headerSetupCompleted;
@property (nonatomic, assign) BOOL didForceLogoutForAccess;
@property (nonatomic, strong) id<FIRListenerRegistration> reg;
@property (nonatomic, strong) id<FIRListenerRegistration> quickActionFulfillmentSignalListener;
@property (nonatomic, strong) id<FIRListenerRegistration> quickActionDeliveryOpenSignalListener;
@property (nonatomic, strong) id<FIRListenerRegistration> quickActionDeliveryAssignedSignalListener;
@property (nonatomic, strong) id quickActionDeliveryAssignedObserver;
@property (nonatomic, strong) id<FIRListenerRegistration> providerSubscriptionStateListener;
@property (nonatomic, strong) id<FIRListenerRegistration> pendingOrdersListener;
@property (nonatomic, strong) id<FIRListenerRegistration> inboxUnreadListener;
@property (nonatomic, assign) NSInteger inboxUnreadCount;
@property (nonatomic, strong) id<FIRListenerRegistration> supportChatsThreadsListener;
@property (nonatomic, strong) id<FIRListenerRegistration> supportChatsMessagesListener;
@property (nonatomic, strong) NSMutableSet<NSString *> *supportChatThreadIDs;
@property (nonatomic, strong) NSMutableSet<NSString *> *supportChatsUnreadThreadIDs;
@property (nonatomic, assign) NSInteger supportChatsUnreadThreadsCount;
@property (nonatomic, copy) NSString *quickActionSignalSignature;
@property (nonatomic, copy) NSSet<NSString *> *fulfillmentQuickActionSignals;
@property (nonatomic, copy) NSSet<NSString *> *deliveryOpenQuickActionSignals;
@property (nonatomic, copy) NSSet<NSString *> *deliveryAssignedQuickActionSignals;
@property (nonatomic, copy) NSArray<PPFulfillmentModel *> *actionableFulfillments;
@property (nonatomic, copy) NSArray<PPDeliveryOrderModel *> *deliveryOpenActionableOrders;
@property (nonatomic, copy) NSArray<PPDeliveryOrderModel *> *deliveryAssignedActionableOrders;
@property (nonatomic, strong) NSArray<PPDeliveryOrderModel *> *pendingOrders;
@property (nonatomic, assign) NSInteger fulfillmentNewRequestsCount;
@property (nonatomic, assign) PPProCommandDataSource commandLoadedSources;
@property (nonatomic, assign) PPProCommandDataSource commandDegradedSources;
@property (nonatomic, assign) BOOL preservesCommandDataDuringRetry;
@property (nonatomic, assign) BOOL hasConfirmedFulfillmentCommandData;
@property (nonatomic, assign) BOOL hasConfirmedDeliveryOpenCommandData;
@property (nonatomic, assign) BOOL hasConfirmedDeliveryAssignedCommandData;
@property (nonatomic, assign) BOOL hasConfirmedSupportThreadsCommandData;
@property (nonatomic, assign) BOOL hasConfirmedSupportMessagesCommandData;
@property (nonatomic, assign) NSUInteger quickActionObservationGeneration;
@property (nonatomic, assign) NSUInteger supportObservationGeneration;
@property (nonatomic, strong) PPProviderOnboardingState *providerSubscriptionState;
@property (nonatomic, copy) NSArray<PPProviderOwnedSubscription *> *ownedSubscriptions;
@property (nonatomic, copy) NSString *ownedSubscriptionsUID;
@property (nonatomic, strong, nullable) NSError *ownedSubscriptionsError;
@property (nonatomic, assign) BOOL isLoadingOwnedSubscriptions;
@property (nonatomic, copy) NSString *loadingOwnedSubscriptionsUID;
@property (nonatomic, assign) BOOL ownedSubscriptionsNeedRefresh;
@property (nonatomic, assign) NSUInteger ownedSubscriptionsGeneration;
@property (nonatomic, strong) NSError *providerSubscriptionError;
@property (nonatomic, assign) BOOL isProviderSubscriptionLoading;
@property (nonatomic, assign) NSUInteger providerSubscriptionObservationGeneration;
@property (nonatomic, assign) BOOL hasUnseenFulfillmentQuickAction;
@property (nonatomic, assign) BOOL hasUnseenDeliveryQuickAction;
@property (nonatomic, assign) BOOL didPlayDashboardEntrance;
@property (nonatomic, assign) BOOL didStartHeaderAccentMotion;
@property (nonatomic, assign) BOOL didCompleteInitialDashboardLoad;
@property (nonatomic, strong, nullable) PPDeliveryCompanyProfile *deliveryCompanyContext;
@property (nonatomic, copy) NSArray<PPDeliveryCompanyRequest *> *deliveryCompanyDashboardRequests;
@property (nonatomic, copy, nullable) NSString *deliveryCompanyDashboardNextPageToken;
@property (nonatomic, strong, nullable) NSError *deliveryCompanyDashboardError;
@property (nonatomic, assign) BOOL isLoadingDeliveryCompanyDashboard;
@property (nonatomic, copy) NSString *refreshingDeliveryHomeUID;
@property (nonatomic, assign) NSUInteger deliveryHomeMembershipGeneration;
@property (nonatomic, assign) BOOL deliveryHomeRefreshPending;
@property (nonatomic, assign) NSUInteger deliverySummaryGeneration;
@property (nonatomic, strong, nullable) PPProCommandCenterSurfaceController *commandCenterSurfaceController;
@property (nonatomic, assign) BOOL isExecutingCommandCenterAction;
- (void)pp_installCommandCenterSurfaceIfNeeded;
- (void)pp_refreshCommandCenterSnapshot;
- (PPProCommandCapabilityDescriptor *)pp_commandCapabilityWithIdentifier:(NSString *)identifier
                                                                   title:(NSString *)title
                                                                subtitle:(NSString *)subtitle
                                                              symbolName:(NSString *)symbolName
                                                                routeTag:(NSString *)routeTag
                                                             actionCount:(NSInteger)actionCount
                                                                readOnly:(BOOL)readOnly;
- (PPProCommandSignalDescriptor *)pp_commandSignalWithIdentifier:(NSString *)identifier
                                           capabilityIdentifiers:(NSArray<NSString *> *)capabilityIdentifiers
                                                          title:(NSString *)title
                                                       subtitle:(NSString *)subtitle
                                                     symbolName:(NSString *)symbolName
                                                       routeTag:(NSString *)routeTag
                                                     badgeCount:(NSInteger)badgeCount
                                                        priority:(NSInteger)priority
                                                          unseen:(BOOL)unseen;
- (PPProCommandActionDescriptor *)pp_resolveCommandActionTargetForSignalIdentifier:(NSString *)signalIdentifier
                                                               capabilityIdentifier:(NSString *)capabilityIdentifier
                                                                    workspaceRouteTag:(NSString *)workspaceRouteTag
                                                               workspaceActionTitle:(NSString *)workspaceActionTitle
                                                                            priority:(NSInteger)priority;
- (PPProCommandActionDescriptor *)pp_workspaceCommandActionTargetWithSignalIdentifier:(NSString *)signalIdentifier
                                                                    capabilityIdentifier:(NSString *)capabilityIdentifier
                                                                         workspaceRouteTag:(NSString *)workspaceRouteTag
                                                                    workspaceActionTitle:(NSString *)workspaceActionTitle
                                                                                 priority:(NSInteger)priority;
- (nullable PPFulfillmentModel *)pp_highestPriorityActionableFulfillment;
- (nullable PPDeliveryOrderModel *)pp_highestPriorityActionableDeliveryOrder;
- (nullable PPDeliveryCompanyRequest *)pp_highestPriorityActionableDeliveryCompanyRequest;
- (nullable NSString *)pp_fulfillmentActionKindForModel:(PPFulfillmentModel *)model;
- (nullable NSString *)pp_deliveryActionKindForOrder:(PPDeliveryOrderModel *)order;
- (nullable NSString *)pp_deliveryCompanyActionKindForRequest:(PPDeliveryCompanyRequest *)request;
- (NSString *)pp_primaryActionTitleForFulfillment:(PPFulfillmentModel *)model;
- (NSString *)pp_primaryActionTitleForDeliveryActionKind:(NSString *)actionKind;
- (NSString *)pp_primaryActionTitleForDeliveryCompanyActionKind:(NSString *)actionKind;
- (NSInteger)pp_actionPriorityForFulfillment:(PPFulfillmentModel *)model;
- (NSInteger)pp_actionPriorityForDeliveryOrder:(PPDeliveryOrderModel *)order;
- (NSInteger)pp_actionPriorityForDeliveryCompanyRequest:(PPDeliveryCompanyRequest *)request;
- (BOOL)pp_deliveryOrderBelongsToCurrentDeliveryUser:(PPDeliveryOrderModel *)order;
- (void)pp_executeCommandCenterActionTarget:(PPProCommandActionDescriptor *)target;
- (void)pp_executeCommandCenterQuickActionTarget:(PPProCommandActionDescriptor *)target;
- (void)pp_finishCommandCenterQuickActionWithSuccess:(BOOL)success
                                              message:(nullable NSString *)message
                                                error:(nullable NSError *)error;
- (void)pp_refreshPulseAfterInvalidActionTarget;
- (void)pp_finishCommandCenterActionNavigation;
- (void)pp_routeCommandCenterRoute:(NSString *)route;
- (void)pp_routeCommandCenterRoute:(NSString *)route inNavigationController:(nullable UINavigationController *)navigationController;
- (void)pp_pushCommandCenterMenuMap;
- (void)pp_pushCommandCenterMore;
- (void)pp_syncDockSelectionWithTopViewController;
- (nullable UserModel *)pp_activeDashboardUser;
- (BOOL)pp_canAccessPermission:(NSString *)permKey;
- (BOOL)pp_canManageDelivery;
- (BOOL)pp_canManageServices;
- (BOOL)pp_canManageVets;
- (BOOL)pp_canManagePharmacy;
- (BOOL)pp_canManageMarketplace;
- (BOOL)pp_canManageFulfillment;
- (BOOL)pp_canManageAdoption;
- (BOOL)pp_canAccessBranches;
- (BOOL)pp_allowsDashboardRoute:(NSString *)route;
- (BOOL)pp_hasDeliveryCompanyWorkspaceForUser:(nullable UserModel *)user;
- (BOOL)pp_hasNonDeliveryCompanyWorkspaceForUser:(nullable UserModel *)user;
- (BOOL)pp_isDeliveryCompanyOnlyDashboardForUser:(nullable UserModel *)user;
- (NSArray<NSString *> *)pp_dashboardWorkspaceTitlesForUser:(nullable UserModel *)user includeDeliveryCompany:(BOOL)includeDeliveryCompany;
- (NSInteger)pp_dashboardWorkspaceCountForUser:(nullable UserModel *)user;
- (NSInteger)pp_dashboardHeroDeliveryCompanyActionCount;
- (NSInteger)pp_dashboardHeroFulfillmentActionCount;
- (NSInteger)pp_dashboardHeroDeliveryActionCount;
- (NSInteger)pp_pendingOrdersCount;
- (NSString *)pp_dashboardHeroActionSummaryWithFulfillmentCount:(NSInteger)fulfillmentCount
                                                  deliveryCount:(NSInteger)deliveryCount
                                           deliveryCompanyCount:(NSInteger)deliveryCompanyCount;
- (XLFormRowDescriptor *)adminRowWithTag:(NSString *)tag
                                    icon:(UIImage *)icon
                                   title:(NSString *)title
                                subtitle:(NSString *)subtitle
                                 vcClass:(Class)vcClass;
- (NSString *)pp_dashboardRoleBadgeTextForUser:(UserModel *)user;
- (NSString *)pp_dashboardSummaryTextForUser:(UserModel *)user;
- (void)pp_rebuildDashboardFormPreservingOffset:(BOOL)preserveOffset;
- (void)pp_reconcileDeliveryCompanyFromServiceDiscovery;
- (void)pp_refreshDeliveryCompanyMembership;
- (void)pp_applyDeliveryCompanyProfile:(nullable PPDeliveryCompanyProfile *)profile;
- (void)pp_refreshDeliveryCompanyDashboardSummary;
- (void)pp_openDeliveryCompanyDashboard;
- (void)pp_openDeliveryCompanyMembers;
- (void)pp_openProfileSettings;
- (void)pp_openProviderProfileEditor;
- (void)pp_openSupportChats;
- (nullable PPDeliveryCompanyRequest *)pp_activeDeliveryCompanyRequest;
- (NSInteger)pp_deliveryCompanyCountForStatuses:(NSArray<NSString *> *)statuses;
- (NSInteger)pp_completedDeliveryCompanyCountToday;
- (NSString *)pp_deliveryCompanyCountText:(NSInteger)count;
- (void)pp_updateDeliveryCompanyHeroState;
- (NSArray<NSString *> *)pp_formSectionSignature:(XLFormDescriptor *)form;
- (void)pp_restoreDashboardOffsetY:(CGFloat)previousOffsetY preserveOffset:(BOOL)preserveOffset;
- (void)pp_animateVisibleCellsModern;
- (void)pp_configureDashboardAppearance;
- (void)pp_buildDashboardHeaderIfNeeded;
- (void)pp_refreshQuickActions;
- (NSArray<PPProQuickActionData *> *)pp_buildProQuickActionsDeck;
- (void)pp_startQuickActionSignalObserversForUser:(UserModel *)user;
- (void)pp_stopQuickActionSignalObservers;
- (void)pp_startPendingOrdersObserverForUID:(NSString *)uid;
- (void)pp_startFulfillmentQuickActionSignalObserverForUID:(NSString *)uid;
- (void)pp_startDeliveryQuickActionSignalObserversForUID:(NSString *)uid;
- (void)pp_startProviderSubscriptionObserver;
- (void)pp_refreshOwnedSubscriptions;
- (void)pp_stopProviderSubscriptionObserver;
- (void)pp_startInboxUnreadObserverForUser:(UserModel *)user;
- (void)pp_stopInboxUnreadObserver;
- (void)pp_updateNotificationsRowBadge;
- (void)pp_startSupportChatsUnreadObserverForUser:(UserModel *)user;
- (void)pp_stopSupportChatsUnreadObserver;
- (void)pp_reconcileSupportChatsObserverForUser:(nullable UserModel *)user;
- (void)pp_recomputeSupportChatsUnreadCount;
- (void)pp_updateSupportChatsRowBadge;
- (PPProCommandDataSource)pp_requiredCommandDataSourcesForUser:(nullable UserModel *)user;
- (BOOL)pp_shouldObserveProviderFulfillmentForUser:(nullable UserModel *)user;
- (void)pp_beginCommandDataSources:(PPProCommandDataSource)sources;
- (void)pp_finishCommandDataSource:(PPProCommandDataSource)source error:(nullable NSError *)error;
- (void)pp_clearCommandDataSources:(PPProCommandDataSource)sources;
- (void)pp_retryCommandCenterOperationalData;
- (void)pp_markQuickActionKindSeen:(NSString *)kind;
- (NSString *)pp_fulfillmentQuickActionSignalFingerprint:(PPFulfillmentModel *)model;
- (void)pp_applyFulfillmentQuickActionSignals:(NSSet<NSString *> *)signals;
- (void)pp_applyDeliveryOpenQuickActionSignals:(NSSet<NSString *> *)signals;
- (void)pp_applyDeliveryAssignedQuickActionSignals:(NSSet<NSString *> *)signals;
- (BOOL)pp_hasUnseenQuickActionSignals:(NSSet<NSString *> *)signals kind:(NSString *)kind;
- (NSSet<NSString *> *)pp_currentDeliveryQuickActionSignals;
- (NSSet<NSString *> *)pp_deliveryQuickActionSignalsFromDocuments:(NSArray<FIRDocumentSnapshot *> *)documents;
- (NSSet<NSString *> *)pp_deliveryQuickActionSignalsFromOrders:(NSArray<PPDeliveryOrderModel *> *)orders;
- (NSArray<PPDeliveryOrderModel *> *)pp_deliveryQuickActionOrdersFromDocuments:(NSArray<FIRDocumentSnapshot *> *)documents;
- (NSString *)pp_deliveryQuickActionSignalFingerprint:(PPDeliveryOrderModel *)order;
- (void)pp_updateDashboardHeroLiveState;
- (void)pp_handleDashboardHeroPrimaryAction;
- (NSString *)pp_accessSummaryForUser:(UserModel *)user;
- (XLFormRowDescriptor *)pp_rowDescriptorForIndexPath:(NSIndexPath *)indexPath;
- (NSString *)pp_formSectionTitleAtIndex:(NSInteger)section;
- (UIButton *)pp_dashboardHeaderButtonWithSymbol:(NSString *)symbol
                                        selector:(SEL)selector
                              accessibilityLabel:(NSString *)accessibilityLabel;
- (void)pp_playDashboardEntranceIfNeeded;
- (void)pp_startHeaderAccentMotionIfNeeded;
- (void)pp_stopHeaderAccentMotion;
- (void)pp_applyAvatarURL:(NSURL * _Nullable)url;
- (NSString *)pp_dashboardGreetingText;
- (void)pp_setupAmbientBackgroundGlows;
- (void)pp_updateAmbientGlowsForStyle;
- (void)pp_buildSubscriptionFooterIfNeeded;
- (void)pp_renderSubscriptionFooter;
- (void)pp_refreshSubscriptionFooterHeight;
- (void)pp_openSubscriptionManagement;
- (BOOL)pp_applyRoleUpdateToCurrentUser:(UserModel *)user;
- (void)pp_startDashboardAccessObserversForUser:(UserModel *)user;
- (UIColor *)pp_dashboardHeroSurfaceColor;
- (UIColor *)pp_dashboardHeroInsetSurfaceColor;
- (UIColor *)pp_dashboardHeroBorderColor;
- (UIColor *)pp_dashboardHeroLineColor;
- (UIColor *)pp_dashboardHeroPulseColor;
- (UIColor *)pp_dashboardHeroDotColor;
- (UIColor *)pp_dashboardHeroThreadColor;
- (UIColor *)pp_dashboardHeroSignalColor;
- (UIColor *)pp_dashboardHeroPlateColor;
- (UIColor *)pp_dashboardAvatarContainerColor;
- (UIColor *)pp_dashboardHeroShadowColor;
- (void)pp_applyDashboardHeroShadow;
- (UIView *)pp_dashboardHeroOrbitRingWithSize:(CGFloat)size accent:(BOOL)accent;
- (void)pp_refreshDashboardHeroMaterials;
@end

#pragma mark - Profile Settings



// PPProAppearanceSettingsViewController is now integrated into PPProProfileSettingsViewController

@implementation AdminDashboardViewController

// Called automatically by InjectionIII after it injects this class
- (void)injected {
    // e.g. rebuild layout / reload data
    [self.view setNeedsLayout];
    [self.view layoutIfNeeded];
    if ([self respondsToSelector:@selector(tableView)]) {
        [(UITableView *)[self valueForKey:@"tableView"] reloadData];
    }
}



- (instancetype)init {
    return [self initWithDeliveryCompanyProfile:nil];
}

- (instancetype)initWithDeliveryCompanyProfile:(PPDeliveryCompanyProfile *)profile {
    self = [super initWithForm:[XLFormDescriptor formDescriptor] style:UITableViewStyleInsetGrouped];
    if (self) {
        _deliveryCompanyDashboardRequests = @[];
        _actionableFulfillments = @[];
        _deliveryOpenActionableOrders = @[];
        _deliveryAssignedActionableOrders = @[];
        [self pp_applyDeliveryCompanyProfile:profile];
        self.form = [self buildLoginForm];
    }
    return self;
}

- (void)configureDeliveryCompanyProfile:(PPDeliveryCompanyProfile *)profile {
    [self pp_applyDeliveryCompanyProfile:profile];
    if (!self.isViewLoaded) {
        return;
    }
    [self pp_refreshDeliveryCompanyDashboardSummary];
    [self pp_refreshCommandCenterSnapshot];
    [self pp_rebuildDashboardFormPreservingOffset:YES];
    if (UsrMgr.currentUser) {
        [self updateHeaderWithUser:UsrMgr.currentUser];
    }
}

#pragma mark - Build Form
- (XLFormDescriptor *)buildLoginForm {

    XLFormDescriptor *form = [XLFormDescriptor formDescriptor];

    CGFloat pointSize = 16;
    NSArray<UIColor *> *palette = @[AppPrimaryClr,
                                    [UIColor.darkGrayColor colorWithAlphaComponent:0.7]];
    NSArray<UIColor *> *palette2 = @[AppPrimaryClrDarker, AppPrimaryClrShiner];

    BOOL canManageDelivery = [self pp_canManageDelivery];
    BOOL canManageServices = [self pp_canManageServices];
    BOOL canManageMarketplace = [self pp_canManageMarketplace];
    BOOL canManageVets = [self pp_canManageVets];
    BOOL canManagePharmacy = [self pp_canManagePharmacy];
    BOOL canManageAdoption = [self pp_canManageAdoption];
    UserModel *dashboardUser = [self pp_activeDashboardUser];

    PPDeliveryCompanyProfile *deliveryCompanyProfile = self.deliveryCompanyContext;
    BOOL hasDeliveryCompanyAccess = [self pp_hasDeliveryCompanyWorkspaceForUser:dashboardUser];
    BOOL isAnyActiveProvider = hasDeliveryCompanyAccess || canManageServices || canManageMarketplace || canManageDelivery || canManageVets || canManagePharmacy || canManageAdoption;



    XLFormSectionDescriptor *notificationsSection = [XLFormSectionDescriptor formSectionWithTitle:kLang(@"NotificationsSupportChatsSection")];
    [form addFormSection:notificationsSection];

    XLFormRowDescriptor *notificationsRow = [self adminRowWithTag:@"notificationsInbox"
                                                             icon:[UIImage pp_symbolNamed:@"bell.badge.fill" pointSize:pointSize weight:UIImageSymbolWeightSemibold scale:UIImageSymbolScaleDefault palette:palette makeTemplate:NO]
                                                            title:kLang(@"NotificationsTitle")
                                                         subtitle:kLang(@"NotificationsDashboardSubtitle")
                                                          vcClass:[NotificationsListViewController class]];
    if (self.inboxUnreadCount > 0) {
        NSMutableDictionary *notificationsValue = [notificationsRow.value mutableCopy] ?: [NSMutableDictionary dictionary];
        notificationsValue[@"badgeCount"] = @(self.inboxUnreadCount);
        notificationsRow.value = notificationsValue;
    }
    [notificationsSection addFormRow:notificationsRow];

    if (isAnyActiveProvider) {
        //  XLFormSectionDescriptor *supportSection = [XLFormSectionDescriptor formSectionWithTitle:kLang(@"ch_provider_support_dashboard_eyebrow")];
        //  [form addFormSection:supportSection];

        XLFormRowDescriptor *supportChatsRow = [self adminRowWithTag:@"providerSupportChats"
                                                                icon:[UIImage pp_symbolNamed:@"message.badge.fill" pointSize:pointSize weight:UIImageSymbolWeightSemibold scale:UIImageSymbolScaleDefault palette:palette makeTemplate:NO]
                                                               title:kLang(@"ch_provider_support_chats_title")
                                                            subtitle:kLang(@"ch_provider_support_chats_subtitle")
                                                             vcClass:[PPProviderSupportChatsViewController class]];
        if (self.supportChatsUnreadThreadsCount > 0) {
            NSMutableDictionary *supportChatsValue = [supportChatsRow.value mutableCopy] ?: [NSMutableDictionary dictionary];
            supportChatsValue[@"badgeCount"] = @(self.supportChatsUnreadThreadsCount);
            supportChatsRow.value = supportChatsValue;
        }
        [notificationsSection addFormRow:supportChatsRow];
    }

if (PPAdminDashboardActivateDeliveryProviders && canManageDelivery) {
        XLFormSectionDescriptor *deliverySection = [XLFormSectionDescriptor formSectionWithTitle:kLang(@"DeliverySection")];
        [form addFormSection:deliverySection];

        XLFormRowDescriptor *deliveryRow = [self adminRowWithTag:@"delivery"
                                                             icon:[UIImage pp_symbolNamed:@"shippingbox.fill" pointSize:pointSize weight:UIImageSymbolWeightLight scale:UIImageSymbolScaleDefault palette:palette makeTemplate:NO]
                                                            title:kLang(@"DeliveryManagement")
                                                         subtitle:kLang(@"DeliveryManagementSubtitle")
                                                            vcClass:[PPDeliveryDriverDashboardHostController class]];
        [deliverySection addFormRow:deliveryRow];
    }

    // Delivery Company section - available only to users with fleet-company access or a resolved membership.
    if (hasDeliveryCompanyAccess) {
        BOOL hasVerifiedDeliveryCompany = deliveryCompanyProfile.companyID.length > 0;
        XLFormSectionDescriptor *deliveryCompanySection =
            [XLFormSectionDescriptor formSectionWithTitle:kLang(@"DeliveryCompany_Section")];
        [form addFormSection:deliveryCompanySection];

        NSString *deliveryCompanySubtitle = hasVerifiedDeliveryCompany
            ? (deliveryCompanyProfile.isDriver
               ? kLang(@"DeliveryCompany_DashboardShell_MyAssignedSubtitle")
               : [NSString stringWithFormat:kLang(@"DeliveryCompany_DashboardEntry_Subtitle_Format"),
                                            deliveryCompanyProfile.name.length ? deliveryCompanyProfile.name : deliveryCompanyProfile.companyID,
                                            PPDeliveryCompanyRoleDisplayName(deliveryCompanyProfile.role)])
            : kLang(@"DeliveryCompany_SetupEntry_Subtitle");
        // The server-resolved workspace decides the destination: a driver-only or
        // restricted membership opens the unified driver cockpit; dispatch
        // workspaces keep the company list.
        BOOL opensDriverCockpit = hasVerifiedDeliveryCompany && deliveryCompanyProfile.prefersDriverCockpit;
        Class deliveryCompanyEntryClass = hasVerifiedDeliveryCompany
            ? (opensDriverCockpit
               ? PPDriverCockpitHostController.class
               : (NSClassFromString(@"PurePetsPro.PPDeliveryListHostController") ?: PPDeliveryCompanyDashboardViewController.class))
            : PPDeliveryCompanySetupViewController.class;
        XLFormRowDescriptor *deliveryCompanyRow =
            [self adminRowWithTag:@"deliveryCompany"
                             icon:[UIImage pp_symbolNamed:(hasVerifiedDeliveryCompany ? @"truck.box.fill" : @"building.2.crop.circle")
                                               pointSize:pointSize
                                                  weight:UIImageSymbolWeightSemibold
                                                   scale:UIImageSymbolScaleDefault
                                                 palette:palette
                                              makeTemplate:NO]
                             title:hasVerifiedDeliveryCompany
                                   ? (deliveryCompanyProfile.isDriver
                                      ? kLang(@"DeliveryCompany_DashboardShell_MyAssigned")
                                      : kLang(@"DeliveryCompany_Title"))
                                   : kLang(@"DeliveryCompany_SetupEntry_Title")
                          subtitle:deliveryCompanySubtitle
                           vcClass:deliveryCompanyEntryClass];
        [deliveryCompanySection addFormRow:deliveryCompanyRow];

        // A member who dispatches (or drives for another fleet) keeps the
        // company list above and reaches their own deliveries here.
        if (hasVerifiedDeliveryCompany && !opensDriverCockpit &&
            (deliveryCompanyProfile.hasDriverWorkspace || PPDeliveryCompanyService.shared.hasDiscoveredDriverWorkspace ||
             (deliveryCompanyProfile.hasServerWorkspaceProjection &&
              [deliveryCompanyProfile.role isEqualToString:PPDeliveryCompanyRoleDriver]))) {
            XLFormRowDescriptor *driverCockpitRow =
                [self adminRowWithTag:@"driverCockpit"
                                 icon:[UIImage pp_symbolNamed:@"steeringwheel"
                                                   pointSize:pointSize
                                                      weight:UIImageSymbolWeightSemibold
                                                       scale:UIImageSymbolScaleDefault
                                                     palette:palette
                                                  makeTemplate:NO]
                                title:kLang(@"DriverCockpit_DashboardRow_Title")
                             subtitle:kLang(@"DriverCockpit_DashboardRow_Subtitle")
                              vcClass:PPDriverCockpitHostController.class];
            [deliveryCompanySection addFormRow:driverCockpitRow];
        }

        if (hasVerifiedDeliveryCompany && deliveryCompanyProfile.canViewMembers) {
            XLFormRowDescriptor *membersRow =
                [self adminRowWithTag:@"deliveryCompanyMembers"
                                 icon:[UIImage pp_symbolNamed:@"person.3.fill"
                                                   pointSize:pointSize
                                                      weight:UIImageSymbolWeightSemibold
                                                       scale:UIImageSymbolScaleDefault
                                                     palette:palette
                                                  makeTemplate:NO]
                                title:kLang(@"DeliveryCompany_Tab_Members")
                             subtitle:kLang(@"DeliveryCompany_Dashboard_MembersShortcutSubtitle")
                              vcClass:nil];
            __weak typeof(self) weakSelf = self;
            membersRow.action.formBlock = ^(__unused XLFormRowDescriptor *rowDescriptor) {
                [weakSelf pp_openDeliveryCompanyMembers];
            };
            [deliveryCompanySection addFormRow:membersRow];
        }
    }




    // Provider Support Chats section - for all active providers to see customer messages


    BOOL canManageFulfillment = [self pp_canManageFulfillment];
    if (canManageServices || canManageMarketplace || canManageFulfillment) {
        NSString *sectionTitle = canManageServices ? kLang(@"ManageServices") :
            (canManageFulfillment ? kLang(@"Fulfillment_Title") : kLang(@"Market_Title"));
        XLFormSectionDescriptor *serviceSection = [XLFormSectionDescriptor formSectionWithTitle:sectionTitle];
        [form addFormSection:serviceSection];

        if (canManageServices) {
            XLFormRowDescriptor *manageServicesRow = [self adminRowWithTag:@"manageServices"
                                                                      icon:[UIImage pp_symbolNamed:@"scissors" pointSize:pointSize weight:UIImageSymbolWeightSemibold scale:UIImageSymbolScaleDefault palette:palette makeTemplate:NO]
                                                                     title:kLang(@"ManageServices")
                                                                  subtitle:kLang(@"ProviderTypeServiceSubtitle")
                                                                   vcClass:[PPServicesListViewController class]];
            [serviceSection addFormRow:manageServicesRow];
        }

        if (canManageFulfillment) {
            XLFormRowDescriptor *fulfillmentRow = [self adminRowWithTag:@"fulfillmentOrders"
                                                                   icon:[UIImage pp_symbolNamed:@"shippingbox.fill" pointSize:pointSize weight:UIImageSymbolWeightSemibold scale:UIImageSymbolScaleDefault palette:palette makeTemplate:NO]
                                                                  title:kLang(@"Fulfillment_Title")
                                                               subtitle:kLang(@"Fulfillment_EmptySubtitle")
                                                                vcClass:[PPFulfillmentListViewController class]];
            [serviceSection addFormRow:fulfillmentRow];
        }

        if (canManageMarketplace) {
            XLFormRowDescriptor *marketRow = [self adminRowWithTag:@"marketItems"
                                                              icon:[UIImage pp_symbolNamed:@"bag.fill" pointSize:pointSize weight:UIImageSymbolWeightSemibold scale:UIImageSymbolScaleDefault palette:palette makeTemplate:NO]
                                                             title:kLang(@"Market_Title")
                                                          subtitle:kLang(@"Market_EmptySubtitle")
                                                           vcClass:[PPProviderMarketItemsViewController class]];
            [serviceSection addFormRow:marketRow];
        }
    }

    if (canManagePharmacy) {
        XLFormSectionDescriptor *pharmacySection = [XLFormSectionDescriptor formSectionWithTitle:kLang(@"Pharmacy_Section_Title")];
        [form addFormSection:pharmacySection];

        XLFormRowDescriptor *managePharmacyRow = [self adminRowWithTag:@"managePharmacy"
                                                                  icon:[UIImage pp_symbolNamed:@"pills.fill" pointSize:pointSize weight:UIImageSymbolWeightSemibold scale:UIImageSymbolScaleDefault palette:palette makeTemplate:NO]
                                                                 title:kLang(@"Pharmacy_Manage_Title")
                                                              subtitle:kLang(@"Pharmacy_Manage_Subtitle")
                                                               vcClass:[PPPharmacyMedicinesViewController class]];
        [pharmacySection addFormRow:managePharmacyRow];
    }

    if (canManageAdoption) {
        XLFormSectionDescriptor *adoptPetsSection = [XLFormSectionDescriptor formSectionWithTitle:kLang(@"AdoptPetsSection")];
        [form addFormSection:adoptPetsSection];

        XLFormRowDescriptor *adoptPetsListRow = [self adminRowWithTag:@"adoptPetsList"
                                                                 icon:[UIImage pp_symbolNamed:@"heart.fill" pointSize:pointSize weight:UIImageSymbolWeightSemibold scale:UIImageSymbolScaleDefault palette:palette makeTemplate:NO]
                                                                title:kLang(@"AdoptPetsTitle")
                                                             subtitle:kLang(@"AdoptPetsSubtitle")
                                                              vcClass:[PPAdoptPetsListViewController class]];
        [adoptPetsSection addFormRow:adoptPetsListRow];
    }

    if (isAnyActiveProvider) {
        XLFormSectionDescriptor *settingsSection = [XLFormSectionDescriptor formSectionWithTitle:kLang(@"Settings")];
        [form addFormSection:settingsSection];

        XLFormRowDescriptor *profileSettingsRow = [self adminRowWithTag:@"profileSettings"
                                                                   icon:[UIImage pp_symbolNamed:@"person.crop.circle.fill" pointSize:pointSize weight:UIImageSymbolWeightSemibold scale:UIImageSymbolScaleDefault palette:palette makeTemplate:NO]
                                                                  title:kLang(@"ProfileSettings")
                                                               subtitle:kLang(@"ProfileSettingsSubtitle")
                                                                vcClass:[PPProProfileSettingsViewController class]];
        [settingsSection addFormRow:profileSettingsRow];

        XLFormRowDescriptor *notificationSettingsRow = [self adminRowWithTag:@"notificationSettings"
                                                                        icon:[UIImage pp_symbolNamed:@"bell.badge.fill" pointSize:pointSize weight:UIImageSymbolWeightSemibold scale:UIImageSymbolScaleDefault palette:palette makeTemplate:NO]
                                                                       title:kLang(@"NotificationSettings")
                                                                    subtitle:kLang(@"NotificationSettingsSubtitle")
                                                                     vcClass:[NotificationSettingsViewController class]];
        [settingsSection addFormRow:notificationSettingsRow];

        if ([self pp_canAccessBranches]) {
            XLFormRowDescriptor *branchesManagementRow = [self adminRowWithTag:@"branchesManagement"
                                                                          icon:[UIImage pp_symbolNamed:@"building.2.crop.circle" pointSize:pointSize weight:UIImageSymbolWeightSemibold scale:UIImageSymbolScaleDefault palette:palette makeTemplate:NO]
                                                                         title:kLang(@"MarketplaceBranches_Manage")
                                                                      subtitle:kLang(@"MarketplaceBranches_ProfileRowSubtitle")
                                                                       vcClass:[PPMarketplaceBranchesViewController class]];
            [settingsSection addFormRow:branchesManagementRow];
        }
    }

    return form;
}

- (void)pp_applyDeliveryCompanyProfile:(PPDeliveryCompanyProfile *)profile {
    BOOL changedScope = ![(self.deliveryCompanyId ?: @"") isEqualToString:(profile.companyID ?: @"")] ||
        ![(self.memberRole ?: @"") isEqualToString:(profile.role ?: @"")] ||
        self.deliveryCompanyContext.hasDispatchWorkspace != profile.hasDispatchWorkspace;
    self.deliveryCompanyContext = profile;
    self.deliveryCompanyId = profile.companyID ?: @"";
    NSString *name = profile.name.length ? profile.name : (profile.legalName.length ? profile.legalName : profile.companyID);
    self.deliveryCompanyName = name ?: @"";
    self.memberRole = profile.role ?: @"";
    self.isDeliveryCompanyMode = profile.companyID.length > 0 && profile.role.length > 0;
    if (changedScope || !self.isDeliveryCompanyMode) {
        self.deliverySummaryGeneration += 1;
        self.deliveryCompanyDashboardRequests = @[];
        self.deliveryCompanyDashboardNextPageToken = nil;
        self.deliveryCompanyDashboardError = nil;
        self.isLoadingDeliveryCompanyDashboard = NO;
        [self pp_clearCommandDataSources:PPProCommandDataSourceDeliveryCompanyRequests];
    }
}

- (nullable UserModel *)pp_activeDashboardUser {
    NSString *uid = PPProSessionCoordinator.shared.activeUID;
    UserModel *user = UsrMgr.currentUser;
    return uid.length && [user.uid isEqualToString:uid] ? user : nil;
}

- (BOOL)pp_applyRoleUpdateToCurrentUser:(UserModel *)user {
    if (!user.uid.length || ![user.uid isEqualToString:PPProSessionCoordinator.shared.activeUID]) return NO;
    UserModel *current = UsrMgr.currentUser;
    if (current && ![current.uid isEqualToString:user.uid]) return NO;
    if (!current) {
        UsrMgr.currentUser = user;
        return YES;
    }

    BOOL changed = current.role != user.role ||
    current.isAdmin != user.isAdmin ||
    current.isSuperAdmin != user.isSuperAdmin ||
    current.isBlocked != user.isBlocked ||
    current.canOfferServices != user.canOfferServices ||
    current.canDelivery != user.canDelivery ||
    current.canOfferServicesFeature != user.canOfferServicesFeature ||
    current.canDeliveryFeature != user.canDeliveryFeature ||
    current.canDeliveryCompanyFeature != user.canDeliveryCompanyFeature ||
    current.canVetFeature != user.canVetFeature ||
    current.canPharmacyFeature != user.canPharmacyFeature ||
    current.canAccessProviderMarketplaceFeature != user.canAccessProviderMarketplaceFeature ||
    current.partnerOnboardingVisible != user.partnerOnboardingVisible ||
    ![PPSafeString(current.partnerApplicationStatus) isEqualToString:PPSafeString(user.partnerApplicationStatus)] ||
    ![PPSafeString(current.selectedPartnerType) isEqualToString:PPSafeString(user.selectedPartnerType)] ||
    current.canAccessPartnerAppPermission != user.canAccessPartnerAppPermission ||
    current.canManageDeliveryPermission != user.canManageDeliveryPermission ||
    current.canManageServiceProviderPermission != user.canManageServiceProviderPermission ||
    current.canManageVetPermission != user.canManageVetPermission ||
    current.canPostVetProfilePermission != user.canPostVetProfilePermission ||
    current.canEditVetInfoPermission != user.canEditVetInfoPermission ||
    current.canManagePetMedicinesPermission != user.canManagePetMedicinesPermission;

    if (!changed) return NO;

    current.role = user.role;
    current.isAdmin = user.isAdmin;
    current.isSuperAdmin = user.isSuperAdmin;
    current.isBlocked = user.isBlocked;
    current.canOfferServices = user.canOfferServices;
    current.canDelivery = user.canDelivery;
    current.canOfferServicesFeature = user.canOfferServicesFeature;
    current.canDeliveryFeature = user.canDeliveryFeature;
    current.canDeliveryCompanyFeature = user.canDeliveryCompanyFeature;
    current.canVetFeature = user.canVetFeature;
    current.canPharmacyFeature = user.canPharmacyFeature;
    current.canAccessProviderMarketplaceFeature = user.canAccessProviderMarketplaceFeature;
    current.partnerOnboardingVisible = user.partnerOnboardingVisible;
    current.partnerApplicationStatus = user.partnerApplicationStatus ?: @"";
    current.selectedPartnerType = user.selectedPartnerType ?: @"";
    current.canAccessPartnerAppPermission = user.canAccessPartnerAppPermission;
    current.canManageDeliveryPermission = user.canManageDeliveryPermission;
    current.canManageServiceProviderPermission = user.canManageServiceProviderPermission;
    current.canManageVetPermission = user.canManageVetPermission;
    current.canPostVetProfilePermission = user.canPostVetProfilePermission;
    current.canEditVetInfoPermission = user.canEditVetInfoPermission;
    current.canManagePetMedicinesPermission = user.canManagePetMedicinesPermission;
    return YES;
}

- (BOOL)pp_canAccessPermission:(NSString *)permKey {
    if (permKey.length == 0) return NO;

    UserModel *user = [self pp_activeDashboardUser];
    if (!user) return NO;

    return [user hasPermissionNamed:permKey];
}

- (UIColor *)pp_settingsurfaceColor {
    return [UIColor ppElevatedSurface];
}

- (BOOL)pp_isOfficialPurePetsUser:(nullable UserModel *)user {
    NSString *activeUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    NSString *uid = user.uid.length ? user.uid : activeUID;
    return [uid isEqualToString:PPFulfillmentOfficialOwnerUID] &&
           [activeUID isEqualToString:PPFulfillmentOfficialOwnerUID];
}

- (BOOL)openServiceRequestWithID:(NSString *)requestID {
    if (!requestID.length || !self.navigationController || ![self pp_canManageServices]) return NO;
    PPServicesListViewController *controller = [[PPServicesListViewController alloc] init];
    controller.focusedRequestID = requestID;
    self.tabBarController.selectedViewController = self.navigationController;
    [self.navigationController pushViewController:controller animated:!UIAccessibilityIsReduceMotionEnabled()];
    return YES;
}

- (BOOL)pp_hasActiveProviderType:(PPProviderType)type {
    UserModel *user = [self pp_activeDashboardUser];
    return user && !user.isBlocked && !self.providerSubscriptionError &&
        [self.providerSubscriptionState allowsWorkspaceForType:type activeUID:user.uid];
}

- (BOOL)pp_canManageServices {
    UserModel *user = [self pp_activeDashboardUser];
    if (!user) return NO;
    if ([self pp_isOfficialPurePetsUser:user]) return YES;

    return [self pp_hasActiveProviderType:PPProviderTypeService] &&
           (user.canOfferServices || user.canOfferServicesFeature) && user.canManageServiceProviderPermission;
}

- (BOOL)pp_canManageDelivery {
    if (!PPProviderTypeIsEnabledInProApp(PPProviderTypeDeliverySubscription)) {
        return NO;
    }
    UserModel *user = [self pp_activeDashboardUser];
    if (!user) return NO;

    return [self pp_hasActiveProviderType:PPProviderTypeDeliverySubscription] &&
           (user.canDelivery || user.canDeliveryFeature) && user.canManageDeliveryPermission;
}

- (BOOL)pp_canManageVets {
    UserModel *user = [self pp_activeDashboardUser];
    if (!user) return NO;
    if ([self pp_isOfficialPurePetsUser:user]) return YES;

    return [self pp_hasActiveProviderType:PPProviderTypeVet] &&
           user.canVetFeature && user.canManageVetPermission;
}

- (BOOL)pp_canManagePharmacy {
    UserModel *user = [self pp_activeDashboardUser];
    if (!user) return NO;
    if ([self pp_isOfficialPurePetsUser:user]) return YES;
    return [self pp_hasActiveProviderType:PPProviderTypePharmacy] &&
           user.canPharmacyFeature && user.canManagePetMedicinesPermission;
}

- (BOOL)pp_canManageAdoption {
    UserModel *user = [self pp_activeDashboardUser];
    if (!user) return NO;
    if ([self pp_isOfficialPurePetsUser:user]) return YES;
    return AppMgr.hasOrganizationWorkspace || (!AppMgr.organizationWorkspaceOnly && user.canAdoption);
}

- (BOOL)pp_canManageMarketplace {
    UserModel *user = [self pp_activeDashboardUser];
    if (!user) return NO;
    if ([self pp_isOfficialPurePetsUser:user]) return YES;
    return [self pp_hasActiveProviderType:PPProviderTypeMarketplace] &&
           user.canAccessProviderMarketplaceFeature;
}

// Approval opens an owner-only status route, never an inventory permission.
- (PPProviderProfile *)pp_marketplaceNeedingAttention {
    UserModel *actor = [self pp_activeDashboardUser];
    PPProviderOnboardingState *state = self.providerSubscriptionState;
    if (!actor.uid.length || actor.isBlocked || state.isBlocked || !state.initialDataAuthoritative ||
        self.providerSubscriptionError || ![state.uid isEqualToString:actor.uid]) return nil;
    PPProviderProfile *profile = [state profileForType:PPProviderTypeMarketplace];
    if (![profile.profileID isEqualToString:[actor.uid stringByAppendingString:@"_marketplace"]] ||
        profile.providerType != PPProviderTypeMarketplace || profile.isRestricted || profile.isSuspended) return nil;
    if ([profile.operationalState isEqualToString:@"setup_required"]) return profile;
    // Keep status reachable between a confirmed activation and the final account projection.
    if ([profile.operationalState isEqualToString:@"active"] &&
        [profile.effectiveSubscriptionStatus isEqualToString:@"active"] &&
        ![self pp_canManageMarketplace]) return profile;
    return nil;
}

- (void)refreshMarketplaceAccessForOwnerUID:(NSString *)uid {
    UserModel *actor = [self pp_activeDashboardUser];
    if (!uid.length || ![uid isEqualToString:actor.uid] || actor.isBlocked ||
        PPProSessionCoordinator.shared.requiresTransitionRecovery) return;
    // The role projection and profile may arrive in either order after activation.
    if (!actor.canAccessProviderMarketplaceFeature) [self pp_startDashboardAccessObserversForUser:actor];
    if (self.providerSubscriptionError || !self.providerSubscriptionStateListener) {
        [self pp_startProviderSubscriptionObserver];
    } else {
        self.ownedSubscriptionsError = nil;
        [self pp_refreshOwnedSubscriptions];
    }
    [self pp_requestDebouncedDashboardRebuild];
    [self pp_refreshCommandCenterSnapshot];
}

- (BOOL)openMarketplaceInventoryForOwnerUID:(NSString *)uid fromController:(UIViewController *)source {
    UINavigationController *nav = source.navigationController;
    if (!uid.length || ![uid isEqualToString:[self pp_activeDashboardUser].uid] ||
        !nav || nav.topViewController != source || !source.viewIfLoaded.window ||
        nav.presentedViewController || PPProSessionCoordinator.shared.requiresTransitionRecovery ||
        (nav != self.navigationController && (!self.tabBarController || self.tabBarController != source.tabBarController))) return NO;
    if (![self pp_hasActiveProviderType:PPProviderTypeMarketplace] || ![self pp_canManageMarketplace]) {
        [self refreshMarketplaceAccessForOwnerUID:uid];
        return NO;
    }
    [self pp_routeCommandCenterRoute:@"marketItems" inNavigationController:nav];
    return [nav.topViewController isKindOfClass:PPProviderMarketItemsViewController.class];
}

- (BOOL)pp_canAccessBranches {
    return [self pp_canManageMarketplace] || [self pp_canManagePharmacy] ||
           [self pp_canManageServices] || [self pp_canManageVets] ||
           ([self pp_activeDashboardUser].canDeliveryCompanyFeature &&
            [self pp_hasActiveProviderType:PPProviderTypeDeliveryCompany]);
}

- (BOOL)pp_canManageItemOrdersForType:(PPProviderType)type {
    NSString *uid = [self pp_activeDashboardUser].uid;
    if (![self.providerSubscriptionState allowsItemOrdersForType:type activeUID:uid]) return NO;
    return type == PPProviderTypePharmacy ? [self pp_canManagePharmacy] : [self pp_canManageMarketplace];
}

- (BOOL)pp_canManageFulfillment {
    UserModel *user = [self pp_activeDashboardUser];
    if (!user || user.isBlocked) return NO;
    return [PPFulfillmentManager canObserveOfficialOrdersForUID:user.uid] ||
           [self pp_canManageItemOrdersForType:PPProviderTypeMarketplace] ||
           [self pp_canManageItemOrdersForType:PPProviderTypePharmacy];
}

- (BOOL)pp_canActOnFulfillment:(PPFulfillmentModel *)model {
    UserModel *user = [self pp_activeDashboardUser];
    if (!user || user.isBlocked || !model) return NO;
    if ([PPFulfillmentManager isOfficialPlatformFulfillment:model forUID:user.uid]) return YES;
    if (![model.ownerID isEqualToString:user.uid] || ![model.ownerType isEqualToString:@"partner"]) return NO;
    if ([model.providerType isEqualToString:@"pharmacy"]) return [self pp_canManageItemOrdersForType:PPProviderTypePharmacy];
    if ([model.providerType isEqualToString:@"marketplace"] || [model.providerType isEqualToString:@"production"]) {
        return [self pp_canManageItemOrdersForType:PPProviderTypeMarketplace];
    }
    return NO;
}

- (BOOL)pp_hasDeliveryCompanyWorkspaceForUser:(UserModel *)user {
    return self.isDeliveryCompanyMode || (user.canDeliveryCompanyFeature &&
           [self pp_hasActiveProviderType:PPProviderTypeDeliveryCompany]);
}

- (BOOL)pp_hasNonDeliveryCompanyWorkspaceForUser:(UserModel *)user {
    if (!user) {
        return NO;
    }
    return [self pp_canManageFulfillment] ||
           [self pp_canManageServices] ||
           [self pp_canManageMarketplace] ||
           [self pp_canManageDelivery] ||
           [self pp_canManageVets] ||
           [self pp_canManagePharmacy] ||
           [self pp_canManageAdoption];
}

- (BOOL)pp_isDeliveryCompanyOnlyDashboardForUser:(UserModel *)user {
    return [self pp_hasDeliveryCompanyWorkspaceForUser:user] &&
           ![self pp_hasNonDeliveryCompanyWorkspaceForUser:user];
}

- (NSArray<NSString *> *)pp_dashboardWorkspaceTitlesForUser:(UserModel *)user includeDeliveryCompany:(BOOL)includeDeliveryCompany {
    NSMutableArray<NSString *> *workspaceTitles = [NSMutableArray array];
    if (!user) {
        return workspaceTitles.copy;
    }

    if ([self pp_canManageFulfillment]) {
        [workspaceTitles addObject:kLang(@"Fulfillment_Title")];
    }
    if ([self pp_canManageMarketplace]) {
        [workspaceTitles addObject:kLang(@"Market_Title")];
    }
    if ([self pp_canManagePharmacy]) {
        [workspaceTitles addObject:kLang(@"Pharmacy_Section_Title")];
    }
    if ([self pp_canManageServices]) {
        [workspaceTitles addObject:kLang(@"ManageServices")];
    }
    if ([self pp_canManageVets]) {
        [workspaceTitles addObject:kLang(@"ProviderTypeVetTitle")];
    }
    if (includeDeliveryCompany && [self pp_hasDeliveryCompanyWorkspaceForUser:user]) {
        NSString *fleetTitle = (self.isDeliveryCompanyMode && self.deliveryCompanyContext.isDriver)
            ? kLang(@"DeliveryCompany_DashboardShell_MyAssigned")
            : kLang(@"DeliveryCompany_Title");
        [workspaceTitles addObject:fleetTitle];
    }
    if ([self pp_canManageDelivery]) {
        [workspaceTitles addObject:kLang(@"DeliverySection")];
    }
    if ([self pp_canManageAdoption]) {
        [workspaceTitles addObject:kLang(@"AdoptPetsTitle")];
    }
    return workspaceTitles.copy;
}

- (NSInteger)pp_dashboardWorkspaceCountForUser:(UserModel *)user {
    return (NSInteger)[self pp_dashboardWorkspaceTitlesForUser:user includeDeliveryCompany:YES].count;
}

- (NSInteger)pp_dashboardHeroDeliveryCompanyActionCount {
    if (!self.isDeliveryCompanyMode || !self.deliveryCompanyContext.companyID.length) {
        return 0;
    }
    NSInteger count = 0;
    for (PPDeliveryCompanyRequest *request in self.deliveryCompanyDashboardRequests ?: @[]) {
        if ([self pp_deliveryCompanyActionKindForRequest:request].length > 0) {
            count++;
        }
    }
    return count;
}

- (NSString *)pp_dashboardHeroActionSummaryWithFulfillmentCount:(NSInteger)fulfillmentCount
                                                  deliveryCount:(NSInteger)deliveryCount
                                           deliveryCompanyCount:(NSInteger)deliveryCompanyCount {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if (fulfillmentCount > 0) {
        [parts addObject:[NSString stringWithFormat:kLang(@"DashboardHero_ActionPart_Fulfillment_Format"), (long)fulfillmentCount]];
    }
    if (deliveryCount > 0) {
        [parts addObject:[NSString stringWithFormat:kLang(@"DashboardHero_ActionPart_Delivery_Format"), (long)deliveryCount]];
    }
    if (deliveryCompanyCount > 0) {
        [parts addObject:[NSString stringWithFormat:kLang(@"DashboardHero_ActionPart_Fleet_Format"), (long)deliveryCompanyCount]];
    }
    return [parts componentsJoinedByString:@" • "];
}

- (NSString *)pp_dashboardRoleBadgeTextForUser:(UserModel *)user {
    if ([self pp_isDeliveryCompanyOnlyDashboardForUser:user] && self.isDeliveryCompanyMode) {
        return PPDeliveryCompanyRoleDisplayName(self.memberRole);
    }
    if (!user) {
        return kLang(@"pp_role_admin");
    }

    NSArray<NSString *> *workspaceTitles = [self pp_dashboardWorkspaceTitlesForUser:user includeDeliveryCompany:YES];
    if (workspaceTitles.count > 0) {
        return [workspaceTitles componentsJoinedByString:@" & "];
    }

    NSString *localizedRole = [PPRolePermission localizedRoleName:user.role];
    return localizedRole.length ? localizedRole : kLang(@"pp_role_admin");
}

- (NSString *)pp_dashboardSummaryTextForUser:(UserModel *)user {
    if ([self pp_isDeliveryCompanyOnlyDashboardForUser:user] && self.isDeliveryCompanyMode) {
        return self.deliveryCompanyContext.isDriver
            ? kLang(@"DeliveryCompany_DashboardShell_DriverSummary")
            : kLang(@"DeliveryCompany_DashboardShell_CompanySummary");
    }
    if (!user) {
        return @"";
    }

    NSMutableArray<NSString *> *workspaceSummaries = [NSMutableArray array];
    if ([self pp_canManageMarketplace]) {
        [workspaceSummaries addObject:kLang(@"Market_EmptySubtitle")];
    }
    if ([self pp_canManagePharmacy]) {
        [workspaceSummaries addObject:kLang(@"Pharmacy_Manage_Subtitle")];
    }
    if ([self pp_canManageServices]) {
        [workspaceSummaries addObject:kLang(@"ProviderTypeServiceSubtitle")];
    }
    if ([self pp_canManageVets]) {
        [workspaceSummaries addObject:kLang(@"Vet_Manage_Subtitle")];
    }
    if ([self pp_hasDeliveryCompanyWorkspaceForUser:user]) {
        NSString *fleetSummary = self.deliveryCompanyContext.isDriver
            ? kLang(@"DeliveryCompany_DashboardShell_DriverSummary")
            : kLang(@"DeliveryCompany_DashboardShell_CompanySummary");
        [workspaceSummaries addObject:fleetSummary];
    }
    if ([self pp_canManageDelivery]) {
        [workspaceSummaries addObject:kLang(@"DeliveryManagementSubtitle")];
    }
    if ([self pp_canManageAdoption]) {
        [workspaceSummaries addObject:kLang(@"AdoptPetsSubtitle")];
    }

    NSString *workspaceSummary = [workspaceSummaries componentsJoinedByString:@" • "];
    if (workspaceSummary.length > 0) {
        return workspaceSummary;
    }

    return [PPRolePermission localizedRoleDescription:user.role] ?: @"";
}

- (NSString *)pp_dashboardGreetingText {
    NSDateComponents *components = [[NSCalendar currentCalendar] components:NSCalendarUnitHour fromDate:[NSDate date]];
    NSInteger hour = components.hour;
    if (hour >= 5 && hour < 12) {
        return kLang(@"Dashboard_Greeting_Morning");
    }
    if (hour >= 12 && hour < 17) {
        return kLang(@"Dashboard_Greeting_Afternoon");
    }
    return kLang(@"Dashboard_Greeting_Evening");
}

- (void)pp_applyDashboardNameForUser:(UserModel *)user {
    NSString *resolvedName = user.displayName.length ? user.displayName : [user PPBestDisplayName];
    if (resolvedName.length == 0) {
        resolvedName = kLang(@"pp_me_guest");
    }

    NSString *greeting = [self pp_dashboardGreetingText];
    NSString *format = kLang(@"Dashboard_Greeting_Name_Format");
    self.welcomeLabel.text = [NSString stringWithFormat:format, greeting, resolvedName];
    [self pp_updateDashboardHeroLiveState];
}

- (void)pp_requestDebouncedDashboardRebuild {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(pp_executeRebuildDashboardForm) object:nil];
    [self performSelector:@selector(pp_executeRebuildDashboardForm) withObject:nil afterDelay:0.15];
}

- (void)pp_reconcileDeliveryCompanyFromServiceDiscovery {
    NSString *activeUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    if (!activeUID.length) {
        if (self.isDeliveryCompanyMode) {
            [self pp_applyDeliveryCompanyProfile:nil];
        }
        return;
    }
    if (PPDeliveryCompanyService.shared.hasDiscoveredDeliveryWorkspace) {
        NSPredicate *allowed = [NSPredicate predicateWithBlock:^BOOL(PPDeliveryCompanyProfile *candidate, __unused NSDictionary *bindings) {
            return candidate.hasDriverWorkspace || candidate.hasDispatchWorkspace;
        }];
        NSArray<PPDeliveryCompanyProfile *> *authorized =
            [(PPDeliveryCompanyService.shared.discoveredProfiles ?: @[]) filteredArrayUsingPredicate:allowed];
        PPDeliveryCompanyProfile *profile =
            [PPDeliveryCompanyService.shared preferredProfileFromProfiles:authorized requiresSelection:NULL];
        self.commandLoadedSources |= PPProCommandDataSourceDeliveryCompanyMembership;
        self.commandDegradedSources &= ~PPProCommandDataSourceDeliveryCompanyMembership;
        BOOL profileChanged = !self.isDeliveryCompanyMode ||
            ![(self.deliveryCompanyId ?: @"") isEqualToString:(profile.companyID ?: @"")] ||
            ![(self.memberRole ?: @"") isEqualToString:(profile.role ?: @"")];
        if (!profile.companyID.length) {
            [self pp_applyDeliveryCompanyProfile:nil];
            return;
        }
        if (profileChanged || self.deliveryCompanyContext.hasDispatchWorkspace != profile.hasDispatchWorkspace) {
            [self pp_applyDeliveryCompanyProfile:profile];
            if (self.isViewLoaded) {
                [self pp_refreshDeliveryCompanyDashboardSummary];
                [self pp_refreshCommandCenterSnapshot];
                [self pp_requestDebouncedDashboardRebuild];
            }
        } else {
            // Refresh permissions even when the company and role names are unchanged.
            [self pp_applyDeliveryCompanyProfile:profile];
            if (self.isViewLoaded) [self pp_refreshCommandCenterSnapshot];
        }
        return;
    }
    if (self.isDeliveryCompanyMode) {
        [self pp_applyDeliveryCompanyProfile:nil];
        if (self.isViewLoaded) {
            [self pp_refreshCommandCenterSnapshot];
            [self pp_requestDebouncedDashboardRebuild];
        }
    }
}

- (void)pp_refreshDeliveryCompanyMembership {
    NSString *requestedUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    if (!requestedUID.length) {
        [self pp_clearCommandDataSources:PPProCommandDataSourceDeliveryCompanyMembership];
        return;
    }
    if ([self.refreshingDeliveryHomeUID isEqualToString:requestedUID]) return;
    self.refreshingDeliveryHomeUID = requestedUID;
    self.deliveryHomeRefreshPending = NO;
    if (!self.preservesCommandDataDuringRetry && !PPDeliveryCompanyService.shared.hasDiscoveredDeliveryWorkspace) {
        [self pp_beginCommandDataSources:PPProCommandDataSourceDeliveryCompanyMembership];
    }
    NSUInteger generation = ++self.deliveryHomeMembershipGeneration;
    __weak typeof(self) weakSelf = self;
    // Resolve every membership, including driver access in a different fleet.
    // A provider feature or a configured company ID cannot create a Home entry.
    [PPDeliveryCompanyService.shared discoverCompanyMembershipsWithCompletion:^(NSArray<PPDeliveryCompanyProfile *> * _Nullable profiles,
                                                                               NSError * _Nullable error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        if (strongSelf.deliveryHomeMembershipGeneration != generation) return;
        strongSelf.refreshingDeliveryHomeUID = nil;
        if (![[PPProSessionCoordinator.shared activeUID] isEqualToString:requestedUID]) return;
        if (strongSelf.deliveryHomeRefreshPending) {
            [PPDeliveryCompanyService.shared invalidateRecentMembershipDiscovery];
            [strongSelf pp_refreshDeliveryCompanyMembership];
            return;
        }
        if (!strongSelf.isViewLoaded) {
            [strongSelf pp_finishCommandDataSource:PPProCommandDataSourceDeliveryCompanyMembership error:error];
            return;
        }
        NSPredicate *allowed = [NSPredicate predicateWithBlock:^BOOL(PPDeliveryCompanyProfile *profile, __unused NSDictionary *bindings) {
            return profile.hasDriverWorkspace || profile.hasDispatchWorkspace;
        }];
        NSArray<PPDeliveryCompanyProfile *> *authorized = error ? @[] : [(profiles ?: @[]) filteredArrayUsingPredicate:allowed];
        PPDeliveryCompanyProfile *profile = [PPDeliveryCompanyService.shared preferredProfileFromProfiles:authorized
                                                                                         requiresSelection:NULL];
        // A background refresh must not switch an open fleet or driver view.
        if (profile.companyID.length > 0 && !PPDeliveryCompanyService.shared.verifiedProfile.companyID.length) {
            [PPDeliveryCompanyService.shared storeVerifiedProfile:profile];
        }
        [strongSelf pp_applyDeliveryCompanyProfile:profile];
        if (profile.companyID.length > 0) {
            [strongSelf pp_refreshDeliveryCompanyDashboardSummary];
        }
        [strongSelf pp_finishCommandDataSource:PPProCommandDataSourceDeliveryCompanyMembership error:error];
        [strongSelf pp_requestDebouncedDashboardRebuild];
    }];
}

- (void)pp_refreshDeliveryCompanyDashboardSummary {
    PPDeliveryCompanyProfile *profile = self.deliveryCompanyContext;
    if (!self.isDeliveryCompanyMode || !profile.companyID.length) {
        [self pp_clearCommandDataSources:PPProCommandDataSourceDeliveryCompanyRequests];
        return;
    }
    if (self.isLoadingDeliveryCompanyDashboard) {
        return;
    }

    NSUInteger summaryGeneration = ++self.deliverySummaryGeneration;
    NSString *summaryUID = PPProSessionCoordinator.shared.activeUID;
    self.isLoadingDeliveryCompanyDashboard = YES;
    self.deliveryCompanyDashboardError = nil;
    [self pp_beginCommandDataSources:PPProCommandDataSourceDeliveryCompanyRequests];
    [self pp_updateDashboardHeroLiveState];
    __weak typeof(self) weakSelf = self;
    [PPDeliveryCompanyService.shared listRequestsForProfile:profile
                                             nextPageToken:nil
                                                completion:^(NSArray<PPDeliveryCompanyRequest *> * _Nullable requests,
                                                             NSString * _Nullable nextPageToken,
                                                             NSError * _Nullable error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) {
                return;
            }
            if (summaryGeneration != self.deliverySummaryGeneration ||
                ![summaryUID isEqualToString:PPProSessionCoordinator.shared.activeUID]) return;
            if (![self.deliveryCompanyId isEqualToString:profile.companyID]) {
                self.isLoadingDeliveryCompanyDashboard = NO;
                [self pp_clearCommandDataSources:PPProCommandDataSourceDeliveryCompanyRequests];
                [self pp_refreshDeliveryCompanyDashboardSummary];
                return;
            }
            self.isLoadingDeliveryCompanyDashboard = NO;
            self.deliveryCompanyDashboardError = error;
            if (!error) {
                self.deliveryCompanyDashboardRequests = requests ?: @[];
                self.deliveryCompanyDashboardNextPageToken = nextPageToken;
            }
            [self pp_updateDashboardHeroLiveState];
            [self pp_refreshQuickActions];
            [self pp_finishCommandDataSource:PPProCommandDataSourceDeliveryCompanyRequests error:error];
        });
    }];
}

- (PPProviderMarketItemsViewController *)pp_marketItemsController {
    PPProviderMarketItemsViewController *controller = [PPProviderMarketItemsViewController new];
    NSString *uid = [self pp_activeDashboardUser].uid;
    __weak typeof(self) weakSelf = self;
    controller.allowsPharmacyInventory = ^BOOL{
        return [uid isEqualToString:PPProSessionCoordinator.shared.activeUID] &&
            [weakSelf pp_canManageMarketplace] && [weakSelf pp_canManagePharmacy];
    };
    return controller;
}

- (void)pp_pushRouteViewController:(UIViewController *)controller {
    if (!controller) {
        return;
    }
    UINavigationController *targetNav = self.pp_activeRouteNavigationController ?: self.navigationController;
    if (!targetNav) {
        return;
    }
    controller.hidesBottomBarWhenPushed = YES;
    [targetNav pushViewController:controller animated:YES];
}

// Use the signed-in account's complete discovery, never a remembered driver
// selection. The destination verifies the company again before loading work.
- (BOOL)pp_bindDashboardDispatchProfile {
    PPDeliveryCompanyService *service = PPDeliveryCompanyService.shared;
    if (!service.hasDiscoveredDeliveryWorkspace || !self.deliveryCompanyId.length) return NO;
    for (PPDeliveryCompanyProfile *profile in service.discoveredProfiles) {
        if (!profile.hasDispatchWorkspace || ![profile.companyID isEqualToString:self.deliveryCompanyId]) continue;
        [self pp_applyDeliveryCompanyProfile:profile];
        [service storeVerifiedProfile:profile];
        [PPDeliveryService.shared setCurrentCompanyID:profile.companyID];
        return YES;
    }
    return NO;
}

- (void)pp_openDeliveryCompanyDashboard {
    if (!self.isDeliveryCompanyMode) {
        return;
    }
    [PPFunc pp_playTapEffect];
    if (self.deliveryCompanyContext.prefersDriverCockpit) {
        [self pp_pushRouteViewController:[[PPDriverCockpitHostController alloc] init]];
        return;
    }
    if (![self pp_bindDashboardDispatchProfile]) return;
    Class hostClass = NSClassFromString(@"PurePetsPro.PPDeliveryListHostController");
    UIViewController *controller = hostClass ? [[hostClass alloc] init] : [[PPDeliveryCompanyDashboardViewController alloc] init];
    [self pp_pushRouteViewController:controller];
}

- (void)pp_openDeliveryCompanyMembers {
    if (![self pp_bindDashboardDispatchProfile] || !self.deliveryCompanyContext.canViewMembers) {
        return;
    }
    [PPFunc pp_playTapEffect];
    PPDeliveryCompanyMembersViewController *controller =
        [[PPDeliveryCompanyMembersViewController alloc] initWithProfile:self.deliveryCompanyContext];
    [self pp_pushRouteViewController:controller];
}

- (void)pp_openProfileSettings {
    if (![self pp_activeDashboardUser]) {
        return;
    }
    [PPFunc pp_playTapEffect];
    PPProProfileSettingsViewController *controller = [[PPProProfileSettingsViewController alloc] init];
    [self pp_pushRouteViewController:controller];
}

- (void)pp_openProviderProfileEditor {
    [PPFunc pp_playTapEffect];
    PPProviderProfileEditorViewController *controller = [[PPProviderProfileEditorViewController alloc] init];
    controller.selectedProfileID = self.providerSubscriptionState.editableCompanyProfiles.firstObject.profileID;
    [self pp_pushRouteViewController:controller];
}

- (void)pp_openSupportChats {
    [PPFunc pp_playTapEffect];
    PPProviderSupportChatsViewController *controller = [[PPProviderSupportChatsViewController alloc] init];
    [self pp_pushRouteViewController:controller];
}

- (PPDeliveryCompanyRequest *)pp_activeDeliveryCompanyRequest {
    for (PPDeliveryCompanyRequest *request in self.deliveryCompanyDashboardRequests) {
        if ([request.status isEqualToString:PPDeliveryCompanyStatusAssigned] ||
            [request.status isEqualToString:PPDeliveryCompanyStatusPickedUp] ||
            [request.status isEqualToString:PPDeliveryCompanyStatusInTransit]) {
            return request;
        }
    }
    return nil;
}

- (NSInteger)pp_deliveryCompanyCountForStatuses:(NSArray<NSString *> *)statuses {
    NSSet<NSString *> *statusSet = [NSSet setWithArray:statuses ?: @[]];
    NSInteger count = 0;
    for (PPDeliveryCompanyRequest *request in self.deliveryCompanyDashboardRequests) {
        if ([statusSet containsObject:request.status ?: @""]) {
            count += 1;
        }
    }
    return count;
}

- (NSInteger)pp_completedDeliveryCompanyCountToday {
    NSCalendar *calendar = NSCalendar.currentCalendar;
    NSInteger count = 0;
    for (PPDeliveryCompanyRequest *request in self.deliveryCompanyDashboardRequests) {
        if ([request.status isEqualToString:PPDeliveryCompanyStatusCompleted] &&
            request.updatedAt &&
            [calendar isDateInToday:request.updatedAt]) {
            count += 1;
        }
    }
    return count;
}

- (NSString *)pp_deliveryCompanyCountText:(NSInteger)count {
    if (self.isLoadingDeliveryCompanyDashboard ||
        (self.deliveryCompanyDashboardError && self.deliveryCompanyDashboardRequests.count == 0)) {
        return @"--";
    }
    return self.deliveryCompanyDashboardNextPageToken.length > 0
        ? [NSString stringWithFormat:@"%ld+", (long)count]
        : [NSString stringWithFormat:@"%ld", (long)count];
}

- (void)pp_executeRebuildDashboardForm {
    [self pp_rebuildDashboardFormPreservingOffset:YES];
}

- (void)pp_rebuildDashboardFormPreservingOffset:(BOOL)preserveOffset {
    CGFloat previousOffsetY = self.tableView.contentOffset.y;
    NSArray<NSString *> *oldSignature = [self pp_formSectionSignature:self.form];
    XLFormDescriptor *updatedForm = [self buildLoginForm];
    [self pp_reconcileSupportChatsObserverForUser:[self pp_activeDashboardUser]];
    NSArray<NSString *> *newSignature = [self pp_formSectionSignature:updatedForm];
    BOOL didChangeSections = ![oldSignature isEqualToArray:newSignature];

    if (!didChangeSections && self.form) {
        if (UsrMgr.currentUser) {
            [self pp_refreshQuickActions];
            [self updateHeaderWithUser:UsrMgr.currentUser];
        }
        [self pp_restoreDashboardOffsetY:previousOffsetY preserveOffset:preserveOffset];
        return;
    }

    self.form = updatedForm;
    if (UsrMgr.currentUser) {
        [self pp_refreshQuickActions];
        [self updateHeaderWithUser:UsrMgr.currentUser];
    }

    BOOL shouldAnimate = didChangeSections && self.isViewLoaded && self.view.window != nil;
    if (shouldAnimate) {
        [UIView transitionWithView:self.tableView
                          duration:0.30
                           options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowAnimatedContent
                        animations:^{
            [self.tableView reloadData];
            [self.tableView layoutIfNeeded];
        } completion:^(__unused BOOL finished) {
            [self pp_restoreDashboardOffsetY:previousOffsetY preserveOffset:preserveOffset];
            [self pp_animateVisibleCellsModern];
        }];
        return;
    }

    [self.tableView reloadData];
    [self pp_restoreDashboardOffsetY:previousOffsetY preserveOffset:preserveOffset];
}

- (void)pp_startDashboardAccessObserversForUser:(UserModel *)user {
    if (!user.uid.length) {
        return;
    }

    if (self.reg) {
        [self.reg remove];
        self.reg = nil;
    }

    __weak typeof(self) weakSelf = self;
    self.reg = [RPM listenPermissionsForUID:user.uid onChange:^(NSDictionary<NSString *,NSNumber *> * _Nonnull perms, NSError * _Nullable error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || error || ![user.uid isEqualToString:PPProSessionCoordinator.shared.activeUID] ||
            ![UsrMgr.currentUser.uid isEqualToString:user.uid]) return;

        NSDictionary *incomingPermissions = perms ?: @{};
        NSDictionary *existingPermissions = UsrMgr.currentUser.permissions ?: @{};
        BOOL hadExistingPermissions = UsrMgr.currentUser.permissions.count > 0;
        if (incomingPermissions.count > 0 || hadExistingPermissions) {
            if (![existingPermissions isEqualToDictionary:incomingPermissions]) {
                if (!UsrMgr.currentUser.permissions) {
                    UsrMgr.currentUser.permissions = [NSMutableDictionary dictionary];
                }
                [UsrMgr.currentUser.permissions setDictionary:incomingPermissions];
                [strongSelf pp_requestDebouncedDashboardRebuild];
                [strongSelf setupHeaderUIWithUser:UsrMgr.currentUser];
            }
        }
    }];

    [RPM listenForRoleChangesOfUser:user.uid completion:^(UserModel * _Nullable incomingUser, NSError * _Nullable error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || ![user.uid isEqualToString:PPProSessionCoordinator.shared.activeUID] ||
            (incomingUser && ![incomingUser.uid isEqualToString:user.uid])) return;
        if (error) {
            NSLog(@"❌ Role listener error: %@", error);
            return;
        }
        if (!incomingUser) {
            NSLog(@"⚠️ Role listener returned no user model yet; keeping current dashboard session");
            return;
        }

        BOOL canAccessAdmin = PPIsAllowedAdminRole(incomingUser.role) || incomingUser.isAdmin || incomingUser.isSuperAdmin;
        BOOL canAccessDeliveryPro = PPAdminDashboardActivateDeliveryProviders && (incomingUser.canDelivery || incomingUser.canDeliveryFeature);
        BOOL canAccessDeliveryCompanyPro = incomingUser.canDeliveryCompanyFeature;
        // A restricted server projection keeps its recovery screen reachable.
        // It grants no task capability; the callables still authorize all work.
        BOOL hasResolvedDeliveryMembership = PPDeliveryCompanyService.shared.hasDiscoveredDriverWorkspace ||
            (strongSelf.isDeliveryCompanyMode &&
             strongSelf.deliveryCompanyContext.companyID.length > 0 &&
             (!strongSelf.deliveryCompanyContext.isRestrictedWorkspace ||
              strongSelf.deliveryCompanyContext.hasServerWorkspaceProjection));
        BOOL hasProviderFeature = incomingUser.canPharmacyFeature || incomingUser.canAccessProviderMarketplaceFeature ||
            incomingUser.canOfferServices || incomingUser.canOfferServicesFeature || incomingUser.canVetFeature ||
            canAccessDeliveryCompanyPro || canAccessDeliveryPro;
        BOOL canAccessPro = canAccessAdmin || hasResolvedDeliveryMembership || hasProviderFeature ||
            AppMgr.hasOrganizationWorkspace || incomingUser.canAdoption;
        BOOL blocked = incomingUser.isBlocked;
        BOOL hasReviewApplication = PPProDashboardUserHasPartnerApplicationInReview(incomingUser);

        NSLog(@"👂 Role update: role=%@ admin=%d pro=%d blocked=%d review=%d",
              [PPRolePermission roleName:incomingUser.role], incomingUser.isAdmin, canAccessPro, blocked, hasReviewApplication);

        // A second activity in review must not sign an existing partner out.
        BOOL reviewOnly = hasReviewApplication && !hasProviderFeature && !hasResolvedDeliveryMembership &&
            !AppMgr.hasOrganizationWorkspace && !AppMgr.hasOrganizationOnboarding;
        if ((blocked || !canAccessPro || reviewOnly) && !strongSelf.didForceLogoutForAccess) {
            strongSelf.didForceLogoutForAccess = YES;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (![user.uid isEqualToString:PPProSessionCoordinator.shared.activeUID]) return;
                if (blocked) {
                    [PPAlertHelper showErrorIn:strongSelf
                                         title:kLang(@"Error")
                                      subtitle:kLang(@"StatusAccountBlocked")];
                    [[UserManager shared] signOut];
                    return;
                }

                PPProviderSubscriptionManagmetVC *statusController = [[PPProviderSubscriptionManagmetVC alloc] init];
                statusController.prefersAutoPresentBecomeProvider = NO;

                [strongSelf.navigationController setViewControllers:@[statusController] animated:YES];
            });
            return;
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            BOOL roleChanged = [strongSelf pp_applyRoleUpdateToCurrentUser:incomingUser];
            if (!roleChanged) {
                return;
            }
            [strongSelf pp_reconcileSupportChatsObserverForUser:UsrMgr.currentUser];
            [strongSelf updateHeaderWithUser:UsrMgr.currentUser];
            [strongSelf pp_requestDebouncedDashboardRebuild];
        });
    }];
}

- (NSArray<NSString *> *)pp_formSectionSignature:(XLFormDescriptor *)form {
    if (!form) return @[];

    NSMutableArray<NSString *> *signature = [NSMutableArray array];
    for (XLFormSectionDescriptor *section in form.formSections) {
        NSString *title = section.title ?: @"";
        NSMutableArray<NSString *> *rowTags = [NSMutableArray array];
        for (XLFormRowDescriptor *row in section.formRows) {
            if (row.tag.length > 0) {
                [rowTags addObject:row.tag];
            }
        }
        NSString *rowsToken = rowTags.count > 0
        ? [rowTags componentsJoinedByString:@","]
        : [NSString stringWithFormat:@"rows:%lu", (unsigned long)section.formRows.count];
        [signature addObject:[NSString stringWithFormat:@"%@|%@", title, rowsToken]];
    }
    return signature.copy;
}

- (void)pp_restoreDashboardOffsetY:(CGFloat)previousOffsetY preserveOffset:(BOOL)preserveOffset {
    [self.tableView layoutIfNeeded];
    CGFloat minOffsetY = -self.tableView.adjustedContentInset.top;
    CGFloat maxOffsetY = MAX(minOffsetY,
                             self.tableView.contentSize.height - self.tableView.bounds.size.height + self.tableView.adjustedContentInset.bottom);
    if (!preserveOffset) {
        [self.tableView setContentOffset:CGPointMake(0, minOffsetY) animated:NO];
        return;
    }

    BOOL wasAtTop = previousOffsetY <= (minOffsetY + 1.0);
    CGFloat clamped = wasAtTop ? minOffsetY : MIN(MAX(previousOffsetY, minOffsetY), maxOffsetY);
    [self.tableView setContentOffset:CGPointMake(0, clamped) animated:NO];
}

- (void)pp_animateVisibleCellsModern {
    NSArray<UITableViewCell *> *cells = self.tableView.visibleCells;
    [cells enumerateObjectsUsingBlock:^(UITableViewCell *cell, NSUInteger idx, __unused BOOL *stop) {
        cell.alpha = 0.0;
        cell.transform = CGAffineTransformMakeTranslation(0, 16);
        [UIView animateWithDuration:0.55
                              delay:0.04 * idx
             usingSpringWithDamping:0.82
              initialSpringVelocity:0.35
                            options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState
                         animations:^{
            cell.alpha = 1.0;
            cell.transform = CGAffineTransformIdentity;
        } completion:nil];
    }];
}

- (XLFormRowDescriptor *)adminRowWithTag:(NSString *)tag
                                    icon:(UIImage *)icon
                                   title:(NSString *)title
                                subtitle:(NSString *)subtitle
                                 vcClass:(Class)vcClass {

    XLFormRowDescriptor *row = [XLFormRowDescriptor formRowDescriptorWithTag:tag
                                                                     rowType:@"XLAdminCell"];
    row.value = @{
        @"icon": icon ?: [UIImage new],
        @"title": title ?: @"",
        @"subtitle": subtitle ?: @""
    };


    // Use formBlock for navigation
    __weak typeof(self) weakSelf = self;
    row.action.formBlock = ^(XLFormRowDescriptor *rowDescriptor) {
        if (vcClass && [weakSelf pp_allowsDashboardRoute:tag]) {
            [PPFunc pp_playTapEffect];
            UIViewController *vc = vcClass == PPProviderMarketItemsViewController.class
                ? [weakSelf pp_marketItemsController] : [[vcClass alloc] init];
            [weakSelf pp_pushRouteViewController:vc];
        }
    };

    return row;
}

- (void)pp_configureDashboardAppearance {
    self.view.backgroundColor = AppBackgroundClrDarker;
    BOOL commandSurfaceOwnsPresentation = self.commandCenterSurfaceController != nil;
    self.tableView.hidden = commandSurfaceOwnsPresentation;
    self.tableView.accessibilityElementsHidden = commandSurfaceOwnsPresentation;
    self.tableView.backgroundColor = UIColor.clearColor;
    self.tableView.clipsToBounds = NO;
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.layoutMargins = UIEdgeInsetsMake(1 ,6, 1, 6);
    self.tableView.separatorInset = UIEdgeInsetsMake(1, 6, 1, 6);
    self.tableView.showsVerticalScrollIndicator = NO;
    self.tableView.showsHorizontalScrollIndicator = NO;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    self.tableView.contentInset = UIEdgeInsetsMake(10, 0, 32, 0);
    self.tableView.tableFooterView = [UIView new];
    self.tableView.estimatedRowHeight = 16.0;
    self.tableView.estimatedSectionHeaderHeight = 46.0;
    self.tableView.sectionHeaderHeight = UITableViewAutomaticDimension;

    if (@available(iOS 15.0, *)) {
        self.tableView.sectionHeaderTopPadding = 4.0;
    }

    self.tableView.refreshControl.tintColor = AppPrimaryClr;

    [self pp_setupAmbientBackgroundGlows];
    [self pp_buildSubscriptionFooterIfNeeded];
}

#pragma mark - Subscription Footer

- (UIColor *)pp_subscriptionFooterSurfaceColor {
    return [[UIColor ppSurface] colorWithAlphaComponent:0.96];
}

- (UIColor *)pp_subscriptionFooterInsetColor {
    return [[UIColor ppSurfaceBorder] colorWithAlphaComponent:0.18];
}

- (void)pp_buildSubscriptionFooterIfNeeded {
    if (self.subscriptionFooterRoot) {
        [self pp_refreshSubscriptionFooterHeight];
        return;
    }

    self.isProviderSubscriptionLoading = YES;

    UIColor *accent = AppPrimaryClr;
    UIColor *secondaryText = SeconderyTextClr;

    UIView *root = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 1.0)];
    root.backgroundColor = UIColor.clearColor;
    root.clipsToBounds = NO;
    root.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    self.subscriptionFooterRoot = root;

    UIView *shadowWrap = [[UIView alloc] init];
    shadowWrap.translatesAutoresizingMaskIntoConstraints = NO;
    shadowWrap.backgroundColor = UIColor.clearColor;
    shadowWrap.layer.shadowColor = (AppShadowColor).CGColor;
    shadowWrap.layer.shadowOpacity = 0.08;
    shadowWrap.layer.shadowRadius = 18.0;
    shadowWrap.layer.shadowOffset = CGSizeMake(0.0, 10.0);
    [root addSubview:shadowWrap];

    UIView *card = [[UIView alloc] init];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = [self pp_subscriptionFooterSurfaceColor];
    card.layer.cornerRadius = 28.0;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.clipsToBounds = YES;
    card.isAccessibilityElement = YES;
    card.accessibilityTraits = UIAccessibilityTraitButton;
    [shadowWrap addSubview:card];
    self.subscriptionFooterCard = card;

    UIView *inset = [[UIView alloc] init];
    inset.translatesAutoresizingMaskIntoConstraints = NO;
    inset.backgroundColor = [self pp_subscriptionFooterInsetColor];
    inset.layer.cornerRadius = 24.0;
    inset.layer.cornerCurve = kCACornerCurveContinuous;
    inset.userInteractionEnabled = NO;
    [card addSubview:inset];

    UIView *iconSurface = [[UIView alloc] init];
    iconSurface.translatesAutoresizingMaskIntoConstraints = NO;
    iconSurface.backgroundColor = [accent colorWithAlphaComponent:0.10];
    iconSurface.layer.cornerRadius = 24.0;
    iconSurface.layer.cornerCurve = kCACornerCurveContinuous;
    [card addSubview:iconSurface];

    UIImageSymbolConfiguration *iconConfig = [UIImageSymbolConfiguration configurationWithPointSize:18.0 weight:UIImageSymbolWeightSemibold];
    UIImageView *iconView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"creditcard.and.123" withConfiguration:iconConfig]];
    iconView.translatesAutoresizingMaskIntoConstraints = NO;
    iconView.tintColor = accent;
    [iconSurface addSubview:iconView];

    self.subscriptionStatusPillLabel = [[PPPaddingLabel alloc] init];
    self.subscriptionStatusPillLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.subscriptionStatusPillLabel.font = [Styling fontBold:11.0];
    self.subscriptionStatusPillLabel.textInsets = UIEdgeInsetsMake(7.0, 12.0, 7.0, 12.0);
    self.subscriptionStatusPillLabel.textColor = accent;
    self.subscriptionStatusPillLabel.backgroundColor = [accent colorWithAlphaComponent:0.10];
    self.subscriptionStatusPillLabel.layer.cornerRadius = 14.0;
    self.subscriptionStatusPillLabel.layer.cornerCurve = kCACornerCurveContinuous;
    self.subscriptionStatusPillLabel.clipsToBounds = YES;
    [card addSubview:self.subscriptionStatusPillLabel];

    UILabel *eyebrow = [[UILabel alloc] init];
    eyebrow.translatesAutoresizingMaskIntoConstraints = NO;
    eyebrow.font = [Styling fontBold:11.0];
    eyebrow.textColor = [accent colorWithAlphaComponent:0.92];
    eyebrow.textAlignment = Language.alignmentForCurrentLanguage;
    eyebrow.text = kLang(@"ProviderSubscriptionCardEyebrow");
    [card addSubview:eyebrow];

    self.subscriptionTitleLabel = [[UILabel alloc] init];
    self.subscriptionTitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.subscriptionTitleLabel.font = [Styling fontBold:22.0];
    self.subscriptionTitleLabel.textColor = PrimaryTextClr;
    self.subscriptionTitleLabel.numberOfLines = 2;
    self.subscriptionTitleLabel.textAlignment = Language.alignmentForCurrentLanguage;
    [card addSubview:self.subscriptionTitleLabel];

    self.subscriptionSubtitleLabel = [[UILabel alloc] init];
    self.subscriptionSubtitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.subscriptionSubtitleLabel.font = [Styling fontRegular:13.0];
    self.subscriptionSubtitleLabel.textColor = [secondaryText colorWithAlphaComponent:0.92];
    self.subscriptionSubtitleLabel.numberOfLines = 0;
    self.subscriptionSubtitleLabel.textAlignment = Language.alignmentForCurrentLanguage;
    [card addSubview:self.subscriptionSubtitleLabel];

    UIStackView *metricsStack = [[UIStackView alloc] initWithArrangedSubviews:@[
        [self pp_subscriptionMetricWithCaption:kLang(@"ProviderSubscriptionCardStatusCaption") valueLabel:&_subscriptionStatusValueLabel],
        [self pp_subscriptionMetricWithCaption:kLang(@"ProviderSubscriptionCardRenewCaption") valueLabel:&_subscriptionRenewalValueLabel],
        [self pp_subscriptionMetricWithCaption:kLang(@"ProviderSubscriptionCardPendingCaption") valueLabel:&_subscriptionPendingValueLabel],
    ]];
    metricsStack.translatesAutoresizingMaskIntoConstraints = NO;
    metricsStack.axis = UILayoutConstraintAxisHorizontal;
    metricsStack.alignment = UIStackViewAlignmentFill;
    metricsStack.distribution = UIStackViewDistributionFillEqually;
    metricsStack.spacing = 8.0;
    metricsStack.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    [card addSubview:metricsStack];

    self.subscriptionChevronView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:Language.isRTL ? @"chevron.left" : @"chevron.right"]];
    self.subscriptionChevronView.translatesAutoresizingMaskIntoConstraints = NO;
    self.subscriptionChevronView.tintColor = secondaryText;
    self.subscriptionChevronView.contentMode = UIViewContentModeScaleAspectFit;
    [card addSubview:self.subscriptionChevronView];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(pp_openSubscriptionManagement)];
    [card addGestureRecognizer:tap];

    [NSLayoutConstraint activateConstraints:@[
        [shadowWrap.topAnchor constraintEqualToAnchor:root.topAnchor constant:12.0],
        [shadowWrap.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:PPAdminDashboardHorizontalInset],
        [shadowWrap.trailingAnchor constraintEqualToAnchor:root.trailingAnchor constant:-PPAdminDashboardHorizontalInset],
        [shadowWrap.bottomAnchor constraintEqualToAnchor:root.bottomAnchor constant:-28.0],

        [card.topAnchor constraintEqualToAnchor:shadowWrap.topAnchor],
        [card.leadingAnchor constraintEqualToAnchor:shadowWrap.leadingAnchor],
        [card.trailingAnchor constraintEqualToAnchor:shadowWrap.trailingAnchor],
        [card.bottomAnchor constraintEqualToAnchor:shadowWrap.bottomAnchor],

        [inset.topAnchor constraintEqualToAnchor:card.topAnchor constant:1.0],
        [inset.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:1.0],
        [inset.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-1.0],
        [inset.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-1.0],

        [iconSurface.topAnchor constraintEqualToAnchor:card.topAnchor constant:20.0],
        [iconSurface.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:20.0],
        [iconSurface.widthAnchor constraintEqualToConstant:48.0],
        [iconSurface.heightAnchor constraintEqualToConstant:48.0],
        [iconView.centerXAnchor constraintEqualToAnchor:iconSurface.centerXAnchor],
        [iconView.centerYAnchor constraintEqualToAnchor:iconSurface.centerYAnchor],

        [self.subscriptionStatusPillLabel.topAnchor constraintEqualToAnchor:card.topAnchor constant:20.0],
        [self.subscriptionStatusPillLabel.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-20.0],

        [eyebrow.topAnchor constraintEqualToAnchor:card.topAnchor constant:22.0],
        [eyebrow.leadingAnchor constraintEqualToAnchor:iconSurface.trailingAnchor constant:14.0],
        [eyebrow.trailingAnchor constraintLessThanOrEqualToAnchor:self.subscriptionStatusPillLabel.leadingAnchor constant:-12.0],

        [self.subscriptionTitleLabel.topAnchor constraintEqualToAnchor:eyebrow.bottomAnchor constant:8.0],
        [self.subscriptionTitleLabel.leadingAnchor constraintEqualToAnchor:eyebrow.leadingAnchor],
        [self.subscriptionTitleLabel.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-20.0],

        [self.subscriptionSubtitleLabel.topAnchor constraintEqualToAnchor:self.subscriptionTitleLabel.bottomAnchor constant:8.0],
        [self.subscriptionSubtitleLabel.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:20.0],
        [self.subscriptionSubtitleLabel.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-20.0],

        [metricsStack.topAnchor constraintEqualToAnchor:self.subscriptionSubtitleLabel.bottomAnchor constant:16.0],
        [metricsStack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14.0],
        [metricsStack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-48.0],
        [metricsStack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-18.0],

        [self.subscriptionChevronView.centerYAnchor constraintEqualToAnchor:metricsStack.centerYAnchor],
        [self.subscriptionChevronView.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-20.0],
        [self.subscriptionChevronView.widthAnchor constraintEqualToConstant:13.0],
        [self.subscriptionChevronView.heightAnchor constraintEqualToConstant:20.0],
    ]];

    self.tableView.tableFooterView = root;
    [self pp_renderSubscriptionFooter];
    [self pp_refreshSubscriptionFooterHeight];
}

- (UIView *)pp_subscriptionMetricWithCaption:(NSString *)caption valueLabel:(UILabel * __strong *)valueLabel {
    UIView *surface = [[UIView alloc] init];
    surface.translatesAutoresizingMaskIntoConstraints = NO;
    surface.backgroundColor = [self pp_subscriptionFooterInsetColor];
    surface.layer.cornerRadius = 16.0;
    surface.layer.cornerCurve = kCACornerCurveContinuous;

    UILabel *captionLabel = [[UILabel alloc] init];
    captionLabel.translatesAutoresizingMaskIntoConstraints = NO;
    captionLabel.font = [Styling fontMedium:10.0];
    captionLabel.textColor = (SeconderyTextClr);
    captionLabel.textAlignment = Language.alignmentForCurrentLanguage;
    captionLabel.text = caption;
    [surface addSubview:captionLabel];

    UILabel *metricValueLabel = [[UILabel alloc] init];
    metricValueLabel.translatesAutoresizingMaskIntoConstraints = NO;
    metricValueLabel.font = [Styling fontBold:13.0];
    metricValueLabel.textColor = PrimaryTextClr;
    metricValueLabel.numberOfLines = 2;
    metricValueLabel.adjustsFontSizeToFitWidth = YES;
    metricValueLabel.minimumScaleFactor = 0.78;
    metricValueLabel.textAlignment = Language.alignmentForCurrentLanguage;
    [surface addSubview:metricValueLabel];
    if (valueLabel) {
        *valueLabel = metricValueLabel;
    }

    [NSLayoutConstraint activateConstraints:@[
        [captionLabel.topAnchor constraintEqualToAnchor:surface.topAnchor constant:12.0],
        [captionLabel.leadingAnchor constraintEqualToAnchor:surface.leadingAnchor constant:12.0],
        [captionLabel.trailingAnchor constraintEqualToAnchor:surface.trailingAnchor constant:-12.0],
        [metricValueLabel.topAnchor constraintEqualToAnchor:captionLabel.bottomAnchor constant:5.0],
        [metricValueLabel.leadingAnchor constraintEqualToAnchor:surface.leadingAnchor constant:12.0],
        [metricValueLabel.trailingAnchor constraintEqualToAnchor:surface.trailingAnchor constant:-12.0],
        [metricValueLabel.bottomAnchor constraintEqualToAnchor:surface.bottomAnchor constant:-12.0],
        [surface.heightAnchor constraintGreaterThanOrEqualToConstant:72.0],
    ]];
    return surface;
}

- (void)pp_startProviderSubscriptionObserver {
    [self pp_stopProviderSubscriptionObserver];
    NSString *uid = [PPProSessionCoordinator.shared activeUID] ?: @"";
    if (!uid.length) return;
    NSUInteger generation = self.providerSubscriptionObservationGeneration;
    self.isProviderSubscriptionLoading = YES;
    self.providerSubscriptionState = nil;
    self.providerSubscriptionError = nil;
    [self pp_startQuickActionSignalObserversForUser:[self pp_activeDashboardUser]];
    self.ownedSubscriptions = @[];
    self.ownedSubscriptionsUID = @"";
    self.ownedSubscriptionsError = nil;
    [self pp_renderSubscriptionFooter];
    [self pp_refreshCommandCenterSnapshot];

    __weak typeof(self) weakSelf = self;
    self.providerSubscriptionStateListener = [[PPProviderApplicationManager shared] observeProviderStateForCurrentUser:^(PPProviderOnboardingState * _Nullable state, NSError * _Nullable error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || generation != strongSelf.providerSubscriptionObservationGeneration ||
            ![[PPProSessionCoordinator.shared activeUID] isEqualToString:uid] ||
            (state && ![state.uid isEqualToString:uid])) return;
        strongSelf.isProviderSubscriptionLoading = !error && (!state || !state.initialDataAuthoritative);
        strongSelf.providerSubscriptionState = error ? nil : state;
        strongSelf.providerSubscriptionError = error;
        // The role listener and profile listeners can arrive in either order.
        // Reconcile order queries immediately, then rebuild retained form rows.
        [strongSelf pp_startQuickActionSignalObserversForUser:[strongSelf pp_activeDashboardUser]];
        [strongSelf pp_requestDebouncedDashboardRebuild];
        if (!error && state.initialDataAuthoritative) [strongSelf pp_refreshOwnedSubscriptions];
        [strongSelf pp_renderSubscriptionFooter];
        [strongSelf pp_refreshCommandCenterSnapshot];
    }];
    // Inventory ownership does not depend on unrelated onboarding reads.
    [self pp_refreshOwnedSubscriptions];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || generation != self.providerSubscriptionObservationGeneration || !self.isProviderSubscriptionLoading ||
            ![[PPProSessionCoordinator.shared activeUID] isEqualToString:uid]) return;
        self.isProviderSubscriptionLoading = NO;
        self.providerSubscriptionError = [NSError errorWithDomain:@"PurePetsPro.ProviderSubscription" code:1
                                                        userInfo:@{NSLocalizedDescriptionKey:kLang(@"ProSubscription_LoadFailed")}];
        [self pp_renderSubscriptionFooter];
        [self pp_refreshCommandCenterSnapshot];
    });
}

- (void)pp_stopProviderSubscriptionObserver {
    self.providerSubscriptionObservationGeneration += 1;
    self.ownedSubscriptionsGeneration += 1;
    self.isLoadingOwnedSubscriptions = NO;
    self.loadingOwnedSubscriptionsUID = nil;
    self.ownedSubscriptionsNeedRefresh = NO;
    [self.providerSubscriptionStateListener remove];
    self.providerSubscriptionStateListener = nil;
}

- (void)pp_refreshOwnedSubscriptions {
    NSString *uid = [PPProSessionCoordinator.shared activeUID] ?: @"";
    if (!uid.length) return;
    // A failed inventory read is terminal until an explicit retry or new session.
    // Firestore metadata and credential refresh events must not restart it.
    if (self.ownedSubscriptionsError && [self.ownedSubscriptionsUID isEqualToString:uid]) return;
    if (self.isLoadingOwnedSubscriptions && [self.loadingOwnedSubscriptionsUID isEqualToString:uid]) {
        self.ownedSubscriptionsNeedRefresh = YES;
        return;
    }
    // Always ask the owner endpoint. Account type alone is not evidence that
    // a provider inventory is empty. The server remains the access authority.
    NSUInteger generation = ++self.ownedSubscriptionsGeneration;
    self.isLoadingOwnedSubscriptions = YES;
    self.loadingOwnedSubscriptionsUID = uid;
    self.ownedSubscriptionsNeedRefresh = NO;
    self.ownedSubscriptionsError = nil;
    __weak typeof(self) weakSelf = self;
    [[PPProviderApplicationManager shared] fetchOwnedSubscriptionsWithCompletion:^(NSArray<PPProviderOwnedSubscription *> *records, NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || generation != self.ownedSubscriptionsGeneration || ![[PPProSessionCoordinator.shared activeUID] isEqualToString:uid]) return;
        self.isLoadingOwnedSubscriptions = NO;
        self.loadingOwnedSubscriptionsUID = nil;
        // Billing can trigger discovery but only membership can grant a workspace.
        NSString *(^fleetRevision)(NSArray<PPProviderOwnedSubscription *> *) = ^NSString *(NSArray<PPProviderOwnedSubscription *> *items) {
            for (PPProviderOwnedSubscription *item in items) {
                if (item.profile.providerType == PPProviderTypeDeliveryCompany && [item.userID isEqualToString:uid]) {
                    return [NSString stringWithFormat:@"%@/%ld/%@/%@", item.profile.profileID,
                            (long)item.version, item.subscriptionStatus, item.operationalStatus];
                }
            }
            return @"";
        };
        NSString *previousFleet = [self.ownedSubscriptionsUID isEqualToString:uid] ? fleetRevision(self.ownedSubscriptions) : @"";
        self.ownedSubscriptionsUID = uid;
        self.ownedSubscriptions = error ? @[] : (records ?: @[]);
        if (!error && ![previousFleet isEqualToString:fleetRevision(self.ownedSubscriptions)]) {
            if ([self.refreshingDeliveryHomeUID isEqualToString:uid]) {
                self.deliveryHomeRefreshPending = YES;
            } else {
                [PPDeliveryCompanyService.shared invalidateRecentMembershipDiscovery];
                [self pp_refreshDeliveryCompanyMembership];
            }
        }
        self.ownedSubscriptionsError = error;
        if (error) DLog(@"[ProSubscriptionInventory] domain=%@ code=%ld", error.domain, (long)error.code);
        [self pp_refreshCommandCenterSnapshot];
        BOOL needsRefresh = self.ownedSubscriptionsNeedRefresh;
        self.ownedSubscriptionsNeedRefresh = NO;
        if (!error && needsRefresh) [self pp_refreshOwnedSubscriptions];
    }];
}

- (BOOL)pp_shouldObserveProviderFulfillmentForUser:(UserModel *)user {
    if (!user || user.isBlocked || ![user.uid isEqualToString:PPProSessionCoordinator.shared.activeUID]) return NO;
    if ([PPFulfillmentManager canObserveOfficialOrdersForUID:user.uid]) return YES;
    // Staff still need their own separately approved seller profile.
    // An old cached UserModel can omit accountType. The live state checks it again.
    return (!user.accountType.length || [user.accountType isEqualToString:@"user"] || [user.accountType isEqualToString:@"staff"]) &&
           [self pp_canManageFulfillment];
}

- (PPProCommandDataSource)pp_requiredCommandDataSourcesForUser:(UserModel *)user {
    if (!user) {
        return PPProCommandDataSourceNone;
    }

    PPProCommandDataSource sources = PPProCommandDataSourceNone;
    NSString *uid = user.uid.length ? user.uid : ([PPProSessionCoordinator.shared activeUID] ?: @"");
    if (uid.length > 0) {
        sources |= PPProCommandDataSourceInbox | PPProCommandDataSourceDeliveryCompanyMembership;
    }
    if ([self pp_shouldObserveProviderFulfillmentForUser:user]) {
        sources |= PPProCommandDataSourceFulfillment;
    }
    if ([self pp_canManageDelivery]) {
        sources |= PPProCommandDataSourceDeliveryOpen | PPProCommandDataSourceDeliveryAssigned;
    }
    if ([self pp_hasNonDeliveryCompanyWorkspaceForUser:user] ||
        [self pp_hasDeliveryCompanyWorkspaceForUser:user]) {
        sources |= PPProCommandDataSourceSupportThreads | PPProCommandDataSourceSupportMessages;
    }
    if (self.isDeliveryCompanyMode && self.deliveryCompanyContext.companyID.length > 0) {
        sources |= PPProCommandDataSourceDeliveryCompanyRequests;
    }
    return sources;
}

- (void)pp_beginCommandDataSources:(PPProCommandDataSource)sources {
    if (sources == PPProCommandDataSourceNone) return;
    if (![NSThread isMainThread]) {
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf pp_beginCommandDataSources:sources];
        });
        return;
    }
    self.commandLoadedSources &= ~sources;
    self.commandDegradedSources &= ~sources;
    [self pp_refreshCommandCenterSnapshot];
}

- (void)pp_finishCommandDataSource:(PPProCommandDataSource)source error:(NSError *)error {
    if (source == PPProCommandDataSourceNone) return;
    if (![NSThread isMainThread]) {
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf pp_finishCommandDataSource:source error:error];
        });
        return;
    }
    self.commandLoadedSources |= source;
    if (error) {
        DLog(@"[ProOperationalData] source=%lu domain=%@ code=%ld", (unsigned long)source, error.domain, (long)error.code);
        self.commandDegradedSources |= source;
    } else {
        self.commandDegradedSources &= ~source;
    }
    [self pp_refreshCommandCenterSnapshot];
}

- (void)pp_clearCommandDataSources:(PPProCommandDataSource)sources {
    if (sources == PPProCommandDataSourceNone) return;
    if (![NSThread isMainThread]) {
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf pp_clearCommandDataSources:sources];
        });
        return;
    }
    self.commandLoadedSources &= ~sources;
    self.commandDegradedSources &= ~sources;
    [self pp_refreshCommandCenterSnapshot];
}

- (void)pp_retryCommandCenterOperationalData {
    UserModel *user = [self pp_activeDashboardUser];
    if (!user) return;

    [PPFunc pp_playTapEffect];
    if (self.providerSubscriptionError) [self pp_startProviderSubscriptionObserver];
    self.preservesCommandDataDuringRetry = YES;
    [self pp_stopQuickActionSignalObservers];
    [self pp_startQuickActionSignalObserversForUser:user];
    [self pp_stopInboxUnreadObserver];
    [self pp_startInboxUnreadObserverForUser:user];
    [self pp_stopSupportChatsUnreadObserver];
    [self pp_reconcileSupportChatsObserverForUser:user];
    [PPDeliveryCompanyService.shared invalidateRecentMembershipDiscovery];
    self.refreshingDeliveryHomeUID = nil;
    [self pp_refreshDeliveryCompanyMembership];
    [self pp_refreshDeliveryCompanyDashboardSummary];
    self.preservesCommandDataDuringRetry = NO;
}

- (void)pp_startInboxUnreadObserverForUser:(UserModel *)user {
    [self pp_stopInboxUnreadObserver];
    (void)user;
    NSString *uid = [PPProSessionCoordinator.shared activeUID] ?: @"";
    if (!uid.length) {
        [self pp_clearCommandDataSources:PPProCommandDataSourceInbox];
        return;
    }

    [self pp_beginCommandDataSources:PPProCommandDataSourceInbox];

    __weak typeof(self) weakSelf = self;
    self.inboxUnreadListener = [[NotificationManager shared] observeInboxForUser:uid stateHandler:^(NSArray<NotificationModel *> *items, NSError *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;

        NSInteger unreadCount = 0;
        for (NotificationModel *item in items) {
            if (![item isKindOfClass:NotificationModel.class]) continue;
            if (!item.isRead) unreadCount += 1;
        }
        strongSelf.inboxUnreadCount = unreadCount;
        [strongSelf pp_updateNotificationsRowBadge];
        [strongSelf pp_finishCommandDataSource:PPProCommandDataSourceInbox error:error];
    }];
}

- (void)pp_stopInboxUnreadObserver {
    [self.inboxUnreadListener remove];
    self.inboxUnreadListener = nil;
    [self pp_clearCommandDataSources:PPProCommandDataSourceInbox];
}

- (void)pp_updateNotificationsRowBadge {
    [self.priorityNotificationCard updateUnreadCount:self.inboxUnreadCount];
    XLFormRowDescriptor *notificationsRow = [self.form formRowWithTag:@"notificationsInbox"];
    if (notificationsRow) {
        NSMutableDictionary *dict = [notificationsRow.value mutableCopy] ?: [NSMutableDictionary dictionary];
        if (self.inboxUnreadCount > 0) {
            dict[@"badgeCount"] = @(self.inboxUnreadCount);
        } else {
            [dict removeObjectForKey:@"badgeCount"];
        }
        notificationsRow.value = dict;
        [self reloadFormRow:notificationsRow];
    }
    [self pp_refreshCommandCenterSnapshot];
}

- (void)pp_startSupportChatsUnreadObserverForUser:(UserModel *)user {
    [self pp_stopSupportChatsUnreadObserver];
    NSUInteger observationGeneration = self.supportObservationGeneration;
    NSString *providerUID = user.uid.length > 0 ? user.uid : ([PPProSessionCoordinator.shared activeUID] ?: @"");
    FIRFirestore *chatDB = [PPProSessionCoordinator.shared activeFirestore];
    if (providerUID.length == 0 || !chatDB) return;

    PPProCommandDataSource supportSources = PPProCommandDataSourceSupportThreads | PPProCommandDataSourceSupportMessages;
    [self pp_beginCommandDataSources:supportSources];

    if (!self.supportChatThreadIDs) {
        self.supportChatThreadIDs = [NSMutableSet set];
    }
    if (!self.supportChatsUnreadThreadIDs) {
        self.supportChatsUnreadThreadIDs = [NSMutableSet set];
    }
    if (!self.preservesCommandDataDuringRetry) {
        self.supportChatsUnreadThreadsCount = 0;
    }
    [self pp_updateSupportChatsRowBadge];

    FIRQuery *threadsQuery =
    [[[chatDB collectionWithPath:@"Chats"]
      queryWhereField:@"members" arrayContains:providerUID]
     queryOrderedByField:@"timestamp" descending:YES];

    __weak typeof(self) weakSelf = self;
    self.supportChatsThreadsListener = [threadsQuery addSnapshotListenerWithIncludeMetadataChanges:YES listener:^(FIRQuerySnapshot *snapshot, NSError *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || strongSelf.supportObservationGeneration != observationGeneration) return;

        dispatch_async(dispatch_get_main_queue(), ^{
            if (strongSelf.supportObservationGeneration != observationGeneration) return;
            if (error || !snapshot) {
                NSLog(@"[DashboardSupportBadge] Thread listener failed: %@", error.localizedDescription ?: @"unknown error");
                NSError *resolvedError = error ?: [NSError errorWithDomain:@"PurePetsPro.CommandCenter"
                                                                       code:1
                                                                   userInfo:nil];
                [strongSelf pp_finishCommandDataSource:PPProCommandDataSourceSupportThreads error:resolvedError];
                return;
            }
            BOOL fromCache = snapshot.metadata.isFromCache;
            if (!fromCache || !strongSelf.hasConfirmedSupportThreadsCommandData) {
                NSMutableSet<NSString *> *threadIDs = [NSMutableSet set];
                for (FIRDocumentSnapshot *doc in snapshot.documents) {
                    if (!doc.exists || doc.documentID.length == 0) continue;
                    NSDictionary *data = doc.data ?: @{};
                    NSString *convType = [data[@"conversationType"] isKindOfClass:NSString.class]
                        ? [(NSString *)data[@"conversationType"] lowercaseString]
                        : @"";
                    if ([convType isEqualToString:@"user_support"] || [convType isEqualToString:@"support"]) continue;
                    NSArray *binnedBy = [data[@"binnedBy"] isKindOfClass:NSArray.class] ? data[@"binnedBy"] : nil;
                    if ([binnedBy containsObject:providerUID]) continue;
                    [threadIDs addObject:doc.documentID];
                }
                strongSelf.supportChatThreadIDs = threadIDs;
                [strongSelf pp_recomputeSupportChatsUnreadCount];
            }
            if (!fromCache) strongSelf.hasConfirmedSupportThreadsCommandData = YES;
            NSError *availabilityError = fromCache ? PPProCommandCenterCacheOnlyError(@"Chats/provider-threads") : nil;
            [strongSelf pp_finishCommandDataSource:PPProCommandDataSourceSupportThreads error:availabilityError];
        });
    }];

    FIRQuery *messagesQuery =
    [[[chatDB collectionGroupWithID:@"Messages"]
      queryWhereField:@"receiverID" isEqualTo:providerUID]
     queryWhereField:@"status" isLessThan:@(PPAdminChatMessageStatusRead)];

    self.supportChatsMessagesListener = [messagesQuery addSnapshotListenerWithIncludeMetadataChanges:YES listener:^(FIRQuerySnapshot *snapshot, NSError *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || strongSelf.supportObservationGeneration != observationGeneration) return;

        dispatch_async(dispatch_get_main_queue(), ^{
            if (strongSelf.supportObservationGeneration != observationGeneration) return;
            if (error || !snapshot) {
                NSLog(@"[DashboardSupportBadge] Unread-message listener failed: %@", error.localizedDescription ?: @"unknown error");
                NSError *resolvedError = error ?: [NSError errorWithDomain:@"PurePetsPro.CommandCenter"
                                                                       code:2
                                                                   userInfo:nil];
                [strongSelf pp_finishCommandDataSource:PPProCommandDataSourceSupportMessages error:resolvedError];
                return;
            }
            BOOL fromCache = snapshot.metadata.isFromCache;
            if (!fromCache || !strongSelf.hasConfirmedSupportMessagesCommandData) {
                NSMutableSet<NSString *> *unreadThreadIDs = [NSMutableSet set];
                for (FIRDocumentSnapshot *doc in snapshot.documents) {
                    if (!doc.exists) continue;
                    NSString *threadID = PPAdminChatThreadIDFromMessage(doc, doc.data ?: @{});
                    if (threadID.length > 0) [unreadThreadIDs addObject:threadID];
                }
                strongSelf.supportChatsUnreadThreadIDs = unreadThreadIDs;
                [strongSelf pp_recomputeSupportChatsUnreadCount];
            }
            if (!fromCache) strongSelf.hasConfirmedSupportMessagesCommandData = YES;
            NSError *availabilityError = fromCache ? PPProCommandCenterCacheOnlyError(@"Messages/provider-unread") : nil;
            [strongSelf pp_finishCommandDataSource:PPProCommandDataSourceSupportMessages error:availabilityError];
        });
    }];
}

- (void)pp_reconcileSupportChatsObserverForUser:(UserModel *)user {
    BOOL shouldObserve = user && ([self pp_hasNonDeliveryCompanyWorkspaceForUser:user] ||
                                  [self pp_hasDeliveryCompanyWorkspaceForUser:user]);
    BOOL isObserving = self.supportChatsThreadsListener != nil || self.supportChatsMessagesListener != nil;
    if (shouldObserve && !isObserving) {
        [self pp_startSupportChatsUnreadObserverForUser:user];
        return;
    }
    if (!shouldObserve && isObserving) {
        [self pp_stopSupportChatsUnreadObserver];
        self.supportChatsUnreadThreadsCount = 0;
        [self pp_updateSupportChatsRowBadge];
    }
}

- (void)pp_recomputeSupportChatsUnreadCount {
    NSMutableSet<NSString *> *intersection = [NSMutableSet setWithSet:self.supportChatsUnreadThreadIDs ?: [NSSet set]];
    [intersection intersectSet:self.supportChatThreadIDs ?: [NSSet set]];
    NSInteger nextCount = (NSInteger)intersection.count;
    if (nextCount == self.supportChatsUnreadThreadsCount) return;
    self.supportChatsUnreadThreadsCount = nextCount;
    [self pp_updateSupportChatsRowBadge];
}

- (void)pp_stopSupportChatsUnreadObserver {
    self.supportObservationGeneration += 1;
    [self.supportChatsThreadsListener remove];
    self.supportChatsThreadsListener = nil;
    [self.supportChatsMessagesListener remove];
    self.supportChatsMessagesListener = nil;
    if (!self.preservesCommandDataDuringRetry) {
        self.supportChatThreadIDs = nil;
        self.supportChatsUnreadThreadIDs = nil;
        self.hasConfirmedSupportThreadsCommandData = NO;
        self.hasConfirmedSupportMessagesCommandData = NO;
    }
    [self pp_clearCommandDataSources:(PPProCommandDataSourceSupportThreads | PPProCommandDataSourceSupportMessages)];
}

- (PPProRootTabBarController *)pp_findRootTabBarController {
    if ([self.tabBarController isKindOfClass:NSClassFromString(@"PPProRootTabBarController")]) {
        return (PPProRootTabBarController *)self.tabBarController;
    }
    if ([self.navigationController.tabBarController isKindOfClass:NSClassFromString(@"PPProRootTabBarController")]) {
        return (PPProRootTabBarController *)self.navigationController.tabBarController;
    }
    UIWindow *window = self.view.window ?: [UIApplication sharedApplication].delegate.window;
    if ([window.rootViewController isKindOfClass:NSClassFromString(@"PPProRootTabBarController")]) {
        return (PPProRootTabBarController *)window.rootViewController;
    }
    return nil;
}

- (void)pp_updateSupportChatsRowBadge {
    XLFormRowDescriptor *supportChatsRow = [self.form formRowWithTag:@"providerSupportChats"];
    if (supportChatsRow) {
        NSMutableDictionary *dict = [supportChatsRow.value mutableCopy] ?: [NSMutableDictionary dictionary];
        if (self.supportChatsUnreadThreadsCount > 0) {
            dict[@"badgeCount"] = @(self.supportChatsUnreadThreadsCount);
        } else {
            [dict removeObjectForKey:@"badgeCount"];
        }
        supportChatsRow.value = dict;
        [self reloadFormRow:supportChatsRow];
    }
    [self pp_refreshQuickActions];

    // Sync official tab bar badge (support + inbox)
    NSInteger combinedBadge = self.inboxUnreadCount + self.supportChatsUnreadThreadsCount;
    PPProRootTabBarController *tabBar = [self pp_findRootTabBarController];
    if (tabBar) {
        [tabBar updateNotificationBadge:combinedBadge];
    }
    // Ensure snapshot reflects support count for menu/more tabs
    [self pp_refreshCommandCenterSnapshot];
}

- (NSArray<NSNumber *> *)pp_providerTypeDisplayOrder {
    NSMutableArray<NSNumber *> *types = [NSMutableArray array];
    for (NSNumber *typeNumber in @[@(PPProviderTypeMarketplace), @(PPProviderTypeDeliveryCompany), @(PPProviderTypeVet), @(PPProviderTypePharmacy), @(PPProviderTypeDeliverySubscription), @(PPProviderTypeService)]) {
        if (PPProviderTypeIsEnabledInProApp(typeNumber.integerValue)) {
            [types addObject:typeNumber];
        }
    }
    return types.copy;
}

- (PPProviderProfile *)pp_primaryActiveProviderProfileForState:(PPProviderOnboardingState *)state {
    for (NSNumber *typeNumber in [self pp_providerTypeDisplayOrder]) {
        PPProviderType type = typeNumber.integerValue;
        PPProviderProfile *profile = [state profileForType:type];
        if (profile && [state allowsWorkspaceForType:type activeUID:PPProSessionCoordinator.shared.activeUID]) {
            return profile;
        }
    }
    return nil;
}

- (NSUInteger)pp_pendingProviderApplicationCountForState:(PPProviderOnboardingState *)state {
    NSUInteger count = 0;
    for (PPProviderApplication *application in state.applications ?: @[]) {
        NSString *status = [PPSafeString(application.status).lowercaseString stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if ([status isEqualToString:@"pending"] || [status isEqualToString:@"under_review"]) {
            count += 1;
        }
    }
    return count;
}

- (NSString *)pp_nextRenewalTextForProfile:(PPProviderProfile *)profile {
    if (!profile.hasManagedSubscription) return kLang(@"PartnerSub_UnmanagedHint");
    if (!profile.subscriptionExpiresAt) return kLang(@"PartnerSub_NoEnd");
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:Language.isRTL ? @"ar" : @"en"];
    formatter.dateStyle = NSDateFormatterMediumStyle;
    return [formatter stringFromDate:profile.subscriptionExpiresAt];
}

- (NSString *)pp_subscriptionPendingTextForCount:(NSUInteger)pendingCount eligibleCount:(NSUInteger)eligibleCount {
    if (pendingCount > 0) {
        return [NSString stringWithFormat:kLang(@"ProviderSubscriptionCardPendingCountFormat"), (unsigned long)pendingCount];
    }
    if (eligibleCount > 0) {
        return [NSString stringWithFormat:kLang(@"ProviderSubscriptionCardEligibleCountFormat"), (unsigned long)eligibleCount];
    }
    return kLang(@"ProviderSubscriptionCardNoPending");
}

- (void)pp_renderSubscriptionFooter {
    [self pp_buildSubscriptionFooterIfNeeded];

    UIColor *accent = AppPrimaryClr;
    UIColor *statusColor = accent;
    NSString *pill = kLang(@"ProviderSubscriptionCardChecking");
    NSString *title = kLang(@"ProviderSubscriptionCardTitle");
    NSString *subtitle = kLang(@"ProviderSubscriptionCardLoadingSubtitle");
    NSString *statusValue = kLang(@"ProviderSubscriptionCardChecking");
    NSString *renewalValue = kLang(@"ProviderSubscriptionCardDash");
    NSString *pendingValue = kLang(@"ProviderSubscriptionCardDash");

    PPProviderOnboardingState *state = self.providerSubscriptionState;
    if (self.providerSubscriptionError) {
        statusColor = [UIColor ppError];
        pill = kLang(@"ProviderHeroErrorBadge");
        subtitle = self.providerSubscriptionError.localizedDescription.length ? self.providerSubscriptionError.localizedDescription : kLang(@"ProviderPlansLoadFailed");
        statusValue = kLang(@"ProviderHeroErrorBadge");
        pendingValue = kLang(@"ProviderRetryButton");
    } else if (!self.isProviderSubscriptionLoading && state) {
        PPProviderProfile *activeProfile = [self pp_primaryActiveProviderProfileForState:state];
        PPProviderProfile *managedInactiveProfile = nil;
        if (!activeProfile) {
            for (NSNumber *type in @[@(PPProviderTypeMarketplace), @(PPProviderTypeDeliveryCompany), @(PPProviderTypeVet), @(PPProviderTypePharmacy), @(PPProviderTypeService)]) {
                PPProviderProfile *candidate = [state profileForType:type.integerValue];
                if (candidate.hasManagedSubscription) { managedInactiveProfile = candidate; break; }
            }
        }
        NSUInteger pendingCount = [self pp_pendingProviderApplicationCountForState:state];
        NSUInteger eligibleCount = state.eligibleProviderTypes.count;

        if (state.isBlocked) {
            statusColor = [UIColor ppError];
            pill = kLang(@"ProviderHeroBlockedBadge");
            title = kLang(@"ProviderSubscriptionCardBlockedTitle");
            subtitle = kLang(@"ProviderSubscriptionCardBlockedSubtitle");
            statusValue = kLang(@"ProviderHeroBlockedBadge");
            renewalValue = kLang(@"ProviderSubscriptionCardManagedByConsole");
        } else if (activeProfile) {
            statusColor = [UIColor ppSuccess];
            pill = kLang(@"ProviderStatusActive");
            NSString *planName = activeProfile.localizedPlanName.length ? activeProfile.localizedPlanName : kLang(@"ProviderSubscriptionCardActivePlanFallback");
            title = planName;
            subtitle = kLang(@"ProviderSubscriptionCardActiveSubtitle");
            statusValue = kLang(@"ProviderStatusActive");
            renewalValue = [self pp_nextRenewalTextForProfile:activeProfile];
        } else if (managedInactiveProfile) {
            statusColor = [UIColor ppWarning];
            pill = kLang([@"PartnerSub_Status_" stringByAppendingString:managedInactiveProfile.effectiveSubscriptionStatus]);
            title = managedInactiveProfile.localizedPlanName;
            subtitle = managedInactiveProfile.localizedSubscriptionSummary;
            statusValue = pill;
            renewalValue = [self pp_nextRenewalTextForProfile:managedInactiveProfile];
        } else if (pendingCount > 0) {
            statusColor = [UIColor ppWarning];
            pill = kLang(@"ProviderHeroReviewBadge");
            title = kLang(@"ProviderSubscriptionCardReviewTitle");
            subtitle = kLang(@"ProviderSubscriptionCardReviewSubtitle");
            statusValue = kLang(@"ProviderStatusUnderReview");
            renewalValue = kLang(@"ProviderSubscriptionCardAfterApproval");
        } else {
            pill = kLang(@"ProviderHeroReadyBadge");
            title = kLang(@"ProviderSubscriptionCardReadyTitle");
            subtitle = eligibleCount > 0 ? kLang(@"ProviderSubscriptionCardReadySubtitle") : kLang(@"ProviderSubscriptionCardCompleteSubtitle");
            statusValue = eligibleCount > 0 ? kLang(@"ProviderStatusNotApplied") : kLang(@"ProviderStatusActive");
            renewalValue = eligibleCount > 0 ? kLang(@"ProviderSubscriptionCardAfterApproval") : kLang(@"ProviderSubscriptionCardManagedByConsole");
        }
        pendingValue = [self pp_subscriptionPendingTextForCount:pendingCount eligibleCount:eligibleCount];
    }

    self.subscriptionStatusPillLabel.text = pill;
    self.subscriptionStatusPillLabel.textColor = statusColor;
    self.subscriptionStatusPillLabel.backgroundColor = [statusColor colorWithAlphaComponent:0.10];
    self.subscriptionTitleLabel.text = title;
    self.subscriptionSubtitleLabel.text = subtitle;
    self.subscriptionStatusValueLabel.text = statusValue;
    self.subscriptionStatusValueLabel.textColor = statusColor;
    self.subscriptionRenewalValueLabel.text = renewalValue;
    self.subscriptionPendingValueLabel.text = pendingValue;
    self.subscriptionChevronView.image = [UIImage systemImageNamed:Language.isRTL ? @"chevron.left" : @"chevron.right"];
    self.subscriptionFooterCard.layer.borderColor = [statusColor colorWithAlphaComponent:0.10].CGColor;
    self.subscriptionFooterCard.accessibilityLabel = [NSString stringWithFormat:@"%@. %@. %@", title ?: @"", statusValue ?: @"", subtitle ?: @""];

    [self pp_refreshSubscriptionFooterHeight];
}

- (void)pp_refreshSubscriptionFooterHeight {
    if (!self.subscriptionFooterRoot) return;
    CGFloat targetWidth = MAX(self.tableView.bounds.size.width, self.view.bounds.size.width);
    CGRect frame = self.subscriptionFooterRoot.frame;
    frame.size.width = targetWidth;
    self.subscriptionFooterRoot.frame = frame;
    [self.subscriptionFooterRoot setNeedsLayout];
    [self.subscriptionFooterRoot layoutIfNeeded];
    CGSize targetSize = CGSizeMake(targetWidth, UILayoutFittingCompressedSize.height);
    CGFloat height = [self.subscriptionFooterRoot systemLayoutSizeFittingSize:targetSize
                                                withHorizontalFittingPriority:UILayoutPriorityRequired
                                                      verticalFittingPriority:UILayoutPriorityFittingSizeLevel].height;
    height = MAX(1.0, height);
    if (fabs(frame.size.height - height) > 0.5) {
        frame.size.height = height;
        self.subscriptionFooterRoot.frame = frame;
        self.tableView.tableFooterView = self.subscriptionFooterRoot;
    }
}

- (void)pp_openSubscriptionManagement {
    if (![self pp_activeDashboardUser]) return;
    SceneDelegate *sceneDelegate = (SceneDelegate *)self.view.window.windowScene.delegate;
    if ([sceneDelegate isKindOfClass:SceneDelegate.class]) [sceneDelegate cancelPendingProAccessRouting];
    [PPFunc pp_playTapEffect];
    if (!UIAccessibilityIsReduceMotionEnabled()) {
        [UIView animateWithDuration:0.10 animations:^{
            self.subscriptionFooterCard.transform = CGAffineTransformMakeScale(0.985, 0.985);
        } completion:^(__unused BOOL finished) {
            [UIView animateWithDuration:0.22
                                  delay:0.0
                 usingSpringWithDamping:0.82
                  initialSpringVelocity:0.4
                                options:UIViewAnimationOptionCurveEaseOut
                             animations:^{
                self.subscriptionFooterCard.transform = CGAffineTransformIdentity;
            } completion:nil];
        }];
    }

    // Always open the owned inventory; zero profiles is an explicit empty state.
    PPProviderSubscriptionManagmetVC *controller = [[PPProviderSubscriptionManagmetVC alloc] init];
    controller.prefersAutoPresentBecomeProvider = NO;
    controller.suppressAutoDashboardTransition = YES;
    [self pp_pushRouteViewController:controller];
}

#pragma mark - Ambient Background Glows

- (void)pp_setupAmbientBackgroundGlows {
    if (self.bgAmbientGlow1) return;

    // Glow 1 — top-trailing, large
    self.bgAmbientGlow1 = [[UIView alloc] init];
    self.bgAmbientGlow1.translatesAutoresizingMaskIntoConstraints = NO;
    self.bgAmbientGlow1.userInteractionEnabled = NO;
    self.bgAmbientGlow1.layer.cornerRadius = 180.0;
    [self.view insertSubview:self.bgAmbientGlow1 atIndex:0];

    // Glow 2 — bottom-leading
    self.bgAmbientGlow2 = [[UIView alloc] init];
    self.bgAmbientGlow2.translatesAutoresizingMaskIntoConstraints = NO;
    self.bgAmbientGlow2.userInteractionEnabled = NO;
    self.bgAmbientGlow2.layer.cornerRadius = 100.0;
    [self.view insertSubview:self.bgAmbientGlow2 atIndex:0];

    // Glow 3 — center-right, small accent
    self.bgAmbientGlow3 = [[UIView alloc] init];
    self.bgAmbientGlow3.translatesAutoresizingMaskIntoConstraints = NO;
    self.bgAmbientGlow3.userInteractionEnabled = NO;
    self.bgAmbientGlow3.layer.cornerRadius = 120.0;
    [self.view insertSubview:self.bgAmbientGlow3 atIndex:0];

    [NSLayoutConstraint activateConstraints:@[
        [self.bgAmbientGlow1.widthAnchor constraintEqualToConstant:360.0],
        [self.bgAmbientGlow1.heightAnchor constraintEqualToConstant:360.0],
        [self.bgAmbientGlow1.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:-92.0],
        [self.bgAmbientGlow1.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:104.0],

        [self.bgAmbientGlow2.widthAnchor constraintEqualToConstant:200.0],
        [self.bgAmbientGlow2.heightAnchor constraintEqualToConstant:200.0],
        [self.bgAmbientGlow2.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor constant:48.0],
        [self.bgAmbientGlow2.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:-64.0],

        [self.bgAmbientGlow3.widthAnchor constraintEqualToConstant:240.0],
        [self.bgAmbientGlow3.heightAnchor constraintEqualToConstant:240.0],
        [self.bgAmbientGlow3.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor constant:60.0],
        [self.bgAmbientGlow3.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:50.0],
    ]];

    [self pp_updateAmbientGlowsForStyle];
}

- (void)pp_updateAmbientGlowsForStyle {
    UIColor *accent = AppPrimaryClr;
    UIColor *secColor = [UIColor ppQuickActionServices];
    BOOL isDark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;

    UIColor *glow1Color = secColor ?: accent;
    UIColor *glow2Color = accent;

    self.bgAmbientGlow1.backgroundColor =[glow2Color colorWithAlphaComponent:isDark ? 0.04 : 0.08];
    self.bgAmbientGlow1.layer.shadowColor = glow1Color.CGColor;
    self.bgAmbientGlow1.layer.shadowOpacity = isDark ? 0.04 : 0.10;
    self.bgAmbientGlow1.layer.shadowRadius = 64.0;
    self.bgAmbientGlow1.layer.shadowOffset = CGSizeZero;

    self.bgAmbientGlow2.backgroundColor = [glow1Color colorWithAlphaComponent:isDark ? 0.06 : 0.12];
    self.bgAmbientGlow2.layer.shadowColor = glow2Color.CGColor;
    self.bgAmbientGlow2.layer.shadowOpacity = isDark ? 0.03 : 0.08;
    self.bgAmbientGlow2.layer.shadowRadius = 72.0;
    self.bgAmbientGlow2.layer.shadowOffset = CGSizeZero;

    self.bgAmbientGlow3.backgroundColor = AppClearClr;// [glow1Color colorWithAlphaComponent:isDark ? 0.03 : 0.06];
    self.bgAmbientGlow3.layer.shadowColor = AppClearClr.CGColor;//glow1Color.CGColor;
    self.bgAmbientGlow3.layer.shadowOpacity = isDark ? 0.02 : 0.06;
    self.bgAmbientGlow3.layer.shadowRadius = 48.0;
    self.bgAmbientGlow3.layer.shadowOffset = CGSizeZero;
}

#pragma mark - Dashboard Hero Palette

- (UIColor *)pp_dashboardHeroSurfaceColor {
    return [[UIColor ppElevatedSurface] colorWithAlphaComponent:0.965];
}

- (UIColor *)pp_dashboardHeroInsetSurfaceColor {
    return [[UIColor ppSurfaceOverlay] colorWithAlphaComponent:0.72];
}

- (UIColor *)pp_dashboardHeroBorderColor {
    return [[UIColor ppSurfaceBorder] colorWithAlphaComponent:0.82];
}

- (UIColor *)pp_dashboardHeroLineColor {
    return [AppPrimaryClrShiner colorWithAlphaComponent:0.6];
}

- (UIColor *)pp_dashboardHeroPulseColor {
    return [AppPageColr colorWithAlphaComponent:0.68];
}

- (UIColor *)pp_dashboardHeroDotColor {
    return [AppPrimaryClr colorWithAlphaComponent:0.36];
}

- (UIColor *)pp_dashboardHeroThreadColor {
    return [[UIColor ppSurfaceBorder] colorWithAlphaComponent:0.16];
}

- (UIColor *)pp_dashboardHeroSignalColor {
    UIColor *accent = AppPrimaryClr;
    return [accent colorWithAlphaComponent:(self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark) ? 0.92 : 0.82];
}

- (UIColor *)pp_dashboardHeroPlateColor {
    return [[UIColor ppSurfaceOverlay] colorWithAlphaComponent:0.84];
}

- (UIColor *)pp_dashboardAvatarContainerColor {
    return [AppBackgroundClrDarker colorWithAlphaComponent:0.35];
}

- (UIColor *)pp_dashboardHeroShadowColor {
    UIColor *accent = AppPrimaryClr;
    BOOL isDark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    return isDark ? [accent colorWithAlphaComponent:0.55] : [[UIColor ppShadow] colorWithAlphaComponent:0.65];
}

- (void)pp_applyDashboardHeroShadow {
    if (!self.heroShadowView) return;

    BOOL isDark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    self.heroShadowView.layer.shadowColor = [self pp_dashboardHeroShadowColor].CGColor;
    self.heroShadowView.layer.shadowOpacity = isDark ? 0.24 : 0.16;
    self.heroShadowView.layer.shadowRadius = isDark ? 26.0 : 30.0;
    self.heroShadowView.layer.shadowOffset = CGSizeMake(0, isDark ? 14.0 : 18.0);

    if (!CGRectIsEmpty(self.heroShadowView.bounds)) {
        UIBezierPath *shadowPath = [UIBezierPath bezierPathWithRoundedRect:self.heroShadowView.bounds
                                                              cornerRadius:PPAdminDashboardHeroRadius];
        self.heroShadowView.layer.shadowPath = shadowPath.CGPath;
    }
}

- (UIView *)pp_dashboardHeroOrbitRingWithSize:(CGFloat)size accent:(BOOL)accent {
    UIView *ring = [[UIView alloc] init];
    ring.translatesAutoresizingMaskIntoConstraints = NO;
    ring.backgroundColor = UIColor.clearColor;
    ring.userInteractionEnabled = NO;
    ring.layer.cornerRadius = size / 2.0;
    ring.layer.cornerCurve = kCACornerCurveContinuous;
    ring.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    ring.layer.borderColor = [self pp_dashboardHeroThreadColor].CGColor;

    UIView *marker = [[UIView alloc] init];
    marker.translatesAutoresizingMaskIntoConstraints = NO;
    marker.backgroundColor = accent ? [self pp_dashboardHeroSignalColor] : [self pp_dashboardHeroDotColor];
    marker.layer.cornerRadius = accent ? 3.0 : 2.5;
    marker.layer.cornerCurve = kCACornerCurveContinuous;
    marker.userInteractionEnabled = NO;
    marker.tag = 2901;
    [ring addSubview:marker];

    CGFloat markerSize = accent ? 6.0 : 5.0;
    [NSLayoutConstraint activateConstraints:@[
        [ring.widthAnchor constraintEqualToConstant:size],
        [ring.heightAnchor constraintEqualToConstant:size],
        [marker.widthAnchor constraintEqualToConstant:markerSize],
        [marker.heightAnchor constraintEqualToConstant:markerSize],
        [marker.centerXAnchor constraintEqualToAnchor:ring.centerXAnchor],
        [marker.topAnchor constraintEqualToAnchor:ring.topAnchor constant:-1.0],
    ]];

    return ring;
}

- (void)pp_refreshDashboardHeroMaterials {
    self.heroSurfaceView.accentColor = AppPrimaryClr;
    [self.heroSurfaceView reapplyPalette];
    [self pp_applyDashboardHeroShadow];

    self.heroLiveLineView.backgroundColor = [self pp_dashboardHeroLineColor];
    self.heroAvatarPulseView.backgroundColor = [self pp_dashboardHeroPulseColor];
    self.heroAvatarContainerView.backgroundColor = [self pp_dashboardAvatarContainerColor];
    self.heroAvatarContainerView.layer.borderColor = [self pp_dashboardHeroBorderColor].CGColor;

    UIColor *dotColor = [self pp_dashboardHeroDotColor];


    UIColor *threadColor = [self pp_dashboardHeroThreadColor];




    [self.heroOrbitRingViews enumerateObjectsUsingBlock:^(UIView *ringView, NSUInteger idx, __unused BOOL *stop) {
        ringView.layer.borderColor = threadColor.CGColor;
        UIView *marker = [ringView viewWithTag:2901];
        marker.backgroundColor = (idx == 0) ? [self pp_dashboardHeroSignalColor] : dotColor;
    }];

    self.heroStatusDotView.backgroundColor = [self pp_dashboardHeroSignalColor];
    self.heroPrimaryActionButton.backgroundColor = AppPrimaryClr;
    [self.heroPrimaryActionButton setTitleColor:AppForgroundColr forState:UIControlStateNormal];
    [self pp_updateDashboardHeroLiveState];
}

- (UIButton *)pp_dashboardHeaderButtonWithSymbol:(NSString *)symbol
                                        selector:(SEL)selector
                              accessibilityLabel:(NSString *)accessibilityLabel {
    UIColor *accentColor = AppPrimaryClr;
    UIColor *buttonSurface = AppForgroundColr;

    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    button.tintColor = accentColor;
    button.backgroundColor = [buttonSurface colorWithAlphaComponent:0.99];
    button.layer.cornerRadius = PPAdminDashboardActionButtonSize / 2.0;
    button.layer.cornerCurve = kCACornerCurveContinuous;
    button.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    button.layer.borderColor = [accentColor colorWithAlphaComponent:0.10].CGColor;
    button.layer.shadowColor = [accentColor colorWithAlphaComponent:0.18].CGColor;
    button.layer.shadowOpacity = 0.12;
    button.layer.shadowRadius = 14.0;
    button.layer.shadowOffset = CGSizeMake(0, 8);
    button.accessibilityLabel = accessibilityLabel;

    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightSemibold];
    UIImage *image = [UIImage systemImageNamed:symbol withConfiguration:config];
    [button setImage:image forState:UIControlStateNormal];
    [button addTarget:self action:selector forControlEvents:UIControlEventTouchUpInside];
    [PPButtonHelper attachTapAnimationToButton:button style:PPButtonAnimationStyleDefault];

    [NSLayoutConstraint activateConstraints:@[
        [button.widthAnchor constraintEqualToConstant:PPAdminDashboardActionButtonSize],
        [button.heightAnchor constraintEqualToConstant:PPAdminDashboardActionButtonSize],
    ]];

    return button;
}

- (void)pp_buildDashboardHeaderIfNeeded {
    if (self.headerSetupCompleted) return;

    UIColor *accentColor = AppPrimaryClr;
    UIColor *surfaceColor = AppForgroundColr;
    UIColor *heroSurfaceColor = [self pp_dashboardHeroSurfaceColor];
    UIColor *heroInsetSurfaceColor = [self pp_dashboardHeroInsetSurfaceColor];
    UIColor *heroBorderColor = [self pp_dashboardHeroBorderColor];
    UIColor *heroLineColor = [self pp_dashboardHeroLineColor];
    UIColor *heroPulseColor = [self pp_dashboardHeroPulseColor];
    UIColor *secondaryTextColor = SeconderyTextClr;
    UIColor *shadowColor = AppShadowColor;

    self.headerRoot = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 1)];
    self.headerRoot.backgroundColor = UIColor.clearColor;
    self.headerRoot.clipsToBounds = NO;

    UIView *heroShadowView = [[UIView alloc] init];
    heroShadowView.translatesAutoresizingMaskIntoConstraints = NO;
    heroShadowView.backgroundColor = UIColor.clearColor;
    heroShadowView.clipsToBounds = NO;
    self.heroShadowView = heroShadowView;
    [self pp_applyDashboardHeroShadow];
    [self.headerRoot addSubview:heroShadowView];

    self.heroSurfaceView = [[PPHero alloc] initWithFrame:CGRectZero];
    self.heroSurfaceView.translatesAutoresizingMaskIntoConstraints = NO;
    self.heroSurfaceView.accentColor = accentColor;
    self.headerCard = self.heroSurfaceView;
    [heroShadowView addSubview:self.headerCard];



    UIView *avatarSurface = [[UIView alloc] init];
    avatarSurface.translatesAutoresizingMaskIntoConstraints = NO;
    avatarSurface.backgroundColor = [self pp_dashboardAvatarContainerColor];
    avatarSurface.layer.cornerRadius = 43.0;
    avatarSurface.layer.cornerCurve = kCACornerCurveContinuous;
    avatarSurface.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    avatarSurface.layer.borderColor = heroBorderColor.CGColor;
    avatarSurface.clipsToBounds = YES;
    self.heroAvatarContainerView = avatarSurface;

    self.avatarIMV = [[UIImageView alloc] init];
    self.avatarIMV.translatesAutoresizingMaskIntoConstraints = NO;
    self.avatarIMV.backgroundColor = heroInsetSurfaceColor;
    self.avatarIMV.tintColor = secondaryTextColor;
    self.avatarIMV.contentMode = UIViewContentModeScaleAspectFill;
    self.avatarIMV.clipsToBounds = YES;
    self.avatarIMV.layer.cornerRadius = 35.0;
    self.avatarIMV.layer.cornerCurve = kCACornerCurveContinuous;
    self.avatarIMV.userInteractionEnabled = YES;
    [avatarSurface addSubview:self.avatarIMV];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(didTapAddProfilePhoto)];
    [self.avatarIMV addGestureRecognizer:tap];

    self.welcomeLabel = [[UILabel alloc] init];
    self.welcomeLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.welcomeLabel.font = [Styling fontMedium:16];
    self.welcomeLabel.textColor = secondaryTextColor;
    self.welcomeLabel.textAlignment = Language.alignmentForCurrentLanguage;
    self.welcomeLabel.text = kLang(@"AdminDashboard");
    self.welcomeLabel.numberOfLines = 1;
    self.welcomeLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [self.welcomeLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
    [self.welcomeLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical];
    [self.welcomeLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical];

    self.adminNameLabel = [[UILabel alloc] init];
    self.adminNameLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.adminNameLabel.font = [Styling fontBold:21];
    self.adminNameLabel.textColor = PrimaryTextClr;
    self.adminNameLabel.numberOfLines = 1;
    self.adminNameLabel.textAlignment = Language.alignmentForCurrentLanguage;
    self.adminNameLabel.text = kLang(@"DashboardHero_Command_AllClear");

    self.dashboardSummaryLabel = [[UILabel alloc] init];
    self.dashboardSummaryLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.dashboardSummaryLabel.font = [Styling fontMedium:12];
    self.dashboardSummaryLabel.textColor = secondaryTextColor;
    self.dashboardSummaryLabel.numberOfLines = 1;
    self.dashboardSummaryLabel.textAlignment = Language.alignmentForCurrentLanguage;

    self.dashboardAccessLabel = [[UILabel alloc] init];
    self.dashboardAccessLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.dashboardAccessLabel.font = [Styling fontMedium:11];
    self.dashboardAccessLabel.textColor = secondaryTextColor;
    self.dashboardAccessLabel.numberOfLines = 2;
    self.dashboardAccessLabel.adjustsFontSizeToFitWidth = NO;
    self.dashboardAccessLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    self.dashboardAccessLabel.textAlignment = Language.alignmentForCurrentLanguage;
    [self.dashboardAccessLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

    self.heroStatusDotView = [[UIView alloc] init];
    self.heroStatusDotView.translatesAutoresizingMaskIntoConstraints = NO;
    self.heroStatusDotView.backgroundColor = [self pp_dashboardHeroSignalColor];
    self.heroStatusDotView.layer.cornerRadius = 3.5;
    self.heroStatusDotView.layer.cornerCurve = kCACornerCurveContinuous;
    self.heroStatusDotView.userInteractionEnabled = NO;

    self.heroStatusPillLabel = [[UILabel alloc] init];
    self.heroStatusPillLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.heroStatusPillLabel.font = [Styling fontBold:10];
    self.heroStatusPillLabel.textColor = PrimaryTextClr;
    self.heroStatusPillLabel.textAlignment = NSTextAlignmentCenter;
    self.heroStatusPillLabel.text = kLang(@"DashboardHero_Status_Live");
    self.heroStatusPillLabel.numberOfLines = 1;

    UIView *statusPillWrap = [[UIView alloc] init];
    statusPillWrap.translatesAutoresizingMaskIntoConstraints = NO;
    statusPillWrap.backgroundColor = [self pp_dashboardHeroPlateColor];
    statusPillWrap.layer.cornerRadius = 14.0;
    statusPillWrap.layer.cornerCurve = kCACornerCurveContinuous;
    statusPillWrap.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    statusPillWrap.layer.borderColor = [self pp_dashboardHeroThreadColor].CGColor;
    statusPillWrap.layer.shadowColor = [UIColor colorWithWhite:0.0 alpha:1.0].CGColor;
    statusPillWrap.layer.shadowOpacity = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark ? 0.18 : 0.045;
    statusPillWrap.layer.shadowRadius = 10.0;
    statusPillWrap.layer.shadowOffset = CGSizeMake(0, 5.0);
    statusPillWrap.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    [statusPillWrap setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [statusPillWrap setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [statusPillWrap addSubview:self.heroStatusDotView];
    [statusPillWrap addSubview:self.heroStatusPillLabel];

    UIView *statusRow = [[UIView alloc] init];
    statusRow.translatesAutoresizingMaskIntoConstraints = NO;
    statusRow.backgroundColor = UIColor.clearColor;
    statusRow.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    [statusRow addSubview:statusPillWrap];

    self.heroCommandNumberLabel = [[UILabel alloc] init];
    self.heroCommandNumberLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.heroCommandNumberLabel.font = [Styling fontBold:34];
    self.heroCommandNumberLabel.textColor = PrimaryTextClr;
    self.heroCommandNumberLabel.textAlignment = NSTextAlignmentNatural;
    self.heroCommandNumberLabel.text = @"0";
    self.heroCommandNumberLabel.adjustsFontSizeToFitWidth = YES;
    self.heroCommandNumberLabel.minimumScaleFactor = 0.72;
    [self.heroCommandNumberLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [self.heroCommandNumberLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    self.heroFulfillmentMetricValueLabel = [[UILabel alloc] init];
    self.heroFulfillmentMetricValueLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.heroFulfillmentMetricValueLabel.font = [Styling fontBold:20];
    self.heroFulfillmentMetricValueLabel.textColor = PrimaryTextClr;
    self.heroFulfillmentMetricValueLabel.textAlignment = NSTextAlignmentCenter;
    self.heroFulfillmentMetricValueLabel.text = @"0";

    self.heroFulfillmentMetricTitleLabel = [[UILabel alloc] init];
    self.heroFulfillmentMetricTitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.heroFulfillmentMetricTitleLabel.font = [Styling fontMedium:10];
    self.heroFulfillmentMetricTitleLabel.textColor = secondaryTextColor;
    self.heroFulfillmentMetricTitleLabel.textAlignment = NSTextAlignmentCenter;
    self.heroFulfillmentMetricTitleLabel.text = kLang(@"DashboardHero_Metric_Fulfillment");
    self.heroFulfillmentMetricTitleLabel.numberOfLines = 1;
    self.heroFulfillmentMetricTitleLabel.adjustsFontSizeToFitWidth = YES;
    self.heroFulfillmentMetricTitleLabel.minimumScaleFactor = 0.78;
    self.heroFulfillmentMetricTitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [self.heroFulfillmentMetricTitleLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [self.heroFulfillmentMetricTitleLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];

    self.heroDeliveryMetricValueLabel = [[UILabel alloc] init];
    self.heroDeliveryMetricValueLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.heroDeliveryMetricValueLabel.font = [Styling fontBold:20];
    self.heroDeliveryMetricValueLabel.textColor = PrimaryTextClr;
    self.heroDeliveryMetricValueLabel.textAlignment = NSTextAlignmentCenter;
    self.heroDeliveryMetricValueLabel.text = @"0";

    self.heroDeliveryMetricTitleLabel = [[UILabel alloc] init];
    self.heroDeliveryMetricTitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.heroDeliveryMetricTitleLabel.font = [Styling fontMedium:10];
    self.heroDeliveryMetricTitleLabel.textColor = secondaryTextColor;
    self.heroDeliveryMetricTitleLabel.textAlignment = NSTextAlignmentCenter;
    self.heroDeliveryMetricTitleLabel.text = kLang(@"DashboardHero_Metric_Delivery");
    self.heroDeliveryMetricTitleLabel.numberOfLines = 1;
    self.heroDeliveryMetricTitleLabel.adjustsFontSizeToFitWidth = YES;
    self.heroDeliveryMetricTitleLabel.minimumScaleFactor = 0.78;
    self.heroDeliveryMetricTitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [self.heroDeliveryMetricTitleLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [self.heroDeliveryMetricTitleLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];

    UIView *fulfillmentMetricCard = [[UIView alloc] init];
    fulfillmentMetricCard.translatesAutoresizingMaskIntoConstraints = NO;
    fulfillmentMetricCard.backgroundColor = [self pp_dashboardHeroPlateColor];
    fulfillmentMetricCard.layer.cornerRadius = 18.0;
    fulfillmentMetricCard.layer.cornerCurve = kCACornerCurveContinuous;
    fulfillmentMetricCard.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    fulfillmentMetricCard.layer.borderColor = [self pp_dashboardHeroThreadColor].CGColor;
    fulfillmentMetricCard.layer.shadowColor = [UIColor colorWithWhite:0.0 alpha:1.0].CGColor;
    fulfillmentMetricCard.layer.shadowOpacity = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark ? 0.20 : 0.055;
    fulfillmentMetricCard.layer.shadowRadius = 16.0;
    fulfillmentMetricCard.layer.shadowOffset = CGSizeMake(0, 8.0);

    UIView *deliveryMetricCard = [[UIView alloc] init];
    deliveryMetricCard.translatesAutoresizingMaskIntoConstraints = NO;
    deliveryMetricCard.backgroundColor = [self pp_dashboardHeroPlateColor];
    deliveryMetricCard.layer.cornerRadius = 18.0;
    deliveryMetricCard.layer.cornerCurve = kCACornerCurveContinuous;
    deliveryMetricCard.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    deliveryMetricCard.layer.borderColor = [self pp_dashboardHeroThreadColor].CGColor;
    deliveryMetricCard.layer.shadowColor = [UIColor colorWithWhite:0.0 alpha:1.0].CGColor;
    deliveryMetricCard.layer.shadowOpacity = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark ? 0.20 : 0.055;
    deliveryMetricCard.layer.shadowRadius = 16.0;
    deliveryMetricCard.layer.shadowOffset = CGSizeMake(0, 8.0);

    UIStackView *fulfillmentMetricStack = [[UIStackView alloc] initWithArrangedSubviews:@[
        self.heroFulfillmentMetricValueLabel,
        self.heroFulfillmentMetricTitleLabel
    ]];
    fulfillmentMetricStack.translatesAutoresizingMaskIntoConstraints = NO;
    fulfillmentMetricStack.axis = UILayoutConstraintAxisVertical;
    fulfillmentMetricStack.alignment = UIStackViewAlignmentCenter;
    fulfillmentMetricStack.distribution = UIStackViewDistributionFill;
    fulfillmentMetricStack.spacing = 1.0;
    fulfillmentMetricStack.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    [fulfillmentMetricCard addSubview:fulfillmentMetricStack];
    fulfillmentMetricStack.hidden = YES;
    UIStackView *deliveryMetricStack = [[UIStackView alloc] initWithArrangedSubviews:@[
        self.heroDeliveryMetricValueLabel,
        self.heroDeliveryMetricTitleLabel
    ]];
    deliveryMetricStack.translatesAutoresizingMaskIntoConstraints = NO;
    deliveryMetricStack.axis = UILayoutConstraintAxisVertical;
    deliveryMetricStack.alignment = UIStackViewAlignmentCenter;
    deliveryMetricStack.distribution = UIStackViewDistributionFill;
    deliveryMetricStack.spacing = 1.0;
    deliveryMetricStack.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    [deliveryMetricCard addSubview:deliveryMetricStack];
    deliveryMetricCard.hidden = YES;
    UIStackView *metricsStack = [[UIStackView alloc] initWithArrangedSubviews:@[
        fulfillmentMetricCard,
        deliveryMetricCard
    ]];
    metricsStack.translatesAutoresizingMaskIntoConstraints = NO;
    metricsStack.axis = UILayoutConstraintAxisHorizontal;
    metricsStack.alignment = UIStackViewAlignmentFill;
    metricsStack.distribution = UIStackViewDistributionFillEqually;
    metricsStack.spacing = 8.0;
    metricsStack.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    metricsStack.hidden = YES;
    self.heroPrimaryActionButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.heroPrimaryActionButton.translatesAutoresizingMaskIntoConstraints = NO;
    self.heroPrimaryActionButton.titleLabel.font = [Styling fontBold:12];
    self.heroPrimaryActionButton.titleLabel.adjustsFontSizeToFitWidth = YES;
    self.heroPrimaryActionButton.titleLabel.minimumScaleFactor = 0.78;
    self.heroPrimaryActionButton.backgroundColor = AppPrimaryClr;
    [self.heroPrimaryActionButton setTitleColor:AppForgroundColr forState:UIControlStateNormal];
    self.heroPrimaryActionButton.layer.cornerRadius = 17.0;
    self.heroPrimaryActionButton.layer.cornerCurve = kCACornerCurveContinuous;
    self.heroPrimaryActionButton.contentEdgeInsets = UIEdgeInsetsMake(0, 14, 0, 14);
    [self.heroPrimaryActionButton addTarget:self action:@selector(pp_handleDashboardHeroPrimaryAction) forControlEvents:UIControlEventTouchUpInside];
    [PPButtonHelper attachTapAnimationToButton:self.heroPrimaryActionButton style:PPButtonAnimationStyleDefault];

    UIView *copyPanel = [[UIView alloc] init];
    copyPanel.translatesAutoresizingMaskIntoConstraints = NO;
    copyPanel.backgroundColor = UIColor.clearColor;

    UIView *copyAccentBar = [[UIView alloc] init];
    copyAccentBar.translatesAutoresizingMaskIntoConstraints = NO;
    copyAccentBar.backgroundColor = heroLineColor;
    copyAccentBar.layer.cornerRadius = 2.0;
    copyAccentBar.layer.cornerCurve = kCACornerCurveContinuous;
    copyAccentBar.userInteractionEnabled = NO;
    self.heroLiveLineView = copyAccentBar;
    [copyPanel addSubview:copyAccentBar];

    UIStackView *identityStack = [[UIStackView alloc] initWithArrangedSubviews:@[
        self.welcomeLabel
    ]];


    identityStack.translatesAutoresizingMaskIntoConstraints = NO;
    identityStack.axis = UILayoutConstraintAxisVertical;
    identityStack.alignment = UIStackViewAlignmentFill;
    identityStack.spacing = 12.0;
    identityStack.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];

    UIStackView *topBarStack = [[UIStackView alloc] initWithArrangedSubviews:@[
        identityStack,
        statusRow
    ]];
    topBarStack.translatesAutoresizingMaskIntoConstraints = NO;
    topBarStack.axis = UILayoutConstraintAxisVertical;
    topBarStack.alignment = UIStackViewAlignmentFill;
    topBarStack.spacing = 6.0;
    topBarStack.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];

    UIStackView *commandRow = [[UIStackView alloc] initWithArrangedSubviews:@[
        self.heroCommandNumberLabel,
        self.adminNameLabel
    ]];
    commandRow.translatesAutoresizingMaskIntoConstraints = NO;
    commandRow.axis = UILayoutConstraintAxisHorizontal;
    commandRow.alignment = UIStackViewAlignmentCenter;
    commandRow.spacing = 9.0;
    commandRow.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];

    UIStackView *summaryStack = [[UIStackView alloc] initWithArrangedSubviews:@[
        commandRow,
        self.dashboardSummaryLabel
    ]];
    summaryStack.translatesAutoresizingMaskIntoConstraints = NO;
    summaryStack.axis = UILayoutConstraintAxisVertical;
    summaryStack.alignment = UIStackViewAlignmentFill;
    summaryStack.spacing = 6.0;
    summaryStack.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];

    UIView *accessPanel = [[UIView alloc] init];
    accessPanel.translatesAutoresizingMaskIntoConstraints = NO;
    accessPanel.backgroundColor = [AppBackgroundClr colorWithAlphaComponent:0.62];
    accessPanel.layer.cornerRadius = 18.0;
    accessPanel.layer.cornerCurve = kCACornerCurveContinuous;
    accessPanel.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    accessPanel.layer.borderColor = heroBorderColor.CGColor;
    accessPanel.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];

    UIView *accessIconWrap = [[UIView alloc] init];
    accessIconWrap.translatesAutoresizingMaskIntoConstraints = NO;
    accessIconWrap.backgroundColor = [self pp_dashboardHeroPulseColor];
    accessIconWrap.layer.cornerRadius = 24.0;
    accessIconWrap.layer.cornerCurve = kCACornerCurveContinuous;
    [accessPanel addSubview:accessIconWrap];

    UIImageView *accessIconView = [[UIImageView alloc] init];
    accessIconView.translatesAutoresizingMaskIntoConstraints = NO;
    accessIconView.tintColor = secondaryTextColor;
    accessIconView.contentMode = UIViewContentModeScaleAspectFit;
    UIImageSymbolConfiguration *accessConfig = [UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold];
    accessIconView.image = [[UIImage systemImageNamed:@"square.grid.2x2.fill"] imageWithConfiguration:accessConfig];
    [accessIconWrap addSubview:accessIconView];
    [accessPanel addSubview:self.dashboardAccessLabel];
    [accessPanel addSubview:self.heroPrimaryActionButton];

    UIStackView *copyColumnStack = [[UIStackView alloc] initWithArrangedSubviews:@[
        topBarStack,
        summaryStack
    ]];
    copyColumnStack.translatesAutoresizingMaskIntoConstraints = NO;
    copyColumnStack.axis = UILayoutConstraintAxisVertical;
    copyColumnStack.alignment = UIStackViewAlignmentFill;
    copyColumnStack.spacing = 10.0;
    copyColumnStack.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    [copyPanel addSubview:copyColumnStack];

    UIView *heroMediaPanel = [[UIView alloc] init];
    heroMediaPanel.translatesAutoresizingMaskIntoConstraints = NO;
    heroMediaPanel.backgroundColor = UIColor.clearColor;
    heroMediaPanel.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];

    UIView *orbitOuterRing = [self pp_dashboardHeroOrbitRingWithSize:112.0 accent:YES];
    UIView *orbitInnerRing = [self pp_dashboardHeroOrbitRingWithSize:96.0 accent:NO];
    [heroMediaPanel addSubview:orbitOuterRing];
    [heroMediaPanel addSubview:orbitInnerRing];
    self.heroOrbitRingViews = @[orbitOuterRing, orbitInnerRing];

    UIView *heroMediaHalo = [[UIView alloc] init];
    heroMediaHalo.translatesAutoresizingMaskIntoConstraints = NO;
    heroMediaHalo.backgroundColor = heroPulseColor;
    heroMediaHalo.layer.cornerRadius = 48.0;
    heroMediaHalo.layer.cornerCurve = kCACornerCurveContinuous;
    heroMediaHalo.userInteractionEnabled = NO;
    self.heroAvatarPulseView = heroMediaHalo;
    [heroMediaPanel addSubview:heroMediaHalo];

    [heroMediaPanel addSubview:avatarSurface];

    UIStackView *topContentRow = [[UIStackView alloc] initWithArrangedSubviews:@[
        copyPanel,
        heroMediaPanel
    ]];
    topContentRow.translatesAutoresizingMaskIntoConstraints = NO;
    topContentRow.axis = UILayoutConstraintAxisHorizontal;
    topContentRow.alignment = UIStackViewAlignmentFill;
    topContentRow.spacing = 12.0;
    topContentRow.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];

    UIStackView *heroBodyStack = [[UIStackView alloc] initWithArrangedSubviews:@[
        topContentRow,
        metricsStack,
        accessPanel
    ]];
    heroBodyStack.translatesAutoresizingMaskIntoConstraints = NO;
    heroBodyStack.axis = UILayoutConstraintAxisVertical;
    heroBodyStack.alignment = UIStackViewAlignmentFill;
    heroBodyStack.spacing = 12.0;
    heroBodyStack.semanticContentAttribute = [Language semanticAttributeForCurrentLanguage];
    [self.headerCard addSubview:heroBodyStack];
    metricsStack.hidden = YES;
    self.addPhotoButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.addPhotoButton.translatesAutoresizingMaskIntoConstraints = NO;
    UIImageSymbolConfiguration *plusConfig = [UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightBold];
    UIImage *plusIcon = [UIImage systemImageNamed:@"plus.circle.fill" withConfiguration:plusConfig];
    [self.addPhotoButton setImage:plusIcon forState:UIControlStateNormal];
    self.addPhotoButton.tintColor = accentColor;
    self.addPhotoButton.backgroundColor = heroSurfaceColor;
    self.addPhotoButton.layer.cornerRadius = 12.0;
    self.addPhotoButton.layer.cornerCurve = kCACornerCurveContinuous;
    self.addPhotoButton.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    self.addPhotoButton.layer.borderColor = heroBorderColor.CGColor;
    self.addPhotoButton.layer.shadowColor = shadowColor.CGColor;
    self.addPhotoButton.layer.shadowOpacity = 0.10;
    self.addPhotoButton.layer.shadowRadius = 10.0;
    self.addPhotoButton.layer.shadowOffset = CGSizeMake(0, 6.0);
    self.addPhotoButton.accessibilityLabel = kLang(@"Add profile photo");
    [self.addPhotoButton addTarget:self action:@selector(didTapAddProfilePhoto) forControlEvents:UIControlEventTouchUpInside];
    [avatarSurface addSubview:self.addPhotoButton];

    [NSLayoutConstraint activateConstraints:@[
        [heroShadowView.topAnchor constraintEqualToAnchor:self.headerRoot.topAnchor constant:12.0],
        [heroShadowView.leadingAnchor constraintEqualToAnchor:self.headerRoot.leadingAnchor constant:PPAdminDashboardHorizontalInset],
        [heroShadowView.trailingAnchor constraintEqualToAnchor:self.headerRoot.trailingAnchor constant:-PPAdminDashboardHorizontalInset],

        [self.headerCard.topAnchor constraintEqualToAnchor:heroShadowView.topAnchor],
        [self.headerCard.leadingAnchor constraintEqualToAnchor:heroShadowView.leadingAnchor],
        [self.headerCard.trailingAnchor constraintEqualToAnchor:heroShadowView.trailingAnchor],
        [self.headerCard.bottomAnchor constraintEqualToAnchor:heroShadowView.bottomAnchor],

        [heroBodyStack.topAnchor constraintEqualToAnchor:self.headerCard.topAnchor constant:18.0],
        [heroBodyStack.leadingAnchor constraintEqualToAnchor:self.headerCard.leadingAnchor constant:18.0],
        [heroBodyStack.trailingAnchor constraintEqualToAnchor:self.headerCard.trailingAnchor constant:-18.0],
        [heroBodyStack.bottomAnchor constraintEqualToAnchor:self.headerCard.bottomAnchor constant:-18.0],

        [topContentRow.heightAnchor constraintGreaterThanOrEqualToConstant:124.0],
        [heroMediaPanel.widthAnchor constraintEqualToConstant:118.0],

        [copyAccentBar.topAnchor constraintEqualToAnchor:copyPanel.topAnchor constant:2.0],
        [copyAccentBar.leadingAnchor constraintEqualToAnchor:copyPanel.leadingAnchor],
        [copyAccentBar.bottomAnchor constraintEqualToAnchor:copyPanel.bottomAnchor constant:-2.0],
        [copyAccentBar.widthAnchor constraintEqualToConstant:3.0],

        [copyColumnStack.topAnchor constraintEqualToAnchor:copyPanel.topAnchor],
        [copyColumnStack.leadingAnchor constraintEqualToAnchor:copyPanel.leadingAnchor constant:14.0],
        [copyColumnStack.trailingAnchor constraintEqualToAnchor:copyPanel.trailingAnchor],
        [copyColumnStack.bottomAnchor constraintEqualToAnchor:copyPanel.bottomAnchor],

        [statusPillWrap.topAnchor constraintEqualToAnchor:statusRow.topAnchor],
         [statusPillWrap.bottomAnchor constraintEqualToAnchor:statusRow.bottomAnchor],
        [statusPillWrap.leadingAnchor constraintGreaterThanOrEqualToAnchor:statusRow.leadingAnchor],

        [self.heroStatusDotView.leadingAnchor constraintEqualToAnchor:statusPillWrap.leadingAnchor constant:10.0],
        [self.heroStatusDotView.centerYAnchor constraintEqualToAnchor:statusPillWrap.centerYAnchor],
        [self.heroStatusDotView.widthAnchor constraintEqualToConstant:7.0],
        [self.heroStatusDotView.heightAnchor constraintEqualToConstant:7.0],

        [self.heroStatusPillLabel.topAnchor constraintEqualToAnchor:statusPillWrap.topAnchor constant:6.0],
        [self.heroStatusPillLabel.leadingAnchor constraintEqualToAnchor:self.heroStatusDotView.trailingAnchor constant:6.0],
        [self.heroStatusPillLabel.trailingAnchor constraintEqualToAnchor:statusPillWrap.trailingAnchor constant:-10.0],
        [self.heroStatusPillLabel.bottomAnchor constraintEqualToAnchor:statusPillWrap.bottomAnchor constant:-6.0],

        [metricsStack.heightAnchor constraintEqualToConstant:52.0],

        [fulfillmentMetricStack.topAnchor constraintEqualToAnchor:fulfillmentMetricCard.topAnchor constant:8.0],
        [fulfillmentMetricStack.leadingAnchor constraintEqualToAnchor:fulfillmentMetricCard.leadingAnchor constant:12.0],
        [fulfillmentMetricStack.trailingAnchor constraintEqualToAnchor:fulfillmentMetricCard.trailingAnchor constant:-12.0],
        [fulfillmentMetricStack.bottomAnchor constraintEqualToAnchor:fulfillmentMetricCard.bottomAnchor constant:-8.0],

        [deliveryMetricStack.topAnchor constraintEqualToAnchor:deliveryMetricCard.topAnchor constant:8.0],
        [deliveryMetricStack.leadingAnchor constraintEqualToAnchor:deliveryMetricCard.leadingAnchor constant:12.0],
        [deliveryMetricStack.trailingAnchor constraintEqualToAnchor:deliveryMetricCard.trailingAnchor constant:-12.0],
        [deliveryMetricStack.bottomAnchor constraintEqualToAnchor:deliveryMetricCard.bottomAnchor constant:-8.0],

        [accessPanel.heightAnchor constraintGreaterThanOrEqualToConstant:74.0],

        [accessIconWrap.leadingAnchor constraintEqualToAnchor:accessPanel.leadingAnchor constant:14.0],
        [accessIconWrap.centerYAnchor constraintEqualToAnchor:accessPanel.centerYAnchor],
        [accessIconWrap.widthAnchor constraintEqualToConstant:48.0],
        [accessIconWrap.heightAnchor constraintEqualToConstant:48.0],

        [accessIconView.centerXAnchor constraintEqualToAnchor:accessIconWrap.centerXAnchor],
        [accessIconView.centerYAnchor constraintEqualToAnchor:accessIconWrap.centerYAnchor],
        [accessIconView.widthAnchor constraintEqualToConstant:18.0],
        [accessIconView.heightAnchor constraintEqualToConstant:18.0],

        [self.dashboardAccessLabel.leadingAnchor constraintEqualToAnchor:accessIconWrap.trailingAnchor constant:12.0],
        [self.dashboardAccessLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.heroPrimaryActionButton.leadingAnchor constant:-12.0],
        [self.dashboardAccessLabel.centerYAnchor constraintEqualToAnchor:accessPanel.centerYAnchor],
        [self.dashboardAccessLabel.topAnchor constraintGreaterThanOrEqualToAnchor:accessPanel.topAnchor constant:12.0],
        [self.dashboardAccessLabel.bottomAnchor constraintLessThanOrEqualToAnchor:accessPanel.bottomAnchor constant:-12.0],

        [self.heroPrimaryActionButton.centerYAnchor constraintEqualToAnchor:accessPanel.centerYAnchor],
        [self.heroPrimaryActionButton.heightAnchor constraintEqualToConstant:34.0],
        [self.heroPrimaryActionButton.trailingAnchor constraintEqualToAnchor:accessPanel.trailingAnchor constant:-14.0],
        [self.heroPrimaryActionButton.widthAnchor constraintGreaterThanOrEqualToConstant:96.0],

        [orbitOuterRing.centerXAnchor constraintEqualToAnchor:heroMediaPanel.centerXAnchor],
        [orbitOuterRing.centerYAnchor constraintEqualToAnchor:heroMediaPanel.centerYAnchor],
        [orbitInnerRing.centerXAnchor constraintEqualToAnchor:heroMediaPanel.centerXAnchor],
        [orbitInnerRing.centerYAnchor constraintEqualToAnchor:heroMediaPanel.centerYAnchor],

        [heroMediaHalo.centerXAnchor constraintEqualToAnchor:heroMediaPanel.centerXAnchor],
        [heroMediaHalo.centerYAnchor constraintEqualToAnchor:heroMediaPanel.centerYAnchor],
        [heroMediaHalo.widthAnchor constraintEqualToConstant:96.0],
        [heroMediaHalo.heightAnchor constraintEqualToConstant:96.0],

        [avatarSurface.centerXAnchor constraintEqualToAnchor:heroMediaPanel.centerXAnchor],
        [avatarSurface.centerYAnchor constraintEqualToAnchor:heroMediaPanel.centerYAnchor],
        [avatarSurface.widthAnchor constraintEqualToConstant:86.0],
        [avatarSurface.heightAnchor constraintEqualToConstant:86.0],

        [self.avatarIMV.topAnchor constraintEqualToAnchor:avatarSurface.topAnchor constant:8.0],
        [self.avatarIMV.leadingAnchor constraintEqualToAnchor:avatarSurface.leadingAnchor constant:8.0],
        [self.avatarIMV.trailingAnchor constraintEqualToAnchor:avatarSurface.trailingAnchor constant:-8.0],
        [self.avatarIMV.bottomAnchor constraintEqualToAnchor:avatarSurface.bottomAnchor constant:-8.0],

        [self.addPhotoButton.widthAnchor constraintEqualToConstant:24.0],
        [self.addPhotoButton.heightAnchor constraintEqualToConstant:24.0],
        [self.addPhotoButton.trailingAnchor constraintEqualToAnchor:avatarSurface.trailingAnchor constant:-2.0],
        [self.addPhotoButton.bottomAnchor constraintEqualToAnchor:avatarSurface.bottomAnchor constant:-2.0],
    ]];

    PPProPriorityNotificationCard *priorityCard = [[PPProPriorityNotificationCard alloc] initWithFrame:CGRectZero];
    priorityCard.translatesAutoresizingMaskIntoConstraints = NO;
    __weak typeof(self) weakSelf = self;
    priorityCard.actionHandler = ^{
        NotificationsListViewController *vc = [[NotificationsListViewController alloc] init];
        [weakSelf.navigationController pushViewController:vc animated:YES];
    };
    [self.headerRoot addSubview:priorityCard];
    self.priorityNotificationCard = priorityCard;
    [self.priorityNotificationCard updateUnreadCount:self.inboxUnreadCount];

    PPProPriorityFulfillmentCard *fulfillmentCard = [[PPProPriorityFulfillmentCard alloc] initWithFrame:CGRectZero];
    fulfillmentCard.translatesAutoresizingMaskIntoConstraints = NO;
    fulfillmentCard.actionHandler = ^{
        PPFulfillmentListViewController *vc = [[PPFulfillmentListViewController alloc] init];
        [weakSelf.navigationController pushViewController:vc animated:YES];
    };
    [self.headerRoot addSubview:fulfillmentCard];
    self.priorityFulfillmentCard = fulfillmentCard;
    [self.priorityFulfillmentCard updateWithFulfillmentModel:self.actionableFulfillments.firstObject pendingCount:self.fulfillmentNewRequestsCount];

    self.quickActionsDeckView = [[PPProQuickActionsDeckView alloc] initWithFrame:CGRectZero];
    self.quickActionsDeckView.translatesAutoresizingMaskIntoConstraints = NO;
    self.quickActionsDeckView.titleKey = @"DashboardQuickActions_Title";
    self.quickActionsDeckView.subtitleKey = @"DashboardQuickActions_Subtitle";
    self.quickActionsDeckView.trailingTitleKey = @"DashboardQuickActions_ViewAll";
    self.quickActionsDeckView.trailingHandler = ^{
        [weakSelf pp_openProfileSettings];
    };
    [self.headerRoot addSubview:self.quickActionsDeckView];

    [NSLayoutConstraint activateConstraints:@[
        [self.priorityNotificationCard.topAnchor constraintEqualToAnchor:heroShadowView.bottomAnchor constant:14.0],
        [self.priorityNotificationCard.leadingAnchor constraintEqualToAnchor:self.headerRoot.leadingAnchor constant:PPAdminDashboardHorizontalInset],
        [self.priorityNotificationCard.trailingAnchor constraintEqualToAnchor:self.headerRoot.trailingAnchor constant:-PPAdminDashboardHorizontalInset],

        [self.priorityFulfillmentCard.topAnchor constraintEqualToAnchor:self.priorityNotificationCard.bottomAnchor constant:14.0],
        [self.priorityFulfillmentCard.leadingAnchor constraintEqualToAnchor:self.headerRoot.leadingAnchor constant:PPAdminDashboardHorizontalInset],
        [self.priorityFulfillmentCard.trailingAnchor constraintEqualToAnchor:self.headerRoot.trailingAnchor constant:-PPAdminDashboardHorizontalInset],

        [self.quickActionsDeckView.topAnchor constraintEqualToAnchor:self.priorityFulfillmentCard.bottomAnchor constant:16.0],
        [self.quickActionsDeckView.leadingAnchor constraintEqualToAnchor:self.headerRoot.leadingAnchor constant:PPAdminDashboardHorizontalInset],
        [self.quickActionsDeckView.trailingAnchor constraintEqualToAnchor:self.headerRoot.trailingAnchor constant:-PPAdminDashboardHorizontalInset],
        [self.quickActionsDeckView.bottomAnchor constraintEqualToAnchor:self.headerRoot.bottomAnchor constant:-16.0],
    ]];

    self.tableView.tableHeaderView = self.headerRoot;
    self.headerSetupCompleted = YES;
    [self pp_updateDashboardHeroLiveState];
}

- (NSArray<PPProQuickActionData *> *)pp_buildProQuickActionsDeck {
    __weak typeof(self) weakSelf = self;
    NSMutableArray<PPProQuickActionData *> *items = [NSMutableArray array];
    UserModel *dashboardUser = [self pp_activeDashboardUser];

    BOOL canManageMarketplace = [self pp_canManageMarketplace];
    BOOL canManagePharmacy = [self pp_canManagePharmacy];
    BOOL canManageDelivery = [self pp_canManageDelivery];
    BOOL canManageVets = [self pp_canManageVets];
    BOOL canManageAdoption = [self pp_canManageAdoption];
    PPDeliveryCompanyProfile *profile = self.deliveryCompanyContext;

    // 1. Active Delivery Trip (Featured for Driver)
    PPDeliveryCompanyRequest *activeRequest = (self.isDeliveryCompanyMode && profile.isDriver) ? [self pp_activeDeliveryCompanyRequest] : nil;
    if (activeRequest.requestID.length > 0) {
        [items addObject:[[PPProQuickActionData alloc] initWithTitleKey:@"DeliveryCompany_DashboardShell_ContinueActive"
                                                           subtitleKey:@"DeliveryCompany_DashboardShell_ContinueActiveSubtitle"
                                                              iconName:@"location.fill"
                                                             badgeText:nil
                                                            isFeatured:YES
                                                    showsBreathingDot:YES
                                                             domainKey:@"active_route"
                                                               handler:^{
            [PPFunc pp_playTapEffect];
            PPDeliveryCompanyDetailViewController *controller =
                [[PPDeliveryCompanyDetailViewController alloc] initWithRequestID:activeRequest.requestID
                                                                         profile:profile];
            [weakSelf.navigationController pushViewController:controller animated:YES];
        }]];
    }

    // 2. Fulfillment Orders & Requests
    if ([self pp_canManageFulfillment]) {
        NSInteger pendingCount = self.fulfillmentNewRequestsCount;
        NSString *badge = pendingCount > 0 ? [NSString stringWithFormat:@"%ld", (long)pendingCount] : nil;
        BOOL breathing = (pendingCount > 0) || self.hasUnseenFulfillmentQuickAction;
        [items addObject:[[PPProQuickActionData alloc] initWithTitleKey:@"Fulfillment_Title"
                                                           subtitleKey:@"Fulfillment_EmptySubtitle"
                                                              iconName:@"shippingbox.fill"
                                                             badgeText:badge
                                                            isFeatured:NO
                                                    showsBreathingDot:breathing
                                                             domainKey:@"fulfillment"
                                                               handler:^{
            if (![weakSelf pp_canManageFulfillment]) return;
            [PPFunc pp_playTapEffect];
            [weakSelf pp_markQuickActionKindSeen:PPAdminQuickActionSignalFulfillment];
            PPFulfillmentListViewController *vc = [[PPFulfillmentListViewController alloc] init];
            [weakSelf.navigationController pushViewController:vc animated:YES];
        }]];
    }

    // 3. Delivery Company Workspace
    if ([self pp_isDeliveryCompanyOnlyDashboardForUser:dashboardUser] && self.isDeliveryCompanyMode) {
        if (profile.isDriver) {
            NSInteger assignedCount = [self pp_deliveryCompanyCountForStatuses:@[PPDeliveryCompanyStatusAssigned]];
            NSInteger inTransitCount = [self pp_deliveryCompanyCountForStatuses:@[PPDeliveryCompanyStatusPickedUp, PPDeliveryCompanyStatusInTransit]];
            NSString *badge = (assignedCount + inTransitCount) > 0 ? [NSString stringWithFormat:@"%ld", (long)(assignedCount + inTransitCount)] : nil;
            [items addObject:[[PPProQuickActionData alloc] initWithTitleKey:@"DeliveryCompany_DashboardShell_MyAssigned"
                                                               subtitleKey:@"DeliveryCompany_DashboardShell_MyAssignedSubtitle"
                                                                  iconName:@"truck.box.fill"
                                                                 badgeText:badge
                                                                isFeatured:NO
                                                        showsBreathingDot:NO
                                                                 domainKey:@"delivery"
                                                                   handler:^{
                [weakSelf pp_openDeliveryCompanyDashboard];
            }]];
        } else {
            NSInteger offeredCount = [self pp_deliveryCompanyCountForStatuses:@[PPDeliveryCompanyStatusOffered]];
            NSString *badge = offeredCount > 0 ? [NSString stringWithFormat:@"%ld", (long)offeredCount] : nil;
            [items addObject:[[PPProQuickActionData alloc] initWithTitleKey:@"DeliveryCompany_Title"
                                                               subtitleKey:@"DeliveryCompany_DashboardShell_OpenCompanySubtitle"
                                                                  iconName:@"truck.box.fill"
                                                                 badgeText:badge
                                                                isFeatured:NO
                                                        showsBreathingDot:offeredCount > 0
                                                                 domainKey:@"delivery"
                                                                   handler:^{
                [weakSelf pp_openDeliveryCompanyDashboard];
            }]];
        }

        if (profile.canViewMembers) {
            [items addObject:[[PPProQuickActionData alloc] initWithTitleKey:@"DeliveryCompany_Tab_Members"
                                                               subtitleKey:@"DeliveryCompany_Dashboard_MembersShortcutSubtitle"
                                                                  iconName:@"person.3.fill"
                                                                 badgeText:nil
                                                                isFeatured:NO
                                                        showsBreathingDot:NO
                                                                 domainKey:@"delivery"
                                                                   handler:^{
                [weakSelf pp_openDeliveryCompanyMembers];
            }]];
        }
    } else if ([self pp_hasDeliveryCompanyWorkspaceForUser:dashboardUser]) {
        BOOL hasVerifiedCompany = self.isDeliveryCompanyMode && profile.companyID.length > 0;
        NSString *titleKey = hasVerifiedCompany
            ? (profile.isDriver ? @"DeliveryCompany_DashboardShell_MyAssigned" : @"DeliveryCompany_Title")
            : @"DeliveryCompany_SetupEntry_Title";
        NSString *subtitleKey = hasVerifiedCompany
            ? (profile.isDriver ? @"DeliveryCompany_DashboardShell_MyAssignedSubtitle" : @"DeliveryCompany_DashboardShell_OpenCompanySubtitle")
            : @"DeliveryCompany_SetupEntry_Subtitle";
        NSString *iconName = hasVerifiedCompany ? @"truck.box.fill" : @"building.2.crop.circle";
        [items addObject:[[PPProQuickActionData alloc] initWithTitleKey:titleKey
                                                           subtitleKey:subtitleKey
                                                              iconName:iconName
                                                             badgeText:nil
                                                            isFeatured:NO
                                                    showsBreathingDot:NO
                                                             domainKey:@"delivery"
                                                               handler:^{
            if (![weakSelf pp_hasDeliveryCompanyWorkspaceForUser:[weakSelf pp_activeDashboardUser]]) return;
            [PPFunc pp_playTapEffect];
            if (weakSelf.isDeliveryCompanyMode) {
                [weakSelf pp_openDeliveryCompanyDashboard];
                return;
            }
            PPDeliveryCompanySetupViewController *vc = [[PPDeliveryCompanySetupViewController alloc] init];
            [weakSelf.navigationController pushViewController:vc animated:YES];
        }]];
    }

    // 4. Marketplace & Store Branches
    if (canManageMarketplace) {
        [items addObject:[[PPProQuickActionData alloc] initWithTitleKey:@"Market_Title"
                                                           subtitleKey:@"Market_EmptySubtitle"
                                                              iconName:@"bag.fill"
                                                             badgeText:nil
                                                            isFeatured:NO
                                                    showsBreathingDot:NO
                                                             domainKey:@"market"
                                                               handler:^{
            if (![weakSelf pp_canManageMarketplace]) return;
            [PPFunc pp_playTapEffect];
            PPProviderMarketItemsViewController *vc = [weakSelf pp_marketItemsController];
            [weakSelf.navigationController pushViewController:vc animated:YES];
        }]];
    }

    // 5. Pharmacy & Medicines
    if (canManagePharmacy) {
        [items addObject:[[PPProQuickActionData alloc] initWithTitleKey:@"Pharmacy_Manage_Title"
                                                           subtitleKey:@"Pharmacy_Manage_Subtitle"
                                                              iconName:@"pills.fill"
                                                             badgeText:nil
                                                            isFeatured:NO
                                                    showsBreathingDot:NO
                                                             domainKey:@"pharmacy"
                                                               handler:^{
            if (![weakSelf pp_canManagePharmacy]) return;
            [PPFunc pp_playTapEffect];
            PPPharmacyMedicinesViewController *vc = [[PPPharmacyMedicinesViewController alloc] init];
            [weakSelf.navigationController pushViewController:vc animated:YES];
        }]];
    }

    // 6. Veterinary Clinic
    if (canManageVets) {
        [items addObject:[[PPProQuickActionData alloc] initWithTitleKey:@"Vet_Manage_Title"
                                                           subtitleKey:@"Vet_Manage_Subtitle"
                                                              iconName:@"cross.case.fill"
                                                             badgeText:nil
                                                            isFeatured:NO
                                                    showsBreathingDot:NO
                                                             domainKey:@"vets"
                                                               handler:^{
            if (![weakSelf pp_canManageVets]) return;
            [PPFunc pp_playTapEffect];
            PPVetsListViewController *vc = [[PPVetsListViewController alloc] init];
            [weakSelf.navigationController pushViewController:vc animated:YES];
        }]];
    }

    // 7. Delivery Management
    if (canManageDelivery && !([self pp_isDeliveryCompanyOnlyDashboardForUser:dashboardUser] && self.isDeliveryCompanyMode)) {
        [items addObject:[[PPProQuickActionData alloc] initWithTitleKey:@"DeliveryManagement"
                                                           subtitleKey:@"DeliveryManagementSubtitle"
                                                              iconName:@"shippingbox.fill"
                                                             badgeText:nil
                                                            isFeatured:NO
                                                    showsBreathingDot:self.hasUnseenDeliveryQuickAction
                                                             domainKey:@"delivery"
                                                               handler:^{
            if (![weakSelf pp_canManageDelivery]) return;
            [PPFunc pp_playTapEffect];
            [weakSelf pp_markQuickActionKindSeen:PPAdminQuickActionSignalDelivery];
            PPDeliveryDriverDashboardHostController *vc = [[PPDeliveryDriverDashboardHostController alloc] init];
            [weakSelf.navigationController pushViewController:vc animated:YES];
        }]];
    }

    // 8. Adoption
    if (canManageAdoption) {
        [items addObject:[[PPProQuickActionData alloc] initWithTitleKey:@"AdoptPetsTitle"
                                                           subtitleKey:@"AdoptPetsSubtitle"
                                                              iconName:@"heart.fill"
                                                             badgeText:nil
                                                            isFeatured:NO
                                                    showsBreathingDot:NO
                                                             domainKey:@"adoption"
                                                               handler:^{
            if (![weakSelf pp_canManageAdoption]) return;
            [PPFunc pp_playTapEffect];
            PPAdoptPetsListViewController *vc = [[PPAdoptPetsListViewController alloc] init];
            [weakSelf.navigationController pushViewController:vc animated:YES];
        }]];
    }

    // 9. Notifications / Inbox
    NSString *unreadBadge = self.inboxUnreadCount > 0 ? [NSString stringWithFormat:@"%ld", (long)self.inboxUnreadCount] : nil;
    [items addObject:[[PPProQuickActionData alloc] initWithTitleKey:@"Notifications"
                                                       subtitleKey:@"NoNewNotifications"
                                                          iconName:@"bell.badge.fill"
                                                         badgeText:unreadBadge
                                                        isFeatured:NO
                                                showsBreathingDot:self.inboxUnreadCount > 0
                                                         domainKey:@"notifications"
                                                           handler:^{
        [PPFunc pp_playTapEffect];
        NotificationsListViewController *vc = [[NotificationsListViewController alloc] init];
        [weakSelf.navigationController pushViewController:vc animated:YES];
    }]];

    // 10. Profile Settings
    [items addObject:[[PPProQuickActionData alloc] initWithTitleKey:@"ProfileSettings"
                                                       subtitleKey:@"ProfileSettingsSubtitle"
                                                          iconName:@"person.crop.circle.fill"
                                                         badgeText:nil
                                                        isFeatured:NO
                                                showsBreathingDot:NO
                                                         domainKey:@"general"
                                                           handler:^{
        [weakSelf pp_openProfileSettings];
    }]];

    return items.copy;
}

- (void)pp_refreshQuickActions {
    NSArray<PPProQuickActionData *> *deckActions = [self pp_buildProQuickActionsDeck];
    [self.quickActionsDeckView setActions:deckActions];

    // Dynamically update the Fulfillment List row descriptor's badge in the form
    XLFormRowDescriptor *fulfillmentRow = [self.form formRowWithTag:@"fulfillmentOrders"];
    if (fulfillmentRow) {
        NSMutableDictionary *dict = [fulfillmentRow.value mutableCopy] ?: [NSMutableDictionary dictionary];
        if (self.fulfillmentNewRequestsCount > 0) {
            dict[@"badgeText"] = [NSString stringWithFormat:@"%ld", (long)self.fulfillmentNewRequestsCount];
        } else {
            dict[@"badgeText"] = @"0";
        }
        fulfillmentRow.value = dict;
        [self reloadFormRow:fulfillmentRow];
    }
    [self pp_refreshCommandCenterSnapshot];
}

- (void)pp_startQuickActionSignalObserversForUser:(UserModel *)user {
    NSString *uid = user.uid.length ? user.uid : ([PPProSessionCoordinator.shared activeUID] ?: @"");
    if ([self pp_isDeliveryCompanyOnlyDashboardForUser:user] && self.isDeliveryCompanyMode) {
        NSString *signature = [NSString stringWithFormat:@"%@|company:%@|role:%@",
                               uid ?: @"",
                               self.deliveryCompanyId ?: @"",
                               self.memberRole ?: @""];
        if ([self.quickActionSignalSignature isEqualToString:signature]) {
            return;
        }
        [self pp_stopQuickActionSignalObservers];
        self.quickActionSignalSignature = signature;
        [self pp_refreshQuickActions];
        [self pp_updateDashboardHeroLiveState];
        return;
    }
    BOOL observesDelivery = uid.length > 0 && [self pp_canManageDelivery];
    BOOL observesFulfillment = uid.length > 0 && [self pp_shouldObserveProviderFulfillmentForUser:user];
    NSString *signature = [NSString stringWithFormat:@"%@|delivery:%d|fulfillment:%d|market:%d|pharmacy:%d",
                           uid ?: @"", observesDelivery, observesFulfillment,
                           [self pp_canManageMarketplace], [self pp_canManagePharmacy]];

    if ([self.quickActionSignalSignature isEqualToString:signature]) {
        return;
    }

    [self pp_stopQuickActionSignalObservers];
    self.quickActionSignalSignature = signature;

    if (!observesDelivery && !observesFulfillment) {
        [self pp_refreshQuickActions];
        [self pp_updateDashboardHeroLiveState];
        return;
    }

    if (observesFulfillment) {
        [self pp_startFulfillmentQuickActionSignalObserverForUID:uid];
        [self pp_startPendingOrdersObserverForUID:uid];
    }
    if (observesDelivery) {
        [self pp_startDeliveryQuickActionSignalObserversForUID:uid];
    }
}

- (void)pp_stopQuickActionSignalObservers {
    self.quickActionObservationGeneration += 1;
    [self.quickActionFulfillmentSignalListener remove];
    [self.quickActionDeliveryOpenSignalListener remove];
    [self.quickActionDeliveryAssignedSignalListener remove];
    if (self.quickActionDeliveryAssignedObserver) {
        [[NSNotificationCenter defaultCenter] removeObserver:self.quickActionDeliveryAssignedObserver];
    }
    [self.pendingOrdersListener remove];
    self.quickActionFulfillmentSignalListener = nil;
    self.quickActionDeliveryOpenSignalListener = nil;
    self.quickActionDeliveryAssignedSignalListener = nil;
    self.quickActionDeliveryAssignedObserver = nil;
    self.pendingOrdersListener = nil;
    self.quickActionSignalSignature = nil;

    if (!self.preservesCommandDataDuringRetry) {
        self.fulfillmentQuickActionSignals = [NSSet set];
        self.fulfillmentNewRequestsCount = 0;
        self.deliveryOpenQuickActionSignals = [NSSet set];
        self.deliveryAssignedQuickActionSignals = [NSSet set];
        self.actionableFulfillments = @[];
        self.deliveryOpenActionableOrders = @[];
        self.deliveryAssignedActionableOrders = @[];
        self.pendingOrders = @[];
        self.hasUnseenDeliveryQuickAction = NO;
        self.hasUnseenFulfillmentQuickAction = NO;
        self.hasConfirmedFulfillmentCommandData = NO;
        self.hasConfirmedDeliveryOpenCommandData = NO;
        self.hasConfirmedDeliveryAssignedCommandData = NO;
    }
    [self pp_clearCommandDataSources:(PPProCommandDataSourceFulfillment |
                                      PPProCommandDataSourceDeliveryOpen |
                                      PPProCommandDataSourceDeliveryAssigned)];
    [self pp_updateDashboardHeroLiveState];
}

- (void)pp_startFulfillmentQuickActionSignalObserverForUID:(NSString *)uid {
    [self pp_beginCommandDataSources:PPProCommandDataSourceFulfillment];
    NSUInteger observationGeneration = self.quickActionObservationGeneration;
    __weak typeof(self) weakSelf = self;
    self.quickActionFulfillmentSignalListener = [[PPFulfillmentManager sharedManager] observeFulfillmentsForOwnerID:uid stateHandler:^(NSArray<PPFulfillmentModel *> *fulfillments, NSError *error, BOOL fromCache) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || strongSelf.quickActionObservationGeneration != observationGeneration) return;
        if (![[PPProSessionCoordinator.shared activeUID] ?: @"" isEqualToString:uid]) return;

        if (error || (fromCache && !fulfillments.count)) {
            strongSelf.fulfillmentNewRequestsCount = 0;
            strongSelf.actionableFulfillments = @[];
            [strongSelf pp_applyFulfillmentQuickActionSignals:[NSSet set]];
        }
        if (error) {
            NSLog(@"[DashboardQuickActions] Fulfillment signal listener error: %@", error.localizedDescription);
            [strongSelf pp_finishCommandDataSource:PPProCommandDataSourceFulfillment error:error];
            return;
        }

        if (fromCache && strongSelf.hasConfirmedFulfillmentCommandData) {
            [strongSelf pp_finishCommandDataSource:PPProCommandDataSourceFulfillment
                                             error:PPProCommandCenterCacheOnlyError(@"FulfillmentOrders")];
            return;
        }

        NSMutableSet<NSString *> *signals = [NSMutableSet set];
        NSMutableArray<PPFulfillmentModel *> *actionableFulfillments = [NSMutableArray array];
        NSInteger newRequestsCount = 0;
        for (PPFulfillmentModel *model in fulfillments ?: @[]) {
            if (![strongSelf pp_canActOnFulfillment:model]) continue;
            NSString *fingerprint = [strongSelf pp_fulfillmentQuickActionSignalFingerprint:model];
            if (fingerprint.length) {
                [signals addObject:fingerprint];
                [actionableFulfillments addObject:model];
            }
            if ([[model.status lowercaseString] isEqualToString:@"new_request"]) {
                newRequestsCount++;
            }
        }
        strongSelf.fulfillmentNewRequestsCount = newRequestsCount;
        strongSelf.actionableFulfillments = actionableFulfillments.copy;
        [strongSelf pp_applyFulfillmentQuickActionSignals:signals.copy];
        if (!fromCache) strongSelf.hasConfirmedFulfillmentCommandData = YES;
        NSError *availabilityError = fromCache ? PPProCommandCenterCacheOnlyError(@"FulfillmentOrders") : nil;
        [strongSelf pp_finishCommandDataSource:PPProCommandDataSourceFulfillment error:availabilityError];
    }];
}

- (void)pp_startPendingOrdersObserverForUID:(NSString *)uid {
    // Pro fulfillment and orders are strictly owner-scoped through PPFulfillmentManager
    // (partner ownerID == uid, or official ownerID == PUIDPOFFICILAL20262214 && ownerType == "platform").
    // Never attach an unscoped root Orders query that mixes partner and official orders.
    (void)uid;
    self.pendingOrders = @[];
    [self pp_refreshQuickActions];
}

- (void)pp_startDeliveryQuickActionSignalObserversForUID:(NSString *)uid {
    UserModel *activeUser = [self pp_activeDashboardUser];
    if (self.isDeliveryCompanyMode || [self pp_isOfficialPurePetsUser:activeUser]) {
        // Company workspaces and the official Pure Pets account consume strictly scoped
        // company/command-center delivery requests, never unscoped root Orders open offers.
        self.deliveryOpenActionableOrders = @[];
        self.deliveryAssignedActionableOrders = @[];
        [self pp_clearCommandDataSources:(PPProCommandDataSourceDeliveryOpen |
                                          PPProCommandDataSourceDeliveryAssigned)];
        return;
    }
    [self pp_beginCommandDataSources:(PPProCommandDataSourceDeliveryOpen |
                                      PPProCommandDataSourceDeliveryAssigned)];
    FIRFirestore *db = [PPProSessionCoordinator.shared activeFirestore];
    if (!db) {
        NSError *unauthErr = [NSError errorWithDomain:PPProSessionCoordinatorErrorDomain
                                                 code:PPProSessionCoordinatorErrorTransitionRequired
                                             userInfo:nil];
        [self pp_finishCommandDataSource:PPProCommandDataSourceDeliveryOpen error:unauthErr];
        [self pp_finishCommandDataSource:PPProCommandDataSourceDeliveryAssigned error:unauthErr];
        return;
    }
    FIRCollectionReference *ordersRef = [db collectionWithPath:@"Orders"];
    NSUInteger observationGeneration = self.quickActionObservationGeneration;
    __weak typeof(self) weakSelf = self;

    FIRQuery *openQuery = [[[ordersRef queryWhereField:@"deliveryStatus" isEqualTo:PPDeliveryStatusRequested]
                            queryOrderedByField:@"createdAt" descending:YES]
                           queryLimitedTo:50];
    self.quickActionDeliveryOpenSignalListener = [openQuery addSnapshotListenerWithIncludeMetadataChanges:YES listener:^(FIRQuerySnapshot * _Nullable snapshot, NSError * _Nullable error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || strongSelf.quickActionObservationGeneration != observationGeneration) return;
        if (![[PPProSessionCoordinator.shared activeUID] ?: @"" isEqualToString:uid]) return;

        if (error || !snapshot) {
            NSLog(@"[DashboardQuickActions] Open delivery signal listener error: %@", error.localizedDescription);
            NSError *resolvedError = error ?: PPProCommandCenterCacheOnlyError(@"Orders/delivery-open");
            [strongSelf pp_finishCommandDataSource:PPProCommandDataSourceDeliveryOpen error:resolvedError];
            return;
        }

        BOOL fromCache = snapshot.metadata.isFromCache;
        if (!fromCache || !strongSelf.hasConfirmedDeliveryOpenCommandData) {
            NSArray<PPDeliveryOrderModel *> *orders = [strongSelf pp_deliveryQuickActionOrdersFromDocuments:snapshot.documents ?: @[]];
            strongSelf.deliveryOpenActionableOrders = orders;
            [strongSelf pp_applyDeliveryOpenQuickActionSignals:[strongSelf pp_deliveryQuickActionSignalsFromOrders:orders]];
        }
        if (!fromCache) strongSelf.hasConfirmedDeliveryOpenCommandData = YES;
        NSError *availabilityError = fromCache ? PPProCommandCenterCacheOnlyError(@"Orders/delivery-open") : nil;
        [strongSelf pp_finishCommandDataSource:PPProCommandDataSourceDeliveryOpen error:availabilityError];
    }];

    void (^applyCanonicalAssignedOrders)(NSError * _Nullable) = ^(NSError * _Nullable error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || strongSelf.quickActionObservationGeneration != observationGeneration) return;
        if (![[PPProSessionCoordinator.shared activeUID] ?: @"" isEqualToString:uid]) return;

        if (error) {
            NSLog(@"[DashboardQuickActions] Canonical assigned-child delivery listener error: %@", error.localizedDescription);
            [strongSelf pp_finishCommandDataSource:PPProCommandDataSourceDeliveryAssigned error:error];
            return;
        }

        NSMutableArray<PPDeliveryOrderModel *> *assignedOrders = [NSMutableArray array];
        for (PPDeliveryOrderModel *order in PPDeliveryManager.shared.allOrders ?: @[]) {
            BOOL exactAssignment = [order.deliveryUserId isEqualToString:uid];
            BOOL canonicalV1 = order.fulfillmentVersion == 1 &&
                order.assignedFulfillmentStatusesByID.count > 0;
            BOOL legacyV0 = order.fulfillmentVersion != 1;
            if (exactAssignment && (canonicalV1 || legacyV0) &&
                [strongSelf pp_deliveryQuickActionSignalFingerprint:order].length > 0) {
                [assignedOrders addObject:order];
            }
        }
        strongSelf.deliveryAssignedActionableOrders = assignedOrders.copy;
        [strongSelf pp_applyDeliveryAssignedQuickActionSignals:[strongSelf pp_deliveryQuickActionSignalsFromOrders:assignedOrders]];
        strongSelf.hasConfirmedDeliveryAssignedCommandData = YES;
        [strongSelf pp_finishCommandDataSource:PPProCommandDataSourceDeliveryAssigned error:nil];
    };
    self.quickActionDeliveryAssignedObserver = [[NSNotificationCenter defaultCenter]
        addObserverForName:PPDeliveryOrdersDidChangeNotification
                    object:PPDeliveryManager.shared
                     queue:NSOperationQueue.mainQueue
                usingBlock:^(NSNotification * _Nonnull notification) {
        id rawError = notification.userInfo[@"error"];
        applyCanonicalAssignedOrders([rawError isKindOfClass:NSError.class] ? rawError : nil);
    }];
    [PPDeliveryManager.shared startListeningForDeliveryOrders];
    applyCanonicalAssignedOrders(nil);
}

- (NSString *)pp_fulfillmentQuickActionSignalFingerprint:(PPFulfillmentModel *)model {
    if (![model isKindOfClass:PPFulfillmentModel.class] || model.fulfillmentID.length == 0 || [model isTerminal]) {
        return nil;
    }
    NSString *status = [[PPSafeString(model.status) lowercaseString] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (status.length == 0 || [model availableActions].count == 0) {
        return nil;
    }
    return [NSString stringWithFormat:@"%@:%@", model.fulfillmentID, status];
}

- (NSSet<NSString *> *)pp_deliveryQuickActionSignalsFromDocuments:(NSArray<FIRDocumentSnapshot *> *)documents {
    return [self pp_deliveryQuickActionSignalsFromOrders:[self pp_deliveryQuickActionOrdersFromDocuments:documents]];
}

- (NSArray<PPDeliveryOrderModel *> *)pp_deliveryQuickActionOrdersFromDocuments:(NSArray<FIRDocumentSnapshot *> *)documents {
    NSMutableArray<PPDeliveryOrderModel *> *orders = [NSMutableArray array];
    for (FIRDocumentSnapshot *doc in documents ?: @[]) {
        NSDictionary *data = doc.data;
        if (![data isKindOfClass:NSDictionary.class]) {
            continue;
        }
        PPDeliveryOrderModel *order = [PPDeliveryOrderModel fromDictionary:data withID:doc.documentID];
        if ([self pp_deliveryQuickActionSignalFingerprint:order].length > 0) {
            [orders addObject:order];
        }
    }
    return orders.copy;
}

- (NSSet<NSString *> *)pp_deliveryQuickActionSignalsFromOrders:(NSArray<PPDeliveryOrderModel *> *)orders {
    NSMutableSet<NSString *> *signals = [NSMutableSet set];
    for (PPDeliveryOrderModel *order in orders ?: @[]) {
        NSString *fingerprint = [self pp_deliveryQuickActionSignalFingerprint:order];
        if (fingerprint.length) {
            [signals addObject:fingerprint];
        }
    }
    return signals.copy;
}

- (NSString *)pp_deliveryQuickActionSignalFingerprint:(PPDeliveryOrderModel *)order {
    if (![order isKindOfClass:PPDeliveryOrderModel.class] || order.orderId.length == 0 || [order isTerminal]) {
        return nil;
    }

    NSString *status = [[PPSafeString(order.deliveryStatus) lowercaseString] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    BOOL hasProviderAction = [order canAcceptDelivery] ||
    [order canConfirmPackageHandover] ||
    [order canMarkInTransit] ||
    [order canMarkDelivered] ||
    [order canCollectCashPayment] ||
    [order canMarkCompleted] ||
    [status isEqualToString:PPDeliveryStatusAssigned];
    if (!hasProviderAction || status.length == 0) {
        return nil;
    }

    NSString *assignee = order.deliveryUserId.length ? order.deliveryUserId : @"open";
    NSString *payment = PPSafeString(order.paymentStatus).lowercaseString ?: @"";
    return [NSString stringWithFormat:@"%@:%@:%@:%@", order.orderId, status, assignee, payment];
}

- (void)pp_applyFulfillmentQuickActionSignals:(NSSet<NSString *> *)signals {
    self.fulfillmentQuickActionSignals = signals ?: [NSSet set];
    [self.priorityFulfillmentCard updateWithFulfillmentModel:self.actionableFulfillments.firstObject pendingCount:self.fulfillmentNewRequestsCount];
    [self pp_refreshQuickActionUnseenFlags];
}

- (void)pp_applyDeliveryOpenQuickActionSignals:(NSSet<NSString *> *)signals {
    self.deliveryOpenQuickActionSignals = signals ?: [NSSet set];
    [self pp_refreshQuickActionUnseenFlags];
}

- (void)pp_applyDeliveryAssignedQuickActionSignals:(NSSet<NSString *> *)signals {
    self.deliveryAssignedQuickActionSignals = signals ?: [NSSet set];
    [self pp_refreshQuickActionUnseenFlags];
}

- (void)pp_refreshQuickActionUnseenFlags {
    self.hasUnseenDeliveryQuickAction = [self pp_hasUnseenQuickActionSignals:[self pp_currentDeliveryQuickActionSignals]
                                                                        kind:PPAdminQuickActionSignalDelivery];
    self.hasUnseenFulfillmentQuickAction = [self pp_hasUnseenQuickActionSignals:self.fulfillmentQuickActionSignals ?: [NSSet set]
                                                                           kind:PPAdminQuickActionSignalFulfillment];

    [self pp_refreshQuickActions];
    [self pp_updateDashboardHeroLiveState];
}

- (NSSet<NSString *> *)pp_currentDeliveryQuickActionSignals {
    NSMutableSet<NSString *> *signals = [NSMutableSet set];
    if (self.deliveryOpenQuickActionSignals.count) {
        [signals unionSet:self.deliveryOpenQuickActionSignals];
    }
    if (self.deliveryAssignedQuickActionSignals.count) {
        [signals unionSet:self.deliveryAssignedQuickActionSignals];
    }
    return signals.copy;
}

- (BOOL)pp_hasUnseenQuickActionSignals:(NSSet<NSString *> *)signals kind:(NSString *)kind {
    if (signals.count == 0) {
        return NO;
    }
    NSMutableSet<NSString *> *unseen = [signals mutableCopy];
    [unseen minusSet:[self pp_seenQuickActionSignalsForKind:kind]];
    return unseen.count > 0;
}

- (NSSet<NSString *> *)pp_seenQuickActionSignalsForKind:(NSString *)kind {
    NSArray<NSString *> *stored = [[NSUserDefaults standardUserDefaults] stringArrayForKey:[self pp_quickActionSeenDefaultsKeyForKind:kind]];
    return [NSSet setWithArray:stored ?: @[]];
}

- (void)pp_markQuickActionKindSeen:(NSString *)kind {
    NSSet<NSString *> *signals = [kind isEqualToString:PPAdminQuickActionSignalDelivery]
    ? [self pp_currentDeliveryQuickActionSignals]
    : (self.fulfillmentQuickActionSignals ?: [NSSet set]);
    if (signals.count == 0) {
        return;
    }

    NSArray<NSString *> *sortedSignals = [[signals allObjects] sortedArrayUsingSelector:@selector(compare:)];
    [[NSUserDefaults standardUserDefaults] setObject:sortedSignals forKey:[self pp_quickActionSeenDefaultsKeyForKind:kind]];

    if ([kind isEqualToString:PPAdminQuickActionSignalDelivery]) {
        self.hasUnseenDeliveryQuickAction = NO;
    } else if ([kind isEqualToString:PPAdminQuickActionSignalFulfillment]) {
        self.hasUnseenFulfillmentQuickAction = NO;
    }
    [self pp_refreshQuickActions];
    [self pp_updateDashboardHeroLiveState];
}

- (NSString *)pp_quickActionSeenDefaultsKeyForKind:(NSString *)kind {
    NSString *uid = UsrMgr.currentUser.uid.length ? UsrMgr.currentUser.uid : ([PPProSessionCoordinator.shared activeUID] ?: @"unknown");
    return [NSString stringWithFormat:@"PPProDashboardQuickActionSeen.%@.%@", uid, kind ?: @"unknown"];
}

- (NSInteger)pp_dashboardHeroFulfillmentActionCount {
    if (![self pp_canManageFulfillment]) {
        return 0;
    }
    return (NSInteger)(self.fulfillmentQuickActionSignals ?: [NSSet set]).count;
}

- (NSInteger)pp_pendingOrdersCount {
    if (![self pp_canManageFulfillment]) {
        return 0;
    }
    if (!self.pendingOrders) {
        return 0;
    }
    NSInteger count = 0;
    for (PPDeliveryOrderModel *order in self.pendingOrders) {
        if ([order.rawStatus isEqualToString:PPOrderRawStatusPending]) {
            count++;
        }
    }
    return count;
}

- (NSInteger)pp_dashboardHeroDeliveryActionCount {
    if (![self pp_canManageDelivery]) {
        return 0;
    }
    return (NSInteger)[self pp_currentDeliveryQuickActionSignals].count;
}

- (void)pp_updateDeliveryCompanyHeroState {
    PPDeliveryCompanyProfile *profile = self.deliveryCompanyContext;
    if (!profile.companyID.length) {
        return;
    }

    NSInteger newCount = [self pp_deliveryCompanyCountForStatuses:@[PPDeliveryCompanyStatusOffered]];
    NSInteger acceptedCount = [self pp_deliveryCompanyCountForStatuses:@[PPDeliveryCompanyStatusAccepted]];
    NSInteger assignedCount = [self pp_deliveryCompanyCountForStatuses:@[PPDeliveryCompanyStatusAssigned]];
    NSInteger inTransitCount = [self pp_deliveryCompanyCountForStatuses:@[
        PPDeliveryCompanyStatusPickedUp,
        PPDeliveryCompanyStatusInTransit
    ]];
    NSInteger deliveredCount = [self pp_deliveryCompanyCountForStatuses:@[PPDeliveryCompanyStatusDelivered]];
    NSInteger activeCount = assignedCount + inTransitCount;
    NSInteger completedTodayCount = [self pp_completedDeliveryCompanyCountToday];

    NSString *commandCount = nil;
    NSString *summary = nil;
    NSString *status = nil;
    NSString *commandTitle = nil;
    NSString *primaryTitle = nil;
    BOOL needsAction = NO;
    BOOL shouldPulse = NO;

    if (profile.isDriver) {
        commandCount = [self pp_deliveryCompanyCountText:activeCount];
        self.heroFulfillmentMetricValueLabel.text = [self pp_deliveryCompanyCountText:assignedCount];
        self.heroDeliveryMetricValueLabel.text = [self pp_deliveryCompanyCountText:inTransitCount];
        self.heroFulfillmentMetricTitleLabel.text = kLang(@"DeliveryCompany_DashboardShell_Metric_Pickups");
        self.heroDeliveryMetricTitleLabel.text = kLang(@"DeliveryCompany_DashboardShell_Metric_InTransit");
        status = kLang(@"DeliveryCompany_DashboardShell_Status_Driver");
        commandTitle = kLang(@"DeliveryCompany_DashboardShell_DriverTitle");
        summary = [NSString stringWithFormat:kLang(@"DeliveryCompany_DashboardShell_DriverSummary_Format"),
                   [self pp_deliveryCompanyCountText:assignedCount],
                   [self pp_deliveryCompanyCountText:inTransitCount],
                   [self pp_deliveryCompanyCountText:completedTodayCount]];
        primaryTitle = kLang(@"DeliveryCompany_DashboardShell_MyAssigned");
        needsAction = activeCount > 0;
        shouldPulse = needsAction;
    } else {
        commandCount = [self pp_deliveryCompanyCountText:newCount];
        self.heroFulfillmentMetricValueLabel.text = [self pp_deliveryCompanyCountText:assignedCount];
        self.heroDeliveryMetricValueLabel.text = [self pp_deliveryCompanyCountText:activeCount];
        self.heroFulfillmentMetricTitleLabel.text = kLang(@"DeliveryCompany_DashboardShell_Metric_Assigned");
        self.heroDeliveryMetricTitleLabel.text = kLang(@"DeliveryCompany_DashboardShell_Metric_Active");
        status = profile.isViewer
            ? kLang(@"DeliveryCompany_DashboardShell_Status_ReadOnly")
            : kLang(@"DeliveryCompany_DashboardShell_Status_Operations");
        commandTitle = profile.isViewer
            ? kLang(@"DeliveryCompany_DashboardShell_ViewerTitle")
            : kLang(@"DeliveryCompany_DashboardShell_OperationsTitle");
        summary = [NSString stringWithFormat:kLang(@"DeliveryCompany_DashboardShell_CompanySummary_Format"),
                   [self pp_deliveryCompanyCountText:acceptedCount],
                   [self pp_deliveryCompanyCountText:deliveredCount]];
        primaryTitle = kLang(@"DeliveryCompany_DashboardShell_OpenCompany");
        needsAction = newCount > 0;
        shouldPulse = needsAction && !profile.isViewer;
    }

    self.heroCommandNumberLabel.text = commandCount ?: @"--";
    self.heroStatusPillLabel.text = status;
    self.adminNameLabel.text = commandTitle;
    self.dashboardSummaryLabel.text = summary;
    self.dashboardSummaryLabel.hidden = NO;
    [self.heroPrimaryActionButton setTitle:primaryTitle forState:UIControlStateNormal];
    self.heroPrimaryActionButton.accessibilityLabel = primaryTitle;

    UIColor *signalColor = [self pp_dashboardHeroSignalColor];
    UIColor *quietColor = [[self pp_dashboardHeroDotColor] colorWithAlphaComponent:0.72];
    self.heroStatusDotView.backgroundColor = shouldPulse ? signalColor : quietColor;
    self.heroStatusDotView.alpha = shouldPulse ? 1.0 : 0.58;
    [self.heroStatusDotView.layer removeAnimationForKey:@"pp.dashboard.hero.status.pulse"];
    if (shouldPulse && !UIAccessibilityIsReduceMotionEnabled()) {
        CABasicAnimation *pulse = [CABasicAnimation animationWithKeyPath:@"opacity"];
        pulse.fromValue = @0.42;
        pulse.toValue = @1.0;
        pulse.duration = 1.15;
        pulse.autoreverses = YES;
        pulse.repeatCount = HUGE_VALF;
        pulse.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [self.heroStatusDotView.layer addAnimation:pulse forKey:@"pp.dashboard.hero.status.pulse"];
    }

    self.headerCard.isAccessibilityElement = NO;
    self.heroCommandNumberLabel.accessibilityLabel =
        [NSString stringWithFormat:kLang(@"DeliveryCompany_DashboardShell_Accessibility_Format"),
                                   commandCount ?: @"--",
                                   status ?: @""];
    self.heroStatusPillLabel.accessibilityLabel = status;
    [self pp_refreshTableHeaderHeight];
}

- (void)pp_updateDashboardHeroLiveState {
    if (!self.heroCommandNumberLabel) {
        return;
    }
    UserModel *dashboardUser = [self pp_activeDashboardUser];
    if ([self pp_isDeliveryCompanyOnlyDashboardForUser:dashboardUser] && self.isDeliveryCompanyMode) {
        [self pp_updateDeliveryCompanyHeroState];
        return;
    }

    NSInteger fulfillmentCount = [self pp_dashboardHeroFulfillmentActionCount];
    NSInteger deliveryCount = [self pp_dashboardHeroDeliveryActionCount];
    NSInteger deliveryCompanyCount = [self pp_dashboardHeroDeliveryCompanyActionCount];
    NSInteger totalCount = fulfillmentCount + deliveryCount + deliveryCompanyCount;
    NSInteger workspaceCount = [self pp_dashboardWorkspaceCountForUser:dashboardUser];
    BOOL needsAction = totalCount > 0;

    self.heroCommandNumberLabel.text = [NSString stringWithFormat:@"%ld", (long)(needsAction ? totalCount : MAX(workspaceCount, 0))];
    self.heroFulfillmentMetricValueLabel.text = [NSString stringWithFormat:@"%ld", (long)workspaceCount];
    self.heroDeliveryMetricValueLabel.text = [NSString stringWithFormat:@"%ld", (long)totalCount];
    self.heroFulfillmentMetricTitleLabel.text = kLang(@"DashboardHero_Metric_Workspaces");
    self.heroDeliveryMetricTitleLabel.text = kLang(@"DashboardHero_Metric_Actions");
    self.heroStatusPillLabel.text = needsAction
        ? kLang(@"DashboardHero_Status_Action")
        : (workspaceCount > 1 ? kLang(@"DashboardHero_Status_MultiWorkspace") : kLang(@"DashboardHero_Status_Live"));
    self.adminNameLabel.text = needsAction
        ? kLang(@"DashboardHero_Command_WorkspacesAction")
        : (workspaceCount > 1 ? kLang(@"DashboardHero_Command_MultiWorkspace") : kLang(@"DashboardHero_Command_AllClear"));

    NSString *summary = nil;
    if (needsAction) {
        NSString *actionSummary = [self pp_dashboardHeroActionSummaryWithFulfillmentCount:fulfillmentCount
                                                                            deliveryCount:deliveryCount
                                                                     deliveryCompanyCount:deliveryCompanyCount];
        summary = [NSString stringWithFormat:kLang(@"DashboardHero_Command_ActionSummary_Format"), actionSummary];
    } else {
        NSArray<NSString *> *workspaceTitles = [self pp_dashboardWorkspaceTitlesForUser:dashboardUser includeDeliveryCompany:YES];
        if (workspaceTitles.count > 0) {
            summary = [NSString stringWithFormat:kLang(@"DashboardHero_Command_WorkspaceSummary_Format"),
                       [workspaceTitles componentsJoinedByString:@" • "]];
        } else {
            summary = kLang(@"DashboardHero_Command_AllClear_Subtitle");
        }
    }
    self.dashboardSummaryLabel.text = summary;
    self.dashboardSummaryLabel.hidden = NO;

    NSString *actionTitle = kLang(@"DashboardHero_CTA_Notifications");
    if (fulfillmentCount > 0 && [self pp_canManageFulfillment]) {
        actionTitle = kLang(@"DashboardHero_CTA_Fulfillment");
    } else if (deliveryCount > 0 && [self pp_canManageDelivery]) {
        actionTitle = kLang(@"DashboardHero_CTA_Delivery");
    } else if (deliveryCompanyCount > 0 && self.isDeliveryCompanyMode) {
        actionTitle = kLang(@"DashboardHero_CTA_DeliveryCompany");
    } else if ([self pp_canManageMarketplace]) {
        actionTitle = kLang(@"DashboardHero_CTA_Marketplace");
    } else if ([self pp_canManagePharmacy]) {
        actionTitle = kLang(@"DashboardHero_CTA_Pharmacy");
    } else if ([self pp_canManageServices]) {
        actionTitle = kLang(@"DashboardHero_CTA_Services");
    } else if ([self pp_canManageVets]) {
        actionTitle = kLang(@"DashboardHero_CTA_Vets");
    } else if ([self pp_hasDeliveryCompanyWorkspaceForUser:dashboardUser]) {
        actionTitle = kLang(@"DashboardHero_CTA_DeliveryCompany");
    } else if ([self pp_canManageDelivery]) {
        actionTitle = kLang(@"DashboardHero_CTA_Delivery");
    } else if ([self pp_canManageAdoption]) {
        actionTitle = kLang(@"DashboardHero_CTA_Adoption");
    }
    [self.heroPrimaryActionButton setTitle:actionTitle forState:UIControlStateNormal];
    self.heroPrimaryActionButton.accessibilityLabel = actionTitle;

    UIColor *signalColor = [self pp_dashboardHeroSignalColor];
    UIColor *quietColor = [[self pp_dashboardHeroDotColor] colorWithAlphaComponent:0.72];
    self.heroStatusDotView.backgroundColor = needsAction ? signalColor : quietColor;
    self.heroStatusDotView.alpha = needsAction ? 1.0 : 0.58;

    [self.heroStatusDotView.layer removeAnimationForKey:@"pp.dashboard.hero.status.pulse"];
    if (needsAction && !UIAccessibilityIsReduceMotionEnabled()) {
        CABasicAnimation *pulse = [CABasicAnimation animationWithKeyPath:@"opacity"];
        pulse.fromValue = @0.42;
        pulse.toValue = @1.0;
        pulse.duration = 1.15;
        pulse.autoreverses = YES;
        pulse.repeatCount = HUGE_VALF;
        pulse.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [self.heroStatusDotView.layer addAnimation:pulse forKey:@"pp.dashboard.hero.status.pulse"];
    }

    self.headerCard.isAccessibilityElement = NO;
    self.heroCommandNumberLabel.accessibilityLabel =
        [NSString stringWithFormat:kLang(@"DashboardHero_Workspace_Accessibility_Format"), (long)totalCount, (long)workspaceCount];
    self.heroStatusPillLabel.accessibilityLabel = self.heroStatusPillLabel.text;
    [self pp_refreshTableHeaderHeight];
}

- (void)pp_handleDashboardHeroPrimaryAction {
    UserModel *dashboardUser = [self pp_activeDashboardUser];
    if ([self pp_isDeliveryCompanyOnlyDashboardForUser:dashboardUser] && self.isDeliveryCompanyMode) {
        [self pp_openDeliveryCompanyDashboard];
        return;
    }
    [PPFunc pp_playTapEffect];

    NSInteger fulfillmentCount = [self pp_dashboardHeroFulfillmentActionCount];
    NSInteger deliveryCount = [self pp_dashboardHeroDeliveryActionCount];
    NSInteger deliveryCompanyCount = [self pp_dashboardHeroDeliveryCompanyActionCount];
    BOOL canOpenFulfillment = [self pp_canManageFulfillment];
    BOOL canOpenDelivery = [self pp_canManageDelivery];

    if (fulfillmentCount > 0 && canOpenFulfillment) {
        [self pp_markQuickActionKindSeen:PPAdminQuickActionSignalFulfillment];
        PPFulfillmentListViewController *vc = [[PPFulfillmentListViewController alloc] init];
        [self.navigationController pushViewController:vc animated:YES];
        return;
    }

    if (deliveryCount > 0 && canOpenDelivery) {
        [self pp_markQuickActionKindSeen:PPAdminQuickActionSignalDelivery];
        PPDeliveryDriverDashboardHostController *vc = [[PPDeliveryDriverDashboardHostController alloc] init];
        [self.navigationController pushViewController:vc animated:YES];
        return;
    }

    if (deliveryCompanyCount > 0 && self.isDeliveryCompanyMode) {
        [self pp_openDeliveryCompanyDashboard];
        return;
    }

    if ([self pp_canManageMarketplace]) {
        PPProviderMarketItemsViewController *vc = [self pp_marketItemsController];
        [self.navigationController pushViewController:vc animated:YES];
        return;
    }

    if ([self pp_canManagePharmacy]) {
        PPPharmacyMedicinesViewController *vc = [[PPPharmacyMedicinesViewController alloc] init];
        [self.navigationController pushViewController:vc animated:YES];
        return;
    }

    if ([self pp_canManageServices]) {
        PPServicesListViewController *vc = [[PPServicesListViewController alloc] init];
        [self.navigationController pushViewController:vc animated:YES];
        return;
    }

    if ([self pp_canManageVets]) {
        PPVetsListViewController *vc = [[PPVetsListViewController alloc] init];
        [self.navigationController pushViewController:vc animated:YES];
        return;
    }

    if ([self pp_hasDeliveryCompanyWorkspaceForUser:dashboardUser]) {
        if (self.isDeliveryCompanyMode) {
            [self pp_openDeliveryCompanyDashboard];
        } else {
            PPDeliveryCompanySetupViewController *vc = [[PPDeliveryCompanySetupViewController alloc] init];
            [self.navigationController pushViewController:vc animated:YES];
        }
        return;
    }

    if (canOpenDelivery) {
        PPDeliveryDriverDashboardHostController *vc = [[PPDeliveryDriverDashboardHostController alloc] init];
        [self.navigationController pushViewController:vc animated:YES];
        return;
    }

    if ([self pp_canManageAdoption]) {
        PPAdoptPetsListViewController *vc = [[PPAdoptPetsListViewController alloc] init];
        [self.navigationController pushViewController:vc animated:YES];
        return;
    }

    NotificationsListViewController *vc = [[NotificationsListViewController alloc] init];
    [self.navigationController pushViewController:vc animated:YES];
}

- (NSString *)pp_accessSummaryForUser:(UserModel *)user {
    if ([self pp_isDeliveryCompanyOnlyDashboardForUser:user] && self.isDeliveryCompanyMode) {
        NSString *companyName = self.deliveryCompanyName.length
            ? self.deliveryCompanyName
            : kLang(@"DeliveryCompany_Title");
        NSString *role = PPDeliveryCompanyRoleDisplayName(self.memberRole);
        NSString *access = self.deliveryCompanyContext.isDriver
            ? kLang(@"DeliveryCompany_DashboardShell_DriverAccess")
            : (self.deliveryCompanyContext.isViewer
               ? kLang(@"DeliveryCompany_DashboardShell_ViewerAccess")
               : kLang(@"DeliveryCompany_DashboardShell_OperationsAccess"));
        return [NSString stringWithFormat:kLang(@"DeliveryCompany_DashboardShell_Access_Format"),
                                          companyName,
                                          role,
                                          access];
    }
    if (!user) return @"";
    //return kLang(@"AdminDashboard_FullControl");
    NSMutableArray<NSString *> *parts = [[self pp_dashboardWorkspaceTitlesForUser:user includeDeliveryCompany:YES] mutableCopy];
    [parts addObject:kLang(@"Notifications")];
    [parts addObject:kLang(@"Settings")];
    return [parts componentsJoinedByString:@" • "];
}

- (XLFormRowDescriptor *)pp_rowDescriptorForIndexPath:(NSIndexPath *)indexPath {
    if (!indexPath) return nil;
    if (indexPath.section >= self.form.formSections.count) return nil;
    XLFormSectionDescriptor *section = self.form.formSections[indexPath.section];
    if (indexPath.row >= section.formRows.count) return nil;
    return section.formRows[indexPath.row];
}

- (NSString *)pp_formSectionTitleAtIndex:(NSInteger)section {
    if (section < 0 || section >= self.form.formSections.count) return @"";
    XLFormSectionDescriptor *formSection = self.form.formSections[section];
    return formSection.title ?: @"";
}

- (void)pp_playDashboardEntranceIfNeeded {
    [self pp_startHeaderAccentMotionIfNeeded];

    if (self.didPlayDashboardEntrance || self.view.window == nil) {
        return;
    }

    self.didPlayDashboardEntrance = YES;

    // Fade in ambient background glows
    NSArray<UIView *> *glows = @[self.bgAmbientGlow1 ?: [UIView new], self.bgAmbientGlow2 ?: [UIView new], self.bgAmbientGlow3 ?: [UIView new]];
    for (UIView *glow in glows) {
        if (!glow.superview) continue;
        glow.alpha = 0.0;
        glow.transform = CGAffineTransformMakeScale(0.8, 0.8);
    }
    [UIView animateWithDuration:1.2 delay:0.0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        for (UIView *glow in glows) {
            if (!glow.superview) continue;
            glow.alpha = 1.0;
            glow.transform = CGAffineTransformIdentity;
        }
    } completion:nil];

NSArray<UIView *> *headerViews = @[self.headerCard ?: [UIView new], self.priorityNotificationCard ?: [UIView new], self.priorityFulfillmentCard ?: [UIView new], self.quickActionsView ?: [UIView new], self.subscriptionFooterCard ?: [UIView new]];
    [headerViews enumerateObjectsUsingBlock:^(UIView *view, NSUInteger idx, __unused BOOL *stop) {
        view.alpha = 0.0;
        view.transform = CGAffineTransformMakeTranslation(0, 18);
        [UIView animateWithDuration:0.62
                            delay:0.06 * idx
             usingSpringWithDamping:0.90
              initialSpringVelocity:0.35
                            options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState
                         animations:^{
            view.alpha = 1.0;
            view.transform = CGAffineTransformIdentity;
        } completion:nil];
    }];

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.08 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self.quickActionsDeckView animateEntrance];
        [self pp_animateVisibleCellsModern];
    });
}

- (void)pp_startHeaderAccentMotionIfNeeded {
    [self.heroSurfaceView startMotion];
    if (self.didStartHeaderAccentMotion) return;

    if (UIAccessibilityIsReduceMotionEnabled()) {
          self.heroLiveLineView.alpha = 1.0;
        self.heroAvatarPulseView.alpha = 1.0;
        self.heroAvatarContainerView.transform = CGAffineTransformIdentity;


        for (UIView *view in self.heroOrbitRingViews) {
            view.alpha = 0.92;
            view.transform = CGAffineTransformIdentity;
        }

        return;
    }

    self.didStartHeaderAccentMotion = YES;

    [self.heroOrbitRingViews enumerateObjectsUsingBlock:^(UIView *view, NSUInteger idx, __unused BOOL *stop) {
        if (!view.superview) return;

        CABasicAnimation *orbitRotation = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
        orbitRotation.fromValue = @0.0;
        orbitRotation.toValue = @((idx == 0) ? (M_PI * 2.0) : -(M_PI * 2.0));
        orbitRotation.duration = (idx == 0) ? 5.8 : 7.2;
        orbitRotation.repeatCount = HUGE_VALF;
        orbitRotation.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
        [view.layer addAnimation:orbitRotation forKey:@"pp.dashboard.hero.orbit.rotation"];

        CABasicAnimation *orbitOpacity = [CABasicAnimation animationWithKeyPath:@"opacity"];
        orbitOpacity.toValue = @((idx == 0) ? 0.92 : 0.38);
        orbitOpacity.duration = (idx == 0) ? 2.6 : 3.4;
        orbitOpacity.autoreverses = YES;
        orbitOpacity.repeatCount = HUGE_VALF;
        orbitOpacity.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [view.layer addAnimation:orbitOpacity forKey:@"pp.dashboard.hero.orbit.opacity"];
    }];

    if (self.heroLiveLineView.superview) {
        CABasicAnimation *lineOpacity = [CABasicAnimation animationWithKeyPath:@"opacity"];
        lineOpacity.toValue = @0.82;
        lineOpacity.duration = 2.6;
        lineOpacity.autoreverses = YES;
        lineOpacity.repeatCount = HUGE_VALF;
        lineOpacity.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [self.heroLiveLineView.layer addAnimation:lineOpacity forKey:@"pp.dashboard.hero.line.opacity"];

        CABasicAnimation *lineScale = [CABasicAnimation animationWithKeyPath:@"transform.scale.x"];
        lineScale.toValue = @0.52;
        lineScale.duration = 3.0;
        lineScale.autoreverses = YES;
        lineScale.repeatCount = HUGE_VALF;
        lineScale.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [self.heroLiveLineView.layer addAnimation:lineScale forKey:@"pp.dashboard.hero.line.scale"];
    }

    if (self.heroAvatarPulseView.superview) {
        CABasicAnimation *pulseScale = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
        pulseScale.toValue = @1.11;
        pulseScale.duration = 3.2;
        pulseScale.autoreverses = YES;
        pulseScale.repeatCount = HUGE_VALF;
        pulseScale.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [self.heroAvatarPulseView.layer addAnimation:pulseScale forKey:@"pp.dashboard.hero.avatar.scale"];

        CABasicAnimation *pulseOpacity = [CABasicAnimation animationWithKeyPath:@"opacity"];
        pulseOpacity.toValue = @0.78;
        pulseOpacity.duration = 3.2;
        pulseOpacity.autoreverses = YES;
        pulseOpacity.repeatCount = HUGE_VALF;
        pulseOpacity.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [self.heroAvatarPulseView.layer addAnimation:pulseOpacity forKey:@"pp.dashboard.hero.avatar.opacity"];
    }

    if (self.heroAvatarContainerView.superview) {
        CABasicAnimation *containerScale = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
        containerScale.toValue = @1.045;
        containerScale.duration = 3.4;
        containerScale.autoreverses = YES;
        containerScale.repeatCount = HUGE_VALF;
        containerScale.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [self.heroAvatarContainerView.layer addAnimation:containerScale forKey:@"pp.dashboard.hero.avatar.container.scale"];
    }

}

- (void)pp_stopHeaderAccentMotion {
    [self.heroSurfaceView stopMotion];
     [self.heroLiveLineView.layer removeAnimationForKey:@"pp.dashboard.hero.line.opacity"];
    [self.heroLiveLineView.layer removeAnimationForKey:@"pp.dashboard.hero.line.scale"];
    [self.heroAvatarPulseView.layer removeAnimationForKey:@"pp.dashboard.hero.avatar.scale"];
    [self.heroAvatarPulseView.layer removeAnimationForKey:@"pp.dashboard.hero.avatar.opacity"];
    [self.heroAvatarContainerView.layer removeAnimationForKey:@"pp.dashboard.hero.avatar.container.scale"];
    [self.heroStatusDotView.layer removeAnimationForKey:@"pp.dashboard.hero.status.pulse"];
    for (UIView *view in self.heroOrbitRingViews) {
        [view.layer removeAnimationForKey:@"pp.dashboard.hero.orbit.rotation"];
        [view.layer removeAnimationForKey:@"pp.dashboard.hero.orbit.opacity"];
    }

    self.didStartHeaderAccentMotion = NO;
}


#pragma mark - Pulse Command Center SwiftUI Bridge

- (void)pp_installCommandCenterSurfaceIfNeeded {
    if (self.commandCenterSurfaceController) {
        // The XLForm remains alive for its established permission-aware routes and
        // listeners, but never regains visual or accessibility ownership when a
        // dashboard lifecycle refresh rebuilds its data.
        self.tableView.hidden = YES;
        self.tableView.accessibilityElementsHidden = YES;
        [self.view bringSubviewToFront:self.commandCenterSurfaceController.view];
        return;
    }

    PPProCommandCenterSurfaceController *surface = [[PPProCommandCenterSurfaceController alloc] init];
    surface.delegate = self;
    self.commandCenterSurfaceController = surface;

    [self addChildViewController:surface];
    surface.view.translatesAutoresizingMaskIntoConstraints = NO;
    surface.view.backgroundColor = UIColor.clearColor;
    [self.view addSubview:surface.view];
    [NSLayoutConstraint activateConstraints:@[
        [surface.view.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [surface.view.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [surface.view.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [surface.view.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
    [surface didMoveToParentViewController:self];

    // XLForm remains the authoritative routing layer under the SwiftUI surface.
    self.tableView.hidden = YES;
    self.tableView.accessibilityElementsHidden = YES;
    [self pp_refreshCommandCenterSnapshot];
}

- (PPProCommandCapabilityDescriptor *)pp_commandCapabilityWithIdentifier:(NSString *)identifier
                                                                   title:(NSString *)title
                                                                subtitle:(NSString *)subtitle
                                                              symbolName:(NSString *)symbolName
                                                                routeTag:(NSString *)routeTag
                                                             actionCount:(NSInteger)actionCount
                                                                readOnly:(BOOL)readOnly {
    PPProCommandCapabilityDescriptor *capability = [[PPProCommandCapabilityDescriptor alloc] init];
    capability.identifier = identifier ?: @"";
    capability.title = title ?: @"";
    capability.subtitle = subtitle ?: @"";
    capability.symbolName = symbolName ?: @"circle.grid.2x2.fill";
    capability.routeTag = routeTag ?: @"";
    capability.actionCount = MAX(0, actionCount);
    capability.isReadOnly = readOnly;
    return capability;
}

- (PPProCommandSignalDescriptor *)pp_commandSignalWithIdentifier:(NSString *)identifier
                                           capabilityIdentifiers:(NSArray<NSString *> *)capabilityIdentifiers
                                                          title:(NSString *)title
                                                       subtitle:(NSString *)subtitle
                                                     symbolName:(NSString *)symbolName
                                                       routeTag:(NSString *)routeTag
                                                     badgeCount:(NSInteger)badgeCount
                                                       priority:(NSInteger)priority
                                                         unseen:(BOOL)unseen {
    PPProCommandSignalDescriptor *signal = [[PPProCommandSignalDescriptor alloc] init];
    signal.identifier = identifier ?: @"";
    signal.capabilityIdentifiers = capabilityIdentifiers ?: @[];
    signal.title = title ?: @"";
    signal.subtitle = subtitle ?: @"";
    signal.symbolName = symbolName ?: @"bolt.fill";
    signal.routeTag = routeTag ?: @"";
    signal.badgeCount = MAX(0, badgeCount);
    signal.priorityRawValue = MAX(0, MIN(2, priority));
    signal.isUnseen = unseen;
    return signal;
}

- (PPProCommandActionDescriptor *)pp_workspaceCommandActionTargetWithSignalIdentifier:(NSString *)signalIdentifier
                                                                    capabilityIdentifier:(NSString *)capabilityIdentifier
                                                                         workspaceRouteTag:(NSString *)workspaceRouteTag
                                                                    workspaceActionTitle:(NSString *)workspaceActionTitle
                                                                                 priority:(NSInteger)priority {
    PPProCommandActionDescriptor *target = [[PPProCommandActionDescriptor alloc] init];
    target.signalIdentifier = signalIdentifier ?: @"";
    target.capabilityIdentifier = capabilityIdentifier ?: @"";
    target.actionKind = @"workspace";
    target.interactionKind = @"workspace";
    target.priorityRawValue = MAX(0, MIN(2, priority));
    target.primaryActionTitle = workspaceActionTitle ?: @"";
    target.workspaceRouteTag = workspaceRouteTag ?: @"";
    target.isConcreteTarget = NO;
    target.isPrimaryActionPermitted = target.workspaceRouteTag.length > 0;
    return target;
}

- (PPProCommandActionDescriptor *)pp_resolveCommandActionTargetForSignalIdentifier:(NSString *)signalIdentifier
                                                               capabilityIdentifier:(NSString *)capabilityIdentifier
                                                                    workspaceRouteTag:(NSString *)workspaceRouteTag
                                                               workspaceActionTitle:(NSString *)workspaceActionTitle
                                                                            priority:(NSInteger)priority {
    PPProCommandActionDescriptor *target = [self pp_workspaceCommandActionTargetWithSignalIdentifier:signalIdentifier
                                                                                   capabilityIdentifier:capabilityIdentifier
                                                                                        workspaceRouteTag:workspaceRouteTag
                                                                                   workspaceActionTitle:workspaceActionTitle
                                                                                                priority:priority];

    // Notifications are read-only navigation, not a lifecycle mutation. The inbox
    // resolves the newest unread model from its authenticated live snapshot.
    if ([signalIdentifier isEqualToString:@"notifications"]) {
        target.actionKind = @"notification.openNewestUnread";
        target.interactionKind = @"primary";
        target.primaryActionTitle = kLang(@"PulseCommand_OpenNewestUnreadAlert");
        target.workspaceActionTitle = kLang(@"PulseCommand_ViewAllNotifications");
        target.isPrimaryActionPermitted = target.workspaceRouteTag.length > 0;
        return target;
    }

    if ([signalIdentifier isEqualToString:@"fulfillment"]) {
        PPFulfillmentModel *model = [self pp_highestPriorityActionableFulfillment];
        NSString *actionKind = [self pp_fulfillmentActionKindForModel:model];
        if (model.fulfillmentID.length > 0 && actionKind.length > 0) {
            target.actionKind = actionKind;
            target.interactionKind = @"primary";
            target.entityID = model.fulfillmentID;
            target.fulfillmentID = model.fulfillmentID;
            target.expectedStatus = model.status ?: @"";
            target.primaryActionTitle = [self pp_primaryActionTitleForFulfillment:model];
            target.detailsActionTitle = kLang(@"Fulfillment_DetailTitle");
            NSString *itemCount = [NSString stringWithFormat:kLang(@"Items_Count"), (long)model.itemCount];
            NSString *amount = PPProCommandFormattedAmount(model.subtotal, model.currency);
            target.detailRows = @[
                PPProCommandDetail(@"order", kLang(@"PulseCommand_TargetOrder"),
                                   model.parentOrderNumber.length > 0 ? model.parentOrderNumber : model.parentOrderId,
                                   @"number.square.fill"),
                PPProCommandDetail(@"status", kLang(@"PulseCommand_LatestStatus"), model.statusDisplayName, @"clock.badge.checkmark.fill"),
                PPProCommandDetail(@"itemsAmount", kLang(@"PulseCommand_ItemsAndAmount"),
                                   [NSString stringWithFormat:@"%@ · %@", itemCount, amount],
                                   @"shippingbox.fill"),
            ];
            NSMutableArray<PPProCommandQuickActionDescriptor *> *quickActions = [NSMutableArray array];
            if (![actionKind isEqualToString:@"fulfillment.reject"] &&
                [model.availableActions containsObject:@"reject"]) {
                [quickActions addObject:PPProCommandQuickAction(@"fulfillment.reject", kLang(@"Fulfillment_Reject"), @"xmark.circle.fill", YES)];
            }
            if (![actionKind isEqualToString:@"fulfillment.cancel_request"] &&
                [model.availableActions containsObject:@"cancel_request"]) {
                [quickActions addObject:PPProCommandQuickAction(@"fulfillment.cancel_request", kLang(@"Fulfillment_CancelRequest"), @"trash.fill", YES)];
            }
            target.quickActions = quickActions.copy;
            target.isConcreteTarget = YES;
            target.isPrimaryActionPermitted = YES;
        }
        return target;
    }

    if ([signalIdentifier isEqualToString:@"delivery"]) {
        PPDeliveryOrderModel *order = [self pp_highestPriorityActionableDeliveryOrder];
        NSString *actionKind = [self pp_deliveryActionKindForOrder:order];
        if (order.orderId.length > 0 && actionKind.length > 0) {
            target.actionKind = actionKind;
            target.interactionKind = @"primary";
            target.entityID = order.orderId;
            target.orderID = order.orderId;
            target.expectedStatus = order.deliveryStatus ?: @"";
            target.primaryActionTitle = [self pp_primaryActionTitleForDeliveryActionKind:actionKind];
            target.detailsActionTitle = kLang(@"OrderDetails");
            NSString *itemCount = [NSString stringWithFormat:kLang(@"Items_Count"), (long)order.items.count];
            target.detailRows = @[
                PPProCommandDetail(@"order", kLang(@"PulseCommand_TargetOrder"), order.bestOrderNumber, @"number.square.fill"),
                PPProCommandDetail(@"status", kLang(@"PulseCommand_LatestStatus"), order.displayStatus, @"clock.badge.checkmark.fill"),
                PPProCommandDetail(@"itemsAmount", kLang(@"PulseCommand_ItemsAndAmount"),
                                   [NSString stringWithFormat:@"%@ · %@", itemCount, order.formattedTotal],
                                   @"shippingbox.fill"),
                PPProCommandDetail(@"location", kLang(@"PulseCommand_DeliveryLocation"),
                                   order.pp_visibleCustomerLocationSummary,
                                   @"location.fill"),
            ];
            NSString *currentUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
            if (order.canCancel && currentUID.length > 0 && [order.deliveryUserId isEqualToString:currentUID]) {
                target.quickActions = @[
                    PPProCommandQuickAction(@"delivery.cancel", kLang(@"Cancel"), @"trash.fill", YES),
                ];
            }
            target.isConcreteTarget = YES;
            target.isPrimaryActionPermitted = YES;
        }
        return target;
    }

    if ([signalIdentifier isEqualToString:@"deliveryCompany"]) {
        PPDeliveryCompanyRequest *request = [self pp_highestPriorityActionableDeliveryCompanyRequest];
        NSString *actionKind = [self pp_deliveryCompanyActionKindForRequest:request];
        PPDeliveryCompanyProfile *profile = self.deliveryCompanyContext;
        if (request.requestID.length > 0 && actionKind.length > 0 && profile.companyID.length > 0) {
            target.actionKind = actionKind;
            target.interactionKind = @"primary";
            target.entityID = request.requestID;
            target.requestID = request.requestID;
            target.orderID = request.orderID ?: @"";
            target.companyID = profile.companyID;
            target.expectedStatus = request.status ?: @"";
            target.primaryActionTitle = [self pp_primaryActionTitleForDeliveryCompanyActionKind:actionKind];
            target.detailsActionTitle = kLang(@"DeliveryCompany_Detail_NavTitle");
            target.detailRows = @[
                PPProCommandDetail(@"order", kLang(@"PulseCommand_TargetOrder"), request.bestOrderNumber, @"number.square.fill"),
                PPProCommandDetail(@"status", kLang(@"PulseCommand_LatestStatus"), request.statusDisplayName, @"clock.badge.checkmark.fill"),
                PPProCommandDetail(@"fee", kLang(@"DeliveryCompany_Detail_Fee"), request.formattedFee, @"banknote.fill"),
                PPProCommandDetail(@"location", kLang(@"PulseCommand_DeliveryLocation"), request.dropoffSummary, @"location.fill"),
            ];
            if (profile.canDispatch && [request.status isEqualToString:PPDeliveryCompanyStatusOffered]) {
                target.quickActions = @[
                    PPProCommandQuickAction(@"deliveryCompany.reject", kLang(@"DeliveryCompany_Action_Reject"), @"xmark.circle.fill", YES),
                ];
            } else if (profile.canDispatch &&
                       ([request.status isEqualToString:PPDeliveryCompanyStatusAccepted] ||
                        [request.status isEqualToString:PPDeliveryCompanyStatusAssigned])) {
                target.quickActions = @[
                    PPProCommandQuickAction(@"deliveryCompany.cancel", kLang(@"DeliveryCompany_Action_Cancel"), @"trash.fill", YES),
                ];
            }
            target.isConcreteTarget = YES;
            target.isPrimaryActionPermitted = YES;
        }
        return target;
    }

    return target;
}

- (nullable NSString *)pp_fulfillmentActionKindForModel:(PPFulfillmentModel *)model {
    if (![model isKindOfClass:PPFulfillmentModel.class] || model.fulfillmentID.length == 0 || model.isTerminal) {
        return nil;
    }
    NSString *action = model.availableActions.firstObject;
    return action.length > 0 ? [@"fulfillment." stringByAppendingString:action] : nil;
}

- (NSString *)pp_primaryActionTitleForFulfillment:(PPFulfillmentModel *)model {
    NSString *title = [model nextActionForStatus];
    return title.length > 0 ? title : kLang(@"PulseCommand_ReviewFulfillment");
}

- (NSInteger)pp_actionPriorityForFulfillment:(PPFulfillmentModel *)model {
    NSString *actionKind = [self pp_fulfillmentActionKindForModel:model];
    if ([actionKind isEqualToString:@"fulfillment.accept"]) return 600;
    if ([actionKind isEqualToString:@"fulfillment.start_preparing"]) return 500;
    if ([actionKind isEqualToString:@"fulfillment.mark_ready"]) return 400;
    if ([actionKind isEqualToString:@"fulfillment.request_delivery"]) return 300;
    if ([actionKind isEqualToString:@"fulfillment.confirm_handover"]) return 200;
    if ([actionKind isEqualToString:@"fulfillment.cancel_request"]) return 100;
    return 0;
}

- (nullable PPFulfillmentModel *)pp_highestPriorityActionableFulfillment {
    PPFulfillmentModel *selected = nil;
    NSInteger selectedPriority = NSIntegerMin;
    for (PPFulfillmentModel *model in self.actionableFulfillments ?: @[]) {
        if (![self pp_fulfillmentActionKindForModel:model].length) {
            continue;
        }
        NSInteger priority = [self pp_actionPriorityForFulfillment:model];
        if (!selected || priority > selectedPriority) {
            selected = model;
            selectedPriority = priority;
        }
    }
    return selected;
}

- (BOOL)pp_deliveryOrderBelongsToCurrentDeliveryUser:(PPDeliveryOrderModel *)order {
    NSString *currentUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    if (currentUID.length == 0) {
        return NO;
    }
    if (order.canAcceptDelivery) {
        return order.deliveryUserId.length == 0;
    }
    return order.deliveryUserId.length > 0 && [order.deliveryUserId isEqualToString:currentUID];
}

- (nullable NSString *)pp_deliveryActionKindForOrder:(PPDeliveryOrderModel *)order {
    if (![order isKindOfClass:PPDeliveryOrderModel.class] || order.orderId.length == 0 || order.isTerminal ||
        ![self pp_deliveryOrderBelongsToCurrentDeliveryUser:order]) {
        return nil;
    }
    if (order.canAcceptDelivery) return @"delivery.accept";
    if (order.canConfirmPackageHandover) return @"delivery.confirm_handover";
    if (order.canMarkInTransit) return @"delivery.mark_in_transit";
    if (order.canMarkDelivered) return @"delivery.mark_delivered";
    if (order.canCollectCashPayment) return @"delivery.collect_cash";
    if (order.canMarkCompleted) return @"delivery.mark_completed";
    return nil;
}

- (NSString *)pp_primaryActionTitleForDeliveryActionKind:(NSString *)actionKind {
    if ([actionKind isEqualToString:@"delivery.accept"]) return kLang(@"AcceptDelivery");
    if ([actionKind isEqualToString:@"delivery.confirm_handover"]) return kLang(@"PickUpFromStore");
    if ([actionKind isEqualToString:@"delivery.mark_in_transit"]) return kLang(@"Deliv_StartTransit");
    if ([actionKind isEqualToString:@"delivery.mark_delivered"]) return kLang(@"MarkAsDelivered");
    if ([actionKind isEqualToString:@"delivery.collect_cash"]) return kLang(@"CollectCashPayment");
    if ([actionKind isEqualToString:@"delivery.mark_completed"]) return kLang(@"Deliv_CompleteOrder");
    return kLang(@"OrderDetails");
}

- (NSInteger)pp_actionPriorityForDeliveryOrder:(PPDeliveryOrderModel *)order {
    NSString *actionKind = [self pp_deliveryActionKindForOrder:order];
    if ([actionKind isEqualToString:@"delivery.mark_delivered"]) return 600;
    if ([actionKind isEqualToString:@"delivery.collect_cash"]) return 500;
    if ([actionKind isEqualToString:@"delivery.mark_completed"]) return 400;
    if ([actionKind isEqualToString:@"delivery.mark_in_transit"]) return 300;
    if ([actionKind isEqualToString:@"delivery.confirm_handover"]) return 200;
    if ([actionKind isEqualToString:@"delivery.accept"]) return 100;
    return 0;
}

- (nullable PPDeliveryOrderModel *)pp_highestPriorityActionableDeliveryOrder {
    NSMutableDictionary<NSString *, PPDeliveryOrderModel *> *ordersByID = [NSMutableDictionary dictionary];
    for (PPDeliveryOrderModel *order in self.deliveryOpenActionableOrders ?: @[]) {
        if (order.orderId.length > 0) ordersByID[order.orderId] = order;
    }
    for (PPDeliveryOrderModel *order in self.deliveryAssignedActionableOrders ?: @[]) {
        if (order.orderId.length > 0) ordersByID[order.orderId] = order;
    }

    PPDeliveryOrderModel *selected = nil;
    NSInteger selectedPriority = NSIntegerMin;
    for (PPDeliveryOrderModel *order in ordersByID.allValues) {
        if (![self pp_deliveryActionKindForOrder:order].length) {
            continue;
        }
        NSInteger priority = [self pp_actionPriorityForDeliveryOrder:order];
        if (!selected || priority > selectedPriority) {
            selected = order;
            selectedPriority = priority;
        }
    }
    return selected;
}

- (nullable NSString *)pp_deliveryCompanyActionKindForRequest:(PPDeliveryCompanyRequest *)request {
    PPDeliveryCompanyProfile *profile = self.deliveryCompanyContext;
    if (![request isKindOfClass:PPDeliveryCompanyRequest.class] || request.requestID.length == 0 ||
        profile.companyID.length == 0 || profile.isViewer) {
        return nil;
    }

    if (profile.canDispatch) {
        if ([request.status isEqualToString:PPDeliveryCompanyStatusOffered]) return @"deliveryCompany.accept";
        if ([request.status isEqualToString:PPDeliveryCompanyStatusAccepted]) return @"deliveryCompany.assign";
        if ([request.status isEqualToString:PPDeliveryCompanyStatusAssigned]) return @"deliveryCompany.reassign";
        if ([request.status isEqualToString:PPDeliveryCompanyStatusDelivered]) return @"deliveryCompany.complete";
        return nil;
    }

    if (profile.isDriver) {
        NSString *currentUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
        if (request.assignedDriverUID.length > 0 && ![request.assignedDriverUID isEqualToString:currentUID]) {
            return nil;
        }
        NSString *nextStatus = request.nextDriverStatus;
        if ([nextStatus isEqualToString:PPDeliveryCompanyStatusPickedUp]) return @"deliveryCompany.mark_picked_up";
        if ([nextStatus isEqualToString:PPDeliveryCompanyStatusInTransit]) return @"deliveryCompany.mark_in_transit";
        if ([nextStatus isEqualToString:PPDeliveryCompanyStatusDelivered]) return @"deliveryCompany.mark_delivered";
    }
    return nil;
}

- (NSString *)pp_primaryActionTitleForDeliveryCompanyActionKind:(NSString *)actionKind {
    if ([actionKind isEqualToString:@"deliveryCompany.accept"]) return kLang(@"DeliveryCompany_Action_Accept");
    if ([actionKind isEqualToString:@"deliveryCompany.assign"]) return kLang(@"DeliveryCompany_Action_Assign");
    if ([actionKind isEqualToString:@"deliveryCompany.reassign"]) return kLang(@"DeliveryCompany_Action_Reassign");
    if ([actionKind isEqualToString:@"deliveryCompany.complete"]) return kLang(@"DeliveryCompany_Action_Complete");
    if ([actionKind isEqualToString:@"deliveryCompany.mark_picked_up"]) return kLang(@"DeliveryCompany_Action_PickedUp");
    if ([actionKind isEqualToString:@"deliveryCompany.mark_in_transit"]) return kLang(@"DeliveryCompany_Action_InTransit");
    if ([actionKind isEqualToString:@"deliveryCompany.mark_delivered"]) return kLang(@"DeliveryCompany_Action_Delivered");
    return kLang(@"DeliveryCompany_Detail_NavTitle");
}

- (NSInteger)pp_actionPriorityForDeliveryCompanyRequest:(PPDeliveryCompanyRequest *)request {
    NSString *actionKind = [self pp_deliveryCompanyActionKindForRequest:request];
    if ([actionKind isEqualToString:@"deliveryCompany.accept"]) return 700;
    if ([actionKind isEqualToString:@"deliveryCompany.assign"]) return 600;
    if ([actionKind isEqualToString:@"deliveryCompany.mark_delivered"]) return 500;
    if ([actionKind isEqualToString:@"deliveryCompany.mark_in_transit"]) return 400;
    if ([actionKind isEqualToString:@"deliveryCompany.mark_picked_up"]) return 300;
    if ([actionKind isEqualToString:@"deliveryCompany.complete"]) return 200;
    if ([actionKind isEqualToString:@"deliveryCompany.reassign"]) return 100;
    return 0;
}

- (nullable PPDeliveryCompanyRequest *)pp_highestPriorityActionableDeliveryCompanyRequest {
    PPDeliveryCompanyRequest *selected = nil;
    NSInteger selectedPriority = NSIntegerMin;
    for (PPDeliveryCompanyRequest *request in self.deliveryCompanyDashboardRequests ?: @[]) {
        if (![self pp_deliveryCompanyActionKindForRequest:request].length) {
            continue;
        }
        NSInteger priority = [self pp_actionPriorityForDeliveryCompanyRequest:request];
        if (!selected || priority > selectedPriority) {
            selected = request;
            selectedPriority = priority;
        }
    }
    return selected;
}

- (void)pp_executeCommandCenterActionTarget:(PPProCommandActionDescriptor *)target {
    if (![self pp_activeDashboardUser]) {
        return;
    }
    if (self.isExecutingCommandCenterAction) {
        return;
    }
    self.isExecutingCommandCenterAction = YES;

    if (![target isKindOfClass:PPProCommandActionDescriptor.class] || !target.isPrimaryActionPermitted) {
        [self pp_refreshPulseAfterInvalidActionTarget];
        return;
    }

    if ([target.actionKind hasPrefix:@"fulfillment."] && ![self pp_canManageFulfillment]) {
        [self pp_refreshPulseAfterInvalidActionTarget];
        return;
    }
    if ([target.interactionKind isEqualToString:@"quickAction"]) {
        [self pp_executeCommandCenterQuickActionTarget:target];
        return;
    }

    if ([target.actionKind isEqualToString:@"notification.openNewestUnread"]) {
        // This is read-only navigation. The existing XLForm route remains the
        // permission-aware owner, then the inbox selects the newest unread item
        // from its authenticated, newest-first live snapshot.
        XLFormRowDescriptor *inboxRow = [self.form formRowWithTag:@"notificationsInbox"];
        if (!inboxRow.action.formBlock) {
            [self pp_refreshPulseAfterInvalidActionTarget];
            return;
        }

        [self pp_routeCommandCenterRoute:@"notificationsInbox"];
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;

            UIViewController *topController = strongSelf.navigationController.topViewController;
            if (![topController isKindOfClass:NotificationsListViewController.class]) {
                [strongSelf pp_refreshPulseAfterInvalidActionTarget];
                return;
            }

            NotificationsListViewController *inbox = (NotificationsListViewController *)topController;
            [inbox pp_openNewestUnreadNotificationWhenReady];
            [strongSelf pp_finishCommandCenterActionNavigation];
        });
        return;
    }

    if ([target.actionKind isEqualToString:@"workspace"]) {
        [self pp_routeCommandCenterRoute:target.workspaceRouteTag];
        [self pp_finishCommandCenterActionNavigation];
        return;
    }

    __weak typeof(self) weakSelf = self;
    BOOL opensDetailsOnly = [target.interactionKind isEqualToString:@"details"];
    if ([target.actionKind hasPrefix:@"fulfillment."] && target.fulfillmentID.length > 0) {
        [[PPFulfillmentManager sharedManager] fetchFulfillmentWithID:target.fulfillmentID completion:^(PPFulfillmentModel * _Nullable model, NSError * _Nullable error) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            NSString *currentActionKind = [strongSelf pp_fulfillmentActionKindForModel:model];
            BOOL canManageFulfillment = [strongSelf pp_canActOnFulfillment:model];
            BOOL actionRemainsCurrent = opensDetailsOnly || [currentActionKind isEqualToString:target.actionKind];
            BOOL statusRemainsCurrent = opensDetailsOnly || target.expectedStatus.length == 0 ||
                [model.status isEqualToString:target.expectedStatus];
            if (error || !model || !canManageFulfillment || !actionRemainsCurrent || !statusRemainsCurrent) {
                [strongSelf pp_refreshPulseAfterInvalidActionTarget];
                return;
            }
            [PPFunc pp_playTapEffect];
            PPFulfillmentDetailViewController *controller = [[PPFulfillmentDetailViewController alloc] initWithModel:model];
            [strongSelf.navigationController pushViewController:controller animated:YES];
            [strongSelf pp_finishCommandCenterActionNavigation];
        }];
        return;
    }

    if ([target.actionKind hasPrefix:@"delivery."] && target.orderID.length > 0) {
        [[PPDeliveryManager shared] fetchDeliveryOrderWithID:target.orderID completion:^(PPDeliveryOrderModel * _Nullable order, NSError * _Nullable error) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            NSString *currentActionKind = [strongSelf pp_deliveryActionKindForOrder:order];
            BOOL actionRemainsCurrent = opensDetailsOnly || [currentActionKind isEqualToString:target.actionKind];
            BOOL statusRemainsCurrent = opensDetailsOnly || target.expectedStatus.length == 0 ||
                [order.deliveryStatus isEqualToString:target.expectedStatus];
            if (error || !order || ![strongSelf pp_canManageDelivery] ||
                ![strongSelf pp_deliveryOrderBelongsToCurrentDeliveryUser:order] ||
                !actionRemainsCurrent || !statusRemainsCurrent) {
                [strongSelf pp_refreshPulseAfterInvalidActionTarget];
                return;
            }
            [PPFunc pp_playTapEffect];
            PPDeliveryOrderDetailViewController *controller = [[PPDeliveryOrderDetailViewController alloc] initWithOrder:order];
            [strongSelf.navigationController pushViewController:controller animated:YES];
            [strongSelf pp_finishCommandCenterActionNavigation];
        }];
        return;
    }

    if ([target.actionKind hasPrefix:@"deliveryCompany."] && target.requestID.length > 0) {
        PPDeliveryCompanyProfile *profile = self.deliveryCompanyContext;
        if (!profile.companyID.length || ![profile.companyID isEqualToString:target.companyID]) {
            [self pp_refreshPulseAfterInvalidActionTarget];
            return;
        }
        if (profile.prefersDriverCockpit) {
            // A driver progresses its own delivery only in the driver cockpit,
            // which re-reads and re-authorizes the task before showing it.
            [PPFunc pp_playTapEffect];
            NSString *authority = profile.isOfficialDriverWorkspace ? @"COMPANY_DELIVERY_REQUEST" : @"PARTNER_COMPANY_REQUEST";
            PPDriverCockpitHostController *cockpit =
                [[PPDriverCockpitHostController alloc] initWithFocusTaskID:target.requestID
                                                                 authority:authority
                                                                 companyID:profile.companyID];
            [self.navigationController pushViewController:cockpit animated:YES];
            [self pp_finishCommandCenterActionNavigation];
            return;
        }
        if (![target.companyID isEqualToString:self.deliveryCompanyId] || ![self pp_bindDashboardDispatchProfile]) {
            [self pp_refreshPulseAfterInvalidActionTarget];
            return;
        }
        [PPDeliveryCompanyService.shared getRequestWithID:target.requestID completion:^(PPDeliveryCompanyRequest * _Nullable request, NSError * _Nullable error) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            NSString *currentActionKind = [strongSelf pp_deliveryCompanyActionKindForRequest:request];
            PPDeliveryCompanyProfile *currentProfile = strongSelf.deliveryCompanyContext;
            BOOL isAuthorizedGlobalOffer = request.companyID.length == 0 &&
                [request.status isEqualToString:PPDeliveryCompanyStatusOffered];
            BOOL isCurrentCompany = currentProfile.companyID.length > 0 &&
                [currentProfile.companyID isEqualToString:target.companyID] &&
                ([request.companyID isEqualToString:target.companyID] || isAuthorizedGlobalOffer);
            BOOL actionRemainsCurrent = opensDetailsOnly || [currentActionKind isEqualToString:target.actionKind];
            BOOL statusRemainsCurrent = opensDetailsOnly || target.expectedStatus.length == 0 ||
                [request.status isEqualToString:target.expectedStatus];
            if (error || !request || !isCurrentCompany || !actionRemainsCurrent || !statusRemainsCurrent) {
                [strongSelf pp_refreshPulseAfterInvalidActionTarget];
                return;
            }
            [PPFunc pp_playTapEffect];
            PPDeliveryCompanyDetailViewController *controller =
                [[PPDeliveryCompanyDetailViewController alloc] initWithRequestID:request.requestID profile:strongSelf.deliveryCompanyContext];
            [strongSelf.navigationController pushViewController:controller animated:YES];
            [strongSelf pp_finishCommandCenterActionNavigation];
        }];
        return;
    }

    [self pp_refreshPulseAfterInvalidActionTarget];
}

- (void)pp_executeCommandCenterQuickActionTarget:(PPProCommandActionDescriptor *)target {
    __weak typeof(self) weakSelf = self;

    if ([target.actionKind hasPrefix:@"fulfillment."] && target.fulfillmentID.length > 0) {
        [[PPFulfillmentManager sharedManager] fetchFulfillmentWithID:target.fulfillmentID completion:^(PPFulfillmentModel * _Nullable model, NSError * _Nullable error) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            NSString *rawAction = [target.actionKind substringFromIndex:@"fulfillment.".length];
            BOOL isSupportedQuickAction = [rawAction isEqualToString:@"reject"] || [rawAction isEqualToString:@"cancel_request"];
            NSString *currentUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
            BOOL isOfficialPlatform = [PPFulfillmentManager isOfficialPlatformFulfillment:model forUID:currentUID];
            BOOL canManageFulfillment = [self pp_canActOnFulfillment:model];
            BOOL statusRemainsCurrent = target.expectedStatus.length == 0 || [model.status isEqualToString:target.expectedStatus];
            if (error || !model || !isSupportedQuickAction || !canManageFulfillment ||
                !statusRemainsCurrent || ![model.availableActions containsObject:rawAction]) {
                [self pp_refreshPulseAfterInvalidActionTarget];
                return;
            }

            [PPAlertHelper showTextPromptIn:self
                                      title:target.primaryActionTitle
                                   subtitle:kLang(@"Fulfillment_ConfirmAction")
                                placeholder:kLang(@"Fulfillment_NoteOptional")
                                initialText:nil
                                confirmText:kLang(@"Confirm")
                                 cancelText:kLang(@"Cancel")
                                 completion:^(NSString * _Nullable note) {
                if (note == nil) {
                    self.isExecutingCommandCenterAction = NO;
                    return;
                }
                if (![self pp_canActOnFulfillment:model]) {
                    [self pp_refreshPulseAfterInvalidActionTarget];
                    return;
                }
                [PPHUD showIndeterminateIn:self.view title:kLang(@"Fulfillment_Updating") subtitle:nil];
                if (isOfficialPlatform) {
                    [[PPFulfillmentManager sharedManager] performOfficialPlatformTransitionAction:rawAction
                                                                                    fulfillmentID:model.fulfillmentID
                                                                                   expectedStatus:model.status
                                                                                             note:note.length ? note : @"Staff quick action"
                                                                                       completion:^(BOOL success, NSString *message, NSError *operationError) {
                        [self pp_finishCommandCenterQuickActionWithSuccess:success message:message error:operationError];
                    }];
                } else {
                    [[PPFulfillmentManager sharedManager] performTransitionAction:rawAction
                                                                   fulfillmentID:model.fulfillmentID
                                                                  expectedStatus:model.status
                                                                       commandID:nil
                                                                            note:note
                                                                      completion:^(BOOL success, NSString *message, NSError *operationError) {
                        [self pp_finishCommandCenterQuickActionWithSuccess:success message:message error:operationError];
                    }];
                }
            }];
        }];
        return;
    }

    if ([target.actionKind isEqualToString:@"delivery.cancel"] && target.orderID.length > 0) {
        [[PPDeliveryManager shared] fetchDeliveryOrderWithID:target.orderID completion:^(PPDeliveryOrderModel * _Nullable order, NSError * _Nullable error) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            NSString *currentUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
            BOOL ownsAssignedOrder = currentUID.length > 0 && [order.deliveryUserId isEqualToString:currentUID];
            BOOL statusRemainsCurrent = target.expectedStatus.length == 0 || [order.deliveryStatus isEqualToString:target.expectedStatus];
            if (error || !order || ![self pp_canManageDelivery] || !ownsAssignedOrder || !order.canCancel || !statusRemainsCurrent) {
                [self pp_refreshPulseAfterInvalidActionTarget];
                return;
            }

            [PPAlertHelper showTextPromptIn:self
                                      title:target.primaryActionTitle
                                   subtitle:kLang(@"PulseCommand_CancelReasonSubtitle")
                                placeholder:kLang(@"DeliveryCompany_Reason_Placeholder")
                                initialText:nil
                                confirmText:kLang(@"Confirm")
                                 cancelText:kLang(@"Cancel")
                                 completion:^(NSString * _Nullable note) {
                if (note == nil) {
                    self.isExecutingCommandCenterAction = NO;
                    return;
                }
                NSString *trimmedNote = [note stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                if (trimmedNote.length < 3) {
                    self.isExecutingCommandCenterAction = NO;
                    [PPAlertHelper showErrorIn:self title:kLang(@"Error") subtitle:kLang(@"PulseCommand_ReasonRequired")];
                    return;
                }
                [PPHUD showIndeterminateIn:self.view title:kLang(@"Deliv_UpdatingStatus") subtitle:nil];
                [[PPDeliveryManager shared] cancelOrder:order.orderId note:trimmedNote completion:^(BOOL success, NSString *message, NSError *operationError) {
                    [self pp_finishCommandCenterQuickActionWithSuccess:success message:message error:operationError];
                }];
            }];
        }];
        return;
    }

    if ([target.actionKind hasPrefix:@"deliveryCompany."] && target.requestID.length > 0) {
        if (![target.companyID isEqualToString:self.deliveryCompanyId] || ![self pp_bindDashboardDispatchProfile]) {
            [self pp_refreshPulseAfterInvalidActionTarget];
            return;
        }
        [PPDeliveryCompanyService.shared getRequestWithID:target.requestID completion:^(PPDeliveryCompanyRequest * _Nullable request, NSError * _Nullable error) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            PPDeliveryCompanyProfile *profile = self.deliveryCompanyContext;
            BOOL isAuthorizedGlobalOffer = request.companyID.length == 0 &&
                [request.status isEqualToString:PPDeliveryCompanyStatusOffered];
            BOOL isCurrentCompany = profile.canDispatch && profile.companyID.length > 0 &&
                [profile.companyID isEqualToString:target.companyID] &&
                ([request.companyID isEqualToString:target.companyID] || isAuthorizedGlobalOffer);
            BOOL isReject = [target.actionKind isEqualToString:@"deliveryCompany.reject"] &&
                [request.status isEqualToString:PPDeliveryCompanyStatusOffered];
            BOOL isCancel = [target.actionKind isEqualToString:@"deliveryCompany.cancel"] &&
                ([request.status isEqualToString:PPDeliveryCompanyStatusAccepted] ||
                 [request.status isEqualToString:PPDeliveryCompanyStatusAssigned]);
            BOOL statusRemainsCurrent = target.expectedStatus.length == 0 || [request.status isEqualToString:target.expectedStatus];
            if (error || !request || !isCurrentCompany || (!isReject && !isCancel) || !statusRemainsCurrent) {
                [self pp_refreshPulseAfterInvalidActionTarget];
                return;
            }

            NSString *confirmationTitle = isReject
                ? kLang(@"DeliveryCompany_Confirm_Reject_Title")
                : kLang(@"DeliveryCompany_Confirm_Cancel_Title");
            [PPAlertHelper showTextPromptIn:self
                                      title:confirmationTitle
                                   subtitle:kLang(@"DeliveryCompany_Reason_Subtitle")
                                placeholder:kLang(@"DeliveryCompany_Reason_Placeholder")
                                initialText:nil
                                confirmText:kLang(@"Confirm")
                                 cancelText:kLang(@"Cancel")
                                 completion:^(NSString * _Nullable reason) {
                if (reason == nil) {
                    self.isExecutingCommandCenterAction = NO;
                    return;
                }
                if (![target.companyID isEqualToString:self.deliveryCompanyId] ||
                    ![self pp_bindDashboardDispatchProfile] || !self.deliveryCompanyContext.canDispatch) {
                    [self pp_refreshPulseAfterInvalidActionTarget];
                    return;
                }
                [PPHUD showIndeterminateIn:self.view title:kLang(@"Updating") subtitle:nil];
                PPDeliveryCompanyActionCompletion completion = ^(NSDictionary * _Nullable result, NSError * _Nullable operationError) {
                    (void)result;
                    [self pp_finishCommandCenterQuickActionWithSuccess:(operationError == nil)
                                                               message:kLang(@"DeliveryCompany_Action_Success")
                                                                 error:operationError];
                };
                if (isReject) {
                    [PPDeliveryCompanyService.shared rejectRequestID:request.requestID reason:reason completion:completion];
                } else {
                    [PPDeliveryCompanyService.shared cancelRequestID:request.requestID reason:reason completion:completion];
                }
            }];
        }];
        return;
    }

    [self pp_refreshPulseAfterInvalidActionTarget];
}

- (void)pp_finishCommandCenterQuickActionWithSuccess:(BOOL)success
                                              message:(NSString *)message
                                                error:(NSError *)error {
    dispatch_async(dispatch_get_main_queue(), ^{
        [PPHUD dismiss];
        self.isExecutingCommandCenterAction = NO;
        if (!success || error) {
            [PPFunc pp_playErrorEffect];
            [PPAlertHelper showErrorIn:self
                                  title:kLang(@"Error")
                               subtitle:message.length > 0 ? message : error.localizedDescription];
            return;
        }

        [PPFunc pp_playSuccessEffect];
        [self.commandCenterSurfaceController resetToUnifiedPulseAnimated:YES];
        [self pp_refreshQuickActions];
        [self pp_refreshDeliveryCompanyDashboardSummary];
        [PPToast toast:message.length > 0 ? message : kLang(@"DeliverySuccess")
                 style:PPToastStyleSuccess
                haptic:NO
              duration:2.0];
    });
}

- (void)pp_refreshPulseAfterInvalidActionTarget {
    self.isExecutingCommandCenterAction = NO;
    [self.commandCenterSurfaceController resetToUnifiedPulseAnimated:YES];
    [self pp_refreshQuickActions];
    [self pp_refreshDeliveryCompanyDashboardSummary];
    [PPToast toast:kLang(@"PulseCommand_ActionUnavailable") style:PPToastStyleError haptic:YES duration:2.4];
}

- (void)pp_finishCommandCenterActionNavigation {
    id<UIViewControllerTransitionCoordinator> coordinator =
        self.navigationController.topViewController.transitionCoordinator ?: self.navigationController.transitionCoordinator;
    if (coordinator) {
        __weak typeof(self) weakSelf = self;
        BOOL queued = [coordinator animateAlongsideTransition:nil completion:^(__unused id<UIViewControllerTransitionCoordinatorContext> context) {
            weakSelf.isExecutingCommandCenterAction = NO;
        }];
        if (queued) {
            return;
        }
    }
    self.isExecutingCommandCenterAction = NO;
}

- (PPProSubscriptionCardDescriptor *)pp_subscriptionCardForUser:(UserModel *)user {
    PPProSubscriptionCardDescriptor *card = [[PPProSubscriptionCardDescriptor alloc] init];
    card.title = kLang(@"ProSubscriptions_HomeTitle");
    card.status = kLang(@"ProviderSubscriptionCardChecking");
    card.message = kLang(@"ProSubscription_Loading");
    card.actionTitle = kLang(@"ProSubscriptions_ViewAll");
    card.isLoading = YES;
    BOOL isOfficialPurePets = [self pp_isOfficialPurePetsUser:user];
    if (isOfficialPurePets) {
        card.isLoading = NO;
        card.status = kLang(@"ProSubscriptions_AdminAllFeaturesActive");
        NSMutableArray<NSString *> *tracks = [NSMutableArray array];
        for (NSNumber *typeNumber in @[@(PPProviderTypeService),
                                       @(PPProviderTypeMarketplace),
                                       @(PPProviderTypeVet),
                                       @(PPProviderTypePharmacy),
                                       @(PPProviderTypeDeliveryCompany),
                                       @(PPProviderTypeDeliverySubscription)]) {
            NSString *track = [PPProviderApplicationManager localizedTitleForProviderType:typeNumber.integerValue];
            if (track.length && ![tracks containsObject:track]) {
                [tracks addObject:track];
            }
        }
        card.message = [tracks componentsJoinedByString:@" · "];
        card.symbolName = @"checkmark.seal.fill";
        card.detail = kLang(@"ProSubscriptions_AdminAllFeaturesDetail");
        card.subscriptionCount = (NSInteger)tracks.count;
        card.activeCount = (NSInteger)tracks.count;
        card.unrecordedTermCount = 0;
        card.attentionCount = 0;
        card.reviewCount = 0;
        card.pendingCount = 0;
        card.actionTitle = kLang(@"ProSubscriptions_ViewAll");
        card.actionRoute = @"__subscription";
        card.additionalActionTitle = @"";
        return card;
    }
    BOOL hasDriverWorkspace = PPDeliveryCompanyService.shared.hasDiscoveredDriverWorkspace;
    PPProviderOnboardingState *state = [self.providerSubscriptionState.uid isEqualToString:user.uid] ? self.providerSubscriptionState : nil;
    // Keep setup reachable even when the final application has left the review queue.
    PPProviderProfile *marketplace = [self pp_marketplaceNeedingAttention];
    if (marketplace) {
        card.marketplaceActionTitle = kLang([marketplace.operationalState isEqualToString:@"setup_required"]
                                            ? @"ProSubscriptions_MarketSetup" : @"ProSubscriptions_MarketStatus");
    }
    if (self.ownedSubscriptionsError) {
        BOOL accessDenied = [PPProviderApplicationManager isSubscriptionAccessDeniedError:self.ownedSubscriptionsError];
        card.isLoading = NO;
        card.status = kLang(accessDenied ? @"ProSubscriptions_AccessDeniedTitle" : @"ProSubscriptions_ReadFailedTitle");
        card.message = [PPProviderApplicationManager subscriptionReadErrorMessage:self.ownedSubscriptionsError];
        NSMutableArray<NSString *> *confirmedAccess = [NSMutableArray array];
        if (state.initialDataAuthoritative && !state.isBlocked) {
            for (PPProviderProfile *profile in state.profilesByType.allValues) {
                if ([state isActiveForType:profile.providerType]) {
                    [confirmedAccess addObject:[PPProviderApplicationManager localizedTitleForProviderType:profile.providerType]];
                }
            }
        }
        if (confirmedAccess.count) {
            card.detail = [NSString stringWithFormat:kLang(@"ProStatus_ApprovedAccessOnly"), [confirmedAccess componentsJoinedByString:@" · "]];
        }

        card.actionTitle = kLang(@"TryAgain");
        card.actionRoute = @"__retrySubscription";
        if (hasDriverWorkspace) {
            if (!accessDenied) card.message = kLang(@"ProSubscription_DriverLoadFailed");
            if (!confirmedAccess.count) card.detail = kLang(@"ProSubscription_DriverRequirement");
            card.additionalActionTitle = kLang(@"ProSubscription_Manage");
            card.additionalActionRoute = @"__subscription";
        }
        return card;
    }
    if (self.isLoadingOwnedSubscriptions || ![self.ownedSubscriptionsUID isEqualToString:user.uid]) return card;
    card.isLoading = NO;
    if (state.isBlocked) {
        card.status = kLang(@"ProviderHeroBlockedBadge");
        card.message = kLang(@"ProviderSubscriptionCardBlockedSubtitle");
        card.symbolName = @"lock.shield";
        return card;
    }
    NSMutableArray<NSString *> *tracks = [NSMutableArray array];
    PPProviderOwnedSubscription *nextEnding = nil;
    for (PPProviderOwnedSubscription *owned in self.ownedSubscriptions) {
        if (![owned.userID isEqualToString:user.uid]) continue;
        card.subscriptionCount += 1;
        if ([owned.subscriptionStatus isEqualToString:@"active"]) card.activeCount += 1;
        if ([owned.subscriptionStatus isEqualToString:@"unmanaged"]) card.unrecordedTermCount += 1;
        BOOL termNeedsAttention = [@[@"expired", @"paused", @"cancelled", @"unavailable"] containsObject:owned.subscriptionStatus];
        BOOL activityNeedsAttention = [@[@"setup_required", @"restricted", @"suspended", @"reactivation_review", @"warning", @"paused", @"disabled", @"inactive"] containsObject:owned.operationalStatus];
        if (termNeedsAttention || activityNeedsAttention) card.attentionCount += 1;
        if ([owned.subscriptionRequest[@"status"] isEqualToString:@"pending"]) card.reviewCount += 1;
        NSString *track = [PPProviderApplicationManager localizedTitleForProviderType:owned.profile.providerType];
        if (track.length && ![tracks containsObject:track]) [tracks addObject:track];
        NSDate *end = owned.profile.subscriptionExpiresAt;
        if (end && end.timeIntervalSinceNow > 0 && ![owned.subscriptionStatus isEqualToString:@"cancelled"] &&
            (!nextEnding || [end compare:nextEnding.profile.subscriptionExpiresAt] == NSOrderedAscending)) nextEnding = owned;
    }
    card.status = card.subscriptionCount == 1 ? kLang(@"ProSubscriptions_OneSubscription") :
        card.subscriptionCount == 2 ? kLang(@"ProSubscriptions_TwoSubscriptions") :
        [NSString stringWithFormat:kLang(card.subscriptionCount < 11 ? @"ProSubscriptions_CountFormat" : @"ProSubscriptions_ManyCountFormat"), (unsigned long)card.subscriptionCount];
    card.message = [tracks componentsJoinedByString:@" · "];
    card.symbolName = @"rectangle.stack";
    if (nextEnding) {
        NSDateFormatter *formatter = [NSDateFormatter new];
        formatter.locale = [NSLocale localeWithLocaleIdentifier:Language.isRTL ? @"ar" : @"en"];
        formatter.dateStyle = NSDateFormatterMediumStyle;
        card.detail = [NSString stringWithFormat:kLang(@"ProSubscriptions_NextEndFormat"),
            [PPProviderApplicationManager localizedTitleForProviderType:nextEnding.profile.providerType],
            [formatter stringFromDate:nextEnding.profile.subscriptionExpiresAt]];
    } else if (card.unrecordedTermCount > 0) {
        card.detail = kLang(@"ProSubscriptions_TermsNotRecordedBody");
    }
    if (card.subscriptionCount == 0) {
        card.status = kLang(@"ProSubscriptions_NoSubscriptions");
        card.message = kLang(hasDriverWorkspace ? @"ProSubscription_DriverBody" : @"ProSubscriptions_EmptyBody");
        if (hasDriverWorkspace) card.detail = kLang(@"ProSubscription_DriverRequirement");
    }
    NSUInteger pendingCount = [self pp_pendingProviderApplicationCountForState:state];
    if (pendingCount > 0) {
        card.pendingCount = (NSInteger)pendingCount;
        card.pendingActionTitle = [NSString stringWithFormat:kLang(@"ProviderSubscriptionCardPendingCountFormat"), (unsigned long)pendingCount];
        card.pendingActionRoute = @"__providerApplicationStatus";
    }
    if (state.initialDataAuthoritative && state.eligibleProviderTypes.count > 0) card.additionalActionTitle = kLang(@"ProSubscription_AddFeature");
    return card;
}

- (void)pp_refreshCommandCenterSnapshot {
    if (![NSThread isMainThread]) {
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf pp_refreshCommandCenterSnapshot];
        });
        return;
    }

    PPProCommandCenterSurfaceController *surface = self.commandCenterSurfaceController;
    if (!surface) {
        return;
    }

    UserModel *user = [self pp_activeDashboardUser];
    if (!user) {
        PPProCommandCenterSnapshotDescriptor *lockedSnapshot = [[PPProCommandCenterSnapshotDescriptor alloc] init];
        lockedSnapshot.workspaceEyebrow = kLang(@"PulseCommand_Workspace_Eyebrow");
        lockedSnapshot.isRTL = Language.isRTL;
        lockedSnapshot.isOperationalLoading = YES;
        lockedSnapshot.isOperationalDegraded = NO;
        lockedSnapshot.canRetryOperationalData = NO;
        [surface applySnapshot:lockedSnapshot animated:NO];
        return;
    }

    BOOL canManageServices = [self pp_canManageServices];
    BOOL canManageMarketplace = [self pp_canManageMarketplace];
    BOOL canManagePharmacy = [self pp_canManagePharmacy];
    // Home delivery visibility comes only from this account's server workspaces.
    BOOL hasDeliveryCompany = PPDeliveryCompanyService.shared.hasDiscoveredDeliveryWorkspace;
    BOOL hasDriverDelivery = hasDeliveryCompany && PPDeliveryCompanyService.shared.hasDiscoveredDriverWorkspace;
    BOOL canManageDelivery = hasDeliveryCompany && [self pp_canManageDelivery];
    BOOL canManageVets = [self pp_canManageVets];
    BOOL canManageAdoption = [self pp_canManageAdoption];
    BOOL canManageFulfillment = [self pp_canManageFulfillment];
    BOOL hasProviderWorkspace = hasDeliveryCompany || canManageFulfillment || canManageServices || canManageMarketplace ||
        canManagePharmacy || canManageDelivery || canManageVets || canManageAdoption;

    NSInteger fulfillmentCount = [self pp_dashboardHeroFulfillmentActionCount];
    NSInteger deliveryCount = canManageDelivery ? [self pp_dashboardHeroDeliveryActionCount] : 0;
    NSInteger deliveryCompanyCount = hasDeliveryCompany ? [self pp_dashboardHeroDeliveryCompanyActionCount] : 0;
    NSInteger operationalActionCount = fulfillmentCount + deliveryCount + deliveryCompanyCount;

    NSMutableArray<PPProCommandCapabilityDescriptor *> *capabilities = [NSMutableArray array];

    if (canManageFulfillment) {
        [capabilities addObject:[self pp_commandCapabilityWithIdentifier:@"fulfillment"
                                                                   title:kLang(@"Fulfillment_Title")
                                                                subtitle:kLang(@"Fulfillment_EmptySubtitle")
                                                              symbolName:@"shippingbox.fill"
                                                                routeTag:@"fulfillmentOrders"
                                                             actionCount:fulfillmentCount
                                                                readOnly:NO]];
    }

    if (canManageMarketplace) {
        [capabilities addObject:[self pp_commandCapabilityWithIdentifier:@"marketplace"
                                                                   title:kLang(@"Market_Title")
                                                                subtitle:kLang(@"Market_EmptySubtitle")
                                                              symbolName:@"bag.fill"
                                                                routeTag:@"marketItems"
                                                             actionCount:0
                                                                readOnly:NO]];
    }
    if (canManagePharmacy) {
        [capabilities addObject:[self pp_commandCapabilityWithIdentifier:@"pharmacy"
                                                                   title:kLang(@"Pharmacy_Section_Title")
                                                                subtitle:kLang(@"Pharmacy_Manage_Subtitle")
                                                              symbolName:@"pills.fill"
                                                                routeTag:@"managePharmacy"
                                                             actionCount:0
                                                                readOnly:NO]];
    }
    if (canManageServices) {
        [capabilities addObject:[self pp_commandCapabilityWithIdentifier:@"services"
                                                                   title:kLang(@"ManageServices")
                                                                subtitle:kLang(@"ProviderTypeServiceSubtitle")
                                                              symbolName:@"scissors"
                                                                routeTag:@"manageServices"
                                                             actionCount:0
                                                                readOnly:NO]];
    }
    if (canManageVets) {
        [capabilities addObject:[self pp_commandCapabilityWithIdentifier:@"veterinary"
                                                                   title:kLang(@"ProviderTypeVetTitle")
                                                                subtitle:kLang(@"Vet_Manage_Subtitle")
                                                              symbolName:@"cross.case.fill"
                                                                routeTag:@"__vet"
                                                             actionCount:0
                                                                readOnly:NO]];
    }
    if (hasDeliveryCompany) {
        NSString *fleetTitle = (self.isDeliveryCompanyMode && self.deliveryCompanyContext.isDriver)
            ? kLang(@"DeliveryCompany_DashboardShell_MyAssigned")
            : kLang(@"DeliveryCompany_Title");
        NSString *fleetSubtitle = self.isDeliveryCompanyMode && self.deliveryCompanyContext.isDriver
            ? kLang(@"DeliveryCompany_DashboardShell_MyAssignedSubtitle")
            : kLang(@"DeliveryCompany_DashboardShell_OpenCompanySubtitle");
        // Driver-only workspaces route to the unified driver cockpit.
        NSString *fleetRouteTag = (self.isDeliveryCompanyMode && self.deliveryCompanyContext.prefersDriverCockpit)
            ? @"driverCockpit"
            : @"deliveryCompany";
        [capabilities addObject:[self pp_commandCapabilityWithIdentifier:@"deliveryCompany"
                                                                   title:fleetTitle
                                                                subtitle:fleetSubtitle
                                                              symbolName:@"truck.box.fill"
                                                                routeTag:fleetRouteTag
                                                             actionCount:deliveryCompanyCount
                                                                readOnly:(self.isDeliveryCompanyMode && self.deliveryCompanyContext.isViewer)]];
        // The command surface hides the form table, so a member whose company
        // entry is not the cockpit still gets a visible way to their deliveries.
        if (hasDriverDelivery && ![fleetRouteTag isEqualToString:@"driverCockpit"]) {
            [capabilities addObject:[self pp_commandCapabilityWithIdentifier:@"driverCockpit"
                                                                       title:kLang(@"DriverCockpit_DashboardRow_Title")
                                                                    subtitle:kLang(@"DriverCockpit_DashboardRow_Subtitle")
                                                                  symbolName:@"steeringwheel"
                                                                    routeTag:@"driverCockpit"
                                                                 actionCount:0
                                                                    readOnly:NO]];
        }
    }
    if (canManageDelivery) {
        [capabilities addObject:[self pp_commandCapabilityWithIdentifier:@"delivery"
                                                                   title:kLang(@"DeliveryManagement")
                                                                subtitle:kLang(@"DeliveryManagementSubtitle")
                                                              symbolName:@"shippingbox.fill"
                                                                routeTag:@"delivery"
                                                             actionCount:deliveryCount
                                                                readOnly:NO]];
    }
    if (canManageAdoption) {
        [capabilities addObject:[self pp_commandCapabilityWithIdentifier:@"adoption"
                                                                   title:kLang(@"AdoptPetsTitle")
                                                                subtitle:kLang(@"AdoptPetsSubtitle")
                                                              symbolName:@"heart.fill"
                                                                routeTag:@"adoptPetsList"
                                                             actionCount:0
                                                                readOnly:NO]];
    }

    NSMutableArray<PPProCommandSignalDescriptor *> *signals = [NSMutableArray array];

    if (canManageFulfillment && fulfillmentCount > 0) {
        PPProCommandSignalDescriptor *signal = [self pp_commandSignalWithIdentifier:@"fulfillment"
                                                               capabilityIdentifiers:@[@"fulfillment"]
                                                                              title:kLang(@"Fulfillment_Title")
                                                                           subtitle:kLang(@"Fulfillment_EmptySubtitle")
                                                                         symbolName:@"shippingbox.fill"
                                                                           routeTag:@"fulfillmentOrders"
                                                                         badgeCount:fulfillmentCount
                                                                           priority:1
                                                                             unseen:self.hasUnseenFulfillmentQuickAction];
        signal.actionTarget = [self pp_resolveCommandActionTargetForSignalIdentifier:@"fulfillment"
                                                                capabilityIdentifier:@"fulfillment"
                                                                     workspaceRouteTag:@"fulfillmentOrders"
                                                                workspaceActionTitle:kLang(@"PulseCommand_ViewAllFulfillmentOrders")
                                                                             priority:1];
        [signals addObject:signal];
    }

    if (deliveryCount > 0 && canManageDelivery) {
        PPProCommandSignalDescriptor *signal = [self pp_commandSignalWithIdentifier:@"delivery"
                                                               capabilityIdentifiers:@[@"delivery"]
                                                                              title:kLang(@"DeliveryManagement")
                                                                           subtitle:kLang(@"DeliveryManagementSubtitle")
                                                                         symbolName:@"shippingbox.fill"
                                                                           routeTag:@"delivery"
                                                                         badgeCount:deliveryCount
                                                                           priority:1
                                                                             unseen:self.hasUnseenDeliveryQuickAction];
        signal.actionTarget = [self pp_resolveCommandActionTargetForSignalIdentifier:@"delivery"
                                                                capabilityIdentifier:@"delivery"
                                                                     workspaceRouteTag:@"delivery"
                                                                workspaceActionTitle:kLang(@"PulseCommand_ViewAllDeliveries")
                                                                             priority:1];
        [signals addObject:signal];
    }

    if (deliveryCompanyCount > 0 && hasDeliveryCompany) {
        NSString *fleetTitle = (self.isDeliveryCompanyMode && self.deliveryCompanyContext.isDriver)
            ? kLang(@"DeliveryCompany_DashboardShell_MyAssigned")
            : kLang(@"DeliveryCompany_Title");
        NSString *fleetSubtitle = (self.isDeliveryCompanyMode && self.deliveryCompanyContext.isDriver)
            ? kLang(@"DeliveryCompany_DashboardShell_MyAssignedSubtitle")
            : kLang(@"DeliveryCompany_DashboardShell_OpenCompanySubtitle");
        NSString *fleetRouteTag = (self.isDeliveryCompanyMode && self.deliveryCompanyContext.prefersDriverCockpit)
            ? @"driverCockpit"
            : @"deliveryCompany";
        PPProCommandSignalDescriptor *signal = [self pp_commandSignalWithIdentifier:@"deliveryCompany"
                                                               capabilityIdentifiers:@[@"deliveryCompany"]
                                                                              title:fleetTitle
                                                                           subtitle:fleetSubtitle
                                                                         symbolName:@"truck.box.fill"
                                                                           routeTag:fleetRouteTag
                                                                         badgeCount:deliveryCompanyCount
                                                                           priority:1
                                                                             unseen:NO];
        signal.actionTarget = [self pp_resolveCommandActionTargetForSignalIdentifier:@"deliveryCompany"
                                                                capabilityIdentifier:@"deliveryCompany"
                                                                     workspaceRouteTag:fleetRouteTag
                                                                workspaceActionTitle:kLang(@"PulseCommand_ViewAllCompanyDeliveries")
                                                                             priority:1];
        [signals addObject:signal];
    }

    if (self.inboxUnreadCount > 0) {
        PPProCommandSignalDescriptor *signal = [self pp_commandSignalWithIdentifier:@"notifications"
                                                               capabilityIdentifiers:@[]
                                                                              title:kLang(@"NotificationsTitle")
                                                                           subtitle:kLang(@"NotificationsDashboardSubtitle")
                                                                         symbolName:@"bell.badge.fill"
                                                                           routeTag:@"notificationsInbox"
                                                                         badgeCount:self.inboxUnreadCount
                                                                           priority:0
                                                                             unseen:YES];
        signal.actionTarget = [self pp_resolveCommandActionTargetForSignalIdentifier:@"notifications"
                                                                capabilityIdentifier:@""
                                                                     workspaceRouteTag:@"notificationsInbox"
                                                                workspaceActionTitle:kLang(@"DashboardHero_CTA_Notifications")
                                                                             priority:0];
        [signals addObject:signal];
    }

    if (hasProviderWorkspace && self.supportChatsUnreadThreadsCount > 0) {
        PPProCommandSignalDescriptor *signal = [self pp_commandSignalWithIdentifier:@"supportChats"
                                                               capabilityIdentifiers:@[]
                                                                              title:kLang(@"ch_provider_support_chats_title")
                                                                           subtitle:kLang(@"ch_provider_support_chats_subtitle")
                                                                         symbolName:@"message.badge.fill"
                                                                           routeTag:@"providerSupportChats"
                                                                         badgeCount:self.supportChatsUnreadThreadsCount
                                                                           priority:0
                                                                             unseen:YES];
        signal.actionTarget = [self pp_resolveCommandActionTargetForSignalIdentifier:@"supportChats"
                                                                capabilityIdentifier:@""
                                                                     workspaceRouteTag:@"providerSupportChats"
                                                                workspaceActionTitle:kLang(@"ch_provider_support_chats_title")
                                                                             priority:0];
        [signals addObject:signal];
    }

    NSArray<NSDictionary *> *expiringDocs = @[];
    for (PPProviderApplication *app in self.providerSubscriptionState.applications ?: @[]) {
        NSArray<NSDictionary *> *exp = [app expiringDocumentsWithinDays:30];
        if (exp.count > 0) {
            expiringDocs = [expiringDocs arrayByAddingObjectsFromArray:exp];
        }
    }
    for (PPProviderProfile *profile in self.providerSubscriptionState.profilesByType.allValues ?: @[]) {
        NSArray<NSDictionary *> *exp = [profile expiringDocumentsWithinDays:30];
        if (exp.count > 0) {
            expiringDocs = [expiringDocs arrayByAddingObjectsFromArray:exp];
        }
    }
    if (expiringDocs.count > 0) {
        BOOL hasExpired = NO;
        for (NSDictionary *d in expiringDocs) {
            if ([d[@"isExpired"] boolValue]) {
                hasExpired = YES;
                break;
            }
        }
        NSString *title = hasExpired ? kLang(@"PulseCommand_DocExpired_Title") : kLang(@"PulseCommand_DocExpiring_Title");
        NSString *subtitle = [NSString stringWithFormat:kLang(@"PulseCommand_DocExpiring_SubtitleFormat"), (long)expiringDocs.count];
        PPProCommandSignalDescriptor *signal = [self pp_commandSignalWithIdentifier:@"expiringDocs"
                                                               capabilityIdentifiers:@[]
                                                                              title:title
                                                                           subtitle:subtitle
                                                                         symbolName:@"exclamationmark.shield.fill"
                                                                           routeTag:@"__providerEditor"
                                                                         badgeCount:expiringDocs.count
                                                                           priority:hasExpired ? 2 : 1
                                                                             unseen:YES];
        signal.actionTarget = [self pp_workspaceCommandActionTargetWithSignalIdentifier:@"expiringDocs"
                                                                  capabilityIdentifier:@""
                                                                     workspaceRouteTag:@"__providerEditor"
                                                                  workspaceActionTitle:kLang(@"PulseCommand_RenewDocument")
                                                                              priority:hasExpired ? 2 : 1];
        [signals addObject:signal];
    }

    PPProCommandCenterSnapshotDescriptor *snapshot = [[PPProCommandCenterSnapshotDescriptor alloc] init];
    snapshot.greeting = [self pp_dashboardGreetingText] ?: @"";

    NSString *resolvedName = user.displayName.length ? user.displayName : [user PPBestDisplayName];
    // Personal surfaces always receive a matched name and portrait. Business
    // has its own pair, from one eligible company, and a separate operator line.
    PPProviderProfile *company = self.providerSubscriptionState.editableCompanyProfiles.firstObject;
    snapshot.displayName = resolvedName.length ? resolvedName : kLang(@"pp_me_guest");
    snapshot.workspaceEyebrow = kLang(@"PulseCommand_Workspace_Eyebrow");
    snapshot.companyName = company.companyName.length ? company.companyName :
        (company ? [PPProviderApplicationManager localizedTitleForProviderType:company.providerType] : @"");
    snapshot.companyLogoURL = company.companyLogoURL ?: @"";
    // The Home header describes the same authorized doors as its workspace rail.
    // Legacy provider delivery flags must not leave a hidden delivery role here.
    NSMutableArray<NSString *> *visibleWorkspaceTitles = [NSMutableArray array];
    for (PPProCommandCapabilityDescriptor *capability in capabilities) {
        if (capability.title.length) [visibleWorkspaceTitles addObject:capability.title];
    }
    snapshot.roleSummary = [visibleWorkspaceTitles componentsJoinedByString:@" & "];
    snapshot.isRTL = Language.isRTL;
    // Collapse delivery-related capabilities (deliveryCompany, driverCockpit, delivery)
    // into a single workspace to match the lens-based workspace rail count.
    NSSet *deliveryIDs = [NSSet setWithObjects:@"deliveryCompany", @"driverCockpit", @"delivery", nil];
    BOOL hasDeliveryLens = NO;
    NSInteger lensCount = 0;
    for (PPProCommandCapabilityDescriptor *cap in capabilities) {
        if ([deliveryIDs containsObject:cap.identifier]) {
            if (!hasDeliveryLens) { hasDeliveryLens = YES; lensCount += 1; }
        } else {
            lensCount += 1;
        }
    }
    snapshot.workspaceCount = lensCount;
    snapshot.actionCount = operationalActionCount;
    snapshot.inboxUnreadCount = self.inboxUnreadCount;
    snapshot.supportUnreadCount = hasProviderWorkspace ? self.supportChatsUnreadThreadsCount : 0;
    PPProCommandDataSource requiredSources = [self pp_requiredCommandDataSourcesForUser:user];
    BOOL isOperationalLoading = self.isProviderSubscriptionLoading ||
        (requiredSources & ~self.commandLoadedSources) != PPProCommandDataSourceNone;
    BOOL isOperationalDegraded = self.providerSubscriptionError != nil ||
        (requiredSources & self.commandDegradedSources) != PPProCommandDataSourceNone;
    snapshot.isOperationalLoading = isOperationalLoading;
    snapshot.isOperationalDegraded = isOperationalDegraded;
    snapshot.canRetryOperationalData = isOperationalDegraded && !isOperationalLoading;
    snapshot.canAccessBranches = [self pp_canAccessBranches];
    snapshot.capabilities = capabilities.copy;
    snapshot.signals = signals.copy;
    snapshot.subscriptionCard = [self pp_subscriptionCardForUser:user];

    NSString *avatarURL = @"";
    if ([user.UserImageUrl isKindOfClass:NSURL.class]) {
        avatarURL = [(NSURL *)user.UserImageUrl absoluteString] ?: @"";
    } else if ([user.UserImageUrl isKindOfClass:NSString.class]) {
        avatarURL = (NSString *)user.UserImageUrl;
    }
    if (avatarURL.length == 0) {
        avatarURL = PPSafeString(user.photoURL);
    }
    if (avatarURL.length == 0) {
        avatarURL = [PPProSessionCoordinator.shared currentUser].photoURL.absoluteString ?: @"";
    }
    snapshot.avatarURLString = avatarURL;

    BOOL animated = self.didCompleteInitialDashboardLoad && self.view.window != nil;
    [surface applySnapshot:snapshot animated:animated];

    // Official root UITabBar badge sync
    NSInteger combinedBadge = self.inboxUnreadCount + (hasProviderWorkspace ? self.supportChatsUnreadThreadsCount : 0);
    NSInteger updatesBadge = operationalActionCount > 0 ? operationalActionCount : signals.count;
    NSInteger workspacesBadge = operationalActionCount;
    NSInteger businessBadge = snapshot.subscriptionCard.attentionCount + snapshot.subscriptionCard.pendingCount + (NSInteger)expiringDocs.count;

    PPProRootTabBarController *tabBar = [self pp_findRootTabBarController];
    if (tabBar) {
        [tabBar updateAllTabBadgesWithUpdates:updatesBadge workspaces:workspacesBadge unread:combinedBadge];
        [tabBar updateBusinessBadge:businessBadge];
    }
}

- (void)pp_pushCommandCenterMenuMap {
    UINavigationController *navigationController = self.navigationController;
    PPProCommandCenterSurfaceController *surface = self.commandCenterSurfaceController;
    if (!navigationController || !surface) return;
    if ([navigationController.topViewController.restorationIdentifier isEqualToString:@"PPProCommandCenterMenuMap"]) return;

    UIViewController *destination = [surface makeCommandCenterMenuMapViewController];
    [navigationController pushViewController:destination animated:YES];
}

- (void)pp_pushCommandCenterMore {
    UINavigationController *navigationController = self.navigationController;
    PPProCommandCenterSurfaceController *surface = self.commandCenterSurfaceController;
    if (!navigationController || !surface) return;
    if ([navigationController.topViewController.restorationIdentifier isEqualToString:@"PPProCommandCenterMore"]) return;

    UIViewController *destination = [surface makeCommandCenterMoreViewController];
    [navigationController pushViewController:destination animated:YES];
}

// Mirrors a UITabBarController's selectedIndex onto the custom SwiftUI dock:
// the selected lane reflects whatever is on top of the navigation stack, and
// reverts to Pulse once the user navigates back to the dashboard root.
- (void)pp_syncDockSelectionWithTopViewController {
    PPProCommandCenterSurfaceController *surface = self.commandCenterSurfaceController;
    if (!surface) return;
    NSString *identifier = self.navigationController.topViewController.restorationIdentifier;
    [surface syncSelectedDockTabForTopRestorationIdentifier:identifier];
}

#pragma mark - UINavigationControllerDelegate

- (void)navigationController:(UINavigationController *)navigationController
       didShowViewController:(UIViewController *)viewController
                    animated:(BOOL)animated {
    (void)viewController;
    (void)animated;
    (void)navigationController;
    // Any push or pop (including the interactive back-swipe) re-syncs the dock
    // so its selected lane never lies about the current destination.
    [self pp_syncDockSelectionWithTopViewController];
}

- (nullable PPProCommandCenterSurfaceController *)pp_commandCenterSurfaceController {
    return self.commandCenterSurfaceController;
}

- (void)pp_routeCommandCenterRoute:(NSString *)route
            inNavigationController:(nullable UINavigationController *)navigationController {
    UINavigationController *previousNav = self.pp_activeRouteNavigationController;
    self.pp_activeRouteNavigationController = navigationController;
    @try {
        [self pp_routeCommandCenterRoute:route];
    } @finally {
        self.pp_activeRouteNavigationController = previousNav;
    }
}

// Both the native form and Swift surfaces can retain a route across an access change.
- (BOOL)pp_allowsDashboardRoute:(NSString *)route {
    if (!route.length || ![self pp_activeDashboardUser]) return NO;
    if ([route isEqualToString:@"branchesManagement"]) return [self pp_canAccessBranches];
    if ([route isEqualToString:@"marketItems"]) return [self pp_canManageMarketplace];
    if ([route isEqualToString:@"managePharmacy"]) return [self pp_canManagePharmacy];
    if ([route isEqualToString:@"fulfillmentOrders"]) return [self pp_canManageFulfillment];
    if ([route isEqualToString:@"manageServices"]) return [self pp_canManageServices];
    if ([route isEqualToString:@"__vet"]) return [self pp_canManageVets];
    if ([route isEqualToString:@"adoptPetsList"]) return [self pp_canManageAdoption];
    if ([route isEqualToString:@"driverCockpit"]) return PPDeliveryCompanyService.shared.hasDiscoveredDriverWorkspace;
    if ([route isEqualToString:@"deliveryCompanyMembers"]) return self.deliveryCompanyContext.canViewMembers;
    if ([route isEqualToString:@"deliveryCompany"]) return PPDeliveryCompanyService.shared.hasDiscoveredDeliveryWorkspace;
    if ([route isEqualToString:@"delivery"] || [route isEqualToString:@"deliveryCockpit"]) {
        return [self pp_canManageDelivery] || PPDeliveryCompanyService.shared.hasDiscoveredDriverWorkspace;
    }
    return YES;
}

- (void)pp_routeCommandCenterRoute:(NSString *)route {
    if (![self pp_allowsDashboardRoute:route]) {
        return;
    }

    if ([route isEqualToString:@"__retryCommandData"]) {
        [self pp_retryCommandCenterOperationalData];
        return;
    }

    if ([route isEqualToString:@"__vet"]) {
        [PPFunc pp_playTapEffect];
        PPVetsListViewController *controller = [[PPVetsListViewController alloc] init];
        [self pp_pushRouteViewController:controller];
        return;
    }

    if ([route isEqualToString:@"__subscription"]) {
        [self pp_openSubscriptionManagement];
        return;
    }

    if ([route isEqualToString:@"__retrySubscription"]) {
        if (self.isLoadingOwnedSubscriptions) return;
        self.ownedSubscriptionsError = nil;
        [self pp_refreshOwnedSubscriptions];
        [self pp_refreshCommandCenterSnapshot];
        return;
    }

    if ([route isEqualToString:@"__marketplaceSetup"]) {
        PPProviderProfile *profile = [self pp_marketplaceNeedingAttention];
        if (!profile) {
            [self pp_refreshCommandCenterSnapshot];
            return;
        }
        SceneDelegate *sceneDelegate = (SceneDelegate *)self.view.window.windowScene.delegate;
        if ([sceneDelegate isKindOfClass:SceneDelegate.class]) [sceneDelegate cancelPendingProAccessRouting];
        PPProviderApplicationStatusViewController *controller = [PPProviderApplicationStatusViewController new];
        controller.focusedApplicationID = profile.profileID;
        controller.prefersAutoPresentBecomeProvider = NO;
        controller.suppressAutoDashboardTransition = YES;
        [self pp_pushRouteViewController:controller];
        return;
    }

    if ([route isEqualToString:@"__providerApplication"]) {
        SceneDelegate *sceneDelegate = (SceneDelegate *)self.view.window.windowScene.delegate;
        if ([sceneDelegate isKindOfClass:SceneDelegate.class]) [sceneDelegate cancelPendingProAccessRouting];
        PPProviderApplicationStatusViewController *controller = [[PPProviderApplicationStatusViewController alloc] init];
        controller.prefersAutoPresentBecomeProvider = YES;
        controller.suppressAutoDashboardTransition = YES;
        [self pp_pushRouteViewController:controller];
        return;
    }

    if ([route isEqualToString:@"__providerApplicationStatus"] ||
        [route isEqualToString:@"__applicationStatus"]) {
        SceneDelegate *sceneDelegate = (SceneDelegate *)self.view.window.windowScene.delegate;
        if ([sceneDelegate isKindOfClass:SceneDelegate.class]) [sceneDelegate cancelPendingProAccessRouting];
        [PPFunc pp_playTapEffect];
        PPProviderApplicationStatusViewController *controller = [[PPProviderApplicationStatusViewController alloc] init];
        controller.prefersAutoPresentBecomeProvider = NO;
        controller.suppressAutoDashboardTransition = YES;
        [self pp_pushRouteViewController:controller];
        return;
    }

    if ([route isEqualToString:@"__providerEditor"] ||
        [route isEqualToString:@"companyProfile"] ||
        [route isEqualToString:@"providerProfile"]) {
        [self pp_openProviderProfileEditor];
        return;
    }

    if ([route isEqualToString:@"__menuMap"]) {
        [self pp_pushCommandCenterMenuMap];
        return;
    }

    if ([route isEqualToString:@"__dockPopToRoot"]) {
        // UITabBarController re-select behavior: pop the active dock lane back
        // to the Pulse root. No-op when already at root.
        if (self.navigationController.viewControllers.count > 1) {
            [self.navigationController popToRootViewControllerAnimated:YES];
        }
        [self pp_syncDockSelectionWithTopViewController];
        return;
    }

    if ([route isEqualToString:@"__more"]) {
        [self pp_pushCommandCenterMore];
        return;
    }

    if ([route isEqualToString:@"fulfillmentOrders"]) {
        [self pp_markQuickActionKindSeen:PPAdminQuickActionSignalFulfillment];
    } else if ([route isEqualToString:@"delivery"] || [route isEqualToString:@"deliveryCompany"] ||
               [route isEqualToString:@"deliveryCockpit"] || [route isEqualToString:@"driverCockpit"]) {
        [self pp_markQuickActionKindSeen:PPAdminQuickActionSignalDelivery];
    }

    // A form row built for a previous membership may still target the cockpit.
    if ([route isEqualToString:@"deliveryCompanyMembers"]) {
        [self pp_openDeliveryCompanyMembers];
        return;
    } else if ([route isEqualToString:@"driverCockpit"]) {
        [PPFunc pp_playTapEffect];
        [self pp_pushRouteViewController:[[PPDriverCockpitHostController alloc] init]];
        return;
    } else if ([route isEqualToString:@"deliveryCompany"]) {
        [self pp_openDeliveryCompanyDashboard];
        return;
    }
    XLFormRowDescriptor *row = [self.form formRowWithTag:route];
    if (row.action.formBlock) {
        row.action.formBlock(row);
        return;
    }

    // The verified grant can arrive before the debounced form rebuild.
    if ([route isEqualToString:@"marketItems"]) {
        if ([self pp_canManageMarketplace]) [self pp_pushRouteViewController:[self pp_marketItemsController]];
        return;
    }

    // Keep current quick-action reachability if a role-gated XLForm row is absent.
    if ([route isEqualToString:@"delivery"] || [route isEqualToString:@"deliveryCockpit"]) {
        [PPFunc pp_playTapEffect];
        PPDeliveryDriverDashboardHostController *controller = [[PPDeliveryDriverDashboardHostController alloc] init];
        [self pp_pushRouteViewController:controller];
        return;
    } else if ([route isEqualToString:@"fulfillmentOrders"]) {
        if (![self pp_canManageFulfillment]) {
            return;
        }
        [PPFunc pp_playTapEffect];
        PPFulfillmentListViewController *vc = [[PPFulfillmentListViewController alloc] init];
        [self pp_pushRouteViewController:vc];
        return;
    } else if ([route isEqualToString:@"profileSettings"]) {
        [self pp_openProfileSettings];
        return;
    } else if ([route isEqualToString:@"providerSupportChats"]) {
        [self pp_openSupportChats];
        return;
    } else if ([route isEqualToString:@"notificationSettings"]) {
        [PPFunc pp_playTapEffect];
        NotificationSettingsViewController *vc = [[NotificationSettingsViewController alloc] init];
        [self pp_pushRouteViewController:vc];
        return;
    } else if ([route isEqualToString:@"notificationsInbox"]) {
        [PPFunc pp_playTapEffect];
        NotificationsListViewController *vc = [[NotificationsListViewController alloc] init];
        [self pp_pushRouteViewController:vc];
        return;
    }
}

- (void)commandCenterSurface:(PPProCommandCenterSurfaceController *)controller didActivateRoute:(NSString *)route {
    (void)controller;
    [self pp_routeCommandCenterRoute:route];
}

- (void)commandCenterSurface:(PPProCommandCenterSurfaceController *)controller
      didActivateActionTarget:(PPProCommandActionDescriptor *)target {
    (void)controller;
    [self pp_executeCommandCenterActionTarget:target];
}

- (void)commandCenterSurfaceDidRequestProfile:(PPProCommandCenterSurfaceController *)controller {
    (void)controller;
    [self pp_openProfileSettings];
}

- (void)commandCenterSurfaceDidRequestLanguageChange:(PPProCommandCenterSurfaceController *)controller {
    (void)controller;
    [self didTapLanguage];
}

- (void)commandCenterSurfaceDidRequestLogout:(PPProCommandCenterSurfaceController *)controller {
    (void)controller;
    [self didTapAuthButton];
}

- (void)commandCenterSurfaceDidRequestChangePhoto:(PPProCommandCenterSurfaceController *)controller {
    (void)controller;
    [self didTapAddProfilePhoto];
}

// Account menu is a read-only projection; never exports slot IDs or credentials.
- (NSDictionary<NSString *, id> *)commandCenterSurfaceAccountSwitcherSnapshot:(PPProCommandCenterSurfaceController *)controller {
    (void)controller;
    NSString *uid = [PPProSessionCoordinator.shared activeUID] ?: @"";
    if (![PPProRememberedAccountStore rolloutEnabled] || uid.length == 0 ||
        PPProSessionCoordinator.shared.isTransitionInProgress) return @{};
    NSError *error = nil;
    NSArray *records = [PPProRememberedAccountStore recordsWithError:&error];
    if (error || !records) return @{};
    NSMutableArray *accounts = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (NSDictionary *record in records) {
        NSString *accountUID = record[@"uid"];
        NSString *label = record[@"label"];
        if (![accountUID isKindOfClass:NSString.class] || accountUID.length == 0 ||
            ![label isKindOfClass:NSString.class] || label.length == 0 || [seen containsObject:accountUID]) continue;
        [seen addObject:accountUID];
        NSString *status = [record[@"sessionStatus"] isKindOfClass:NSString.class] ? record[@"sessionStatus"] : @"";
        NSDictionary *row = @{@"uid": accountUID, @"label": label, @"sessionStatus": status};
        if ([accountUID isEqualToString:uid]) [accounts insertObject:row atIndex:0];
        else [accounts addObject:row];
    }
    return @{@"enabled": @YES, @"activeUID": uid, @"accounts": accounts};
}

- (SceneDelegate *)pp_accountMenuSceneForExpectedUID:(NSString *)expectedActiveUID {
    if (![PPProRememberedAccountStore rolloutEnabled] || expectedActiveUID.length == 0 ||
        ![[PPProSessionCoordinator.shared activeUID] isEqualToString:expectedActiveUID] ||
        PPProSessionCoordinator.shared.isTransitionInProgress) return nil;
    id delegate = self.view.window.windowScene.delegate;
    return [delegate isKindOfClass:SceneDelegate.class] ? (SceneDelegate *)delegate : nil;
}

- (void)commandCenterSurface:(PPProCommandCenterSurfaceController *)controller
    didRequestSwitchAccountUID:(NSString *)uid expectedActiveUID:(NSString *)expectedActiveUID {
    (void)controller;
    SceneDelegate *scene = [self pp_accountMenuSceneForExpectedUID:expectedActiveUID];
    if (!scene || uid.length == 0 || [uid isEqualToString:expectedActiveUID]) return;
    NSError *error = nil;
    NSArray *records = [PPProRememberedAccountStore recordsWithError:&error];
    if (error) return;
    for (NSDictionary *record in records) {
        if ([record[@"uid"] isEqualToString:uid]) {
            [scene switchToRememberedAccountUID:uid animated:YES];
            return;
        }
    }
}

- (void)commandCenterSurface:(PPProCommandCenterSurfaceController *)controller
    didRequestAddAccountForActiveUID:(NSString *)expectedActiveUID {
    (void)controller;
    SceneDelegate *scene = [self pp_accountMenuSceneForExpectedUID:expectedActiveUID];
    [scene beginAddAccountTransitionAnimated:YES];
}

#pragma mark - Lifecycle

- (void)viewDidLoad {
    [super viewDidLoad];
    [self pp_configureDashboardAppearance];
    [self pp_installCommandCenterSurfaceIfNeeded];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(pp_handleUserProfileDidUpdateNotification:)
                                                 name:@"PPProUserProfileDidUpdateNotification"
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(pp_handleDeliveryCompanyMembershipDidChangeNotification:)
                                                 name:PPDeliveryCompanyMembershipDidChangeNotification
                                               object:nil];
    [self pp_reconcileDeliveryCompanyFromServiceDiscovery];
    [self pp_refreshDeliveryCompanyDashboardSummary];
    [self pp_refreshDeliveryCompanyMembership];

    NSString *currentUID = [PPProSessionCoordinator.shared activeUID];
    UserModel *curUser = UsrMgr.currentUser;
    __weak typeof(self) weakSelf = self;
    void (^applyDashboardUser)(UserModel *) = ^(UserModel *user) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || !currentUID.length || ![currentUID isEqualToString:PPProSessionCoordinator.shared.activeUID] ||
            ![user.uid isEqualToString:currentUID]) return;
        UsrMgr.currentUser = user;
        [strongSelf setupHeaderUIWithUser:user];
        [strongSelf pp_rebuildDashboardFormPreservingOffset:NO];
        [strongSelf pp_startProviderSubscriptionObserver];
        [strongSelf pp_startDashboardAccessObserversForUser:user];
        [strongSelf pp_startInboxUnreadObserverForUser:user];
        [strongSelf pp_reconcileSupportChatsObserverForUser:user];
        strongSelf.didCompleteInitialDashboardLoad = YES;
    };
    if (currentUID.length && [curUser.uid isEqualToString:currentUID]) {
        PPLOG(@"[FUM] viewDidLoad cached dashboard user: uid=%@ email=%@ name=%@",
              curUser.uid, curUser.UserEmail, curUser.displayName);
        applyDashboardUser(curUser);
    } else {
        void (^reloadFromServer)(void) = ^{
            [FUM reloadCurrentUserWithCompletion:^(UserModel * _Nullable user, NSError * _Nullable error) {
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf || ![currentUID isEqualToString:PPProSessionCoordinator.shared.activeUID]) return;

                if (error || ![user.uid isEqualToString:currentUID]) {
                    [strongSelf showLogin];
                    return;
                }

                PPLOG(@"[FUM] viewDidLoad reloaded dashboard user: uid=%@ email=%@ name=%@",
                      user.uid, user.UserEmail, user.displayName);

                UsrMgr.currentUser = user;
                [UsrMgr p_cacheUser:user];
                NSString *cachedUID = (user.ID.length ? user.ID : user.uid);
                if (currentUID.length && ![currentUID isEqualToString:cachedUID]) {
                    [UsrMgr p_writeUserToDiskAsync:user forUID:currentUID];
                }

                dispatch_async(dispatch_get_main_queue(), ^{
                    applyDashboardUser(user);
                });
            }];
        };
        if (currentUID.length) {
            [UsrMgr p_readUserFromDiskAsync:currentUID completion:^(UserModel * _Nullable diskUser) {
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf || ![currentUID isEqualToString:PPProSessionCoordinator.shared.activeUID]) return;
                if ([diskUser.uid isEqualToString:currentUID]) {
                    PPLOG(@"[FUM] viewDidLoad cached dashboard user: uid=%@ email=%@ name=%@",
                          diskUser.uid, diskUser.UserEmail, diskUser.displayName);
                    applyDashboardUser(diskUser);
                    return;
                }
                reloadFromServer();
            }];
        } else {
            reloadFromServer();
        }
        return;
    }
}

#pragma mark - UI Header
- (void)setupHeaderUIWithUser:(UserModel *)curUser {
    if (!curUser) return;

    PPLOG(@"[FUM] setupHeaderUIWithUser: uid=%@ email=%@ name=%@",
          curUser.uid, curUser.UserEmail, curUser.displayName);

    [self pp_buildDashboardHeaderIfNeeded];
    [self pp_refreshQuickActions];
    [self updateHeaderWithUser:curUser];
    [self pp_refreshTableHeaderHeight];
}

- (void)didTapAddProfilePhoto {
    [PPFunc pp_playTapEffect];
    if (![PPProSessionCoordinator.shared currentUser]) {
        NSLog(@"⚠️ [ProfilePhoto] User not logged in");
        [PPToast toast:kLang(@"Please login first")];
        return;
    }

    NSLog(@"📸 [ProfilePhoto] System photo picker opened");

    if (@available(iOS 14.0, *)) {
        // iOS 14+: PHPicker (no permission prompt, handles iCloud automatically)
        PHPickerConfiguration *config = [[PHPickerConfiguration alloc] init];
        config.selectionLimit = 1;
        config.filter = [PHPickerFilter imagesFilter];
        // Prefer the current/full rep; iCloud download handled by the system
        config.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCurrent;

        PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:config];
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
    } else {
        // iOS 13 and earlier: UIImagePickerController
        if (![UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypePhotoLibrary]) {
            [PPToast toast:kLang(@"Photo library unavailable")];
            return;
        }
        UIImagePickerController *picker = [UIImagePickerController new];
        picker.sourceType = UIImagePickerControllerSourceTypePhotoLibrary;
        picker.mediaTypes = @[(NSString *)kUTTypeImage];
        picker.delegate = self;
        picker.allowsEditing = NO;
        [self presentViewController:picker animated:YES completion:nil];
    }
}

#pragma mark - PHPicker (iOS 14+)

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results API_AVAILABLE(ios(14.0)){
    [picker dismissViewControllerAnimated:YES completion:nil];

    if (results.count == 0) {
        NSLog(@"🚫 [ProfilePhoto] Photo picker canceled / no selection");
        return;
    }

    PHPickerResult *result = results.firstObject;
    NSItemProvider *provider = result.itemProvider;

    if ([provider canLoadObjectOfClass:[UIImage class]]) {
        // HUD – ring
        self.hud = [JGProgressHUD progressHUDWithStyle:JGProgressHUDStyleDark];
        self.hud.indicatorView = [[JGProgressHUDRingIndicatorView alloc] init];
        self.hud.textLabel.text = kLang(@"Preparing…");
        [self.hud showInView:self.view];
        NSLog(@"⏳ [ProfilePhoto] HUD displayed (Preparing…)");

        __weak typeof(self) weakSelf = self;
        [provider loadObjectOfClass:[UIImage class] completionHandler:^(__kindof id<NSItemProviderReading>  _Nullable object, NSError * _Nullable error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) self = weakSelf;
                if (!self) return;

                if (error) {
                    NSLog(@"❌ [ProfilePhoto] ItemProvider load error: %@", error);
                    [self.hud dismiss];
                    [PPToast toast:kLang(@"Image load failed")];
                    return;
                }

                UIImage *image = (UIImage *)object;
                if (!image) {
                    NSLog(@"❌ [ProfilePhoto] ItemProvider returned nil image");
                    [self.hud dismiss];
                    [PPToast toast:kLang(@"Image load failed")];
                    return;
                }

                [PPFunc pp_presentCircularCropperWithImage:image fromController:self];



            });
        }];
    } else if ([provider hasItemConformingToTypeIdentifier:@"public.jpeg"]) {
        // Fallback path: load data rep if UIImage class isn’t directly available
        self.hud = [JGProgressHUD progressHUDWithStyle:JGProgressHUDStyleDark];
        self.hud.indicatorView = [[JGProgressHUDRingIndicatorView alloc] init];
        self.hud.textLabel.text = kLang(@"Preparing…");
        [self.hud showInView:self.view];

        __weak typeof(self) weakSelf = self;
        [provider loadDataRepresentationForTypeIdentifier:@"public.jpeg"
                                        completionHandler:^(NSData * _Nullable data, NSError * _Nullable error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) self = weakSelf;
                if (!self) return;

                if (error || data.length == 0) {
                    NSLog(@"❌ [ProfilePhoto] Data rep load failed: %@", error);
                    [self.hud dismiss];
                    [PPToast toast:kLang(@"Image load failed")];
                    return;
                }
                UIImage *img = [UIImage imageWithData:data];
                if (!img) {
                    NSLog(@"❌ [ProfilePhoto] Failed to decode JPEG");
                    [self.hud dismiss];
                    [PPToast toast:kLang(@"Image load failed")];
                    return;
                }

                NSLog(@"✅ [ProfilePhoto] Image ready for upload");
                [PPFunc pp_presentCircularCropperWithImage:img fromController:self];

            });
        }];
    } else {
        NSLog(@"⚠️ [ProfilePhoto] Provider cannot load UIImage or public.jpeg");
        [PPToast toast:kLang(@"Unsupported image type")];
    }
}

-(void)cropViewController:(TOCropViewController *)cropViewController didCropToCircularImage:(UIImage *)image withRect:(CGRect)cropRect angle:(NSInteger)angle
{
    [cropViewController dismissViewControllerAnimated:YES completion:^{

        [self startUploadOfImage:image];
    }];
}

#pragma mark - UIImagePickerController (iOS 13-)

- (void)imagePickerController:(UIImagePickerController *)picker
didFinishPickingMediaWithInfo:(NSDictionary<UIImagePickerControllerInfoKey,id> *)info {
    [picker dismissViewControllerAnimated:YES completion:nil];

    UIImage *image = info[UIImagePickerControllerOriginalImage] ?: info[UIImagePickerControllerEditedImage];
    if (!image) {
        NSLog(@"❌ [ProfilePhoto] No image from UIImagePickerController");
        [PPToast toast:kLang(@"Image load failed")];
        return;
    }
    [PPHUD dismiss];
    [PPHUD showRingIn:self.view title:kLang(@"Preparing…")];
    NSLog(@"⏳ [ProfilePhoto] HUD displayed (Preparing…)");

    NSLog(@"✅ [ProfilePhoto] Image ready for upload (legacy picker)");
    [PPFunc pp_presentCircularCropperWithImage:image fromController:self];
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    [picker dismissViewControllerAnimated:YES completion:nil];
    NSLog(@"🚫 [ProfilePhoto] Photo picker canceled");
}



// Upload helper using FUManager progress
- (void)startUploadOfImage:(UIImage *)img {
    NSLog(@"📤 [Upload] Starting upload process…");
    [PPHUD dismiss];
    self.hud.textLabel.text = kLang(@"Uploading…");
    self.hud.detailTextLabel.text = nil;
    JGProgressHUDRingIndicatorView *ring = (JGProgressHUDRingIndicatorView *)self.hud.indicatorView;
    ring.progress = 0.0;

    __weak typeof(self) weakSelf = self;
    [[FUManager shared] updatePhotoImage:img
                         maxDimension_px:800
                                maxBytes:350*1024
                                progress:^(double fraction) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self.hud) return;

        ring.progress = fraction;
        self.hud.textLabel.text = [NSString stringWithFormat:@"%.0f%%", fraction * 100.0];

        NSLog(@"📊 [Upload] Progress: %.1f%%", fraction * 100.0);
    }
                              completion:^(NSURL * _Nullable url, NSError * _Nullable error)
     {
        __strong typeof(weakSelf) self = weakSelf;

        if (error || !url) {
            NSLog(@"❌ [Upload] Failed with error: %@", error.localizedDescription);

            self.hud.indicatorView = [[JGProgressHUDErrorIndicatorView alloc] init];
            self.hud.textLabel.text = kLang(@"Failed");
            self.hud.detailTextLabel.text = error.localizedDescription ?: kLang(@"Upload failed");
            [self.hud dismissAfterDelay:1.4];
            self.hud = nil;
            return;
        }

        NSLog(@"✅ [Upload] Success! File URL: %@", url.absoluteString);

        // Success -> swap indicator, then set the avatar
        self.hud.indicatorView = [[JGProgressHUDSuccessIndicatorView alloc] init];
        self.hud.textLabel.text = kLang(@"Done");
        self.hud.detailTextLabel.text = nil;
        [self.hud dismissAfterDelay:0.9];
        self.hud = nil;


        UsrMgr.currentUser.UserImageUrl = url;
        UsrMgr.currentUser.photoURL = url.absoluteString;
        [UsrMgr p_cacheUser:UsrMgr.currentUser];

        [self updateHeaderWithUser:UsrMgr.currentUser];
        [[NSNotificationCenter defaultCenter] postNotificationName:@"PPProUserProfileDidUpdateNotification" object:nil];
        [PPToast toast:kLang(@"Saved") style:PPToastStyleSuccess haptic:YES duration:1.6];
    }];
}





- (void)pp_setAddPhotoBadgeVisible:(BOOL)visible {
    if (!self.addPhotoButton) return;
    self.addPhotoButton.hidden = NO;
    [UIView animateWithDuration:0.20
                     animations:^{
        self.addPhotoButton.alpha = visible ? 1.0 : 0.0;
        self.addPhotoButton.transform = visible ? CGAffineTransformIdentity : CGAffineTransformMakeScale(0.88, 0.88);
    } completion:^(__unused BOOL finished) {
        self.addPhotoButton.hidden = !visible;
    }];
}

- (NSData *)pp_avatarPNGFromImage:(UIImage *)image maxSide:(CGFloat)side {
    if (!image) return nil;

    CGSize s = image.size;
    CGFloat maxDim = MAX(s.width, s.height);
    UIImage *outImg = image;

    if (maxDim > side) {
        CGFloat scale = side / maxDim;
        CGSize newSize = CGSizeMake(floor(s.width * scale), floor(s.height * scale));

        UIGraphicsBeginImageContextWithOptions(newSize, NO, 1.0);
        [image drawInRect:(CGRect){.origin=CGPointZero, .size=newSize}];
        outImg = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
    }
    NSData *data = UIImagePNGRepresentation(outImg);
    return data;
}

// Called whenever data changes (can be reused)
- (void)updateHeaderWithUser:(UserModel *)u {
    if (!u) return;
    PPLOG(@"updateHeaderWithUser: uid=%@ role(raw)=%ld -> localized=%@",
          u.uid, (long)u.role, [PPRolePermission localizedRoleName:u.role]);
    PPLOG(@"updateHeaderWithUser: %@ / %@", u.uid, u.displayName);

    [self pp_applyDashboardNameForUser:u];
    self.dashboardAccessLabel.text = [self pp_accessSummaryForUser:u];
    [self pp_startQuickActionSignalObserversForUser:u];
    [self pp_updateDashboardHeroLiveState];
    [self pp_refreshQuickActions];

    NSURL *url = nil;
    if ([u.UserImageUrl isKindOfClass:NSURL.class]) {
        url = (NSURL *)u.UserImageUrl;
    } else if ([u.UserImageUrl isKindOfClass:NSString.class]) {
        url = [NSURL URLWithString:(NSString *)u.UserImageUrl];
    }

    if (!url.absoluteString.length && [PPProSessionCoordinator.shared currentUser].photoURL.absoluteString.length) {
        url = [PPProSessionCoordinator.shared currentUser].photoURL;
    }

    [self pp_applyAvatarURL:url];
    [self pp_refreshTableHeaderHeight];
}

- (void)didTapEditNameButton {
    [PPFunc pp_playTapEffect];


    [PPAlertHelper showTextPromptIn:self
                              title:kLang(@"EditName")
                           subtitle:kLang(@"EnterYourName")
                        placeholder:UsrMgr.currentUser.displayName
                        initialText:UsrMgr.currentUser.displayName
                        confirmText:nil
                         cancelText:nil
                        secureEntry:NO
                       keyboardType:UIKeyboardTypeAlphabet
                         completion:^(NSString * _Nullable text) {

        [PPHUD showRingIn:self.view title:kLang(@"Updating") subtitle:kLang(@"Please wait")];
        if (text.length == 0) { [PPHUD dismiss]; return; }

        UserModel *usr = UsrMgr.currentUser;
        usr.displayName = text;
        [UsrMgr p_cacheUser:usr];
        [usr SYNC:^(NSError * _Nullable error) {

            dispatch_async(dispatch_get_main_queue(), ^{
                // Your code to execute on main thread
                [UIView animateWithDuration:0.4 animations:^{
                    [self updateHeaderWithUser:UsrMgr.currentUser];
                } completion:^(BOOL finished) {

                    [PPHUD dismiss];
                    [PPHUD showSuccess:kLang(@"Saved")];

                }];

            });
        }];
    }];
}


- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self pp_refreshTableHeaderHeight];
    [self pp_refreshSubscriptionFooterHeight];
    [self pp_applyDashboardHeroShadow];
}

#pragma mark - UI Header

- (void)pp_applyAvatarURL:(NSURL * _Nullable)url {
    UIImage *placeholder = [UIImage systemImageNamed:@"person.crop.circle.fill"];
    self.avatarIMV.image = placeholder;
    self.avatarIMV.tintColor = SeconderyTextClr;

    if (!url.absoluteString.length) {
        self.avatarIMV.contentMode = UIViewContentModeCenter;
        [self pp_setAddPhotoBadgeVisible:YES];
        return;
    }

    __weak typeof(self) weakSelf = self;
    [self.avatarIMV setImageFromUrl:url.absoluteString
                   placeholderImage:@"person.crop.circle.fill"
                         completion:^(UIImage *image) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        BOOL hasImage = (image != nil);
        strongSelf.avatarIMV.contentMode = hasImage ? UIViewContentModeScaleAspectFill : UIViewContentModeCenter;
        [strongSelf pp_setAddPhotoBadgeVisible:!hasImage];
        [strongSelf pp_refreshTableHeaderHeight];
    }];
}

- (void)pp_refreshTableHeaderHeight {
    if (!self.headerRoot) return;

    CGFloat targetWidth = MAX(self.tableView.bounds.size.width, self.view.bounds.size.width);
    CGFloat currentMinOffsetY = -self.tableView.adjustedContentInset.top;
    CGFloat currentOffsetY = self.tableView.contentOffset.y;
    BOOL wasPinnedToTop = currentOffsetY <= (currentMinOffsetY + 1.0);
    CGRect frame = self.headerRoot.frame;
    BOOL didChangeWidth = fabs(frame.size.width - targetWidth) > 0.5;
    frame.size.width = targetWidth;
    self.headerRoot.frame = frame;

    [self.headerRoot setNeedsLayout];
    [self.headerRoot layoutIfNeeded];

    CGSize targetSize = CGSizeMake(targetWidth, UILayoutFittingCompressedSize.height);
    CGFloat height = [self.headerRoot systemLayoutSizeFittingSize:targetSize
                                    withHorizontalFittingPriority:UILayoutPriorityRequired
                                          verticalFittingPriority:UILayoutPriorityFittingSizeLevel].height;
    height = MAX(1.0, height);

    if (didChangeWidth || fabs(self.headerRoot.frame.size.height - height) > 0.5) {
        frame.size.height = height;
        self.headerRoot.frame = frame;
        self.tableView.tableHeaderView = self.headerRoot;
        if (wasPinnedToTop) {
            [self.tableView setContentOffset:CGPointMake(0, -self.tableView.adjustedContentInset.top) animated:NO];
        }
    }

    self.avatarIMV.layer.cornerRadius = self.avatarIMV.bounds.size.height / 2.0;
    self.avatarIMV.clipsToBounds = YES;
}

#pragma mark - Table reload animation

- (void)reloadTableAnimated:(BOOL)animated {
    [self.tableView reloadData];
    [self.tableView layoutIfNeeded];

    if (animated) {
        [self pp_animateVisibleCellsModern];
    }
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    return [self pp_formSectionTitleAtIndex:section].length > 0 ? 46.0 : 14.0;
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section {
    return section == self.form.formSections.count - 1 ? 12.0 : 8.0;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    NSString *title = [self pp_formSectionTitleAtIndex:section];
    UIView *container = [[UIView alloc] init];
    container.backgroundColor = UIColor.clearColor;
    container.semanticContentAttribute = UISemanticContentAttributeForceLeftToRight;

    if (title.length == 0) {
        return container;
    }

    UILabel *label = [[UILabel alloc] init];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.font = [Styling fontBold:14];
    label.textColor = SeconderyTextClr;
    label.text = title;
    label.textAlignment = Language.alignmentForCurrentLanguage;
    [container addSubview:label];

    UIView *dotView = [[UIView alloc] init];
    dotView.translatesAutoresizingMaskIntoConstraints = NO;
    dotView.backgroundColor = [AppPrimaryClr colorWithAlphaComponent:0.20];
    dotView.layer.cornerRadius = 4.0;
    [container addSubview:dotView];

    UIView *line = [[UIView alloc] init];
    line.translatesAutoresizingMaskIntoConstraints = NO;
    line.backgroundColor = [AppPrimaryClr colorWithAlphaComponent:0.12];
    line.layer.cornerRadius = 1.0;
    [container addSubview:line];

    BOOL isRTL = Language.isRTL;
    NSMutableArray<NSLayoutConstraint *> *constraints = [NSMutableArray arrayWithArray:@[
        [dotView.centerYAnchor constraintEqualToAnchor:container.centerYAnchor constant:4.0],
        [dotView.widthAnchor constraintEqualToConstant:8.0],
        [dotView.heightAnchor constraintEqualToConstant:8.0],
        [label.centerYAnchor constraintEqualToAnchor:dotView.centerYAnchor],
        [line.centerYAnchor constraintEqualToAnchor:dotView.centerYAnchor],
        [line.heightAnchor constraintEqualToConstant:1.0],
    ]];

    if (isRTL) {
        [constraints addObjectsFromArray:@[
            [dotView.trailingAnchor constraintEqualToAnchor:container.trailingAnchor constant:-(PPAdminDashboardHorizontalInset + 4.0)],
            [label.trailingAnchor constraintEqualToAnchor:dotView.leadingAnchor constant:-10.0],
            [line.leadingAnchor constraintEqualToAnchor:container.leadingAnchor constant:PPAdminDashboardHorizontalInset + 4.0],
            [line.trailingAnchor constraintEqualToAnchor:label.leadingAnchor constant:-12.0],
        ]];
    } else {
        [constraints addObjectsFromArray:@[
            [dotView.leadingAnchor constraintEqualToAnchor:container.leadingAnchor constant:PPAdminDashboardHorizontalInset + 4.0],
            [label.leadingAnchor constraintEqualToAnchor:dotView.trailingAnchor constant:10.0],
            [line.leadingAnchor constraintEqualToAnchor:label.trailingAnchor constant:12.0],
            [line.trailingAnchor constraintEqualToAnchor:container.trailingAnchor constant:-(PPAdminDashboardHorizontalInset + 4.0)],
        ]];
    }

    [NSLayoutConstraint activateConstraints:constraints];

    return container;
}

#pragma mark - TableView Background Section Style
- (void)tableView:(UITableView *)tableView willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)indexPath {

    /* ── XLAdminCell cards handle their own rendering ── */
    if ([cell isKindOfClass:[XLAdminCell class]]) {
        cell.backgroundColor = UIColor.clearColor;
        cell.contentView.backgroundColor = UIColor.clearColor;
        cell.preservesSuperviewLayoutMargins = NO;
        cell.layoutMargins = UIEdgeInsetsMake(0, 12, 0, 12);
        cell.separatorInset = UIEdgeInsetsMake(0, 12, 0, 12);
        return;
    }

    /* ── Standard rows (switch, etc.) → card-style surface ── */
    UIColor *accent  = AppPrimaryClr;
    UIColor *surface = AppForgroundColr;
    BOOL isDark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;

    cell.backgroundColor = UIColor.clearColor;
    cell.contentView.backgroundColor = UIColor.clearColor;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.textLabel.font = [Styling fontMedium:15];
    cell.textLabel.textColor = PrimaryTextClr;
    cell.preservesSuperviewLayoutMargins = NO;
    cell.layoutMargins = UIEdgeInsetsMake(0, 12, 0, 12);
    cell.separatorInset = UIEdgeInsetsMake(0, 12, 0, 12);

    /* Reuse or create a background card view (tag 8801) */
    UIView *bg = [cell.contentView viewWithTag:8801];
    if (!bg) {
        bg = [[UIView alloc] init];
        bg.tag = 8801;
        bg.translatesAutoresizingMaskIntoConstraints = NO;
        bg.layer.cornerRadius  = 22.0;
        bg.layer.cornerCurve   = kCACornerCurveContinuous;
        bg.userInteractionEnabled = NO;
        [cell.contentView insertSubview:bg atIndex:0];
        [NSLayoutConstraint activateConstraints:@[
            [bg.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:4],
            [bg.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-4],
            [bg.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:2],
            [bg.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-2],
        ]];
    }
    bg.backgroundColor = surface;
    bg.layer.borderWidth  = 1.0 / UIScreen.mainScreen.scale;
    bg.layer.borderColor  = [accent colorWithAlphaComponent:isDark ? 0.12 : 0.08].CGColor;
    bg.layer.shadowColor  = UIColor.clearColor.CGColor;
    bg.layer.shadowOpacity = isDark ? 0.10 : 0.04;
    bg.layer.shadowRadius  = 8.0;
    bg.layer.shadowOffset  = CGSizeMake(0, 3);
    bg.clipsToBounds = NO;
    cell.clipsToBounds = NO;
    cell.contentView.clipsToBounds = NO;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    XLFormRowDescriptor *row = [self pp_rowDescriptorForIndexPath:indexPath];
    return [row.rowType isEqualToString:@"XLAdminCell"] ? 78.0 : 78.0;
}


#pragma mark - Language Actions

- (void)didTapLanguage {
    [PPFunc pp_playTapEffect];

    NSInteger newLangVal = ([Language languageVal] == 0) ? 1 : 0;
    NSString *newLang = LanguageCode[newLangVal];
    UIImage *warnIcon = [UIImage systemImageNamed:@"globe.central.south.asia.fill"]; // AlertIcon
    __weak typeof(self) weakSelf = self;
    [PPAlertHelper showConfirmationIn:self
                                title:kLang(@"Confirm_LanguageChange_Title")
                             subtitle:kLang(@"Confirm_LanguageChange_Msg")
                          placeholder:nil
                        confirmButton:kLang(@"Confirm")
                         cancelButton:kLang(@"Cancel")
                                 icon:warnIcon
                         confirmBlock:^{
        [Language userSelectedLanguage:newLang];
        [PPAlertHelper showSuccessIn:weakSelf
                               title:kLang(@"Success")
                            subtitle:kLang(@"Language changed successfully")];
    }
                          cancelBlock:nil];
}
// Minimal login presentation that uses your AdminLoginViewController
- (void)showLogin {
    [PPFunc pp_playTapEffect];
    AdminLoginViewController *vc = [[AdminLoginViewController alloc] init];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)dealloc {
    [self pp_stopHeaderAccentMotion];
    [self pp_stopQuickActionSignalObservers];
    [self pp_stopProviderSubscriptionObserver];
    [self pp_stopInboxUnreadObserver];
    [self pp_stopSupportChatsUnreadObserver];
    if (self.reg) {
        [self.reg remove];
        self.reg = nil;
    }
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}


- (void)pp_handleUserProfileDidUpdateNotification:(__unused NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{
        UserModel *activeUser = [self pp_activeDashboardUser];
        if (activeUser) {
            [self updateHeaderWithUser:activeUser];
        } else {
            [self pp_refreshCommandCenterSnapshot];
        }
    });
}

- (void)pp_handleDeliveryCompanyMembershipDidChangeNotification:(__unused NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self pp_reconcileDeliveryCompanyFromServiceDiscovery];
    });
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    NSString *activeUID = PPProSessionCoordinator.shared.activeUID;
    if (activeUID.length) {
        __weak typeof(self) weakSelf = self;
        [AppMgr resolveOrganizationAccessForUID:activeUID completion:^(__unused NSDictionary *access, __unused NSError *error) {
            if ([PPProSessionCoordinator.shared.activeUID isEqual:activeUID]) [weakSelf pp_requestDebouncedDashboardRebuild];
        }];
    }
    [self pp_installCommandCenterSurfaceIfNeeded];
    [self pp_refreshDeliveryCompanyDashboardSummary];
    [self pp_refreshDeliveryCompanyMembership];
    if (self.providerSubscriptionState.initialDataAuthoritative) [self pp_refreshOwnedSubscriptions];

    if (UsrMgr.currentUser) {
        [self updateHeaderWithUser:UsrMgr.currentUser];
        // Reconcile the dashboard-owned listener with the current Firebase Auth
        // owner and any staff/provider eligibility changes made while away.
        [self pp_startInboxUnreadObserverForUser:UsrMgr.currentUser];
    }
    if (self.didCompleteInitialDashboardLoad) {
        [self pp_rebuildDashboardFormPreservingOffset:YES];
    }

    // The SwiftUI greeting header is the dashboard's single navigation owner.
    // Remove the retained legacy bar before hiding UINavigationBar so the
    // command surface reclaims its vertical space and no stale controls are
    // reattached by the shared PPNavBar lifecycle hook.
    [self pp_removeNavBar];
    [self.navigationController setNavigationBarHidden:YES animated:animated];

    // Own the navigation delegate so the custom SwiftUI dock tracks the stack
    // like a UITabBarController: returning to this dashboard root reselects
    // Pulse. Assigning here (rather than once) keeps ownership after any pushed
    // destination that may have set itself as delegate.
    self.navigationController.delegate = self;
    [self pp_syncDockSelectionWithTopViewController];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self pp_stopHeaderAccentMotion];

    // Pushed destinations continue to own their established PPNavBar setup.
    // Restore the host only when another controller is becoming the stack top;
    // returning to this dashboard hides it again in viewWillAppear:.
    if (self.navigationController.topViewController != self) {
        [self.navigationController setNavigationBarHidden:NO animated:animated];
        // Sync one last time so the dock reflects the destination we are
        // pushing before we relinquish the navigation delegate.
        [self pp_syncDockSelectionWithTopViewController];
        if (self.navigationController.delegate == (id<UINavigationControllerDelegate>)self) {
            self.navigationController.delegate = nil;
        }
    }
}

- (void)didTapBiometric {
    DLog(@"[Biometric] Dashboard biometric entry tapped while service is disabled");
    [PPToast toast:kLang(@"Biometric authentication is disabled") style:PPToastStyleInfo haptic:NO duration:2.0];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];

    [self pp_playDashboardEntranceIfNeeded];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self pp_updateAmbientGlowsForStyle];
        [self pp_refreshDashboardHeroMaterials];
        self.subscriptionFooterCard.backgroundColor = [self pp_subscriptionFooterSurfaceColor];
        [self pp_renderSubscriptionFooter];
        [self.tableView reloadData];
    }
}

- (void)didTapAuthButton {
    [PPFunc pp_playTapEffect];


    UIImage *warnIcon = [UIImage systemImageNamed:@"power.circle.fill"];
    // __weak typeof(self) weakSelf = self;


    [PPAlertHelper showConfirmationIn:self
                                title:kLang(@"Logout_Confirm_Title")
                             subtitle:kLang(@"Logout_Confirm_Message")
                          placeholder:nil
                        confirmButton:kLang(@"Confirm")
                         cancelButton:kLang(@"Cancel")
                                 icon:warnIcon
                         confirmBlock:^{
        // do the logout
        [[UserManager shared] signOut];

        // optional: if you use Face ID for login, clear saved creds
        // [BiometricHelper clearCredentials];

        // Flip to dashboard (SceneDelegate listens)
        [[NSNotificationCenter defaultCenter]
         postNotificationName:UserManagerAuthStateDidChangeNotification object:nil];

        // success feedback
        [PPAlertHelper showSuccessIn:self
                               title:kLang(@"Success")
                            subtitle:kLang(@"Logged out successfully")];

        // keep your toast too (optional)

        [PPToast toast:kLang(@"Logged out successfully") style:PPToastStyleSuccess haptic:YES duration:2.0 position:PPToastPositionBottom inView:self.tableView];
    } cancelBlock:nil];



}











/*



 // already logged in? -> nothing to do
 if ([FIRAuth auth].currentUser) return;

 // disabled due to non-admin last time?
 if ([[NSUserDefaults standardUserDefaults] boolForKey:kBiometricDisabledUntilManualLogin]) {
 DLog(@"[Biometric] disabled until manual admin login → skipping auto-auth");
 return;
 }

 // don't schedule twice + need stored creds
 if (self.didScheduleAutoFaceID || ![BiometricHelper hasStoredCredentials]) return;
 self.didScheduleAutoFaceID = YES;

 self.pendingAutoBlock = dispatch_block_create(0, ^{
 [BiometricHelper authenticateFrom:weakSelf delay:0 completion:^(NSString *email, NSString *password, NSError *err) {
 if (err) { DLog(@"[Biometric] auto-auth failed: %@", err.localizedDescription); return; }

 // Firebase sign-in
 [[FIRAuth auth] signInWithEmail:email password:password completion:^(FIRAuthDataResult * _Nullable result, NSError * _Nullable err2) {
 if (err2) { [PPAlertHelper showErrorIn:weakSelf title:kLang(@"Error") subtitle:err2.localizedDescription]; return; }

 FIRUser *user = result.user;
 [user getIDTokenResultWithCompletion:^(FIRAuthTokenResult * _Nullable tokenResult, NSError * _Nullable err3) {
 if (err3) { [PPAlertHelper showErrorIn:weakSelf title:kLang(@"Error") subtitle:kLang(@"StatusFetchClaims")]; return; }

 BOOL isAdmin = [tokenResult.claims[@"admin"] boolValue];
 if (!isAdmin) {
 // 🔴 Non-admin creds → disable Face ID auto & clear saved creds to stop the loop
 DLog(@"[Biometric] saved creds are NOT admin → disabling Face ID auto");
 [BiometricHelper clearCredentials];
 [[NSUserDefaults standardUserDefaults] setBool:YES forKey:kBiometricDisabledUntilManualLogin];

 [PPAlertHelper showErrorIn:weakSelf title:kLang(@"Error") subtitle:kLang(@"StatusNoAccess")];
 [UserManager.shared signOut];
 return; // do NOT re-schedule
 }

 // ✅ Admin path
 [[UserManager shared] ensureUserDocumentExistsForAuthUser:user completion:^(__unused UserModel * _Nullable userModel, NSError * _Nullable e3) {
 if (e3) { [PPAlertHelper showErrorIn:weakSelf title:kLang(@"Error") subtitle:kLang(@"StatusUserDocError")]; return; }

 [[UserManager shared] startListeningUserWithUID:user.uid onChange:^(__unused UserModel * _Nullable u) {}];
 // ✅ NAVIGATION HANDOFF — SceneDelegate will switch root
 [[NSNotificationCenter defaultCenter] postNotificationName:UserManagerAuthStateDidChangeNotification
 object:nil];
 //return; // do not push / pop here
 [PPToast toast:kLang(@"Login successful") style:PPToastStyleSuccess haptic:YES duration:2.0 position:PPToastPositionTop inView:self.tableView];


 }];
 }];
 }];
 }];
 });



 */
@end
