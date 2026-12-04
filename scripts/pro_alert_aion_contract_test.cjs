const assert = require('node:assert/strict');
const fs = require('node:fs');
const cp = require('node:child_process');
const path = 'PurePetsPro/ThirdParty/PPStyles/PPAlertHelper.m';
const source = fs.readFileSync(path, 'utf8');
const baseline = cp.execFileSync('git', ['show', 'HEAD:' + path], { encoding: 'utf8' });
const facade = s => s.slice(s.indexOf('@implementation PPAlertHelper')).replace(/\+ \(void\)showErrorIn:\(UIViewController \*\)vc\s+title:\(NSString \*\)title\s+subtitle:\(NSString \* _Nullable\)subtitle\s+completion:\(void \(\^ _Nullable\)\(void\)\)completion \{\n    \[self showFailIn:vc title:title subtitle:subtitle completion:completion\];\n\}\n\n/, '');
const checks = [
 ['declared error completion overload implemented', () => assert.match(source,/showErrorIn:\(UIViewController \*\)vc\s+title:\(NSString \*\)title\s+subtitle:\(NSString \* _Nullable\)subtitle\s+completion:[^}]+showFailIn:vc title:title subtitle:subtitle completion:completion/)],
 ['existing public helper implementations preserved byte-for-byte', () => assert.equal(facade(source), facade(baseline))],
 ['public header unchanged', () => assert.equal(fs.readFileSync(path.replace(/m$/, 'h'), 'utf8'), cp.execFileSync('git',['show','HEAD:'+path.replace(/m$/, 'h')], {encoding:'utf8'}))],
 ['scrollable content bounded to safe area and keyboard', () => {assert.match(source,/contentLayoutGuide/);assert.match(source,/frameLayoutGuide/);assert.match(source,/safeAreaLayoutGuide\.topAnchor/);assert.match(source,/keyboardLayoutGuide\.topAnchor/);assert.match(source,/naturalHeight.priority = UILayoutPriorityDefaultLow - 1/)}],
 ['modal accessibility and scaled brand fonts', () => {assert.match(source,/accessibilityViewIsModal = YES/);assert.match(source,/UIFontMetrics/);assert.match(source,/UIAccessibilityTraitHeader/)}],
 ['single action consumption before dismissal', () => assert.match(source,/if \(self\.didConsumeAction \|\| idx < 0 \|\| idx >= self\.actionItems\.count\) return;\s*self\.didConsumeAction = YES/)],
 ['cancel and text callback contract remains intact', () => {assert.match(source,/PPAlertTrimmedText\(self\.textField\.text\)/);assert.match(source,/item\.completion\(inputText, \(item\.style != PPAlertActionStyleCancel\)\)/);assert.match(source,/if \(!self\.shouldDismissOnBackgroundTap\) return;/)}],
 ['preserve optional focus and reduced motion', () => {assert.match(source,/self\.autoFocusTextField/);assert.match(source,/UIAccessibilityIsReduceMotionEnabled\(\)/)}]
];
let failed = 0;
for (const [name, check] of checks) {try {check();console.log('PASS',name)}catch(e){failed++;console.error('FAIL',name, e.message.split('\n')[0])}}
console.log(checks.length-failed+'/'+checks.length+' passed');process.exitCode=failed?1:0;
