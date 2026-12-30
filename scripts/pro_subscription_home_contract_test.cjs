// Source contracts only. Compilation and native behavior need an authorized iPhone run.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(__dirname, '..');
const read = name => fs.readFileSync(path.join(root, name), 'utf8');
const home = read('PurePetsPro/AdminCore/Auth/PPProLoginSurfaceController.swift');
const dashboard = read('PurePetsPro/AdminDashboardViewController.m');
const login = read('PurePetsPro/AdminCore/Auth/AdminLoginViewController.m');
const scene = read('PurePetsPro/SceneDelegate.m');
const status = read('PurePetsPro/ProviderOnboarding/PPProviderApplicationStatusViewController.m');
const studio = read('PurePetsPro/ProviderOnboarding/PPProviderSubscriptionStudioView.swift');
const alert = read('PurePetsPro/ThirdParty/PPStyles/PPAlertHelper.m');
const section = (source, start, end) => {
  const a = source.indexOf(start);
  const b = source.indexOf(end, a + start.length);
  assert(a >= 0 && b > a, `Missing source boundary ${start}`);
  return source.slice(a, b);
};
let passed = 0;
const check = (name, body) => { body(); passed++; console.log(`PASS ${name}`); };

check('Pro access remains feature/subscription based and separate from staff claims', () => {
  const gate = section(read('PurePetsPro/AppManager.m'), 'static BOOL PPUserDocAllowsProAccess', 'typedef void (^PPUsersColRootCompletion)');
  for (const feature of ['serviceProvider', 'production', 'veterinarians', 'pharmacy', 'delivery']) {
    const featureMap = section(read('PurePetsPro/AppManager.m'), '+ (BOOL)allowsProviderType:', '+ (NSDate *)nextProviderExpirationForUserDocument:');
    assert(featureMap.includes('@"' + feature + '"'));
  }
  assert(gate.includes('PPProAccountIsBlocked(root)'));
  assert(gate.includes('[AppManager allowsProviderType:activity forUserDocument:root]'));
  assert(!/isAdmin|isOwner|customClaims/.test(gate));
});

check('fleet preflight binds the active account and never grants a workspace on lookup failure', () => {
  const preflight = section(login, '- (void)pp_preflightDeliveryCompanyMembershipForUID:', '- (void)pp_gatekeepServiceProviderForUID:');
  // Ignore the declaration in the SceneDelegate class extension.
  const route = section(scene.slice(scene.indexOf('@implementation SceneDelegate')),
    '- (void)pp_routeAfterDeliveryCompanyPreflightForUID:', '- (void)pp_rememberAuthorizedIdentity');
  for (const body of [preflight, route]) {
    const guard = section(body, 'NSString *activeUID =', 'BOOL requiresSelection =');
    assert(guard.includes('[PPProSessionCoordinator.shared activeUID]'));
    assert.match(guard, /if \(!\[activeUID isEqualToString:uid\]\) \{[^}]*return;/);
    const member = section(body, 'if (profile.companyID.length > 0)', 'if (error)');
    assert.match(member, /if \(!profile.isRestrictedWorkspace\) \{\s*\[PPDeliveryCompanyService.shared storeVerifiedProfile:profile\];/);
    assert(member.includes('showDeliveryWorkspaceForProfile:profile'));
    assert.doesNotMatch(body.slice(body.indexOf('if (error)')),
      /storeVerifiedProfile:|showDeliveryWorkspaceForProfile:|initWithDeliveryCompanyProfile:|AppRootDashboard/);
    assert.doesNotMatch(body, /ProAccess_(CheckFailedTitle|NotEnabledTitle|BecomePartner|UseAnotherAccount)|DeliveryLogin_CheckFailed/);
  }
  assert.match(preflight, /if \(error\) \{[^}]*self.resumePartnerApplicationAfterAuth = NO;\s*\}[\s\S]*\[self pp_continueToProviderOnboarding\];/);
  const failed = section(route, 'if (error)', 'if (!hasProviderAccess && fallbackRoot == AppRootProviderStatus)');
  assert(failed.includes('self.pp_autoPresentProviderStatusOnNextRoot = NO'));
  assert.match(failed, /if \(hasProviderAccess\) \{\s*\[self setRoot:fallbackRoot animated:animated\];\s*\} else \{\s*\[self setRoot:AppRootProviderStatus animated:animated\];\s*\}\s*return;/);
  assert.match(route, /if \(!hasProviderAccess && fallbackRoot == AppRootProviderStatus\) \{[^}]*setRoot:AppRootProviderStatus[^}]*return;/);
  assert(route.includes('routingGeneration != self.pp_proAccessRoutingGeneration'));
});

