// Static source contracts. Device tests must confirm account transitions, RTL and actual callable responses.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(__dirname, '..');
const read = file => fs.readFileSync(path.join(root, file), 'utf8');
const app = file => read('PurePetsPro/' + file);
const onboarding = file => app('ProviderOnboarding/PPProvider' + file);
const hub = onboarding('AccountingHubView.swift');
const studio = onboarding('SubscriptionStudioView.swift');
const manager = onboarding('ApplicationManager.m');
const project = read('PurePetsPro.xcodeproj/project.pbxproj');
const requireAll = (src, tokens) => tokens.forEach(token => assert(src.includes(token), 'Missing ' + token));
const check = (name, test) => { test(); console.log('PASS ' + name); };

check('Single billing destination for service and veterinarian owners', () => {
  assert.equal((project.match(/PPProviderAccountingHubView\.swift in Sources/g) || []).length, 2);
  for (const [dir, type] of [['ServiceSection', 'Service'], ['VeterinarianSection', 'Vet']]) {
    const detail = app(dir + '/PP' + type + 'DetailViewController.m');
    requireAll(detail, ['PPProviderSubscriptionManagmetVC alloc', 'selectedSubscriptionProfileID']);
    const retired = 'PP' + type + 'SubscriptionViewController';
    assert(!project.includes(retired) && !detail.includes(retired));
  }
});

check('Signed reads bind the caller, account generation, contract and the requested object', () => {
  const reads = manager.slice(manager.indexOf('- (void)readProviderFinance:'), manager.indexOf('- (void)submitSubscriptionRequest:'));
  const operations = ['getMyProviderLedger', 'getMyProviderAccountingSummary', 'getProviderSettlementReceipt'];
  requireAll(reads, [...operations, 'isSuspendedOrLocked', 'isTransitionInProgress', 'uid isEqualToString:PPSafeString(result[@"userId"])',
    'isEqualToString:payload[receipt ? @"settlementId" : @"profileId"]', 'pp_callSubscriptionFunction:operation']);
  requireAll(manager, ['sessionGeneration != coordinator.sessionGeneration', '[response[@"contractVersion"] integerValue] != 1']);
  requireAll(hub, [...operations, 'generation == token', 'captured == self.generation', 'PPProSessionDidSuspendNotification',
    'PPProSessionTransitionWillBeginNotification', 'if next == .background { reset() }', 'if next == .active { refresh() }']);
});

