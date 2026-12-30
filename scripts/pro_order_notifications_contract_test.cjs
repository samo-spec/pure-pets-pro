// Source checks only. Runtime behavior belongs to XCTest and physical-device QA.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const read = name => fs.readFileSync(path.resolve(__dirname, '../PurePetsPro', name), 'utf8');
const app = read('AppDelegate.m');
const scene = read('SceneDelegate.m');
const targets = read('NotificationsSection/NotificationManager+Targets.m');
const inbox = read('NotificationsSection/NotificationManager.m');
const model = read('FulfillmentSection/PPFulfillmentModel.m');
const detail = read('FulfillmentSection/PPFulfillmentDetailViewController.m');
const manager = read('FulfillmentSection/PPFulfillmentManager.m');
const presenter = read('NotificationsSection/PPProInAppNotificationPresenter.m');

function section(text, start, end) {
  const a = text.indexOf(start);
  const b = text.indexOf(end, a + start.length);
  assert.ok(a >= 0 && b > a, 'Missing implementation for ' + start);
  return text.slice(a, b);
}
function ordered(text, ...fragments) {
  let at = 0;
  for (const fragment of fragments) {
    const found = text.indexOf(fragment, at);
    assert.ok(found >= 0, 'Missing or misplaced ' + fragment);
    at = found + fragment.length;
  }
}