check('provider access rejects blocked or stale sessions before onboarding or dashboard routing', () => {
  const gate = section(login, '- (void)pp_gatekeepServiceProviderForUID:', '- (void)pp_finishLoginAndStartUserStream');
  assert.match(gate, /!\[PPProSessionCoordinator\.shared\.currentUser\.uid isEqualToString:uid\]\) \{\s*return;/);
  const denied = section(gate, 'if (!allowed)', '[self pp_finishLoginAndStartUserStream]');
  const blocked = section(denied, 'if (PPProLoginUserDocIsBlocked', 'if ([userDoc[@"ppOrganizationApplicant"]');
  assert(blocked.includes('forceSecuritySignOutWithCompletion:nil'));
  assert.doesNotMatch(blocked, /pp_continueToProviderOnboarding|pp_preflightDeliveryCompanyMembershipForUID:/);
  assert(denied.includes('[self pp_preflightDeliveryCompanyMembershipForUID:uid]'));
  assert(denied.includes('onboarding.count > 0 ? onboarding : userDoc'));
  assert(denied.includes('stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet'));
  const restore = section(scene, '- (void)startFlowForAuthUser:', '- (void)setRoot:(AppRoot)target animated:(BOOL)animated {');
  assert.match(restore, /!\[\[PPProSessionCoordinator\.shared currentUser\]\.uid isEqualToString:authUID\]\) return;/);
  assert.match(restore, /if \(error \|\| !userDoc\) \{\s*\[weakSelf setRoot:AppRootLogin animated:YES\];\s*return;/);
  assert.match(restore, /if \(PPSceneUserDocIsBlocked\([^\n]*\)\) \{[^}]*forceSecuritySignOutWithCompletion:nil[^}]*setRoot:AppRootLogin[^}]*return;/);
  assert.match(restore, /hasProviderAccess:NO\s+fallbackRoot:AppRootProviderStatus/);
  assert(restore.includes('hasProviderAccess:YES'));
  assert(scene.includes('if (generation != self.pp_rootTransitionGeneration) return;'));
  assert(scene.includes('generation:generation completion:completion'));
  assert(!scene.includes('weakSelf.currentRoot = AppRootSplash;\n                    [weakSelf setRoot:capturedTarget'));
});

check('account switch requires an explicit action in the informational PPAlert', () => {
  const body = section(alert, 'primaryButton:(NSString *)primaryTitle', '+ (void)showInfoIn:(UIViewController *)vc\n             title:(NSString *)title\n          subtitle:(NSString * _Nullable)subtitle\n        completion:');
  assert(body.includes('PPAlertTypeInfo'));
  assert(body.includes('PPAlertActionStyleSecondary'));
  assert(body.includes('shouldDismissOnBackgroundTap:NO'));
});

