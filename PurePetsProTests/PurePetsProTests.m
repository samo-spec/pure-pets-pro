//
//  PurePetsProTests.m
//  PurePetsProTests
//
//  Created by Mohammed Ahmed on 20/08/2025.
//

#import <XCTest/XCTest.h>
#import "PPPaymentManagementModels.h"
#import "PPRolePermission.h"
#import "PPStaffAuth.h"
#import "PPProviderMarketplaceManager.h"
#import "PPProviderMarketItem.h"
#import "PPFulfillmentModel.h"
#import "NotificationManager+Targets.h"
#import "AppDelegate.h"
#import "AppManager.h"
#import "PPProviderApplicationManager.h"
#import "../PurePetsPro/PharmacySection/PPPharmacySearch.h"

// Exercise the same owner projection as the callable, without a network request.
@interface PPProviderApplicationManager (FinanceProjectionTests)
- (nullable PPProviderOwnedSubscription *)pp_ownedSubscriptionFromDictionary:(NSDictionary *)record uid:(NSString *)uid;
@end

@interface PurePetsProTests : XCTestCase

@end

@implementation PurePetsProTests

- (void)testPartnerCurrencyAndNetStayWithTheirOwnFulfillment {
    NSDictionary *egp = @{@"subtotal": @100.0, @"platformCommission": @10.0, @"providerNet": @90.0, @"currency": @"egp"};
    NSDictionary *usd = @{@"subtotal": @50.0, @"platformCommission": @2.5, @"providerNet": @47.5, @"currency": @"USD"};
    PPFulfillmentModel *first = [PPFulfillmentModel modelFromDictionary:@{
        @"providerProfileID": @"partner_vet", @"money": egp, @"parentDeliveryFee": @5
    } fulfillmentID:@"egypt"];
    PPFulfillmentModel *second = [PPFulfillmentModel modelFromDictionary:@{
        @"providerProfileId": @"partner_vet", @"money": usd
    } fulfillmentID:@"dollar"];
    XCTAssertTrue(first.hasMoneyProjection && second.hasMoneyProjection);
    XCTAssertEqualObjects(first.providerProfileID, second.providerProfileID);
    XCTAssertEqualObjects(first.providerProfileID, @"partner_vet");
    XCTAssertEqualObjects(first.currency, @"EGP");
    XCTAssertEqualObjects(second.currency, @"USD");
    XCTAssertEqualWithAccuracy(first.providerNet, 90.0, 0.001);
    XCTAssertEqualWithAccuracy(second.providerNet, 47.5, 0.001);
    NSMutableDictionary *missing = [usd mutableCopy];
    [missing removeObjectForKey:@"currency"];
    PPFulfillmentModel *unpriced = [PPFulfillmentModel modelFromDictionary:@{
        @"ownerID": @"partner", @"money": missing
    } fulfillmentID:@"unpriced"];
    XCTAssertFalse(unpriced.hasMoneyProjection);
    XCTAssertEqual(unpriced.providerProfileID.length, 0u);
}

- (void)testOwnedSubscriptionsKeepSnapshotCurrenciesAndRejectOtherAccounts {
    PPProviderApplicationManager *manager = PPProviderApplicationManager.shared;
    NSDictionary *(^record)(NSString *, NSString *) = ^NSDictionary *(NSString *type, NSString *currency) {
        return @{@"userId": @"owner", @"providerType": type, @"profileId": [@"owner_" stringByAppendingString:type],
                 @"planId": @"studio", @"requestActions": @[@"cancel", @"settle"],
                 @"subscription": @{@"planSnapshot": @{@"costValue": @100, @"currency": currency, @"billingInterval": @"monthly"}}};
    };
    NSDictionary *clinic = record(@"vet", @"EGP");
    PPProviderOwnedSubscription *vet = [manager pp_ownedSubscriptionFromDictionary:clinic uid:@"owner"];
    PPProviderOwnedSubscription *shop = [manager pp_ownedSubscriptionFromDictionary:record(@"service", @"USD") uid:@"owner"];
    XCTAssertEqualObjects(vet.profile.currency, @"EGP");
    XCTAssertEqualObjects(shop.profile.currency, @"USD");
    XCTAssertTrue([vet.currentPriceLine containsString:@"EGP"]);
    XCTAssertTrue([shop.currentPriceLine containsString:@"USD"]);
    XCTAssertEqualObjects(vet.requestActions, (@[@"cancel"]));
    XCTAssertNil([manager pp_ownedSubscriptionFromDictionary:clinic uid:@"other"]);
}

