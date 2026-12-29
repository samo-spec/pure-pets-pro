const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const sourcePath = path.resolve(__dirname, '../PurePetsPro/Main Controllers/PPProRootTabBarController.swift');
const s = fs.readFileSync(sourcePath, 'utf8');

assert.match(s, /private enum PPProDockArt: Int, CaseIterable/);
assert.match(s, /private final class PPProCustomDockView: UIView/);
assert.match(s, /private final class PPProDockItemControl: UIControl/);

for (const [lane, symbol] of [
  ['pulse', 'pawprint'],
  ['manage', 'square.stack.3d.up'],
  ['connect', 'bubble.left.and.text.bubble.right'],
  ['business', 'building.2'],
]) {
  assert.ok(s.includes('case .' + lane + ': return "' + symbol + '"'));
}
for (const symbol of ['pawprint.fill', 'square.stack.3d.up.fill', 'bubble.left.and.text.bubble.right.fill', 'building.2.fill']) {
  assert.ok(s.includes('return "' + symbol + '"'));
}

assert.match(s, /viewControllers = \[dashNav, manageNav, connectNav, businessNav\]/);
for (const [name, id] of [['dashNav', 0], ['manageNav', 1], ['connectNav', 2], ['businessNav', 3]]) {
  assert.ok(s.includes(name + '.tabBarItem.tag = ' + id));
}

// UIKit remains the only navigation/stack/visibility owner.
for (const source of [
  'UITabBarControllerDelegate',
  'tabBar.addSubview(dock)',
  'tabBar.bringSubviewToFront(customDock)',
  'vc.hidesBottomBarWhenPushed = true',
  'selectedDestinationHidesDock',
  'if !selectedDestinationHidesDock',
  'tabBarController(self, shouldSelect: controllers[index])',
  'selectedIndex = index',
  'tabBarController(_ tabBarController: UITabBarController, didSelect viewController: UIViewController)',
  'PPProTabTransitionAnimator',
  'host.pp_routeCommandCenterRoute(route, inNavigationController: nav)',
  'guard customDock == nil else { return }',
  'tabBar.accessibilityElements = customDock.accessibilityControls'
]) assert.ok(s.includes(source), 'Missing navigation contract: ' + source);

// Inset, opaque Pro surface and shared live/transition safe-area geometry.
for (const source of [
  'surface.backgroundColor = .ppSurface',
  'surface.layer.cornerRadius = 24',
  'traitCollection.accessibilityContrast == .high',
  'surface.layer.borderWidth = highContrast ? 1.5 : 1',
  'let bottomSpacer = max(10, window?.safeAreaInsets.bottom ?? safeAreaInsets.bottom)',
  'private static let rowMinimum: CGFloat = 64',
  'private let phoneHorizontalInset: CGFloat = 13',
  'private let wideHorizontalInset: CGFloat = 20',
  'private let wideRailMaximum: CGFloat = 760',
  'itemsStack.spacing = railSpacing',
  'let available = max(0, width - insets.left - insets.right)',
  'let targetFrame = expectedBottomDockFrame()',
  'let dockFrame = expectedBottomDockFrame()',
  'preferredContentHeight(forWidth: view.bounds.width)',
  'targetHeight = minimumDockContentHeight + max(10, safeBottom)'
]) assert.ok(s.includes(source), 'Missing Pro dock layout contract: ' + source);

// Selection, Beiruti typography, icon geometry and reduced motion.
for (const source of [
  'selectionPlate.layer.cornerRadius = 19',
  'UIColor.ppPrimary.withAlphaComponent(',
  'selectionPlate.layer.borderWidth = highContrast ? 1.5 : 0',
  'Styling.fontBold(16)',
  'Styling.fontMedium(16)',
  'UIFontMetrics(forTextStyle: .caption1)',
  'iconPlate.widthAnchor.constraint(equalToConstant: 25)',
  'iconView.widthAnchor.constraint(equalToConstant: 23)',
  'contentStack.spacing = 3',
  'contentStack.isUserInteractionEnabled = false',
  'badgePill.isUserInteractionEnabled = false',
  'self.alpha = self.isHighlighted ? 0.76 : 1',
  'self.isHighlighted && !UIAccessibility.isReduceMotionEnabled',
  'if animated && !UIAccessibility.isReduceMotionEnabled',
  'withDuration: 0.12'
]) assert.ok(s.includes(source), 'Missing Pro dock interaction contract: ' + source);

// Adaptation, localization direction, selection semantics and retained badges.
for (const source of [
  'accessibilityTraits = selected ? [.button, .selected] : .button',
  'Language.isRTL()',
  'scrollView.semanticContentAttribute = direction',
  'itemsStack.semanticContentAttribute = direction',
  'UIAccessibility.isReduceMotionEnabled',
  'accessibilityElements = buttons',
  'accessibilityIdentifier = "pro.rootTab.',
  'adjustsFontForContentSizeCategory = true',
  'isAccessibilityCategory',
  'let needsScrolling = itemWidth < desiredWidth',
  'scrollView.scrollRectToVisible(',
  'accessibilityLanguage = Language.currentLanguageCode()',
  'accessibilityValue = PPProDockArt(rawValue: index)?.badgeDescription(display)',
  'let counts = [self.pulseBadgeCount, self.menuBadgeCount, self.notificationBadgeCount, self.businessBadgeCount]',
  'guard count > 0 else { return nil }',
  'count > 99 ? "99+"',
  'badgePill.isHidden = true',
  'badgePill.backgroundColor = .ppTextPrimary',
  'badgeLabel.textColor = .ppSurface',
  'badgePill.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor',
  'item?.badgeColor = .clear',
  'item?.badgeValue = nil',
  'refreshDockBadges()',
  'updateAllTabBadges(updates: Int, workspaces: Int, unread: Int)'
]) assert.ok(s.includes(source), 'Missing adaptation/accessibility contract: ' + source);

