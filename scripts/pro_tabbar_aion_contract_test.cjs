const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const sourcePath = path.resolve(__dirname, '../PurePetsPro/Main Controllers/PPProRootTabBarController.swift');
const s = fs.readFileSync(sourcePath, 'utf8');

assert.match(s, /private enum PPProDockArt: Int, CaseIterable/);
assert.match(s, /private final class PPProCustomDockView: UIView/);
assert.match(s, /private final class PPProDockItemControl: UIControl/);
for (const [lane, symbol] of [
  ['pulse', 'waveform.path.ecg'],
  ['menu', 'square.grid.2x2'],
  ['inbox', 'bell'],
  ['more', 'ellipsis'],
]) {
  assert.ok(s.includes('case .' + lane + ': return "' + symbol + '"'));
}
assert.match(s, /viewControllers = \[dashNav, menuNav, notifNavInstance, moreNavInstance\]/);
for (const [name, id] of [['dashNav', 0], ['menuNav', 1], ['notifNavInstance', 2], ['moreNavInstance', 3]]) {
  assert.ok(s.includes(name + '.tabBarItem.tag = ' + id));
}

// UIKit remains the navigation, stack, and visibility owner; the custom dock
// is an overlay of the native bar, so hidesBottomBarWhenPushed still applies.
assert.match(s, /UITabBarControllerDelegate/);
assert.match(s, /tabBar.addSubview\(dock\)/);
assert.match(s, /tabBar.bringSubviewToFront\(customDock\)/);
assert.match(s, /vc.hidesBottomBarWhenPushed = true/);
assert.match(s, /selectedDestinationHidesDock/);
assert.match(s, /if !selectedDestinationHidesDock/);
assert.match(s, /tabBarController\(self, shouldSelect: controllers\[index\]\)/);
assert.match(s, /selectedIndex = index/);
assert.match(s, /tabBarController\(_ tabBarController: UITabBarController, didSelect viewController: UIViewController\)/);

// The bar and dock both use the actual device safe-area boundary.
assert.match(s, /let minimumDockContentHeight = max\(48, ceil\(24 \+ scaledDockLabelFont\.pointSize \+ 6\)\)/);
assert.match(s, /desiredHeight = minimumDockContentHeight \+ safeBottom/);
assert.match(s, /y: view.bounds.height - targetHeight/);
assert.match(s, /let bottomInset = min\(bounds.height, window\?\.safeAreaInsets.bottom \?\? safeAreaInsets.bottom\)/);
assert.match(s, /let contentBottom = max\(0, bounds.height - bottomInset\)/);
assert.match(s, /let surfaceHeight = max\(44, contentBottom - 2\)/);
assert.match(s, /let surfaceY = max\(0, contentBottom - surfaceHeight - 1\)/);

// Selection, accessibility, localization, and responsive behavior.
assert.match(s, /tabBar.accessibilityElements = customDock.accessibilityControls/);
assert.match(s, /accessibilityTraits = selected \? \[\.button, \.selected\] : \.button/);
assert.match(s, /adjustsFontForContentSizeCategory = true/);
assert.match(s, /Language\.isRTL\(\)/);
assert.match(s, /semanticContentAttribute = direction/);
assert.match(s, /UIAccessibility\.isReduceMotionEnabled/);
assert.match(s, /UISelectionFeedbackGenerator\(\)\.selectionChanged\(\)/);
assert.match(s, /surfaceWidth = min\(620/);
assert.match(s, /compact = contentBottom < 44/);

// Preserve source-owned menu/more capability routing and existing badges.
assert.match(s, /surface\.makeMenuMapViewController/);
assert.match(s, /surface\.makeMoreViewController/);
assert.match(s, /self\.notificationBadgeCount > 99 \? "99\+"/);
assert.match(s, /self\.pulseBadgeCount > 99 \? "99\+"/);
assert.match(s, /self\.menuBadgeCount > 99 \? "99\+"/);
assert.match(s, /refreshDockBadges\(\)/);
assert.match(s, /updateAllTabBadges\(updates: Int, workspaces: Int, unread: Int\)/);
assert.match(s, /PPProTabTransitionAnimator/);
assert.doesNotMatch(s, /UIGraphicsImageRenderer/);

console.log('PASS custom Pro safe-area dock, four navigation stacks, badges, RTL, accessibility and motion contracts (source only)');