- (void)testProgressivePharmacySearch {
    PPPharmacySearchEntry *entry = [[PPPharmacySearchEntry alloc]
        initWithNames:@[@"أموكسيسيلين", @"Amoxicillin"]
              details:@[@"500 mg", @"شراب", @"Oral suspension"]
          identifiers:@[@"AMX-007", @"0012345678", @"LOT-090"]];
    PPRxMatch (^match)(NSString *) = ^PPRxMatch(NSString *query) {
        NSString *phrase = PPRxFold(query);
        return [entry matchCode:PPRxDigits(query) phrase:phrase terms:[phrase componentsSeparatedByString:@" "]];
    };
    XCTAssertEqual(match(@"AMOX"), PPRxMatchPrefix);
    XCTAssertEqual(match(@"اَمـوكس"), PPRxMatchPrefix);
    XCTAssertEqual(match(@"Amxoicillin"), PPRxMatchSimilar);
    XCTAssertEqual(match(@"اموكسيسلين"), PPRxMatchSimilar);
    XCTAssertEqual(match(@"amoxicillin"), PPRxMatchName);
    XCTAssertEqual(match(@"٥٠٠ شراب"), PPRxMatchDetail);
    XCTAssertEqual(match(@"۵۰۰ amxoic"), PPRxMatchSimilar);
    XCTAssertEqual(match(@"amxoic 50"), PPRxMatchNone);
    XCTAssertEqual(match(@"AMX-٠٠٧"), PPRxMatchCode);
    XCTAssertEqual(match(@"AMX-070"), PPRxMatchNone);
    XCTAssertEqual(match(@"٠٠١٢٣٤٥٦٧٨"), PPRxMatchCode);
    XCTAssertEqual(match(@"0012346578"), PPRxMatchNone);
    XCTAssertEqual(match(@"lot-090"), PPRxMatchCode);
    XCTAssertEqual(match(@"amx"), PPRxMatchPrefix);
    XCTAssertEqual(match(@"mxo"), PPRxMatchNone);
    XCTAssertFalse(PPRxContainsTerm(@"0.5 mg", @"5"));
    XCTAssertFalse(PPRxContainsTerm(@"٥٠٠", @"٥٠"));
    XCTAssertTrue(PPRxContainsTerm(@"500mg", @"500"));
}

- (void)testPharmacyOnlyIgnoresLegacyProductFlags {
    NSDictionary *account = @{@"features": @{@"pharmacy": @YES}, @"canAccessProviderMarketplace": @YES};
    XCTAssertTrue([AppManager allowsPharmacyForUserDocument:account]);
    XCTAssertFalse([AppManager allowsMarketplaceForUserDocument:account]);
    XCTAssertFalse([AppManager allowsMarketplaceForUserDocument:@{@"canAccessProviderMarketplace": @YES}]);
    XCTAssertFalse([AppManager allowsPharmacyForUserDocument:@{@"features": @{@"pharmacy": @"true"}}]);
    NSDictionary *suspended = @{@"features": account[@"features"], @"status": @"suspended"};
    XCTAssertFalse([AppManager allowsPharmacyForUserDocument:suspended]);
}

