//
//  NotificationManager 2.m
//  PurePetsAdmin
//
//  Created by Mohammed Ahmed on 24/08/2025.
//


// NotificationManager+Targets.m
#import "NotificationManager+Targets.h"
#import "ChatThreadModel.h"
#import "NotificationModel.h"
#import "PPDeliveryOrderDetailViewController.h"
#import "PPDeliveryOrderModel.h"
#import "PPFulfillmentDetailViewController.h"
#import "PPFulfillmentManager.h"
#import "PPAlertHelper.h"
#import "PPFulfillmentModel.h"
#import "PPHUD.h"
#import "PPProInAppNotificationPresenter.h"
#import "PPToast.h"
#import "PPUserMessagesViewController.h"
#import "PPFirebaseCompat.h"
#import "AppDelegate.h"
#import "Language.h"
#import "PurePetsPro-Swift.h"

NSString * const PPPartnerLifecycleRouteNotification = @"PPPartnerLifecycleRouteNotification";

static NSString *PPProNotificationTargetsTrimmedString(id value)
{
    if ([value isKindOfClass:NSString.class]) {
        return [(NSString *)value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    }
    if ([value isKindOfClass:NSNumber.class]) {
        return [(NSNumber *)value stringValue];
    }
    return @"";
}

static NSDictionary *PPProNotificationTargetsSafeDictionary(id value)
{
    return [value isKindOfClass:NSDictionary.class] ? value : @{};
}

static NSString *PPProNotificationTargetsFirstStringForKeys(NSDictionary *source, NSArray<NSString *> *keys)
{
    NSDictionary *safeSource = PPProNotificationTargetsSafeDictionary(source);
    for (NSString *key in keys) {
        NSString *value = PPProNotificationTargetsTrimmedString(safeSource[key]);
        if (value.length > 0) return value;
    }
    return @"";
}

static NSString *PPProNotificationTargetsNestedStringForKeys(NSDictionary *source,
                                                             NSArray<NSString *> *containerKeys,
                                                             NSArray<NSString *> *valueKeys)
{
    NSDictionary *safeSource = PPProNotificationTargetsSafeDictionary(source);
    for (NSString *containerKey in containerKeys) {
        NSDictionary *nested = PPProNotificationTargetsSafeDictionary(safeSource[containerKey]);
        NSString *value = PPProNotificationTargetsFirstStringForKeys(nested, valueKeys);
        if (value.length > 0) return value;
    }
    return @"";
}

static NSString *PPProNotificationTargetsNormalizedString(id value)
{
    NSString *clean = [[PPProNotificationTargetsTrimmedString(value) lowercaseString] copy];
    clean = [clean stringByReplacingOccurrencesOfString:@"." withString:@"_"];
    clean = [clean stringByReplacingOccurrencesOfString:@"-" withString:@"_"];
    clean = [clean stringByReplacingOccurrencesOfString:@" " withString:@"_"];
    return clean;
}

static BOOL PPProNotificationDocumentIDIsValid(NSString *value)
{
    return value.length > 0 && value.length <= 500 && ![value containsString:@"/"] &&
        ![value isEqualToString:@"."] && ![value isEqualToString:@".."] &&
        !([value hasPrefix:@"__"] && [value hasSuffix:@"__"]);
}

// The Pro push adapter calls this fulfillmentId. The same staff.order.created
// inbox row retains officialFulfillmentId and the parent's payments_order route.
static BOOL PPProOfficialOrderNotification(NSDictionary *payload)
{
    NSString *event = PPProNotificationTargetsNormalizedString(payload[@"eventType"]);
    NSString *route = PPProNotificationTargetsNormalizedString(payload[@"route"]);
    return [event isEqualToString:@"staff_order_created"] ||
        (!event.length && payload[@"officialFulfillmentId"] &&
         ([route isEqualToString:@"payments_order"] || [route isEqualToString:@"fulfillment_order"]));
}

static NSString *PPProNotificationFulfillmentID(NSDictionary *payload)
{
    NSString *child = PPProNotificationTargetsFirstStringForKeys(payload, @[@"fulfillmentId", @"fulfillmentID"]);
    if (!PPProOfficialOrderNotification(payload)) return child;
    NSString *official = PPProNotificationTargetsTrimmedString(payload[@"officialFulfillmentId"]);
    return official.length ? official : child;
}

static BOOL PPProNotificationTargetsIsCompanyDeliveryPayload(NSDictionary *payload)
{
    NSDictionary *safePayload = PPProNotificationTargetsSafeDictionary(payload);
    NSString *type = PPProNotificationTargetsNormalizedString(PPProNotificationTargetsFirstStringForKeys(safePayload, @[@"notificationType", @"type", @"eventKey"]));
    NSString *route = PPProNotificationTargetsNormalizedString(safePayload[@"route"]);
    // Workforce driver tasks ("driver_task") are delivery requests too. They are
    // handed to the scene's company-delivery handler, which opens the driver
    // cockpit instead of reading FulfillmentOrders/Orders from the client.
    return [type hasPrefix:@"company_delivery"] || [route isEqualToString:@"fleet_partner"] ||
           [route isEqualToString:@"driver_task"];
}

static void PPProNotificationTargetsComplete(BOOL handled, void (^completion)(BOOL handled))
{
    if (!completion) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        completion(handled);
    });
}