test('F14 · readiness, driver pickup and cancellation remain separate', () => {
  assert.match(model, /delivery_assigned".+self\.deliveryUserId\.length \? @\[@"confirm_handover", @"cancel_request"\] : @\[@"cancel_request"\]/);
  assert.match(model, /awaiting_handover".+@\[@"cancel_request"\]/);
  assert.match(model, /@"confirm_handover": @"awaiting_handover"/);
  for (const [language, note] of [['en', 'Store ready · Awaiting driver pickup'], ['ar', 'الطلب جاهز في المتجر · بانتظار استلام المندوب']]) {
    const values = read(language + '.lproj/Localizable.strings');
    const entries = [...values.matchAll(/^"Fulfillment_AutoNote_confirm_handover"\s*=\s*"([^"]+)";/gm)];
    assert.deepEqual(entries.map(m => m[1]), [note]);
    assert.ok(model.includes('return @"' + note + '";'));
    assert.match(values, /^"ProFulfillment_AssignedDriver"\s*=\s*"[^"]*%@";/m);
  }
});

test('F14 · slide, retry, callable and readback stay pinned to one driver', () => {
  ordered(detail, 'displayedDriverUID isEqualToString:strongSelf.model.deliveryUserId', 'self.pendingDriverUID = [action isEqualToString:@"confirm_handover"]',
    'DRIVER_ASSIGNMENT_CHANGED', 'model.deliveryUserId isEqualToString:self.pendingDriverUID', '[self observedPendingTarget:model]', 'BOOL driverChanged =',
    '!self.pendingDriverUID.length', 'self.model.deliveryUserId isEqualToString:self.pendingDriverUID');
  const observed = section(detail, '- (BOOL)observedPendingTarget:(PPFulfillmentModel *)model {', '- (void)finishObservedFulfillmentAction {');
  ordered(observed, 'self.pendingAction isEqualToString:@"confirm_handover"',
    'self.commandAccepted && [model.status isEqualToString:self.pendingTargetStatus]',
    'self.pendingDriverUID.length > 0 && [model.deliveryUserId isEqualToString:self.pendingDriverUID]');
  assert.equal((detail.match(/\[self observedPendingTarget:model\]/g) || []).length, 2);
  assert.equal((detail.match(/expectedDriverUID:self\.pendingDriverUID/g) || []).length, 2);
  ordered(manager, 'confirmsReadiness != (driverUID.length > 0)', 'if (confirmsReadiness) {',
    '@[resolvedCommandID, driverUID]', 'payload[@"expectedDriverUid"] = driverUID;');
});

test('F15 · inbox, push, hub and detail use the same child checks', () => {
  assert.match(targets, /staff_order_created/);
  assert.match(targets, /PPProNotificationFulfillmentID[\s\S]*@"officialFulfillmentId"/);
  assert.equal((targets.match(/= PPProNotificationFulfillmentID\(/g) || []).length, 3);
  const child = section(targets, 'case PPProNotificationTargetKindFulfillment: {', 'case PPProNotificationTargetKindDeliveryOrder: {');
  ordered(child, 'FIRFirestoreSourceServer', 'orderRouteIsCurrent()', 'isFromCache', 'hasPendingWrites',
    'isOfficialPlatformFulfillment:model forUID:routeUID', 'model.ownerID isEqualToString:routeUID',
    'model.parentOrderId isEqualToString:orderID', 'orderUnavailable(', 'pushViewController:');
  assert.doesNotMatch(child, /collectionWithPath:@"Orders"/);
  const primary = section(read('NotificationsSection/NotificationDetailViewController.m'),
    '- (void)handlePrimaryAction {', '- (void)pp_openSupportChatsListGracefully {');
  assert.match(primary, /NotificationManager routePayload:/);
  assert.doesNotMatch(primary, /collectionWithPath:@"(?:FulfillmentOrders|Orders)"/);
  ordered(read('NotificationsSection/PPProNotificationsHubViewController.m'),
    'targetKindForPayload:payload] == PPProNotificationTargetKindFulfillment', 'NotificationManager routePayload:');
});

test('F16 · cold callbacks share one response and retain only addressing', () => {
  const ref = section(app, '+ (NSDictionary<NSString *, NSString *> *)pp_orderReferenceForPayload:', '- (void)pp_routeNotificationResponse:');
  ordered(ref, 'targetApp', 'schemaVersion', 'requiresRecipient:YES', 'return @{@"notificationId": notificationID, @"targetUid": targetUID, @"scope": scope};');
  ordered(app, 'pp_routeNotificationResponse:response inScene:PPProActiveSceneDelegate()', 'pp_lastOrderResponseID', 'pp_lastOrderResponseDate]) return;',
    '!uid.length || !scene.window || scene.pp_waitingForLaunchSession', 'deferOrderNotificationReference:reference',
    'PPProPushIsForSignedInAccount(payload)');
  ordered(scene, 'pp_routeNotificationResponse:connectionOptions.notificationResponse inScene:self', 'performColdStartRecoveryCheckWithCompletion:',
    'pp_handleSessionDidSuspend:(NSNotification *)note {', 'pp_pendingOrderReference = nil;', 'pp_orderLookupID = nil;');
});

test('F16 · authorized server inbox and a fresh session precede order navigation', () => {
  const lookup = section(inbox, '- (void)resolveOrderNotificationReference:', '- (NSArray<NotificationModel *> *)mergedNotificationsWithUserItems:');
  ordered(lookup, 'targetUid', 'staffInboxForUser:uid', 'inboxForUser:uid', 'FIRFirestoreSourceServer', 'sessionGeneration',
    'doc.metadata.isFromCache', 'doc.metadata.hasPendingWrites', 'model.nid isEqualToString:notificationID',
    'model.targetUserID isEqualToString:uid', 'pro_ios', 'allowedEvents containsObject:');
  const resolve = section(scene, '- (void)pp_resolvePendingOrderReference {', '- (void)openNotificationsTabFromNotificationPayload:');
  ordered(resolve, 'AppRootDashboard', 'requiresRecipient:YES', 'pp_captureNotificationEpoch', 'resolveOrderNotificationReference:',
    'pp_notificationEpochIsCurrent:epoch', 'payload[@"scope"] = reference[@"scope"]', 'requiresRecipient:YES', 'openNotificationsTabFromNotificationPayload:',
    'FIRFirestoreErrorCodeUnavailable', '@"Retry"', 'pp_notificationEpochIsCurrent:epoch');
  ordered(targets, 'generation == PPProSessionCoordinator.shared.sessionGeneration', 'activeUID isEqualToString:routeUID', 'activeFirestore == db', '!PPProSessionCoordinator.shared.isSuspendedOrLocked');
});

test('F19 · muted, handled and unhandled foreground deliveries have independent outcomes', () => {
  const foreground = section(app, 'willPresentNotification:(UNNotification *)notification', 'didReceiveNotificationResponse:(UNNotificationResponse *)response');
  ordered(app, 'notificationPreferencesAllowPayload:safePayload', 'return PPProForegroundNotificationSuppressed;');
  ordered(foreground, 'result == PPProForegroundNotificationSuppressed', 'completionHandler(UNNotificationPresentationOptionNone);', 'return;',
    'result == PPProForegroundNotificationShown', 'if (allowsSound)', 'playNotificationSoundForPayload:payload',
    'completionHandler(UNNotificationPresentationOptionNone);', 'return;', 'if (allowsSound) options |= UNNotificationPresentationOptionSound;');
  assert.equal((foreground.match(/UNNotificationPresentationOptionSound/g) || []).length, 1);
  ordered(app, 'if (aps[@"alert"] || aps[@"sound"])', 'UIBackgroundFetchResultNoData', 'return;', 'playNotificationSoundForPayload:userInfo');
  ordered(presenter, 'settings.authorizationStatus != UNAuthorizationStatusAuthorized',
    'settings.soundSetting != UNNotificationSettingEnabled', 'notificationPreferencesAllowSoundForPayload:payload');
});

test('F25 · exact active staff grants control order visibility and registration', () => {
  const visibility = section(manager, '+ (BOOL)canObserveOfficialOrdersForUID:', '+ (BOOL)isOfficialPlatformFulfillment:');
  ordered(visibility, 'activeUID', 'PPFulfillmentOfficialOwnerUID', 'staff.uid isEqualToString:uid', 'staff.isActive', 'staff.permissions containsObject:kStaffPermPaymentsManage');
  assert.doesNotMatch(visibility, /\bisAdmin\b|\bisOwner\b|\bisSuperAdmin\b|\[staff hasPermission:|hasPermissionNamed:/);
  assert.doesNotMatch(manager, /@"legacy:"|@"providerProfileID" isEqualTo:NSNull\.null/);
  assert.match(manager, /@"providerProfileID" isEqualTo:profile\.documentID/);
  const registration = section(app, 'BOOL officialOrders = staffAccount', 'BOOL sellerOnly =');
  ordered(registration, 'staff.isActive', 'permissions containsObject:kStaffPermPaymentsManage', 'permissions containsObject:kStaffPermNotificationsView');
  assert.doesNotMatch(registration, /canObserveOfficialOrdersForUID:|\|\|/);
});