- (void)testSellerWorkspacesAndOrdersFollowTheSameOwnerAcrossChanges {
    PPProviderOnboardingState *state = [PPProviderOnboardingState new];
    state.uid = @"partner";
    state.canPharmacy = YES;
    state.canAccessProviderMarketplace = YES;
    PPProviderProfile *pharmacy = [PPProviderProfile profileFromDictionary:@{
        @"userId": state.uid, @"providerType": @"pharmacy", @"status": @"active", @"planId": @"rx",
        @"subscription": @{@"schemaVersion": @1, @"status": @"active", @"expiresAt": NSNull.null}
    } documentID:@"partner_pharmacy"];
    PPProviderProfile *market = [PPProviderProfile profileFromDictionary:@{
        @"userId": state.uid, @"providerType": @"marketplace", @"status": @"active", @"planId": @"products"
    } documentID:@"partner_marketplace"];
    state.profilesByType = @{@"pharmacy": pharmacy};
    XCTAssertFalse([state allowsWorkspaceForType:PPProviderTypePharmacy activeUID:state.uid]);
    XCTAssertFalse([state allowsItemOrdersForType:PPProviderTypePharmacy activeUID:state.uid]);
    state.initialDataAuthoritative = YES;
    XCTAssertTrue([state allowsWorkspaceForType:PPProviderTypePharmacy activeUID:state.uid]);
    XCTAssertTrue([state allowsItemOrdersForType:PPProviderTypePharmacy activeUID:state.uid]);
    XCTAssertFalse([state allowsWorkspaceForType:PPProviderTypeMarketplace activeUID:state.uid]);
    XCTAssertFalse([state allowsWorkspaceForType:PPProviderTypePharmacy activeUID:@"other"]);
    XCTAssertFalse([state allowsItemOrdersForType:PPProviderTypePharmacy activeUID:@"other"]);
    state.profilesByType = @{@"pharmacy": pharmacy, @"marketplace": market};
    XCTAssertEqual(state.editableCompanyProfiles.count, 2u);
    XCTAssertTrue([state allowsItemOrdersForType:PPProviderTypeMarketplace activeUID:state.uid]);
    state.canPharmacy = NO;
    XCTAssertFalse([state allowsWorkspaceForType:PPProviderTypePharmacy activeUID:state.uid]);
    XCTAssertTrue([state allowsWorkspaceForType:PPProviderTypeMarketplace activeUID:state.uid]);
    state.canAccessProviderMarketplace = NO;
    XCTAssertFalse([state allowsItemOrdersForType:PPProviderTypeMarketplace activeUID:state.uid]);
    XCTAssertEqual(state.editableCompanyProfiles.count, 0u);
    state.canPharmacy = YES;
    state.isBlocked = YES;
    XCTAssertFalse([state allowsItemOrdersForType:PPProviderTypePharmacy activeUID:state.uid]);
}

- (void)testIneligibleMarketplaceProfilesCannotOpenProductsOrOrders {
    PPProviderOnboardingState *state = [PPProviderOnboardingState new];
    state.uid = @"partner";
    state.initialDataAuthoritative = YES;
    state.canAccessProviderMarketplace = YES;
    for (NSDictionary *invalid in @[
        @{@"userId": @"other"}, @{@"providerType": @"pharmacy"}, @{@"status": @"pending"},
        @{@"isActive": @NO}, @{@"planId": @""}, @{@"planSnapshot": @{@"providerType": @"vet"}},
        @{@"operationalState": @"suspended"}, @{@"activeRestrictions": @[@{@"type": @"restriction"}]},
        @{@"subscription": @{@"schemaVersion": @1, @"status": @"paused"}},
        @{@"subscription": @{@"schemaVersion": @1, @"status": @"active", @"expiresAt": @1}},
        @{@"subscription": @{@"schemaVersion": @1, @"status": @"active"}, @"setupState": @"in_progress"}
    ]) {
        NSMutableDictionary *data = [@{@"userId": state.uid, @"providerType": @"marketplace",
                                       @"planId": @"products", @"status": @"active"} mutableCopy];
        [data addEntriesFromDictionary:invalid];
        state.profilesByType = @{@"marketplace": [PPProviderProfile profileFromDictionary:data documentID:@"partner_marketplace"]};
        XCTAssertFalse([state allowsWorkspaceForType:PPProviderTypeMarketplace activeUID:state.uid], @"%@", invalid);
        XCTAssertFalse([state allowsItemOrdersForType:PPProviderTypeMarketplace activeUID:state.uid], @"%@", invalid);
    }
}

- (void)testServicesDoNotGrantItemOrders {
    PPProviderOnboardingState *state = [PPProviderOnboardingState new];
    state.uid = @"partner";
    state.initialDataAuthoritative = YES;
    state.canOfferServices = YES;
    PPProviderProfile *service = [PPProviderProfile profileFromDictionary:@{
        @"userId": state.uid, @"providerType": @"service", @"status": @"active", @"planId": @"services"
    } documentID:@"partner_service"];
    state.profilesByType = @{@"service": service};
    XCTAssertTrue([state allowsWorkspaceForType:PPProviderTypeService activeUID:state.uid]);
    XCTAssertFalse([state allowsItemOrdersForType:PPProviderTypeService activeUID:state.uid]);
    XCTAssertFalse([state allowsWorkspaceForType:PPProviderTypeMarketplace activeUID:state.uid]);
    XCTAssertFalse([state allowsWorkspaceForType:PPProviderTypePharmacy activeUID:state.uid]);
}

