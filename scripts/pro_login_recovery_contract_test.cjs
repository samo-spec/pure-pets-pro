const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(__dirname,'..','PurePetsPro');
const ui = fs.readFileSync(path.join(root,'AdminCore/Auth/PPProLoginSurfaceController.swift'),'utf8');
const auth = fs.readFileSync(path.join(root,'AdminCore/Auth/AdminLoginViewController.m'),'utf8');
assert(ui.includes('didChangeCountryCode') && auth.includes('didChangeCountryCode:'), 'Country selection must reach Objective-C owner immediately');
assert(ui.includes('accessibilityFocused($authenticationFocused)'), 'Partner application must move accessible focus');
assert(ui.includes('ProLoginProviderHeadline') && ui.includes('ProLoginProviderSubtitle'), 'Partner application must communicate its actual action');
assert(!ui.slice(ui.indexOf('private struct PPProIdentityGateView:'),ui.indexOf('// MARK: - PULSE COMMAND CENTER')).includes('g.circle.fill'), 'Google action must not use generic fake mark');
assert(!auth.includes('3.0 * NSEC_PER_SEC'), 'OTP resend must follow actual completion, not a fixed timer');
assert(auth.includes('verifyAction.enabled = NO'), 'Incomplete code must not dismiss OTP entry');
assert(!auth.includes('stringForKey:kPPDefaultsVerificationIDKey'), 'Do not restore an old unscoped OTP challenge');
console.log('PASS login reviewer regression contracts');

const route = ui.slice(ui.indexOf('@objc(continueRememberedAccountWithUID:)'), ui.indexOf('private struct PPProIdentityGateView:'));
assert(route.includes('model.selectedRememberedAccountUID = uid'), 'Remembered action must bind the selected UID before invoking authentication');
assert(route.includes('case "google.com":') && route.includes('proLoginSurfaceDidTapGoogle(self)'), 'Google remembered account must start Google verification');
assert(route.includes('case "apple.com":') && route.includes('proLoginSurfaceDidTapApple(self)'), 'Apple remembered account must start Apple verification');
assert(route.includes('case "phone":') && route.includes('focusLoginFormCard()'), 'Phone remembered account must reveal its number-entry step');
assert(route.includes('model.requiresTransitionRecovery') && route.includes('model.isBusy'), 'Remembered action must respect busy and recovery locks');
const rows = ui.slice(ui.indexOf('private var rememberedAccountSection:'), ui.indexOf('private var authenticationPanel:'));
assert(rows.includes('onReauthenticateAccount(uid)'), 'Non-ready account row must invoke actual reauthentication, not only select');
assert(rows.includes('ProIdentitySignInAction') && rows.includes('rememberedProviderTitle'), 'Non-ready row must have visible sign-in action and provider context');
assert(auth.includes('continueRememberedAccountWithUID:uid'), 'Fast-switch fallback must reach the same verification route');
for (const lang of ['ar','en']) {
  const strings = fs.readFileSync(path.join(root, lang+'.lproj/Localizable.strings'),'utf8');
  for (const key of ['ProIdentitySignInAction','ProIdentitySignInProviderGoogle','ProIdentitySignInProviderApple','ProIdentitySignInProviderPhone']) assert(strings.includes('"'+key+'"'), lang+' missing '+key);
}
console.log('PASS remembered account actionable reauthentication contracts');

// Remembered identity roster: shared surface, separate destructive target, adaptive actions.
assert(rows.includes('private func rememberedIdentityRow('), 'Use a dedicated roster row');
assert(rows.includes('ViewThatFits(in: .horizontal)'), 'Actions must reflow at narrow widths');
assert(rows.includes('onQuickSwitchAccount(uid)') && rows.includes('onRemoveRememberedAccount(uid)'), 'Preserve exact account callbacks');
assert(rows.includes('ProIdentityRemoveAccountAccessibility'), 'Removal must identify the specific masked account');
assert(rows.includes('palette.accentSoft') && !rows.includes('lineWidth: selected ? 2 : 1'), 'Selected state must not use a heavy perimeter');
console.log('PASS remembered identity roster source contracts');
