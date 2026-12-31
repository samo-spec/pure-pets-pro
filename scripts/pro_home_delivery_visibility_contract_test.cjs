/* Source contracts only: no Firebase calls, app build or native runtime claim. */
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(__dirname, '..');
const read = relative => fs.readFileSync(path.join(root, relative), 'utf8');
const service = read('PurePetsPro/DeliveryCompanySection/PPDeliveryCompanyService.m');
const header = read('PurePetsPro/DeliveryCompanySection/PPDeliveryCompanyService.h');
const dashboard = read('PurePetsPro/AdminDashboardViewController.m');
const surface = read('PurePetsPro/AdminCore/Auth/PPProLoginSurfaceController.swift');
const models = read('PurePetsPro/DeliveryCompanySection/PPDeliveryCompanyModels.m');
function section(source, start, end) {
  const a = source.indexOf(start);
  assert(a >= 0, `Missing source owner: ${start}`);
  const b = end ? source.indexOf(end, a + start.length) : source.length;
  assert(b > a, `Missing boundary: ${end}`);
  return source.slice(a, b);
}
const discovery = section(service, '- (void)discoverCompanyMembershipsWithCompletion:', '- (void)verifyAndStoreCompanyID:');
const homeAccess = section(service, '- (BOOL)hasDiscoveredDeliveryWorkspace {', '\n@end');
const refresh = section(dashboard, '- (void)pp_refreshDeliveryCompanyMembership {', '- (void)pp_refreshDeliveryCompanyDashboardSummary {');
const snapshot = section(dashboard, '- (void)pp_refreshCommandCenterSnapshot {', '\n- (');
const pulse = section(surface, 'struct PPProPulseView:', 'private struct PPProMoreDestinationView');
let passed = 0;
const check = (name, body) => { body(); passed++; console.log(`PASS ${name}`); };