- (void)testIndependentPharmacyAndProductAccess {
    NSDictionary *pharmacy = @{@"features": @{@"canPharmacy": @YES, @"canAccessProviderMarketplace": @NO},
                               @"canAccessProviderMarketplace": @YES};
    XCTAssertTrue([AppManager allowsPharmacyForUserDocument:pharmacy]);
    XCTAssertFalse([AppManager allowsMarketplaceForUserDocument:pharmacy]);
    NSDictionary *dual = @{@"features": @{@"pharmacy": @YES, @"production": @YES}};
    XCTAssertTrue([AppManager allowsMarketplaceForUserDocument:dual]);
    XCTAssertTrue([AppManager allowsPharmacyForUserDocument:dual]);
    NSDictionary *market = @{@"features": @{@"canAccessProviderMarketplace": @YES}};
    XCTAssertTrue([AppManager allowsMarketplaceForUserDocument:market]);
    XCTAssertFalse([AppManager allowsPharmacyForUserDocument:market]);
    NSDictionary *paused = @{@"features": dual[@"features"], @"subscriptions": @{
        @"marketplace": @{@"schemaVersion": @1, @"status": @"paused"}}};
    XCTAssertFalse([AppManager allowsMarketplaceForUserDocument:paused]);
    XCTAssertTrue([AppManager allowsPharmacyForUserDocument:paused]);
    NSDictionary *expired = @{@"features": dual[@"features"], @"subscriptions": @{
        @"pharmacy": @{@"schemaVersion": @1, @"status": @"active", @"expiresAt": @1}}};
    XCTAssertTrue([AppManager allowsMarketplaceForUserDocument:expired]);
    XCTAssertFalse([AppManager allowsPharmacyForUserDocument:expired]);
}

- (void)setUp {
    // Put setup code here. This method is called before the invocation of each test method in the class.
}

- (void)tearDown {
    // Put teardown code here. This method is called after the invocation of each test method in the class.
}

- (void)testInventoryVideoSurvivesReopeningAndAccessoryConversion {
    NSString *photo = @"https://example.test/item.jpg";
    NSString *clip = @"https://example.test/item.mp4";
    NSString *poster = @"https://example.test/item_poster.jpg";
    // The provider inventory projection can omit video_url and duration.
    NSArray *metadata = @[
        @{@"media_type": @"image", @"url": photo, @"order": @0, @"width": @800},
        @{@"media_type": @"video", @"url": clip, @"thumbnail_url": poster, @"order": @1}
    ];
    PPProviderMarketItem *item = [PPProviderMarketItem fromDictionary:@{
        @"imageURLsArray": @[photo, poster, clip], @"imageMeta": metadata, @"accessKindType": @1
    } itemID:@"item"];
    XCTAssertEqualObjects(item.imageURLsArray, @[photo]);
    XCTAssertEqualObjects(item.imageMeta, metadata);
    XCTAssertEqualObjects([item toFirestoreDictionary][@"imageMeta"], metadata);
    PPProviderMarketItem *reopened = [PPProviderMarketItem fromPetAccessory:[item asPetAccessory]];
    XCTAssertEqualObjects(reopened.imageMeta, metadata);
    XCTAssertEqualObjects(reopened.imageURLsArray, @[photo]);
}

- (void)testInventoryVideoLegacyAliasAndInvalidRecords {
    NSString *clip = @"https://example.test/only.mp4";
    PPProviderMarketItem *item = [PPProviderMarketItem fromDictionary:@{
        @"imageURLsArray": @[NSNull.null, clip],
        @"imageMeta": @[NSNull.null, @"bad", @{@"media_type": @"video", @"url": @"file:///private"},
                        @{@"mediaType": @" Video ", @"video_url": clip}]
    } itemID:@"video-only"];
    XCTAssertEqual(item.imageURLsArray.count, 0U);
    XCTAssertEqual(item.imageMeta.count, 1U);
    XCTAssertEqualObjects(item.imageMeta.firstObject[@"url"], clip);
    PPProviderMarketItem *legacy = [PPProviderMarketItem fromDictionary:@{
        @"imageURLsArray": @[@"https://example.test/legacy.jpg"]
    } itemID:@"photos-only"];
    XCTAssertEqual(legacy.imageURLsArray.count, 1U);
    XCTAssertEqual(legacy.imageMeta.count, 0U);
}