assert.doesNotMatch(s, /shadowShell|layer\.shadowOpacity = 0\.16|surfaceWidth = min\(620/);
assert.doesNotMatch(s, /UIGraphicsImageRenderer/);
assert.doesNotMatch(s, /selectionSignature/);

// The root screens must never create their own backend session or navigation stack.
const roots = s.slice(s.indexOf('private struct PPProOperationsStudioView'), s.indexOf('// MARK: - In-App Legal'));
assert(!/Firestore\.firestore|FirebaseAuth|NavigationStack\(/.test(roots));
for (const token of [
  'snapshot.capabilities', 'selected.id == item.id', 'open(selected.routeTag)', 'matches(item.title',
  'selectedFilter', 'snapshot.canAccessBranches', 'canViewDeliveryMembers', 'item.isReadOnly',
  'guard hasProviderWorkspace else { return .alerts }', 'guard channels.contains(channel)',
  'snapshot.supportUnreadCount : snapshot.inboxUnreadCount', 'Channel(rawValue: $0.routeTag) == nil',
  'if compact && count > 99', 'countText(channel, compact: true)', 'accessibilityValue(Text(detail(channel)))',
  'onRoute(signal.routeTag)', 'onRoute("notificationSettings")', 'onRoute("__retryCommandData")',
  'onRoute(card.actionRoute)', 'onRoute(card.pendingActionRoute)', 'onRoute(card.additionalActionRoute)',
  'selection = expanded ? nil : entry.id', 'onLanguageChange', 'onLogout', 'openTermsOfUse()',
  'openPrivacyPolicy()', 'snapshot.isRTL ? .rightToLeft : .leftToRight'
]) assert(roots.includes(token), 'Missing provider tab contract: ' + token);
assert(s.includes('nav.topViewController is PPProSurfaceTabController'));
assert(s.includes('nav.setNavigationBarHidden(false, animated: animated)'));

const dashboard = fs.readFileSync(path.resolve(__dirname, '../PurePetsPro/AdminCore/Auth/PPProLoginSurfaceController.swift'), 'utf8');
assert.doesNotMatch(dashboard, /PPProPulseDock\s*\(/, 'Pulse must not render a second tab bar');
for (const locale of ['en', 'ar']) {
  const strings = fs.readFileSync(path.resolve(__dirname, '../PurePetsPro', locale + '.lproj', 'Localizable.strings'), 'utf8');
  const values = strings.split('\n').filter(line => line.startsWith('"pro.round.'));
  for (const key of new Set((s + dashboard).match(/"pro\.round\.[a-zA-Z.]+"(?!\w)/g))) {
    assert.equal(values.filter(line => line.startsWith(key)).length, 1, 'Missing or duplicate ' + locale + ' key ' + key);
  }
  for (const label of ['updates', 'tasks', 'unread', 'review']) {
    const key = '"pro.round.dock.' + label + '"';
    assert.ok(s.includes(key), 'Missing badge description key: ' + key);
    const matches = strings.split('\n').filter(line => line.includes(key));
    assert.equal(matches.length, 1, 'Expected a single ' + locale + ' translation for ' + key);
    assert.ok(matches[0].includes('%@'), 'Missing localized count placeholder for ' + key);
  }
}

// Fulfillment Detail coordinated fade + slide bottom dock hide/show contract.
for (const source of [
  'animateCustomDockHiddenForPushOfController:animated:alongsideTransitionCoordinator:',
  'animateCustomDockVisibleForPopOfController:animated:alongsideTransitionCoordinator:',
  'finishCustomDockTransitionForController:',
  'CGAffineTransform(translationX: 0, y: slideDistance)',
  'coordinator.animate(',
  'context.isCancelled'
]) assert.ok(s.includes(source), 'Missing custom dock fade+slide contract: ' + source);

const detailPath = path.resolve(__dirname, '../PurePetsPro/FulfillmentSection/PPFulfillmentDetailViewController.m');
const detailSource = fs.readFileSync(detailPath, 'utf8');
for (const source of [
  'self.hidesBottomBarWhenPushed = YES;',
  'animateCustomDockHiddenForPushOfController:self',
  'animateCustomDockVisibleForPopOfController:self',
  'finishCustomDockTransitionForController:self',
  'self.isMovingToParentViewController',
  'self.isMovingFromParentViewController'
]) assert.ok(detailSource.includes(source), 'Missing Fulfillment Detail dock hook: ' + source);

console.log('PASS Pro inset tab bar source contract, Pro navigation, badges, safe areas, RTL, accessibility and motion (source only)');