check('Home access is a read-only service projection, not a user feature or remembered company', () => {
  assert(header.includes('readonly) BOOL hasDiscoveredDeliveryWorkspace;'));
  assert(discovery.includes('profile.hasDriverWorkspace || profile.hasDispatchWorkspace'));
  assert(discovery.includes('self.deliveryWorkspaceUID = anyDeliveryWorkspace ? currentUID : @"";'));
  assert(!/canDelivery|features|isAdmin|isStaff|configuredCompanyID|NSUserDefaults|\.role/.test(homeAccess));
});
check('unknown or changed accounts cannot reuse the previous Home grant', () => {
  assert(homeAccess.includes('return uid.length > 0 && [self.deliveryWorkspaceUID isEqualToString:uid];'));
  assert(discovery.includes('if (![activeUID isEqualToString:currentUID])'));
  assert(discovery.indexOf('if (![activeUID isEqualToString:currentUID])') < discovery.indexOf('self.deliveryWorkspaceUID = anyDeliveryWorkspace'));
});
check('failed membership discovery clears all Home grant inputs before returning the error', () => {
  const error = section(discovery, '        if (error) {', '        NSMutableArray');
  for (const token of ['self.discoveredProfiles = @[];', 'self.driverWorkspaceUID = @"";', 'self.deliveryWorkspaceUID = @"";']) {
    assert(error.includes(token), token);
    assert(error.indexOf(token) < error.indexOf('if (completion) completion(nil, error);'));
  }
});
check('only server driver and fleet workspace kinds qualify; restricted and legacy roles do not', () => {
  const driver = section(models, '- (BOOL)hasDriverWorkspace {', '- (BOOL)hasDispatchWorkspace {');
  const fleet = section(models, '- (BOOL)hasDispatchWorkspace {', '- (BOOL)isOfficialDriverWorkspace');
  for (const token of ['PPDeliveryWorkspaceKindOfficialDriver', 'PPDeliveryWorkspaceKindPartnerDriver']) assert(driver.includes(token));
  for (const token of ['PPDeliveryWorkspaceKindPartnerDispatch', 'PPDeliveryWorkspaceKindOfficialFleetStaff']) assert(fleet.includes(token));
  assert(!/Restricted|\.role|canDeliveryFeature/.test(driver + fleet));
});
check('Home resolves all memberships, including a driver in a different company, once per account refresh', () => {
  assert(refresh.includes('if ([self.refreshingDeliveryHomeUID isEqualToString:requestedUID]) return;'));
  assert(refresh.includes('discoverCompanyMembershipsWithCompletion:'));
  assert(refresh.includes('if (![[PPProSessionCoordinator.shared activeUID] isEqualToString:requestedUID]) return;'));
  assert(refresh.includes('return profile.hasDriverWorkspace || profile.hasDispatchWorkspace;'));
  assert(refresh.includes('error ? @[]'));
  assert(!/verifyAndStoreCompanyID|setConfiguredCompanyID|setData:|updateData:/.test(refresh));
});
check('a selected-company refresh cannot replace the full discovery result used by Home', () => {
  const configuredRefresh = section(service, '- (void)refreshConfiguredProfileWithCompletion:', '- (void)discoverCompanyMembershipsWithCompletion:');
  const storeSelection = section(service, '- (void)storeVerifiedProfile:', '- (void)listRequestsForProfile:');
  assert(!configuredRefresh.includes('deliveryWorkspaceUID'));
  assert(!storeSelection.includes('deliveryWorkspaceUID'));
  assert(!homeAccess.includes('self.discoveredProfiles'));
});
check('an older account refresh cannot clear or apply the newer Home request', () => {
  const generationGuard = refresh.indexOf('if (strongSelf.deliveryHomeMembershipGeneration != generation) return;');
  assert(generationGuard > 0);
  assert(generationGuard < refresh.indexOf('strongSelf.refreshingDeliveryHomeUID = nil;'));
  assert(generationGuard < refresh.indexOf('[strongSelf pp_applyDeliveryCompanyProfile:profile]'));
  assert(refresh.includes('NSUInteger generation = ++self.deliveryHomeMembershipGeneration;'));
});
check('the Home membership refresh calls the declared profile selector without inventing an API', () => {
  assert(/preferredProfileFromProfiles:\(NSArray<PPDeliveryCompanyProfile \*> \*\)profiles\s+requiresSelection:/.test(header));
  assert(/preferredProfileFromProfiles:authorized\s+requiresSelection:NULL/.test(refresh));
});
check('pharmacy, vet and provider delivery flags alone cannot emit a Home delivery capability', () => {
  assert(snapshot.includes('BOOL hasDeliveryCompany = PPDeliveryCompanyService.shared.hasDiscoveredDeliveryWorkspace;'));
  assert(snapshot.includes('BOOL canManageDelivery = hasDeliveryCompany && [self pp_canManageDelivery];'));
  assert(snapshot.includes('if (hasDeliveryCompany) {'));
  assert(snapshot.includes('if (canManageDelivery) {'));
  assert(!snapshot.includes('BOOL hasDeliveryCompany = [self pp_hasDeliveryCompanyWorkspaceForUser:user];'));
});
check('driver discovery remains separate from fleet-only and selected-company role inference', () => {
  assert(snapshot.includes('BOOL hasDriverDelivery = hasDeliveryCompany && PPDeliveryCompanyService.shared.hasDiscoveredDriverWorkspace;'));
  const extraDriver = section(snapshot, 'if (hasDriverDelivery &&', '    if (canManageDelivery)');
  assert(extraDriver.includes('routeTag:@"driverCockpit"'));
  assert(!/PPDeliveryCompanyRoleDriver|isAdmin|\.isDriver/.test(extraDriver));
});
check('delivery counts and header describe only the same authorized Home doors', () => {
  assert(snapshot.includes('NSInteger deliveryCount = canManageDelivery ? [self pp_dashboardHeroDeliveryActionCount] : 0;'));
  assert(snapshot.includes('NSInteger deliveryCompanyCount = hasDeliveryCompany ? [self pp_dashboardHeroDeliveryCompanyActionCount] : 0;'));
  assert(snapshot.includes('for (PPProCommandCapabilityDescriptor *capability in capabilities)'));
  assert(snapshot.includes('snapshot.roleSummary = [visibleWorkspaceTitles componentsJoinedByString:@" & "];'));
});
check('My Deliveries requires the driver route, so a fleet-only account never gets a personal driver error card', () => {
  const delivery = section(pulse, 'private var deliverySection: some View {', 'private var workspaceBand:');
  assert(delivery.includes('let driverRoute = driverWorkspaceRoute'));
  assert(delivery.includes('driverHomeStore.boundUID == PPDeliveryCompanyService.currentAccountUID()'));
  assert(delivery.includes('PPDriverHomeAvailabilitySection'));
  assert(!delivery.includes('PPDeliveryHomeEntrySection('));
});
check('revocation and account changes release the Home driver store without a compatibility fallback', () => {
  const reconcile = section(pulse, 'private func reconcileDriverHomeStore() {', '// MARK: Command bar');
  assert(reconcile.includes('guard hasDeliveryCapability, driverWorkspaceRoute != nil, !uid.isEmpty else'));
  assert(reconcile.includes('driverHomeStore?.setVisible(false)'));
  assert(reconcile.includes('driverHomeStore = nil'));
  assert(pulse.includes('.onChange(of: driverWorkspaceRoute)'));
  assert(pulse.includes('.onChange(of: PPDeliveryCompanyService.currentAccountUID())'));
});
check('other provider workspaces and the backend command boundary remain in their existing owners', () => {
  for (const identifier of ['fulfillment', 'marketplace', 'pharmacy', 'services', 'veterinary', 'adoption']) {
    assert(snapshot.includes(`pp_commandCapabilityWithIdentifier:@"${identifier}"`), identifier);
  }
  assert(!/setData:|updateData:|setCustomUserClaims|executeDriverDeliveryTask/.test(refresh + homeAccess));
});
check('callable App Check refresh targets the named account slot app and bounds transient read retries to discovery', () => {
  const callBody = section(service, '- (void)callFunction:(NSString *)name\n             payload:(NSDictionary *)payload\n          allowRetry:(BOOL)allowRetry', '- (void)refreshConfiguredProfileWithCompletion:');
  assert(callBody.includes('FIRAuth *auth = [session activeAuth];'));
  assert(callBody.includes('FIRApp *targetApp = auth.app ?: [session activeAuth].app;'));
  assert(callBody.includes('[FIRAppCheck appCheckWithApp:targetApp]'));
  assert(!callBody.includes('functions.app') && !callBody.includes('currentUser.app'));
  assert(callBody.includes('PPDCIsTransientReadDiscoveryError(name, error)'));
  const retryClassifier = section(service, 'static BOOL PPDCIsTransientReadDiscoveryError', '- (void)callFunction:(NSString *)name\n             payload:(NSDictionary *)payload\n          allowRetry:(BOOL)allowRetry');
  assert(retryClassifier.includes('[functionName isEqualToString:PPDCFunctionGetMyCompanies]'));
  assert(!retryClassifier.includes('FIRFunctionsErrorCodePermissionDenied'));
});
check('membership discovery coalesces concurrent launch bursts and posts synchronization notifications', () => {
  assert(discovery.includes('self.membershipDiscoveryCompletions'));
  assert(discovery.includes('self.discoveringMembershipsUID'));
  assert(discovery.includes('PPDeliveryCompanyMembershipDidChangeNotification'));
  assert(header.includes('- (void)invalidateRecentMembershipDiscovery;'));
});
check('Home tracks delivery membership as a required operational source and retries it on recovery', () => {
  assert(dashboard.includes('PPProCommandDataSourceDeliveryCompanyMembership = 1 << 7'));
  const required = section(dashboard, '- (PPProCommandDataSource)pp_requiredCommandDataSourcesForUser:(UserModel *)user {', '- (void)pp_beginCommandDataSources:');
  assert(required.includes('PPProCommandDataSourceDeliveryCompanyMembership'));
  assert(refresh.includes('[strongSelf pp_finishCommandDataSource:PPProCommandDataSourceDeliveryCompanyMembership error:error];'));
  const retry = section(dashboard, '- (void)pp_retryCommandCenterOperationalData {', '- (void)pp_startInboxUnreadObserverForUser:');
  assert(retry.includes('[PPDeliveryCompanyService.shared invalidateRecentMembershipDiscovery];'));
  assert(retry.includes('[self pp_refreshDeliveryCompanyMembership];'));
  assert(dashboard.includes('name:PPDeliveryCompanyMembershipDidChangeNotification'));
  const configureProfile = section(dashboard, '- (void)configureDeliveryCompanyProfile:(PPDeliveryCompanyProfile *)profile {', '#pragma mark - Build Form');
  assert(configureProfile.includes('[self pp_refreshCommandCenterSnapshot];'));
});
const management = read('PurePetsPro/Main Controllers/PPProRootTabBarController.swift');
check('a remembered driver company cannot mask a second dispatch workspace', () => {
  const choose = section(service, '- (PPDeliveryCompanyProfile *)preferredProfileFromProfiles:', '- (BOOL)hasDiscoveredDriverWorkspace');
  const match = choose.indexOf('isEqualToString:configured');
  assert(match > 0 && choose.indexOf('profile.hasDispatchWorkspace') < match);
  assert(choose.includes('dispatch.count ? dispatch : usable'));
  assert(choose.includes('in candidates)'));
  assert(choose.includes('return candidates.firstObject;'));
  assert(snapshot.includes('hasDriverDelivery && ![fleetRouteTag isEqualToString:@"driverCockpit"]'));
  assert(snapshot.includes('routeTag:@"driverCockpit"'));
});
check('a one-company response never truncates the discovery cache or invents a discovery result', () => {
  const selected = section(service, '- (void)refreshConfiguredProfileWithCompletion:', '- (void)discoverCompanyMembershipsWithCompletion:');
  const stored = section(service, '- (void)storeVerifiedProfile:', '- (void)disconnectCompany');
  assert(!/discoveredProfiles\s*=\s*@\[self\.verifiedProfile\]/.test(selected));
  assert(!stored.includes('self.discoveredProfiles ='));
  assert(discovery.includes('self.discoveredProfiles = profiles.copy;'));
  assert(discovery.includes('session.sessionGeneration != currentGeneration'));
});
check('the Fleet route binds the verified fleet before consulting legacy form rows', () => {
  const route = section(dashboard, '- (void)pp_routeCommandCenterRoute:(NSString *)route {', '\n- (');
  const open = section(dashboard, '- (void)pp_openDeliveryCompanyDashboard {', '- (void)pp_openDeliveryCompanyMembers');
  assert(route.indexOf('[self pp_openDeliveryCompanyDashboard]') >= 0 &&
         route.indexOf('[self pp_openDeliveryCompanyDashboard]') < route.indexOf('formRowWithTag:route'));
  assert(open.includes('pp_bindDashboardDispatchProfile'));
  const bind = section(dashboard, '- (BOOL)pp_bindDashboardDispatchProfile {', '\n- (');
  for (const token of ['hasDiscoveredDeliveryWorkspace', 'hasDispatchWorkspace', 'discoveredProfiles',
                       'isEqualToString:self.deliveryCompanyId', 'storeVerifiedProfile:', 'setCurrentCompanyID:']) assert(bind.includes(token), token);
});
check('subscription changes recheck server discovery without granting a workspace from billing', () => {
  const inventory = section(dashboard, '- (void)pp_refreshOwnedSubscriptions {', '\n- (');
  assert(inventory.includes('PPProviderTypeDeliveryCompany'));
  assert(inventory.includes('invalidateRecentMembershipDiscovery'));
  assert(inventory.includes('pp_refreshDeliveryCompanyMembership'));
  assert(!inventory.includes('pp_applyDeliveryCompanyProfile:'));
  assert(refresh.includes('deliveryHomeRefreshPending'));
});
check('Management keeps the fleet shortcut when commerce and orders coexist', () => {
  const shortcuts = section(management, 'private var shortcuts: [PPProCommandCapability]', 'private func taskLabel');
  assert(shortcuts.indexOf('routeTag == "deliveryCompany"') >= 0);
  assert(shortcuts.indexOf('routeTag == "deliveryCompany"') < shortcuts.indexOf('for item in capabilities where'));
});
console.log(`PASS ${passed} Home delivery visibility source contracts. Native runtime is UNVERIFIED.`);