check('Home card is account-level presentation in both width layouts', () => {
  const card = section(home, 'private struct PPProSubscriptionHomeCard:', 'struct PPProPulseView:');
  assert(!/FIRFirestore|observeProvider|fetchPlans|canApply/.test(card));
  assert(card.includes('summary.additionalActionRoute'));
  assert(card.includes('summary.pendingActionRoute'));
  assert(card.includes('pro.home.subscription.pendingRequest'));
  assert(card.includes('sizeCategory.isAccessibilityCategory'));
  assert(card.includes('.fixedSize(horizontal: false, vertical: true)'));
  assert(card.includes('layoutDirection == .rightToLeft'));
  assert(card.includes('PPProHomeControlStyle()'));
  const phone = section(home, 'private var phoneContent: some View {', '// MARK: iPad (Regular Width)');
  const pad = section(home, 'private var padContent: some View {', 'private func homeSection');
  assert(phone.includes('subscriptionCard'));
  assert(pad.includes('subscriptionCard'));
  assert(home.includes('snapshot.subscriptionCard == nil'));
  assert(dashboard.includes('snapshot.subscriptionCard = [self pp_subscriptionCardForUser:user]'));
});

check('pending provider application row is an interactive route to application status', () => {
  assert(dashboard.includes('card.pendingActionRoute = @"__providerApplicationStatus"'));
  const route = section(dashboard, '- (void)pp_routeCommandCenterRoute:(NSString *)route', '- (void)commandCenterSurface:');
  assert(route.includes('__providerApplicationStatus'));
  assert(route.includes('controller.prefersAutoPresentBecomeProvider = NO'));
  assert(route.includes('controller.suppressAutoDashboardTransition = YES'));
});

check('driver membership does not fabricate a plan or block the management entry on read failure', () => {
  const card = section(dashboard, '- (PPProSubscriptionCardDescriptor *)pp_subscriptionCardForUser:', '- (void)pp_refreshCommandCenterSnapshot {');
  assert(card.includes('ProSubscription_DriverBody'));
  assert(card.includes('ProSubscription_DriverRequirement'));
  assert(card.includes('ProSubscription_DriverLoadFailed'));
  assert(!/priceAmount|\[\[PPProviderProfile alloc\] init\]/.test(card));
  assert(card.includes('self.ownedSubscriptions'));
  assert(card.includes('[owned.userID isEqualToString:user.uid]'));
  assert(!card.includes('PPProviderProfile *activeProfile'));
  const route = section(dashboard, '- (void)pp_openSubscriptionManagement {', '- (');
  assert(route.includes('PPProviderSubscriptionManagmetVC'));
  assert(!route.includes('if (!hasProviderProfile)'));
  assert(route.includes('suppressAutoDashboardTransition = YES'));
});

check('onboarding intent waits for current authoritative eligibility and cancels stale work', () => {
  const body = section(status, '- (void)pp_presentBecomeProviderWithType:', '- (void)pp_transitionToDashboard');
  assert(status.includes('self.prefersAutoPresentBecomeProvider = NO'));
  assert(status.includes('[sceneDelegate cancelPendingProAccessRouting]'));
  assert(dashboard.includes('[sceneDelegate cancelPendingProAccessRouting]'));
  for (const text of ['generation != self.applicationIntentGeneration', 'currentUser.uid isEqualToString:uid',
    '!state.initialDataAuthoritative', 'state.isBlocked || state.eligibleProviderTypes.count == 0',
    'initWithState:state', 'eligibleProviderTypes:eligibleTypes', 'preferredProviderType:preferredType']) assert(body.includes(text));
  assert(!body.includes('initWithState:nil'));
  assert(!body.includes('eligibleProviderTypes:@[]'));
  assert(status.includes('[self.applicationIntentListener remove]'));
  assert(status.includes('15 * NSEC_PER_SEC'));
});