@implementation NotificationManager (Targets)

+ (BOOL)isOrganizationCasePayload:(NSDictionary *)payload forUID:(NSString *)uid
{
    if (![payload isKindOfClass:NSDictionary.class] || !uid.length ||
        ![payload[@"targetUid"] isEqual:uid] || ![payload[@"targetApp"] isEqual:@"pro_ios"] ||
        ![payload[@"targetActorKey"] isEqual:[@"provider:" stringByAppendingString:uid]] ||
        ![[payload[@"schemaVersion"] description] isEqualToString:@"2"] ||
        ![[payload[@"organizationProtocol"] description] isEqualToString:@"1"] ||
        ![payload[@"route"] isEqual:@"adoption/application"] ||
        ![payload[@"contextType"] isEqual:@"adoption_application"] ||
        ![payload[@"contextId"] isEqual:payload[@"applicationId"]]) return NO;
    for (NSString *key in @[@"notificationId", @"organizationId", @"applicationId", @"listingId"]) {
        if (![payload[key] isKindOfClass:NSString.class] || !PPProNotificationDocumentIDIsValid(payload[key])) return NO;
    }
    BOOL chat = [[payload[@"caseChat"] description] isEqualToString:@"1"];
    return [payload[@"scope"] isEqual:(chat ? @"provider.chat" : @"provider.community")] &&
        [payload[@"eventType"] isEqual:(chat ? @"provider.chat.message" : @"provider.community.update")];
}

+ (NSDictionary *)routingPayloadForNotificationModel:(NotificationModel *)model
{
    if (![model isKindOfClass:NotificationModel.class]) {
        return nil;
    }

    NSDictionary *meta = PPProNotificationTargetsSafeDictionary(model.meta);
    NSMutableDictionary *payload = [NSMutableDictionary dictionary];
    for (NSString *containerKey in @[@"order", @"orderData", @"payload"]) {
        NSDictionary *nested = PPProNotificationTargetsSafeDictionary(meta[containerKey]);
        if (nested.count > 0) {
            [payload addEntriesFromDictionary:nested];
        }
    }
    [payload addEntriesFromDictionary:meta];
    if (model.targetUserID.length) payload[@"targetUserID"] = model.targetUserID;

    NSString *notificationID = PPProNotificationTargetsFirstStringForKeys(payload, @[@"notificationId", @"id"]);
    if (notificationID.length == 0) notificationID = PPProNotificationTargetsTrimmedString(model.nid);
    if (notificationID.length > 0) payload[@"notificationId"] = notificationID;

    NSString *orderID = PPProNotificationTargetsFirstStringForKeys(payload, @[@"orderId", @"orderID", @"parentOrderId", @"parentOrderID"]);
    if (orderID.length > 0) payload[@"orderId"] = orderID;

    NSString *threadID = PPProNotificationTargetsFirstStringForKeys(payload, @[@"conversationId", @"threadId", @"threadID"]);
    if (threadID.length > 0) payload[@"threadId"] = threadID;

    NSString *fulfillmentID = PPProNotificationFulfillmentID(payload);
    if (fulfillmentID.length && !PPProNotificationTargetsTrimmedString(payload[@"fulfillmentId"]).length) {
        payload[@"fulfillmentId"] = fulfillmentID;
    }

    NSString *type = PPProNotificationTargetsFirstStringForKeys(payload, @[@"notificationType", @"type", @"eventKey", @"threadType", @"conversationType", @"route"]);
    if (type.length > 0) {
        payload[@"type"] = type;
        if (PPProNotificationTargetsTrimmedString(payload[@"notificationType"]).length == 0) {
            payload[@"notificationType"] = type;
        }
    }

    NSString *title = [model pp_localizedTitleForCurrentLanguage];
    if (title.length == 0) title = PPProNotificationTargetsTrimmedString(model.title);
    NSString *body = [model pp_localizedBodyForCurrentLanguage];
    if (body.length == 0) body = PPProNotificationTargetsTrimmedString(model.body);
    if (title.length > 0) payload[@"title"] = title;
    if (body.length > 0) payload[@"body"] = body;

    return payload.copy;
}

