/* Static presentation contracts. These do not assert a native build or device run. */
const fs = require("node:fs");
const assert = require("node:assert/strict");
const read = p => fs.readFileSync("PurePetsPro/" + p, "utf8");
const source = read("AdminCore/Auth/PPProLoginSurfaceController.swift");
const driver = read("DeliverySection/PPDeliveryDriverHomeControlSection.swift");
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
required(projection, ["ids.contains($0.id)", "$0.routeTag == route", "driver ?? choices.first",
  "$0.routeTag != first?.routeTag", "nextActions = snapshot.capabilities.filter"]);
assert(!projection.includes("badgeCount"), "a large inbox must never select a workspace");
required(home, ["[.delivery, .attention, .workspaces]", "case .attention:", "case .workspaces:",
  "ProHomeFocus_WhatsNext", "activate(item.routeTag)", "selectLens(item.id)",
  "driverWorkspaceRoute != nil", "degradedBanner.padding", "activate(summary.pendingActionRoute)"]);
const section = block(home, "private var workspaceFocus:", "private func providerFocus(");
assert(section.indexOf("providerFocus(item)") >= 0 &&
  section.indexOf("providerFocus(item)") < section.indexOf("degradedBanner"),
  "a transient warning must stay below the active workspace");
const intents = block(home, "private var workspaceBand:", "private func reconcileDriverHomeStore()");
required(intents, ["ForEach(intents)", "PPProWorkspaceLens.isDelivery(item)", "driverWorkspaceRoute",
  "activate(item.routeTag)", "selectLens(PPProWorkspaceLens.deliveryID)", "selectLens(item.id)",
  "chevron.forward", "arrow.up.left", "arrow.up.right", "minHeight: 58"]);
assert(!intents.includes("LazyVGrid"), "D uses a single list in both languages");
const selection = block(home, "private var workspaceUndo:", "private func focusSignal(");
required(selection, ["rememberPrevious: true", "rememberPrevious: false", "previousWorkspace",
  "activeUID", "store.workspaceLenses", "store.selectedCapabilityID = id"]);
assert(!/onRoute\(|activate\(|\.perform\(|\.retry\(|\.select\(/.test(selection),
  "undo must only change local scope");
required(source, ["ProHomeFocus_Now", "ProHomeFocus_UndoHint", "pro.home.undoWorkspace",
  "arrow.forward", "PPProNowCard", "pro.home.scope"]);
required(personal, ["PPProNowCard", "onUndoWorkspace", "ProHomeFocus_ActiveCount", "focusStatus"]);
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
console.log("PASS Home D selection, undo, route, command and bilingual contracts (" + keys.size + " keys).");
