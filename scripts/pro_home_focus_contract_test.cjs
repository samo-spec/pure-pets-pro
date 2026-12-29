/* Static presentation contracts. These do not assert a native build or device run. */
const fs = require("node:fs");
const assert = require("node:assert/strict");
const read = p => fs.readFileSync("PurePetsPro/" + p, "utf8");
const source = read("AdminCore/Auth/PPProLoginSurfaceController.swift");
const driver = read("DeliverySection/PPDeliveryDriverHomeControlSection.swift");
const dashboard = read("AdminDashboardViewController.m");
function block(s, from, through) {
  const a = s.indexOf(from), b = s.indexOf(through, a + from.length);
  assert(a >= 0 && b > a, "Missing Home boundary " + from);
  return s.slice(a, b);
}
const focus = block(source, "struct PPProHomeFocus {", "// MARK: - Workspace index");
const home = block(source, "struct PPProPulseView: View", "private struct PPProMoreDestinationView");
const personal = block(driver, "private var focusHeader:", "// MARK: Active delivery");
const required = (s, values) => values.forEach(value => assert(s.includes(value), value));

required(focus, ["driverRoute", "PPProWorkspaceLens.capabilityIDs(for: selectedID, in: snapshot)", "snapshot.capabilities", "primary",
  "nextActions", "accountSignals", ".capabilityIDs.isEmpty", "workspaceSignals"]);