check('owned inventory, selected detail and request results stay with their account and profile', () => {
  assert(dashboard.includes('generation != strongSelf.providerSubscriptionObservationGeneration'));
  assert(studio.includes('cancelObservation = { registration.remove() }'));
  assert(studio.includes('.onDisappear { stopObserving() }'));
  assert(studio.includes('generation == requestGeneration'));
  assert(studio.includes('record.profile.profileID == profileID'));
  assert(studio.includes('generation == submissionGeneration'));
  const resolution = section(studio, 'private func reloadData(', 'private func prepareRequest');
  assert(!resolution.includes('eligibleProviderTypes'));
  assert(resolution.includes('fetchOwnedSubscriptions'));
  assert(resolution.includes('fetchSubscriptionOptions(forProfileID: profileID)'));
  assert(!studio.includes('primaryActiveProviderType'));
  assert(!/Standard Partner Tier|Regular Weekly Payouts|certified processing|Commission Based/.test(studio));
  const upgrade = section(read('PurePetsPro/ProviderOnboarding/PPProviderSubscriptionManagmetVC.m'), '- (void)pp_presentBecomeProviderForUpgradeWithType:', '#pragma mark - PPBecome');
  assert(upgrade.includes('showInfoIn:self'));
  assert(!/submitDraft|initWithState:nil/.test(upgrade));
});

check('provider requests freeze the reviewed identity and retry only that intent', () => {
  const submit = section(studio, 'private func submit(', 'private func showPendingMessage');
  assert(submit.includes('if reviewedPayload == nil'));
  for (const field of ['profileId', 'expectedPlanHash', 'expectedVersion', 'idempotencyKey']) assert(submit.includes('"' + field + '"'));
  assert(submit.includes('submitSubscriptionRequest(payload)'));
  assert(!submit.includes('submitDraft'));
  const rebinding = section(studio, 'private func startObserving()', 'private func reloadData(');
  assert(rebinding.includes('isSubmitting = false'));
  assert(rebinding.includes('reviewedPayload = nil'));
  assert(rebinding.includes('submissionGeneration = UUID()'));
  assert(studio.includes('onDismiss: showPendingMessage'));
  assert(!studio.includes('.alert('));
});

check('new Arabic and English copy is unique and format-compatible', () => {
  const localized = ['ar', 'en'].map(lang => read(`PurePetsPro/${lang}.lproj/Localizable.strings`));
  const sources = [home, dashboard, login, scene, status, studio, read('PurePetsPro/ProviderOnboarding/PPProviderSubscriptionManagmetVC.m')].join('\n');
  const keys = [...new Set(sources.match(/Pro(?:Access|Subscriptions?)_[A-Za-z_]+/g))].filter(key => !key.endsWith('_'));
  for (const key of keys) {
    const values = localized.map((text, i) => {
      const rows = [...text.matchAll(new RegExp(`^"${key}"\\s*=\\s*"(.*)";`, 'gm'))];
      assert.equal(rows.length, 1, `${['ar', 'en'][i]} ${key}`);
      return rows[0][1];
    });
    const formats = value => value.match(/%(?:\d+\$)?(?:lu|ld|@|d|f)/g) || [];
    assert.deepEqual(formats(values[0]), formats(values[1]), key);
  }
});

check('driver application entry is independent from subscription owner account type', () => {
  const inventory = section(studio, 'private var inventory:', 'private func inventoryRow');
  assert(!inventory.includes('if !workforceOnly'));
  assert(inventory.includes('pro.subscription.applyAdditional'));
  assert(dashboard.includes('state.initialDataAuthoritative && state.eligibleProviderTypes.count > 0'));
  assert(!dashboard.includes('state.eligibleProviderTypes.count > 0 && ![user.accountType'));
  assert(status.includes('state.isBlocked || state.eligibleProviderTypes.count == 0'));
});
check('manual workspace CTA is separate from automatic routing suppression', () => {
  const manual = section(status, '- (void)pp_openWorkspaceExplicitly {', '#pragma mark - PPBecome');
  assert(!manual.includes('suppressAutoDashboardTransition'));
  assert(manual.includes('popToRootViewControllerAnimated:'));
  assert(manual.includes('updateRootForUser:'));
  assert(status.includes('allowsAutomaticDashboardTransition'));
});
check('status exposes eligible tracks regardless of existing approved or pending applications', () => {
  const view = read('PurePetsPro/ProviderOnboarding/PPProviderApplicationStatusStudioView.swift');
  assert(view.includes('eligibleTracksSection'));
  assert(view.includes('state.initialDataAuthoritative'));
  assert(view.includes('onPresentApply(type)'));
  assert(view.includes('cancelObservation = { registration.remove() }'));
  assert(view.includes('generation == observationGeneration'));
  assert(!view.includes('repeatForever'));
});
check('root onboarding status has an explicit safe exit', () => {
  const close = section(status, '- (void)pp_closeStatusExplicitly {', '- (void)pp_transitionToDashboard {');
  assert(close.includes('popViewControllerAnimated:'));
  assert(close.includes('presentingViewController'));
  assert(close.includes('signOutWithCompletion:'));
  assert(close.includes('ProStatus_ExitMessage'));
});
check('staff inventory is not falsely reported as confirmed empty', () => {
  const fetch = section(dashboard, '- (void)pp_refreshOwnedSubscriptions {', '- (BOOL)pp_shouldObserveProviderFulfillmentForUser:');
  assert(!fetch.includes('self.ownedSubscriptionsUID = uid;\n        self.ownedSubscriptionsError = nil;'));
  assert(fetch.includes('fetchOwnedSubscriptionsWithCompletion:'));
  assert(!studio.includes('if workforceOnly && selectedProfileID == nil'));
  assert(dashboard.includes('ProStatus_ApprovedAccessOnly'));
  assert(dashboard.includes('[ProOperationalData]'));
});


