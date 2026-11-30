const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const src=fs.readFileSync(path.join(__dirname,'../PurePetsPro/AdminCore/Security/PPProFirebaseAccountRuntime.m'),'utf8');
for(const seam of ['configureWithName:','authWithApp:','firestoreForApp:','functionsForApp:','storageForApp:','providerWithAuth:','getIDTokenResultForcingRefresh:YES','waitForPendingWritesWithCompletion:']) assert(src.includes(seam), 'missing named-app SDK seam '+seam);
assert(!src.includes('[FIRAuth auth]') && !src.includes('[FIRFirestore firestore]'), 'slot cannot use default identity or database');
assert(src.includes('rolloutEnabled'), 'uncertified named-app runtime stays gated');
console.log('PASS named Firebase account runtime source contracts');
const coordinator=fs.readFileSync(path.join(__dirname,'../PurePetsPro/AdminCore/Security/PPProSessionCoordinator.m'),'utf8');
const login=fs.readFileSync(path.join(__dirname,'../PurePetsPro/AdminCore/Auth/AdminLoginViewController.m'),'utf8');
assert(src.includes('PPSlotError(PPProFirebaseAccountRuntimeErrorIdentityMismatch)'), 'Runtime must emit a named identity mismatch error after successful signout');
assert(coordinator.includes('[error.domain isEqualToString:PPProFirebaseAccountRuntimeErrorDomain]') && coordinator.includes('error.code == PPProFirebaseAccountRuntimeErrorIdentityMismatch'), 'Coordinator must translate the exact runtime domain/code');
assert(coordinator.includes('PPWrapCoordinatorError(PPProSessionCoordinatorErrorIdentityMismatch, nil, error)'), 'Mismatch must retain underlying diagnostic');
assert(login.includes('[error.domain isEqualToString:PPProSessionCoordinatorErrorDomain] && error.code == PPProSessionCoordinatorErrorIdentityMismatch'), 'Login must dispatch by domain AND code');
console.log('PASS named-slot mismatch recovery routing');

const teardown = src.slice(src.indexOf('- (void)teardownSlotAppWithCompletion:'));
assert(teardown.includes('PPProSlotCleanupQueue()'), 'Potentially blocking SDK teardown must not run on the UI thread');
assert(teardown.indexOf('[db terminateWithCompletion:') < teardown.indexOf('signOutAfterFirestoreTermination();') && teardown.includes('[db clearPersistenceWithCompletion:deleteNow]'), 'Terminate and unregister even cold Firestore instances before clearing');
assert(!teardown.includes('FIRFirestoreErrorCodeFailedPrecondition'), 'Do not delete a named app with a cold Firestore instance still registered');
assert(teardown.includes('dispatch_async(dispatch_get_main_queue(), ^{'), 'Completion returns to the main state owner');
console.log('PASS explicit Firestore termination and nonblocking teardown contracts');

assert(teardown.includes('if (!db) { finish(NO, PPSlotError(2)); return; }'), 'Missing database cannot count as verified cache cleanup');
const removal = login.slice(login.indexOf('- (void)proLoginSurface:(PPProLoginSurfaceController *)controller didRequestRemoveRememberedAccount:'), login.indexOf('- (void)pp_cancelStagedTransitionIfNeededWithCompletion:'));
assert(removal.includes('isRemovingRememberedAccount = YES') && removal.includes('isRemovingRememberedAccount = NO'), 'Removal progress must clear on completion');
assert(!removal.includes('PPHUD showIndeterminateIn'), 'Account removal must use nonmodal progress');
console.log('PASS fail-closed cleanup and inline removal progress contracts');

assert(teardown.includes('terminateAndClearSlot'), 'Cleanup must explicitly stop Firestore before changing its authentication identity');
assert(teardown.includes('signOutAfterFirestoreTermination'), 'Sign-out must occur after termination and before deletion');
assert(teardown.indexOf('[db terminateWithCompletion:') < teardown.indexOf('signOutAfterFirestoreTermination();'), 'Do not send credential changes to a live Firestore client during removal');
console.log('PASS credential-safe cleanup ordering contract');

assert(teardown.includes('slotAuth.currentUser != nil'), 'Do not clear data until sign-out is verified');
assert(teardown.includes('self.invalidated = YES') && teardown.includes('self.authAttempt = nil'), 'Fence access before SDK cleanup');