+ (PPProNotificationTargetKind)targetKindForPayload:(NSDictionary *)payload
{
    NSDictionary *safePayload = PPProNotificationTargetsSafeDictionary(payload);
    if (safePayload.count == 0) {
        return PPProNotificationTargetKindUnknown;
    }

    // A scoped chat notification belongs to its authorized case, never the general message inbox.
    NSString *caseRoute = PPProNotificationTargetsTrimmedString(safePayload[@"route"]).lowercaseString;
    NSString *caseScope = PPProNotificationTargetsTrimmedString(safePayload[@"scope"]).lowercaseString;
    NSDictionary *financeMeta = [safePayload[@"meta"] isKindOfClass:NSDictionary.class] ? safePayload[@"meta"] : @{};
    NSString *financialRoute = caseRoute.length ? caseRoute : PPProNotificationTargetsTrimmedString(financeMeta[@"route"]);
    NSString *financialScope = caseScope.length ? caseScope : PPProNotificationTargetsTrimmedString(financeMeta[@"scope"]);
    if (([financialRoute isEqualToString:@"provider/accounting"] && [financialScope isEqualToString:@"provider.settlements"]) ||
        ([financialScope isEqualToString:@"provider.account"] && PPProNotificationTargetsTrimmedString(safePayload[@"subscriptionEvent"] ?: financeMeta[@"subscriptionEvent"]).length)) {
        return PPProNotificationTargetKindPartnerLifecycle;
    }
    NSString *organizationID = PPProNotificationTargetsTrimmedString(safePayload[@"organizationId"]);
    if ([caseRoute isEqualToString:@"community/organization"]) {
        return [caseScope isEqualToString:@"provider.onboarding"] && PPProNotificationDocumentIDIsValid(organizationID) &&
            [PPProNotificationTargetsTrimmedString(safePayload[@"providerType"]) isEqualToString:@"organization"]
            ? PPProNotificationTargetKindPartnerLifecycle : PPProNotificationTargetKindUnknown;
    }
    if ([caseRoute isEqualToString:@"adoption/application"] || [caseRoute isEqualToString:@"community/adoption/application"]) {
        if (caseScope.length && ![caseScope isEqualToString:@"provider.community"] && ![caseScope isEqualToString:@"provider.chat"]) {
            return PPProNotificationTargetKindUnknown;
        }
        BOOL chat = [PPProNotificationTargetsTrimmedString(safePayload[@"caseChat"]) isEqual:@"1"];
        if (organizationID.length || chat || [caseScope isEqualToString:@"provider.chat"]) {
            if (!PPProNotificationDocumentIDIsValid(organizationID) ||
                ![caseScope isEqualToString:(chat ? @"provider.chat" : @"provider.community")]) {
                return PPProNotificationTargetKindUnknown;
            }
        }
        return PPProNotificationDocumentIDIsValid(PPProNotificationTargetsFirstStringForKeys(safePayload, @[@"applicationId", @"applicationID"]))
            ? PPProNotificationTargetKindAdoptionApplication : PPProNotificationTargetKindUnknown;
    }
    if (PPProNotificationTargetsIsCompanyDeliveryPayload(safePayload) &&
        PPProNotificationTargetsFirstStringForKeys(safePayload, @[@"requestId"]).length > 0) {
        return PPProNotificationTargetKindCompanyDelivery;
    }

    NSString *threadID = PPProNotificationTargetsFirstStringForKeys(safePayload, @[@"conversationId", @"threadId", @"threadID"]);
    NSString *conversationType = PPProNotificationTargetsNormalizedString(PPProNotificationTargetsFirstStringForKeys(safePayload, @[@"conversationType", @"threadType"]));
    NSString *type = PPProNotificationTargetsNormalizedString(PPProNotificationTargetsFirstStringForKeys(safePayload, @[@"notificationType", @"type", @"eventKey", @"route"]));
    if (threadID.length > 0 ||
        [conversationType containsString:@"chat"] ||
        [conversationType containsString:@"support"] ||
        [type containsString:@"chat"] ||
        [type containsString:@"support"]) {
        return PPProNotificationTargetKindChat;
    }

    NSString *fulfillmentID = PPProNotificationFulfillmentID(safePayload);
    NSString *status = PPProNotificationTargetsNormalizedString(PPProNotificationTargetsFirstStringForKeys(safePayload, @[@"status"]));
    if (fulfillmentID.length > 0 || (PPProOfficialOrderNotification(safePayload) && safePayload[@"officialFulfillmentId"]) ||
        [type isEqualToString:@"provider_order_cancelled"] ||
        [type isEqualToString:@"provider_new_fulfillment"] ||
        [type isEqualToString:@"fulfillment_order"] ||
        [status isEqualToString:@"new_request"]) {
        return PPProNotificationTargetKindFulfillment;
    }

    NSString *orderID = PPProNotificationTargetsFirstStringForKeys(safePayload, @[@"orderId", @"orderID", @"parentOrderId", @"parentOrderID"]);
    if (orderID.length > 0 ||
        [type hasPrefix:@"delivery"] ||
        [type hasPrefix:@"drivers_delivery_"] ||
        [type hasPrefix:@"customer_delivery_"] ||
        [type isEqualToString:@"request"] ||
        [type hasPrefix:@"order"]) {
        return PPProNotificationTargetKindDeliveryOrder;
    }

    NSString *lifecycleEvent = PPProNotificationTargetsNormalizedString(PPProNotificationTargetsFirstStringForKeys(safePayload, @[@"lifecycleEvent"]));
    NSString *normalizedRoute = PPProNotificationTargetsNormalizedString(PPProNotificationTargetsFirstStringForKeys(safePayload, @[@"route"]));
    NSString *eventType = PPProNotificationTargetsNormalizedString(PPProNotificationTargetsFirstStringForKeys(safePayload, @[@"eventType", @"notificationType"]));
    NSString *scope = PPProNotificationTargetsNormalizedString(PPProNotificationTargetsFirstStringForKeys(safePayload, @[@"scope"]));
    if ([lifecycleEvent hasPrefix:@"partner_"] ||
        [lifecycleEvent hasPrefix:@"partner."] ||
        [normalizedRoute isEqualToString:@"onboarding"] ||
        [normalizedRoute isEqualToString:@"pro_access_request"] ||
        [normalizedRoute isEqualToString:@"restrictions"] ||
        [normalizedRoute isEqualToString:@"dashboard"] ||
        [normalizedRoute isEqualToString:@"offboarding"] ||
        [eventType isEqualToString:@"applicant_access_updated"] ||
        [eventType isEqualToString:@"provider_application_updated"] ||
        [scope isEqualToString:@"applicant_access"] ||
        [scope isEqualToString:@"provider_onboarding"] ||
        [type isEqualToString:@"provider_account_updated"] ||
        [type isEqualToString:@"partner_lifecycle"]) {
        return PPProNotificationTargetKindPartnerLifecycle;
    }

    return PPProNotificationTargetKindUnknown;
}