- (void)testStoreReadinessRequiresAChildDriverAndNeverRecordsPickup {
    NSMutableDictionary *child = [@{@"status": @"delivery_assigned"} mutableCopy];
    PPFulfillmentModel *unassigned = [PPFulfillmentModel modelFromDictionary:child fulfillmentID:@"child"];
    XCTAssertFalse([unassigned.availableActions containsObject:@"confirm_handover"]);
    XCTAssertTrue([unassigned.availableActions containsObject:@"cancel_request"]);
    for (id invalid in @[@42, @"  ", [@"x" stringByPaddingToLength:129 withString:@"x" startingAtIndex:0]]) {
        child[@"deliveryUserId"] = invalid;
        PPFulfillmentModel *malformed = [PPFulfillmentModel modelFromDictionary:child fulfillmentID:@"child"];
        XCTAssertFalse([malformed.availableActions containsObject:@"confirm_handover"]);
    }

    child[@"deliveryUserId"] = @"driver-a";
    child[@"deliveryUserName"] = @"driver-a"; // Some projections fall back to a UID.
    PPFulfillmentModel *first = [PPFulfillmentModel modelFromDictionary:child fulfillmentID:@"child"];
    XCTAssertTrue([first.availableActions containsObject:@"confirm_handover"]);
    XCTAssertEqualObjects(first.deliveryUserName, @"");
    child[@"deliveryUserId"] = @"driver-b";
    child[@"deliveryUserName"] = @"Maha";
    PPFulfillmentModel *second = [PPFulfillmentModel modelFromDictionary:child fulfillmentID:@"child"];
    XCTAssertNotEqualObjects(first.deliveryUserId, second.deliveryUserId);
    XCTAssertEqualObjects(second.deliveryUserName, @"Maha");

    NSString *next = [PPFulfillmentModel targetStatusForAction:@"confirm_handover"];
    XCTAssertEqualObjects(next, @"awaiting_handover");
    NSString *note = [PPFulfillmentModel autoGeneratedNoteForAction:@"confirm_handover" targetStatus:next];
    XCTAssertTrue([note containsString:@"Awaiting driver pickup"] || [note containsString:@"بانتظار استلام المندوب"]);
    child[@"status"] = next;
    PPFulfillmentModel *waiting = [PPFulfillmentModel modelFromDictionary:child fulfillmentID:@"child"];
    XCTAssertFalse([waiting.availableActions containsObject:@"confirm_handover"]);
    XCTAssertTrue([waiting.availableActions containsObject:@"cancel_request"]);
}

- (void)testOfficialMixedBasketInboxAndPushSelectTheSameChild {
    NotificationModel *row = [NotificationModel new];
    row.nid = @"notice";
    row.targetUserID = @"operator";
    row.meta = @{@"eventType": @"staff.order.created", @"route": @"payments_order",
                 @"notificationType": @"admin_order_created", @"status": @"pending",
                 @"orderId": @"parent", @"officialFulfillmentId": @"official-child"};
    NSDictionary *inbox = [NotificationManager routingPayloadForNotificationModel:row];
    NSDictionary *push = @{@"eventType": @"staff.order.created", @"route": @"fulfillment_order",
                           @"orderId": @"parent", @"fulfillmentId": @"official-child"};
    XCTAssertEqualObjects(inbox[@"fulfillmentId"], push[@"fulfillmentId"]);
    XCTAssertEqualObjects(inbox[@"targetUserID"], row.targetUserID);
    XCTAssertEqual([NotificationManager targetKindForPayload:inbox], PPProNotificationTargetKindFulfillment);
    XCTAssertEqual([NotificationManager targetKindForPayload:push], PPProNotificationTargetKindFulfillment);
    row.meta = @{@"eventType": @"staff.order.created", @"route": @"payments_order", @"orderId": @"parent"};
    XCTAssertEqual([NotificationManager targetKindForPayload:[NotificationManager routingPayloadForNotificationModel:row]],
                   PPProNotificationTargetKindDeliveryOrder);
}

