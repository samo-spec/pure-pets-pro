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
  ['menu', 'square.grid.2x2'],
  ['inbox', 'bell'],
  ['more', 'ellipsis.circle'],
]) {
  assert.ok(s.includes('case .' + lane + ': return "' + symbol + '"'));
}
for (const symbol of ['pawprint.fill', 'square.grid.2x2.fill', 'bell.fill', 'ellipsis.circle.fill']) {
  assert.ok(s.includes('return "' + symbol + '"'));
}

assert.match(s, /viewControllers = \[dashNav, menuNav, notifNavInstance, moreNavInstance\]/);
for (const [name, id] of [['dashNav', 0], ['menuNav', 1], ['notifNavInstance', 2], ['moreNavInstance', 3]]) {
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
  'PPProTabTransitionAnimator'
]) assert.ok(s.includes(source), 'Missing navigation contract: ' + source);

// Admin V6 full-width material plane, hairline and safe-area geometry.
for (const source of [
  'UIBlurEffect(style: .systemMaterial)',
  'let alpha: CGFloat = traitCollection.userInterfaceStyle == .dark ? 0.88 : 0.94',
  'UIAccessibility.isReduceTransparencyEnabled',
  'traitCollection.accessibilityContrast == .high',
  'UIColor.ppSurfaceBorder.withAlphaComponent(highContrast ? 1 : 0.55)',
  'let bottomSpacer = max(10, bottomInset)',
  'let rowHeight = max(48, bounds.height - bottomSpacer - 12)',
  'private let phoneHorizontalInset: CGFloat = 12',
  'private let wideHorizontalInset: CGFloat = 20',
  'private let wideRailMaximum: CGFloat = 760',
  'itemsStack.spacing = railSpacing',
  'private let railSpacing: CGFloat = 4',
  'scrollView.frame = CGRect(x: layout.originX, y: 8, width: layout.width, height: rowHeight)',
  'bounds.height - bottomSpacer - 12',
  'preferredContentHeight(forWidth: view.bounds.width) ?? 68',
  'desiredHeight = minimumDockContentHeight + max(10, safeBottom)'
]) assert.ok(s.includes(source), 'Missing Admin V6 layout contract: ' + source);

// Admin V6 selected plate, Beiruti typography, icon geometry and causal motion.
for (const source of [
  'selectionPlate.layer.cornerRadius = 15',
  'UIColor.ppPrimary.withAlphaComponent(',
  'traitCollection.userInterfaceStyle == .dark ? 0.23 : 0.10',
  'width: 20',
  'height: highContrast ? 3 : 2',
  'selectionPlate.layer.borderWidth = highContrast ? 1.5 : 0',
  'Styling.fontBold(13)',
  'Styling.fontMedium(13)',
  'UIFontMetrics(forTextStyle: .caption1)',
  'iconPlate.widthAnchor.constraint(equalToConstant: 25)',
  'iconView.widthAnchor.constraint(equalToConstant: 20)',
  'contentStack.spacing = 3',
  'withDuration: 0.32',
  'usingSpringWithDamping: 0.86',
  'self.alpha = self.isHighlighted ? 0.76 : 1',
  'CGAffineTransform(scaleX: 0.96, y: 0.96)',
  'withDuration: 0.12'
]) assert.ok(s.includes(source), 'Missing Admin V6 interaction contract: ' + source);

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
  '? 104 : 76',
  'self.notificationBadgeCount > 99 ? "99+"',
  'self.pulseBadgeCount > 99 ? "99+"',
  'self.menuBadgeCount > 99 ? "99+"',
  'refreshDockBadges()',
  'updateAllTabBadges(updates: Int, workspaces: Int, unread: Int)'
]) assert.ok(s.includes(source), 'Missing adaptation/accessibility contract: ' + source);

assert.doesNotMatch(s, /shadowShell|layer\.shadowOpacity = 0\.16|surfaceWidth = min\(620/);
assert.doesNotMatch(s, /UIGraphicsImageRenderer/);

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

console.log('PASS Admin V6 visual-pattern parity contract, Pro navigation, badges, safe areas, RTL, accessibility and motion (source only)');