check('subscription chrome is semi-square and refresh events are not lost', () => {
  assert(studio.includes('private var subscriptionHeader: some View'));
  assert(studio.includes('RoundedRectangle(cornerRadius: 14, style: .continuous)'));
  assert(studio.includes('.toolbar(.hidden, for: .navigationBar)'));
  assert(studio.includes('refreshQueued = true'));
  assert(studio.includes('drainQueuedRefresh()'));
});

check('commercial grants require live schema 1 terms and a matching profile', () => {
  const gate = section(read('PurePetsPro/AppManager.m'), 'static BOOL PPProSubscriptionIsActive', 'static BOOL PPUserDocAllowsProAccess');
  for (const token of ['CFBooleanGetTypeID()', '[schemaVersion doubleValue] != 1', 'isEqual:@"active"',
      'end.timeIntervalSinceNow > 0', '!PPProStrictTrue(features[canonical])', '!PPProSubscriptionIsActive(terms[activity])', '!PPProStrictTrue(features[capability])',
      '!PPProSameTerm(terms[activity], terms[canonical])', '![profileID isEqual:terms[canonical][@"profileId"]]']) {
    assert(gate.includes(token), token);
  }
  assert(!gate.includes('@"trial"'));
  const source = read('PurePetsPro/ProviderOnboarding/PPProviderApplicationManager.m');
  const profile = section(source, '- (BOOL)allowsOperationsForOwnerUID:', '- (NSString *)companyName');
  assert(profile.includes('self.effectiveSubscriptionStatus isEqualToString:@"active"'));
  assert(!profile.includes('setup_required'));
  assert(!/legacy:|legacyFlow|legacyApplicationKey/.test(source));
  const detail = section(source, '- (void)fetchSubscriptionOptionsForProfileID:', '- (void)readProviderFinance:');
  assert(!detail.includes('fetchOwnedSubscriptionsWithCompletion:'));
});
check('subscription service rejects outdated sessions and malformed successful reads', () => {
  const service = read('PurePetsPro/ProviderOnboarding/PPProviderApplicationManager.m');
  const call = section(service, '- (void)pp_callSubscriptionFunction:', '- (PPProviderOwnedSubscription *)pp_ownedSubscriptionFromDictionary:');
  assert(call.includes('sessionGeneration != coordinator.sessionGeneration'));
  const inventory = section(service, '- (void)pp_fetchOwnedSubscriptionsAfter:', '- (void)fetchSubscriptionOptionsForProfileID:');
  assert(inventory.includes('![result[@"partners"] isKindOfClass:NSArray.class]'));
  assert(inventory.includes('completion(nil, PPProviderError'));
});
check('subscription inventory retries authorization only once using the same Firebase identity', () => {
  const service = read('PurePetsPro/ProviderOnboarding/PPProviderApplicationManager.m');
  const call = section(service, '- (void)pp_callSubscriptionFunction:', '- (PPProviderOwnedSubscription *)pp_ownedSubscriptionFromDictionary:');
  assert(call.includes('[name isEqualToString:@"getMyProviderSubscriptions"]'));
  assert(call.includes('!didRefreshAuth'));
  assert(call.includes('didRefreshAuth:YES'));
  assert(call.includes('appCheckWithApp:auth.app'));
  assert(call.includes('coordinator.activeAuth != auth'));
  assert(!call.includes('FIRFunctionsErrorCodePermissionDenied')); // authoritative denial is terminal
  assert(call.includes('FIRFunctionsErrorCodeUnauthenticated'));
  assert(call.includes('dispatch_after'));
});
check('subscription refresh stops on failure and only explicit retry reopens it', () => {
  const fetch = section(dashboard, '- (void)pp_refreshOwnedSubscriptions {', '- (BOOL)pp_shouldObserveProviderFulfillmentForUser:');
  assert(fetch.includes('self.ownedSubscriptionsError && [self.ownedSubscriptionsUID isEqualToString:uid]'));
  assert(fetch.includes('!error && needsRefresh'));
  const route = section(dashboard, 'if ([route isEqualToString:@"__retrySubscription"]) {', 'if ([route isEqualToString:@"__providerApplication"])');
  assert(route.includes('self.ownedSubscriptionsError = nil'));
  assert(!route.includes('pp_startProviderSubscriptionObserver'));
  assert(studio.includes('guard errorMessage == nil else { return }'));
  assert(studio.includes('guard errorMessage == nil, refreshQueued'));
});
check('owner projection honors explicit server read-only policy', () => {
  const service = read('PurePetsPro/ProviderOnboarding/PPProviderApplicationManager.m');
  const parse = section(service, '- (PPProviderOwnedSubscription *)pp_ownedSubscriptionFromDictionary:', '- (void)fetchOwnedSubscriptionsWithCompletion:');
  assert(parse.includes('record[@"requestFlowAvailable"]'));
  assert(parse.includes('if (!owned.requestFlowAvailable) owned.requestActions = @[];'));
});
const marketStatus = read('PurePetsPro/ProviderOnboarding/PPProviderApplicationStatusStudioView.swift');
check('Marketplace setup survives the last approval and opens only the verified owner activity', () => {
  const tabs = read('PurePetsPro/Main Controllers/PPProRootTabBarController.swift');
  const setup = section(dashboard, '- (PPProviderProfile *)pp_marketplaceNeedingAttention {', '- (void)refreshMarketplaceAccessForOwnerUID:');
  for (const fragment of ['initialDataAuthoritative', 'state.uid isEqualToString:actor.uid', 'actor.isBlocked',
    'state.isBlocked', 'PPProviderTypeMarketplace', 'profile.isRestricted', 'profile.isSuspended', '_marketplace', 'setup_required']) {
    assert(setup.includes(fragment), fragment);
  }
  assert(!setup.includes('pendingCount'));
  assert(setup.includes('profile.effectiveSubscriptionStatus') && setup.includes('![self pp_canManageMarketplace]'));
  assert(dashboard.includes('@"ProSubscriptions_MarketSetup" : @"ProSubscriptions_MarketStatus"'));
  assert(home.includes('activate("__marketplaceSetup")') && home.includes('onRoute("__marketplaceSetup")'));
  assert(tabs.includes('onRoute("__marketplaceSetup")'));
  const route = section(dashboard, 'if ([route isEqualToString:@"__marketplaceSetup"])', 'if ([route isEqualToString:@"__providerApplication"])');
  for (const token of ['pp_marketplaceNeedingAttention', 'cancelPendingProAccessRouting',
    'controller.focusedApplicationID = profile.profileID', 'suppressAutoDashboardTransition = YES']) assert(route.includes(token));
  assert(!route.includes('marketItems'));
  assert(marketStatus.indexOf('if let setup { profileSection(setup, state: state) }') >= 0);
  assert(marketStatus.indexOf('if let setup { profileSection(setup, state: state) }') < marketStatus.indexOf('{ workspaceSection(state) }'));
});