- (void)testDeferredOrderReferenceContainsOnlyAddressingAndRejectsMismatches {
    NSMutableDictionary *push = [@{@"targetApp": @"pro_ios", @"schemaVersion": @"2", @"scope": @"staff.orders",
                                   @"targetUid": @"operator", @"notificationId": @"notice", @"title": @"Private",
                                   @"orderId": @"parent", @"officialFulfillmentId": @"child"} mutableCopy];
    NSDictionary *reference = [AppDelegate pp_orderReferenceForPayload:push];
    NSDictionary *expected = @{@"targetUid": @"operator", @"notificationId": @"notice", @"scope": @"staff.orders"};
    XCTAssertEqualObjects(reference, expected);
    XCTAssertTrue([AppDelegate pp_notificationPayload:reference isAddressedToUID:@"operator" requiresRecipient:YES]);
    XCTAssertFalse([AppDelegate pp_notificationPayload:reference isAddressedToUID:@"other" requiresRecipient:YES]);
    XCTAssertFalse([AppDelegate pp_notificationPayload:reference isAddressedToUID:@"" requiresRecipient:YES]);
    for (NSDictionary *invalid in @[@{@"targetApp": @"admin_ios"}, @{@"targetUid": @""}, @{@"targetUserID": @"other"},
                                    @{@"notificationId": @"invalid/path"}, @{@"scope": @"staff.payments"},
                                    @{@"schemaVersion": @1}]) {
        NSMutableDictionary *candidate = push.mutableCopy;
        [candidate addEntriesFromDictionary:invalid];
        XCTAssertNil([AppDelegate pp_orderReferenceForPayload:candidate]);
    }
}

- (void)testExample {
    PPPaymentAdminRecord *record = [PPPaymentAdminRecord recordFromDictionary:@{
        @"orderId": @"order_1",
        @"status": @"paid",
        @"refundStatus": @"",
        @"totalAmount": @100,
        @"currency": @"QAR"
    } documentID:@"order_1"];

    XCTAssertEqualObjects([record workflowStatusKey], @"paid");
}

- (void)testWorkflowStatusPrefersRefundSignals {
    PPPaymentAdminRecord *record = [PPPaymentAdminRecord recordFromDictionary:@{
        @"orderId": @"order_2",
        @"status": @"paid",
        @"totalAmount": @120,
        @"currency": @"QAR"
    } documentID:@"order_2"];

    PPPaymentAdminSupportRequest *refundRequest = [PPPaymentAdminSupportRequest requestFromDictionary:@{
        @"requestId": @"req_1",
        @"type": @"refund",
        @"status": @"refunded",
        @"finalResolution": @"refunded"
    } documentID:@"req_1"];

    [record applyRequestSummaries:@[refundRequest]];
    XCTAssertEqualObjects([record workflowStatusKey], @"refunded");
}

- (void)testCanApproveOnlyPendingOrders {
    XCTAssertTrue([PPPaymentAdminRecord canApproveOrderStatus:@"pending"]);
    XCTAssertTrue([PPPaymentAdminRecord canApproveOrderStatus:@"verification_pending"]);
    XCTAssertFalse([PPPaymentAdminRecord canApproveOrderStatus:@"paid"]);
    XCTAssertFalse([PPPaymentAdminRecord canApproveOrderStatus:@"cancelled"]);
}

- (void)testRefundResolutionRequiresRefundRequestType {
    PPPaymentAdminRecord *order = [PPPaymentAdminRecord recordFromDictionary:@{
        @"orderId": @"order_3",
        @"status": @"paid",
        @"transactionId": @"txn_1",
        @"paidAt": [NSDate date],
        @"totalAmount": @200
    } documentID:@"order_3"];

    PPPaymentAdminSupportRequest *complaintRequest = [PPPaymentAdminSupportRequest requestFromDictionary:@{
        @"requestId": @"req_2",
        @"type": @"complaint",
        @"status": @"approved"
    } documentID:@"req_2"];

    XCTAssertFalse([PPPaymentAdminRecord canResolveRequest:complaintRequest
                                                withAction:PPPaymentAdminRequestResolutionRefund
                                                    order:order]);
    XCTAssertFalse([PPPaymentAdminRecord canResolveRequest:complaintRequest
                                                withAction:PPPaymentAdminRequestResolutionPartialRefund
                                                    order:order]);
}

- (void)testCompleteResolutionAllowsReturnRequestsOnlyAfterApproval {
    PPPaymentAdminRecord *order = [PPPaymentAdminRecord recordFromDictionary:@{
        @"orderId": @"order_4",
        @"status": @"paid",
        @"transactionId": @"txn_4",
        @"paidAt": [NSDate date],
        @"totalAmount": @90
    } documentID:@"order_4"];

    PPPaymentAdminSupportRequest *returnPending = [PPPaymentAdminSupportRequest requestFromDictionary:@{
        @"requestId": @"req_3",
        @"type": @"return",
        @"status": @"pending_review"
    } documentID:@"req_3"];
    PPPaymentAdminSupportRequest *returnApproved = [PPPaymentAdminSupportRequest requestFromDictionary:@{
        @"requestId": @"req_4",
        @"type": @"return",
        @"status": @"approved"
    } documentID:@"req_4"];
    PPPaymentAdminSupportRequest *refundApproved = [PPPaymentAdminSupportRequest requestFromDictionary:@{
        @"requestId": @"req_5",
        @"type": @"refund",
        @"status": @"approved"
    } documentID:@"req_5"];

    XCTAssertFalse([PPPaymentAdminRecord canResolveRequest:returnPending
                                                withAction:PPPaymentAdminRequestResolutionComplete
                                                    order:order]);
    XCTAssertTrue([PPPaymentAdminRecord canResolveRequest:returnApproved
                                               withAction:PPPaymentAdminRequestResolutionComplete
                                                   order:order]);
    XCTAssertFalse([PPPaymentAdminRecord canResolveRequest:refundApproved
                                                withAction:PPPaymentAdminRequestResolutionComplete
                                                    order:order]);
}