assert(!/Firebase|Firestore|onRoute\(|activate\(|isAdmin/.test(focus), "presentation cannot grant access");
required(home, ["driverHomeStore.boundUID == PPDeliveryCompanyService.currentAccountUID()",
  "isActive: showsDeliverySection", ".accessibilityHidden(!showsDeliverySection)",
  ".allowsHitTesting(showsDeliverySection)", "PPProHomeFocus(", "scrollTo(", "PPProLensRail(",
  "pro.home.workspace.", "pro.home.notifications", "pro.home.subscription.pendingRequest",
  "summary.additionalActionRoute", "summary.actionRoute", "summary.attentionCount",
  "focusSignal(signal)", "selectedWorkspaceID", "degradedBanner", "isAccessibilitySize"]);
assert.equal((home.match(/PPDriverHomeAvailabilitySection\(/g) || []).length, 1);
assert(!home.includes("legacyRegularPhoneContent"), "one responsive phone composition");
required(personal, ["ProHomeFocus_ViewMine", "onOpenCockpit", "isCommandInFlight", "statusText",
  "isExpanded", "accessibilitySummary", "contextName(", "confirmedAvailability",
  "store.isStale", "activeDeliveryCount"]);
assert(!personal.includes("activeDeliveryCount ?? 0"), "unknown is not zero");
required(driver, ["store.retryUncertainCommand()", "PPDriverConfirmSheet", "store.focus(on: task)",
  "store.setVisible(isOnScreen && active && scenePhase == .active)", "store.canPerformCurrentAction"]);
const projection = block(focus, "init(snapshot:", "private enum PPProHomeLabel");
required(projection, ["ids.contains($0.id)", "$0.routeTag == route",
  "choices.first { $0.id == selectedID } ?? driver ?? choices.first",
  "!$0.routeTag.isEmpty", "$0.routeTag != first?.routeTag", "seen.insert($0.routeTag).inserted",
  "nextActions = snapshot.capabilities.filter"]);
assert(!projection.includes("badgeCount"), "a large inbox must never select a workspace");
required(home, ["[.delivery, .attention, .workspaces]", "case .attention:", "case .workspaces:",
  "ProHomeFocus_WhatsNext", "selectedID: store.selectedCapabilityID",
  "phoneFocus.primary?.routeTag == driverRoute", "activate(item.routeTag)",
  "driverWorkspaceRoute != nil", "activate(summary.pendingActionRoute)"]);
const section = block(home, "private var workspaceFocus:", "private func providerFocus(");
required(section, ["providerFocus(item)", "streamingState", "lockedNotice"]);
assert(!section.includes("degradedBanner"), "refresh warnings must not displace workspace actions");
const bar = block(home, "private var commandBar:", "private var avatarInitials:");
assert.match(bar, /phoneRefreshStatus\s+avatarMenu/, "keep a stable iPhone status slot");
const status = block(home, "private var phoneRefreshStatus:", "private var commandBar:");
required(status, [".frame(width: 44, height: 44)", ".opacity(snapshot.isOperationalDegraded ? 1 : 0)",
  ".allowsHitTesting(snapshot.isOperationalDegraded)", ".accessibilityHidden(!snapshot.isOperationalDegraded)",
  "PulseCommand_DegradedTitle", "PulseCommand_DegradedSubtitle", "PulseCommand_Retry",
  "guard snapshot.isOperationalDegraded, snapshot.canRetryOperationalData else { return }",
  'activate("__retryCommandData")', "if !degraded { refreshDetailsPresented = false }"]);
required(block(home, "private var attentionBand:", "private var degradedBanner:"), ["degradedBanner"]);
const intents = block(home, "private var workspaceBand:", "private func reconcileDriverHomeStore()");
required(intents, ["ForEach(intents, id: \\.routeTag)", "driverWorkspaceRoute",
  "openNextWorkspace(item)", "chevron.forward", "ProHomeFocus_OpenHint", "minHeight: 58"]);
assert(!/LazyVGrid|arrow\.up\.|selectLens\(|ProHomeFocus_SwitchHint/.test(intents),
  "each row is a direct destination in both languages");
const open = block(intents, "private func openNextWorkspace(", "private func intentRow(");
required(open, ["guard phoneFocus.nextActions.contains", "$0.id == item.id && $0.routeTag == item.routeTag",
  "item.routeTag == driverWorkspaceRoute", "driverHomeStore.boundUID == PPDeliveryCompanyService.currentAccountUID()",
  "!driverHomeStore.isCommandInFlight", "store.selectedCapabilityID = item.id", "activate(item.routeTag)"]);
required(intents, ["@ObservedObject var store: PPDriverCockpitStore", ".disabled(store.isCommandInFlight)",
  "row.modifier(DriverEntryAvailability(store: driverHomeStore))", "ProHomeFocus_RecentPending"]);
assert(open.indexOf("store.selectedCapabilityID = item.id") < open.indexOf("activate(item.routeTag)"));
assert.equal((intents.match(/activate\(/g) || []).length, 1, "one existing route callback");
assert(!/asyncAfter|Task\.sleep|onRoute\(/.test(intents), "no waiting for a hero animation or extra push");
required(dashboard, ['routeTag:@"managePharmacy"', 'adminRowWithTag:@"managePharmacy"',
  'vcClass:[PPPharmacyMedicinesViewController class]', "if (![self pp_allowsDashboardRoute:route])"]);
const dispatch = block(dashboard, "- (BOOL)pp_allowsDashboardRoute:(NSString *)route {",
  "- (void)commandCenterSurface:(PPProCommandCenterSurfaceController *)controller didActivateRoute:");
required(dispatch, ['if ([route isEqualToString:@"managePharmacy"]) return [self pp_canManagePharmacy]',
  'if ([route isEqualToString:@"driverCockpit"]) return PPDeliveryCompanyService.shared.hasDiscoveredDriverWorkspace',
  'if ([route isEqualToString:@"deliveryCompany"]) return PPDeliveryCompanyService.shared.hasDiscoveredDeliveryWorkspace',
  "[self.form formRowWithTag:route]", "row.action.formBlock(row)"]);
assert.match(dispatch, /else if \(\[route isEqualToString:@"driverCockpit"\]\) \{[^}]*PPDriverCockpitHostController/);
assert.match(dispatch, /else if \(\[route isEqualToString:@"deliveryCompany"\]\) \{[\s\S]*pp_openDeliveryCompanyDashboard/);
const selection = block(home, "private func selectLens(", "private func focusSignal(");
required(selection, ["store.workspaceLenses", "store.selectedCapabilityID = id"]);
assert(!/onRoute\(|activate\(|\.perform\(|\.retry\(|\.select\(/.test(selection),
  "the workspace picker must only change local scope");
assert(!/onUndoWorkspace|workspaceUndo|previousWorkspace|pro\.home\.undoWorkspace|ProHomeFocus_Undo/.test(source + driver));
required(source, ["ProHomeFocus_Now", "PPProNowCard", "pro.home.scope"]);
const card = block(source, "struct PPProNowCard", "// MARK: - Workspace index");
const cta = block(card, "private var action:", "var body:");
assert.match(cta, /Text\(title\)[\s\S]*HStack\(alignment: \.center,[\s\S]*Text\(subtitle\)[\s\S]*Image\(systemName: "arrow\.forward"\)/);
required(cta, ["Button(action: onOpen)", ".frame(width: 44, height: 44)", ".background(palette.accent, in: Circle())"]);
assert.match(card, /var body:[\s\S]*\baction\s+Divider\(\)[\s\S]*detail\(\)/,
  "the detail row is below the divider, outside the navigation button");
const info = block(home, "private func workspaceInfo(", "private func workspaceDetail(");
required(info, ["item.isReadOnly", "snapshot.isOperationalDegraded", "snapshot.isOperationalLoading",
  'case "fulfillment", "delivery", "deliveryCompany":', "item.actionCount > 0", "ProHomeFocus_OrdersClear",
  "ProHomeFocus_DeliveriesClear", "ProHomeFocus_PharmacyTip", "ProHomeFocus_ProductTip",
  "ProHomeFocus_ServiceTip", "ProHomeFocus_VetTip", "ProHomeFocus_AdoptionTip"]);
assert(info.indexOf("snapshot.isOperationalLoading") < info.indexOf("item.actionCount > 0"));
assert(info.indexOf("snapshot.isOperationalDegraded") < info.indexOf("item.actionCount > 0"));
assert(!info.slice(info.indexOf('case "pharmacy":')).includes("actionCount"),
  "unmeasured queues must not announce a placeholder zero");
required(personal, ["PPProNowCard", "DriverCockpit_DashboardRow_Subtitle",
  "ProHomeFocus_ActiveCount", "focusStatus", "driver.home.readiness.disclosure"]);
assert(!source.includes("PPProHomePrimaryAction("), "the full-width F action has been retired");
const account = block(home, "private var accountActivity:", "private func subscriptionRows(");
assert(account.indexOf("subscriptionRows(summary)") < account.indexOf("openNotifications()"));
assert(account.includes('$0.id != "notifications"'), "one activity row for notifications");
required(personal, ["store.lastConfirmedAt != nil", "store.uncertainCommand == nil",
  "else { return nil }", "assignedTasks.count", "ProHomeFocus_NoActive", "ProHomeFocus_Stale"]);
assert(!/store\.(perform|select|refresh|retryUncertainCommand)\(/.test(personal),
  "a disclosure must not issue a driver command");

const keys = new Set((source + driver).match(/ProHomeFocus_\w+/g));
assert(keys.size > 10);
const formats = new Map();
for (const lang of ["ar", "en"]) {
  const table = read(lang + ".lproj/Localizable.strings");
  for (const key of keys) {
    const rows = table.split("\n").filter(line => line.startsWith('"' + key + '"'));
    assert.equal(rows.length, 1, key + " missing or duplicated in " + lang);
    assert.match(rows[0], /= ".+";/);
    const markers = (rows[0].match(/%(?:[0-9]+\$)?@/g) || []).sort();
    if (formats.has(key)) assert.deepEqual(markers, formats.get(key), "Format mismatch in " + key);
    formats.set(key, markers);
  }
}
console.log("PASS Pulse hero, direct selection, guarded routes, driver controls and bilingual source contracts (" + keys.size + " keys).");
