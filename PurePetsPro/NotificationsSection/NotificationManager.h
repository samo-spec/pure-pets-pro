//
//  NotificationManager.h
//  PurePetsPro
//
//  Created by Mohammed Ahmed on 24/08/2025.
//


// NotificationManager.h
#import <Foundation/Foundation.h>
#import "PPFirebaseCompat.h"
#import "NotificationModel.h"
NS_ASSUME_NONNULL_BEGIN

typedef void(^PPNotifPage)(NSArray<NotificationModel *> *items, FIRDocumentSnapshot *_Nullable lastDoc, NSError *_Nullable err);
typedef void(^PPInboxObserverStateHandler)(NSArray<NotificationModel *> *items, NSError *_Nullable error);

@interface NotificationManager : NSObject
+ (instancetype)shared;

// paths: admin notifications collection (global) and per-user inbox
- (FIRCollectionReference *)adminCollection;     // /admin/notifications/items
- (FIRCollectionReference *)inboxForUser:(NSString *)uid; // /users/{uid}/inbox

// reads
/// Resolve an inert V2 order tap from the active account's authoritative inbox.
- (void)resolveOrderNotificationReference:(NSDictionary<NSString *, NSString *> *)reference
                               completion:(void (^)(NotificationModel * _Nullable model, NSError * _Nullable error))completion;

- (id<FIRListenerRegistration> _Nullable)observeInboxForUser:(NSString *)uid
                                                     handler:(void(^)(NSArray<NotificationModel *> *items))handler;

/// Error-aware dashboard observer. It waits for every inbox source authorized for
/// the current account to answer once, preserves each source's last confirmed data
/// across listener replacement, and emits every subsequent merged update. Any
/// configured source failure or cache-only snapshot is reported as degraded while
/// confirmed items remain available. Existing items-only callers remain compatible.
- (id<FIRListenerRegistration> _Nullable)observeInboxForUser:(NSString *)uid
                                                stateHandler:(PPInboxObserverStateHandler)handler;

- (void)stopListening;

- (void)fetchInboxPageForUser:(NSString *)uid
                        limit:(NSInteger)limit
                     startAfter:(FIRDocumentSnapshot *_Nullable)startAfter
                      completion:(PPNotifPage)completion;

// writes
- (void)markRead:(NotificationModel *)model forUser:(NSString *_Nullable)uid completion:(void(^_Nullable)(NSError * _Nullable err ))completion;

@end
NS_ASSUME_NONNULL_END