check('Marketplace first-term requests preserve the read-only, pending and disagreement guards', () => {
  const host = read('PurePetsPro/ProviderOnboarding/PPProviderSubscriptionManagmetVC.m');
  const first = section(studio, 'private func needsFirstTerm', 'private func pendingRequest');
  for (const token of ['isOwnedMarketplace(record)', '"unmanaged"', 'record.version == 0', '!record.profile.hasManagedSubscription()']) assert(first.includes(token));
  const allowed = section(studio, 'private func requestAllowed', '@ViewBuilder private var marketplaceSupport');
  for (const token of ['record.requestFlowAvailable', '!pendingRequest(record)', '!requiresVerification(record)']) assert(allowed.includes(token));
  const verification = section(studio, 'private func requiresVerification', 'private func requestAllowed');
  for (const token of ['!termMismatch(record)', 'needsFirstTerm(record)', 'PPPartnerCommissionSchedule', 'else { return true }']) assert(verification.includes(token));
  assert(!verification.includes('"unavailable"'));
  assert(studio.includes('ProSubscriptions_MarketChosen') && studio.includes('ProSubscriptions_MarketStaff'));
  const focused = section(host, 'self.hostingController.onMarketplaceSetup =', 'self.hostingController.onMessage =');
  for (const token of ['self.actorUID', 'self.selectedSubscriptionProfileID', '_marketplace', 'requiresTransitionRecovery',
    'status.focusedApplicationID = profileID', 'status.suppressAutoDashboardTransition = YES']) assert(focused.includes(token));
  assert(studio.includes('else { onApplications(false) }'));
});