check('Currency buckets, status and date filters, and independent opaque pagination', () => {
  requireAll(hub, ['totals.count == Set(codes).count', 'page.allSatisfy({ $0["currency"] as? String == currency })',
    'payload["currency"] = currency', 'payload["status"] = status', '"fromDate"', '"toDate"',
    'payouts ? "settlementCursor" : "cursor"', 'payouts ? "nextSettlementCursor" : "nextCursor"', 'known.insert(id).inserted',
    '"commissionRatePercent"', '"pendingBalance"', '"payoutHoldReason"', '"lastSettlementAt"', 'rate(balance.summary["activeCommissionRate"])']);
  assert(!/\.reduce\(|commissionRateSnapshot|\.collection\(/.test(hub));
});

check('Receipts stay in memory with type, size, UID, profile and resolution guards', () => {
  requireAll(hub, ['result["profileId"] as? String == profileID', 'data.count <= 2 * 1024 * 1024', 'encoded.utf8.count <= 2796204',
    '["application/pdf", "image/png", "image/jpeg"].contains(type)', 'kCGImageSourceThumbnailMaxPixelSize', 'CGPDFDocument(provider)',
    'receipt = nil', '.privacySensitive()', '.localOnly: true', '.expirationDate:']);
  assert(!/\.write\(|URLSession|FileManager|UserDefaults|WKWebView/.test(hub));
});

check('Fulfillment uses one owned profile and routes filterable order details', () => {
  const detail = app('FulfillmentSection/PPFulfillmentDetailViewController.m');
  const route = detail.slice(detail.indexOf('- (void)pp_viewPartnerAccounting'), detail.indexOf('- (void)appendOrderAmounts:'));
  requireAll(route, ['fetchOwnedSubscriptionsWithCompletion', 'entry.userID isEqualToString:uid', 'matches.count != 1',
    'entry.profile.profileID isEqualToString:profileID', 'type == entry.profile.providerType', 'vc.accountingOrderID = orderID']);
  assert(!route.includes('ownerID'));
  requireAll(hub, ['payload["orderID"] = orderID', 'orderID = ""; reloadStream()']);
});

check('Finance alerts and subscription changes refresh the signed workspace', () => {
  for (const file of ['AppDelegate.m', 'SceneDelegate.m', 'NotificationsSection/NotificationManager+Targets.m']) {
    requireAll(app(file), ['provider/accounting', 'provider.settlements', 'provider.account', 'subscriptionEvent']);
  }
  for (const source of [hub, studio]) requireAll(source, ['.ppProviderFinanceChanged']);
});

check('Plan comparison, owner-safe feedback, immutable cancellation requests and invoices', () => {
  requireAll(studio, ['PPProviderBalanceLink(profile: record.profile.profileID, owner: record.userID)', 'record.billingInvoices',
    'record.subscriptionHistory', 'snapshot["localizedFeatures"]', 'request["partnerMessage"]', 'record.requestActions.contains("cancel")',
    'notes.utf16.count <= 500', 'notes.count >= 3', 'guard let payload = reviewedPayload', '$0.planHash == plan.planHash']);
  assert.match(studio, /if intent\.action == "change_plan" \{\s*payload\["planId"\] = intent.planID\s*payload\["expectedPlanHash"\] = intent.planHash\s*\}/);
  assert(!/request\["(?:reason|internalNotes|rejectionReason)"\]/.test(studio));
});

check('English and Arabic have equal, unique keys and matching format arguments', () => {
  function copy(language) {
    const result = {};
    for (const [, key, text] of app(language + '.lproj/Localizable.strings').matchAll(/^"PartnerFinance_(\w+)"\s*=\s*"(.+)";/gm)) {
      assert(!Object.hasOwn(result, key), 'Duplicate ' + key);
      result[key] = text.match(/%(?:\d+\$)?[@df]/g) || [];
    }
    return result;
  }
  const en = copy('en');
  assert.deepEqual(copy('ar'), en);
  const required = ['state_pending', 'state_settled', 'state_voided', 'all', 'openOrder', 'emptyLedger', 'emptyPayouts', 'cancel'];
  for (const [, key] of hub.matchAll(/\b(?:label|fact)\("(\w+)"[\),]/g)) required.push(key);
  for (const [, key] of studio.matchAll(/\bformat\("(\w+)"\)/g)) required.push(key);
  for (const key of required) assert(Object.hasOwn(en, key), 'Missing localized label ' + key);
  requireAll(hub, ['.rightToLeft', 'size.isAccessibilitySize', '.accessibilityLabel(', '.accessibilityElement(children: .combine)']);
});

check('Commission agreement and request are bound to a server revision', () => {
  requireAll(studio, ['PPPartnerCommissionSchedule', 'CFBooleanGetTypeID()', 'maximum: 10_000', 'list("products")',
    'list("services")', 'raw["defaultBps"] is NSNull', 'Double(row.basisPoints) / 100', 'rules.version == intent.agreementVersion',
    'payload["expectedCommissionVersion"] = version', 'current.requestActions.contains(intent.action)']);
  requireAll(manager, ['owned.commissionRules = PPSafeDict(record[@"commissionRules"])']);
  const localized = lang => Object.fromEntries([...app(lang + '.lproj/Localizable.strings')
    .matchAll(/^"(Partner(?:Terms|Flow)_\w+)"\s*=\s*"(.+)";/gm)].map(([,key, value]) => [key, value.match(/%ld/g) || []]));
  const en = localized('en');
  assert.deepEqual(en, localized('ar'));
  for (const key of ['PartnerTerms_planRate', 'PartnerTerms_services', 'PartnerTerms_products', 'PartnerFlow_payout_account']) assert(key in en);
});