+ (BOOL)payloadHasDirectTarget:(NSDictionary *)payload
{
    return [self targetKindForPayload:payload] != PPProNotificationTargetKindUnknown;
}

+ (NSString *)callToActionTitleForPayload:(NSDictionary *)payload
{
    switch ([self targetKindForPayload:payload]) {
        case PPProNotificationTargetKindCompanyDelivery:
            return kLang(@"Notification_CTA_OpenDeliveryRequest");
        case PPProNotificationTargetKindFulfillment:
            return kLang(@"Notification_CTA_OpenFulfillment");
        case PPProNotificationTargetKindDeliveryOrder:
            return kLang(@"Notification_CTA_OpenDelivery");
        case PPProNotificationTargetKindChat:
            return kLang(@"Notification_CTA_OpenChat");
        case PPProNotificationTargetKindAdoptionApplication:
            return [Language isRTL] ? @"فتح طلب التبني" : @"Open adoption application";
        case PPProNotificationTargetKindPartnerLifecycle:
            return kLang(@"Notification_CTA_OpenPartnerAction");
        case PPProNotificationTargetKindUnknown:
        default:
            return @"";
    }
}

+ (void)routePayload:(NSDictionary *)payload
fromNavigationController:(UINavigationController *)navigationController
           presenter:(UIViewController *)presenter
          completion:(void (^)(BOOL handled))completion
{
    NSDictionary *safePayload = PPProNotificationTargetsSafeDictionary(payload);
    if (![AppDelegate pp_isNotificationPayloadRoutable:safePayload]) {
        NSLog(@"[NotificationRoute] Rejected malformed or cross-app notification payload.");
        PPProNotificationTargetsComplete(NO, completion);
        return;
    }
    NSString *routeUID = [PPProSessionCoordinator.shared activeUID] ?: @"";
    FIRFirestore *db = [PPProSessionCoordinator.shared activeFirestore];
    if (!navigationController || safePayload.count == 0 || routeUID.length == 0 || !db) {
        NSLog(@"[NotificationRoute] Missing navigation controller or payload.");
        PPProNotificationTargetsComplete(NO, completion);
        return;
    }

    PPProNotificationTargetKind targetKind = [self targetKindForPayload:safePayload];
    NSUInteger generation = PPProSessionCoordinator.shared.sessionGeneration;
    UIViewController *origin = navigationController.topViewController;
    BOOL (^orderRouteIsCurrent)(void) = ^BOOL{
        return generation == PPProSessionCoordinator.shared.sessionGeneration &&
            [PPProSessionCoordinator.shared.activeUID isEqualToString:routeUID] &&
            PPProSessionCoordinator.shared.activeFirestore == db &&
            !PPProSessionCoordinator.shared.isSuspendedOrLocked &&
            [AppDelegate pp_isNotificationPayloadRoutable:safePayload] &&
            navigationController.topViewController == origin;
    };
    // An unavailable child is a handled result. Never retry by parent ID or
    // match a different notification from the same mixed basket.
    void (^orderUnavailable)(NSError *) = ^(NSError *error) {
        BOOL transient = [error.domain isEqualToString:FIRFirestoreErrorDomain] &&
            (error.code == FIRFirestoreErrorCodeUnavailable || error.code == FIRFirestoreErrorCodeDeadlineExceeded);
        if (transient && origin && !origin.presentedViewController) {
            [PPAlertHelper showConfirmationIn:origin title:kLang(@"Notifications")
                                    subtitle:kLang(@"ProFulfillment_OrderUnavailable") placeholder:nil
                               confirmButton:kLang(@"Retry") cancelButton:kLang(@"Cancel")
                                confirmBlock:^{
                if (orderRouteIsCurrent()) {
                    [self routePayload:safePayload fromNavigationController:navigationController presenter:origin completion:nil];
                }
            } cancelBlock:nil];
        } else {
            [PPHUD showError:kLang(@"ProFulfillment_OrderUnavailable")];
        }
        PPProNotificationTargetsComplete(YES, completion);
    };
    switch (targetKind) {
        case PPProNotificationTargetKindCompanyDelivery: {
            NSString *requestID = PPProNotificationTargetsFirstStringForKeys(safePayload, @[@"requestId"]);
            if (requestID.length == 0) {
                NSLog(@"[NotificationRoute] Company delivery payload missing requestId.");
                PPProNotificationTargetsComplete(NO, completion);
                return;
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                if (![[PPProSessionCoordinator.shared activeUID] ?: @"" isEqualToString:routeUID]) {
                    PPProNotificationTargetsComplete(NO, completion);
                    return;
                }
                [[NSNotificationCenter defaultCenter] postNotificationName:PPProCompanyDeliveryNotificationTappedNotification
                                                                    object:requestID
                                                                  userInfo:safePayload];
                PPProNotificationTargetsComplete(YES, completion);
            });
            return;
        }

        case PPProNotificationTargetKindFulfillment: {
            NSString *fulfillmentID = PPProNotificationFulfillmentID(safePayload);
            NSString *orderID = PPProNotificationTargetsFirstStringForKeys(safePayload, @[@"orderId", @"orderID", @"parentOrderId", @"parentOrderID"]);
            BOOL official = PPProOfficialOrderNotification(safePayload);
            NSString *scope = PPProNotificationTargetsTrimmedString(safePayload[@"scope"]);
            NSArray *apps = [safePayload[@"targetApps"] isKindOfClass:NSArray.class] ? safePayload[@"targetApps"] : nil;
            NSString *canonical = PPProNotificationTargetsFirstStringForKeys(safePayload, @[@"fulfillmentId", @"fulfillmentID"]);
            if (!PPProNotificationDocumentIDIsValid(fulfillmentID) ||
                (canonical.length && ![canonical isEqualToString:fulfillmentID]) ||
                (scope.length && ![scope isEqualToString:(official ? @"staff.orders" : @"provider.orders")]) ||
                (safePayload[@"targetApps"] && ![apps containsObject:@"pro_ios"])) {
                orderUnavailable(nil);
                return;
            }
            FIRDocumentReference *reference = [[db collectionWithPath:@"FulfillmentOrders"] documentWithPath:fulfillmentID];
            [reference getDocumentWithSource:FIRFirestoreSourceServer completion:^(FIRDocumentSnapshot *snapshot, NSError *error) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (!orderRouteIsCurrent()) {
                        PPProNotificationTargetsComplete(YES, completion);
                        return;
                    }
                    if (error || !snapshot.exists || !snapshot.data || snapshot.metadata.isFromCache ||
                        snapshot.metadata.hasPendingWrites || ![snapshot.documentID isEqualToString:fulfillmentID]) {
                        orderUnavailable(error);
                        return;
                    }
                    PPFulfillmentModel *model = [PPFulfillmentModel modelFromDictionary:snapshot.data fulfillmentID:snapshot.documentID];
                    BOOL legacyUnscoped = !scope.length && !PPProNotificationTargetsTrimmedString(safePayload[@"eventType"]).length;
                    BOOL authorizedOfficial = (official || legacyUnscoped) &&
                        [PPFulfillmentManager isOfficialPlatformFulfillment:model forUID:routeUID];
                    BOOL authorizedPartner = !official && [model.ownerType isEqualToString:@"partner"] && [model.ownerID isEqualToString:routeUID];
                    if ((!authorizedOfficial && !authorizedPartner) ||
                        (orderID.length && ![model.parentOrderId isEqualToString:orderID])) {
                        orderUnavailable(nil);
                        return;
                    }
                    PPFulfillmentDetailViewController *controller = [[PPFulfillmentDetailViewController alloc] initWithModel:model];
                    controller.hidesBottomBarWhenPushed = YES;
                    [navigationController pushViewController:controller animated:!UIAccessibilityIsReduceMotionEnabled()];
                    PPProNotificationTargetsComplete(YES, completion);
                });
            }];
            return;
        }

        case PPProNotificationTargetKindDeliveryOrder: {
            NSString *orderID = PPProNotificationTargetsFirstStringForKeys(safePayload, @[@"orderId", @"orderID", @"parentOrderId", @"parentOrderID"]);
            if (!PPProNotificationDocumentIDIsValid(orderID)) {
                orderUnavailable(nil);
                return;
            }
            FIRDocumentReference *reference = [[db collectionWithPath:@"Orders"] documentWithPath:orderID];
            [reference getDocumentWithSource:FIRFirestoreSourceServer completion:^(FIRDocumentSnapshot *snapshot, NSError *error) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (!orderRouteIsCurrent()) {
                        PPProNotificationTargetsComplete(YES, completion);
                        return;
                    }
                    if (error || !snapshot.exists || !snapshot.data || snapshot.metadata.isFromCache ||
                        snapshot.metadata.hasPendingWrites || ![snapshot.documentID isEqualToString:orderID]) {
                        orderUnavailable(error);
                        return;
                    }
                    PPDeliveryOrderModel *order = [PPDeliveryOrderModel fromDictionary:snapshot.data withID:snapshot.documentID];
                    if (!order) {
                        orderUnavailable(nil);
                        return;
                    }
                    PPDeliveryOrderDetailViewController *controller = [[PPDeliveryOrderDetailViewController alloc] initWithOrder:order];
                    controller.hidesBottomBarWhenPushed = YES;
                    [navigationController pushViewController:controller animated:!UIAccessibilityIsReduceMotionEnabled()];
                    PPProNotificationTargetsComplete(YES, completion);
                });
            }];
            return;
        }

        case PPProNotificationTargetKindChat: {
            NSString *threadID = PPProNotificationTargetsFirstStringForKeys(safePayload, @[@"conversationId", @"threadId", @"threadID"]);
            if (threadID.length == 0) {
                NSLog(@"[NotificationRoute] Chat payload missing threadId.");
                PPProNotificationTargetsComplete(NO, completion);
                return;
            }
            FIRDocumentReference *reference = [[db collectionWithPath:@"Chats"] documentWithPath:threadID];
            [reference getDocumentWithCompletion:^(FIRDocumentSnapshot * _Nullable snapshot, NSError * _Nullable error) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (![[PPProSessionCoordinator.shared activeUID] ?: @"" isEqualToString:routeUID]) {
                        PPProNotificationTargetsComplete(NO, completion);
                        return;
                    }
                    if (error || !snapshot.exists || !snapshot.data) {
                        NSLog(@"[NotificationRoute] Chat fetch failed for %@: %@", threadID, error.localizedDescription ?: @"missing document");
                        [PPHUD showError:kLang(@"ch_provider_support_error") ?: @"Unable to load chat"];
                        PPProNotificationTargetsComplete(NO, completion);
                        return;
                    }

                    ChatThreadModel *thread = [[ChatThreadModel alloc] initWithDictionary:snapshot.data];
                    thread.ID = snapshot.documentID;
                    PPUserMessagesViewController *controller = [[PPUserMessagesViewController alloc] initWithChatThread:thread];
                    controller.hidesBottomBarWhenPushed = YES;
                    [navigationController pushViewController:controller animated:YES];
                    PPProNotificationTargetsComplete(YES, completion);
                });
            }];
            return;
        }

        case PPProNotificationTargetKindAdoptionApplication: {
            NSString *applicationID = PPProNotificationTargetsFirstStringForKeys(safePayload, @[@"applicationId", @"applicationID"]);
            if (applicationID.length == 0) {
                PPProNotificationTargetsComplete(NO, completion);
                return;
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                NSString *activeUID = PPProSessionCoordinator.shared.activeUID ?: @"";
                NSString *providerID = PPProNotificationTargetsTrimmedString(safePayload[@"providerId"]);
                BOOL managed = [[safePayload[@"organizationProtocol"] description] isEqualToString:@"1"];
                if (![activeUID isEqualToString:routeUID] || !orderRouteIsCurrent() ||
                    PPProSessionCoordinator.shared.isTransitionInProgress ||
                    (managed && ![self isOrganizationCasePayload:safePayload forUID:activeUID]) ||
                    (providerID.length && ![providerID isEqualToString:routeUID])) {
                    PPProNotificationTargetsComplete(NO, completion);
                    return;
                }
                PPAdoptProApplicationRouteHostController *controller =
                    [[PPAdoptProApplicationRouteHostController alloc] initWithApplicationID:applicationID];
                controller.expectedOrganizationID = PPProNotificationTargetsTrimmedString(safePayload[@"organizationId"]);
                if (managed) controller.expectedListingID = PPProNotificationTargetsTrimmedString(safePayload[@"listingId"]);
                controller.openCaseChat = [PPProNotificationTargetsTrimmedString(safePayload[@"caseChat"]) isEqualToString:@"1"];
                controller.hidesBottomBarWhenPushed = YES;
                [navigationController pushViewController:controller animated:YES];
                PPProNotificationTargetsComplete(YES, completion);
            });
            return;
        }

        case PPProNotificationTargetKindPartnerLifecycle: {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (![[PPProSessionCoordinator.shared activeUID] ?: @"" isEqualToString:routeUID]) {
                    PPProNotificationTargetsComplete(NO, completion);
                    return;
                }
                [[NSNotificationCenter defaultCenter] postNotificationName:PPPartnerLifecycleRouteNotification
                                                                    object:nil
                                                                  userInfo:safePayload];
                PPProNotificationTargetsComplete(YES, completion);
            });
            return;
        }

        case PPProNotificationTargetKindUnknown:
        default:
            NSLog(@"[NotificationRoute] Unsupported notification payload for direct routing. type=%@ route=%@",
                  PPProNotificationTargetsFirstStringForKeys(safePayload, @[@"notificationType", @"type", @"eventKey"]),
                  PPProNotificationTargetsTrimmedString(safePayload[@"route"]));
            if (presenter) {
                [PPToast toast:kLang(@"Notifications") ?: @"Notifications"
                         style:PPToastStyleInfo
                        haptic:NO
                      duration:1.4
                      position:PPToastPositionBottom
                        inView:presenter.view];
            }
            PPProNotificationTargetsComplete(NO, completion);
            return;
    }
}

@end