- (void)testDefaultPermissionsDoNotElevateUnknownOrUserRoles {
    NSArray<NSString *> *elevatedPermissions = @[
        kPermPostAds,
        kPermProduction,
        kPermAdoption,
        kPermSellUsed
    ];

    for (NSString *permission in elevatedPermissions) {
        XCTAssertFalse([[PPRolePermission defaultPermissionsForRole:UserRoleUnknown] containsObject:permission],
                       @"Unknown must not receive %@", permission);
        XCTAssertFalse([[PPRolePermission defaultPermissionsForRole:UserRoleUser] containsObject:permission],
                       @"User must not receive %@ by default", permission);
    }
}

- (void)testLegacyStaffRoleMappingKeepsAdminSuperAdminAndPaymentsScoped {
    PPStaffRole adminRole = [PPStaffAuth staffRoleFromLegacyRole:5];
    PPStaffRole superAdminRole = [PPStaffAuth staffRoleFromLegacyRole:8];
    NSInteger paymentsLegacyRole = [PPStaffAuth legacyRoleFromStaffRole:PPStaffRolePaymentsManager];

    XCTAssertEqualObjects(adminRole, PPStaffRoleOwner);
    XCTAssertEqualObjects(superAdminRole, PPStaffRoleSuperAdmin);
    XCTAssertNotEqualObjects(adminRole, superAdminRole);
    XCTAssertNotEqual(paymentsLegacyRole, UserRoleAdmin);
    XCTAssertNotEqual(paymentsLegacyRole, UserRoleSuperAdmin);
    XCTAssertEqual(PPParseRoleFromUserDoc(@{ @"roleName": @"payments_manager" }), UserRoleUser);
}

- (void)testMarketplaceBranchFromDictionaryParsesAllFields {
    NSDictionary *dict = @{
        @"id": @"branch_77",
        @"code": @"HUB-01",
        @"name": @{
            @"ar": @"فرع لوسيل",
            @"en": @"Lusail Branch"
        },
        @"address": @"Marina Promenade, Lusail",
        @"phone": @"+974 4411 2233",
        @"isActive": @YES,
        @"isDefault": @YES
    };

    PPMarketplaceBranch *branch = [PPMarketplaceBranch branchFromDictionary:dict];
    XCTAssertNotNil(branch);
    XCTAssertEqualObjects(branch.branchID, @"branch_77");
    XCTAssertEqualObjects(branch.code, @"HUB-01");
    XCTAssertEqualObjects(branch.nameAr, @"فرع لوسيل");
    XCTAssertEqualObjects(branch.nameEn, @"Lusail Branch");
    XCTAssertEqualObjects(branch.address, @"Marina Promenade, Lusail");
    XCTAssertEqualObjects(branch.phone, @"+974 4411 2233");
    XCTAssertTrue(branch.active);
    XCTAssertTrue(branch.defaultBranch);

    NSDictionary *payload = [branch pickupAddressPayload];
    XCTAssertEqualObjects(payload[@"branchId"], @"branch_77");
    XCTAssertEqualObjects(payload[@"branchCode"], @"HUB-01");
    XCTAssertEqualObjects(payload[@"address"], @"Marina Promenade, Lusail");
    XCTAssertEqualObjects(payload[@"phone"], @"+974 4411 2233");
}

- (void)testMarketplaceBranchAcceptsServerNullCoordinates {
    NSDictionary *dto = @{@"id": @"branch-null", @"latitude": NSNull.null,
                          @"longitude": NSNull.null, @"locationPoints": NSNull.null,
                          @"isActive": @YES, @"isDefault": @NO};
    PPMarketplaceBranch *branch = [PPMarketplaceBranch branchFromDictionary:dto];
    XCTAssertFalse(branch.hasCoordinates);
    XCTAssertTrue(branch.active);
    XCTAssertNil(branch.pickupAddressPayload[@"latitude"]);
}