check('Marketplace activation and inventory revalidate the session, term, checklist and dashboard', () => {
  const submit = section(marketStatus, 'private func submit(_ profile:', 'private func reconcileChange');
  for (const token of ['profile.isReadyForActivation()', 'profile.effectiveSubscriptionStatus() == "active"',
    'PPPartnerDeclaration.allCases.allSatisfy', 'profile.profileVersion > 0', '$0 === profile']) assert(submit.includes(token));
  for (const kind of ['unmanaged', 'expired', 'cancelled', 'paused']) assert(marketStatus.includes('case "' + kind + '":'));
  assert(marketStatus.includes('live.isActive(for: .marketplace)'));
  assert(marketStatus.includes('marketplaceNeedsRefresh = !onOpenMarketplace(boundUID)'));
  assert(marketStatus.includes('profile.profileVersion >= version'));
  assert(status.includes('pp_matchesMarketplaceActor:uid'));
  const open = section(dashboard, '- (BOOL)openMarketplaceInventoryForOwnerUID:', '- (BOOL)pp_canAccessBranches {');
  for (const token of ['pp_activeDashboardUser', 'nav.topViewController != source', 'pp_hasActiveProviderType:PPProviderTypeMarketplace',
    'pp_canManageMarketplace', 'refreshMarketplaceAccessForOwnerUID:uid', 'pp_routeCommandCenterRoute:@"marketItems"']) assert(open.includes(token));
  assert(open.indexOf('pp_canManageMarketplace') < open.indexOf('pp_routeCommandCenterRoute:@"marketItems"'));
  for (const lang of ['ar','en']) {
    const localized = read(`PurePetsPro/${lang}.lproj/Localizable.strings`);
    for (const [, key] of marketStatus.matchAll(/flow\("(market\w+)"\)/g)) {
      assert.equal(localized.split('"PartnerFlow_' + key + '" = ').length, 2, lang + ' ' + key);
    }
  }
});

console.log(`PASS ${passed} subscription/access source contracts. Native build, rendering and runtime are UNVERIFIED.`);
