const fs=require('node:fs'),assert=require('node:assert/strict');
const read=p=>fs.readFileSync('PurePetsPro/'+p,'utf8');
const login=read('AdminCore/Auth/AdminLoginViewController.m'),session=read('AdminCore/Security/PPProSessionCoordinator.m'),app=read('AppDelegate.m'),ui=read('AdminCore/Auth/PPProLoginSurfaceController.swift'),form=read('ProviderOnboarding/PPProviderApplicationStatusStudioView.swift');
const checks=[
['all auth instances receive forwarding probe without short circuit',()=>{const b=session.slice(session.indexOf('- (BOOL)canHandleAuthNotification:'),session.indexOf('- (void)setAPNSTokenForActiveAuths:'));assert.match(b,/for \(FIRAuth \*auth in/);assert.match(b,/\[auth canHandleNotification:userInfo\]/);assert.doesNotMatch(b,/canHandleNotification:userInfo\]\) return YES/)}],
['token cached and applied to selected provider',()=>{assert.match(session,/self\.cachedPhoneAPNSToken = \[deviceToken copy\]/);assert.match(session,/setAPNSToken:self\.cachedPhoneAPNSToken/)}],
['no default phone provider fallback',()=>assert.doesNotMatch(login,/activePhoneProvider\] \?: \[FIRPhoneAuthProvider provider\]/)],
['foreground auth forwarding before account filtering',()=>assert.match(app,/canHandleAuthNotification:payload\][\s\S]{0,220}PPProPushIsForSignedInAccount/)],
['native OTP sheet with autofill and cooldown',()=>{assert.match(login,/PPProOTPHostingController/);assert.match(ui,/\.textContentType\(\.oneTimeCode\)/);assert.match(ui,/resendAt\.timeIntervalSince/)}],
['country is selected, not typed',()=>{assert.doesNotMatch(form,/TextField\(l\("country"\)/);assert.match(form,/Locale\.Region\.isoRegions/)}],
['technical auth error localized',()=>assert.match(login,/code == 17054[\s\S]{0,150}ProLoginPhoneVerificationUnavailable/)]
];let f=0;for(const [n,c] of checks){try{c();console.log('PASS',n)}catch(e){f++;console.log('FAIL',n)}}console.log((checks.length-f)+'/'+checks.length+' passed');process.exitCode=f?1:0;