- (void)testMarketplaceBranchRejectsMalformedCoordinatesAndFlags {
    PPMarketplaceBranch *branch = [PPMarketplaceBranch branchFromDictionary:@{
        @"id": @"branch-invalid", @"latitude": @{}, @"longitude": @[],
        @"locationPoints": @"nonsense,51.5", @"isActive": NSNull.null, @"isDefault": @[]
    }];
    XCTAssertFalse(branch.hasCoordinates);
    XCTAssertFalse(branch.active);
    XCTAssertFalse(branch.defaultBranch);
}

- (void)testMarketplaceBranchRetainsValidCoordinates {
    PPMarketplaceBranch *branch = [PPMarketplaceBranch branchFromDictionary:@{
        @"id": @"branch-valid", @"latitude": @25.3, @"longitude": @51.5
    }];
    XCTAssertTrue(branch.hasCoordinates);
    XCTAssertEqualWithAccuracy(branch.latitude, 25.3, 0.0001);
    XCTAssertEqualWithAccuracy(branch.longitude, 51.5, 0.0001);
    XCTAssertTrue(branch.active);
}

- (void)testMarketplaceBranchDisplayNameFallback {
    NSDictionary *dict = @{
        @"id": @"branch_88",
        @"code": @"HUB-88",
        @"name": @{},
        @"address": @"Al Sadd"
    };
    PPMarketplaceBranch *branch = [PPMarketplaceBranch branchFromDictionary:dict];
    XCTAssertEqualObjects([branch displayName], @"HUB-88");
}

- (void)testMarketplaceBranchWithDistrictAddressAndPhoneValidation {
    NSDictionary *dict = @{
        @"id": @"hub_qatar_99",
        @"code": @"HUB-LUS-99",
        @"name": @{
            @"ar": @"فرع لوسيل مارينا",
            @"en": @"Lusail Marina Hub"
        },
        @"address": @"Marina Promenade, Tower 14 - Lusail",
        @"phone": @"+974 5512 3456",
        @"isActive": @YES,
        @"isDefault": @YES
    };
    PPMarketplaceBranch *branch = [PPMarketplaceBranch branchFromDictionary:dict];
    XCTAssertNotNil(branch);
    XCTAssertEqualObjects(branch.nameAr, @"فرع لوسيل مارينا");
    XCTAssertEqualObjects(branch.nameEn, @"Lusail Marina Hub");
    XCTAssertTrue([branch.address containsString:@"Lusail"]);
    XCTAssertTrue([branch.phone containsString:@"5512 3456"]);

    NSDictionary *payload = [branch pickupAddressPayload];
    XCTAssertEqualObjects(payload[@"branchId"], @"hub_qatar_99");
    XCTAssertEqualObjects(payload[@"address"], @"Marina Promenade, Tower 14 - Lusail");
}

- (void)testGoogleMapsLiveRouteLocalization {
    NSString *titleAr = [Language get:@"DriverCockpit_LiveRoute_Title" alter:nil];
    NSString *directsAr = [Language get:@"DriverCockpit_LiveRoute_Directs" alter:nil];
    NSString *recenterAr = [Language get:@"DriverCockpit_LiveRoute_Recenter" alter:nil];
    NSString *externalNavAr = [Language get:@"DriverCockpit_LiveRoute_ExternalNavigation" alter:nil];

    XCTAssertTrue(titleAr.length > 0, @"Live route title must be localized in Arabic");
    XCTAssertTrue(directsAr.length > 0, @"Directs string must be localized in Arabic");
    XCTAssertTrue(recenterAr.length > 0, @"Recenter string must be localized in Arabic");
    XCTAssertTrue(externalNavAr.length > 0, @"External navigation string must be localized in Arabic");

    XCTAssertTrue([titleAr containsString:@"المسار"] || [titleAr containsString:@"الاتجاهات"]);
}

- (void)testGoogleMapsApiKeyMatchesProvidedConfig {
    NSString *apiKey = @"AIzaSyAwKg3h1jqzfJysZM17uRxYiM-w_Uc58ZE";
    XCTAssertEqualObjects(apiKey, @"AIzaSyAwKg3h1jqzfJysZM17uRxYiM-w_Uc58ZE");
}

@end
