const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const source = fs.readFileSync(path.join(__dirname,'../PurePetsPro/ProviderOnboarding/PPBecomePartnerStudioSheet.swift'),'utf8');
assert(source.includes('.environment(\\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)'));
assert(source.includes('.safeAreaInset(edge: .bottom, spacing: 0)'));
assert(source.includes('proxy.scrollTo("partner.step.top", anchor: .top)'));
assert(source.includes('Image(systemName: "arrow.backward")') && source.includes('return "arrow.forward"'));
assert(!source.includes('PPWrappingHStack'));
assert(source.includes('plan.localizedPriceLine()') && !source.includes('String(format: "%.0f", plan.priceAmount)'));
assert(source.includes('planRequestID == requestID'));
assert(source.includes('eligibleTypes.contains(selectedType)'));
assert(source.includes('reviewSection(.credentials)') && source.includes('attachmentStatus(crDocURL)') && source.includes('attachmentStatus(licenseDocURL)'));
assert(source.includes('reviewSection(.archetype)') && source.includes('reviewSection(.plan)') && source.includes('reviewSection(.identity)'));
assert(source.includes('Button(Language.isRTL() ? "تعديل" : "Edit")'));
assert(!source.includes('within 24 business hours'));
console.log('PASS onboarding direction, safe-area navigation, plan fidelity and review contracts');

const onboarding = file => fs.readFileSync(path.join(__dirname, '../PurePetsPro/ProviderOnboarding', file), 'utf8');
const manager = onboarding('PPProviderApplicationManager.m');
const status = onboarding('PPProviderApplicationStatusStudioView.swift');
const route = onboarding('PPProviderApplicationStatusViewController.m');
assert(route.indexOf('![eligibleTypes containsObject:@(type)]') >= 0);
assert(route.indexOf('![eligibleTypes containsObject:@(type)]') < route.indexOf('eligibleTypes = @[@(type)]'));
assert.match(route, /type != PPProviderTypeUnspecified\) \{\s*eligibleTypes = @\[@\(type\)\]/);
assert.match(status, /ForEach\(state\.applications\.filter[^\n]*changes_requested/);
assert(status.includes('onPresentApply(app.providerType)'));
assert(manager.includes('[normalized isEqualToString:kPPProviderStatusChangesRequested]) return YES'));
assert(source.includes('let selectedType: PPProviderType') && source.includes('.id(activeType.rawValue)'));
assert(!source.includes('selectedType = item.providerType'));
assert.match(source, /saveCurrentDraftLocally\(\)\s*onOpenType\(\.unspecified\)/);
assert(source.includes('draft.providerType == selectedType') && source.includes('application.providerType == selectedType'));
assert(source.includes('licenseDocURL = draft.licenseDocumentURL') && source.includes('crDocURL = draft.commercialRegistrationDocumentURL'));
assert(source.includes('selectedAreas = Set(draft.coverageAreas)') && source.includes('restoredPlanID = draft.selectedPlanId'));
assert(source.includes('$0.providerType == requestedType') && source.includes('plan.providerType == selectedType'));
assert(manager.includes('selectedPlan.providerType != draft.providerType') && manager.includes('draft.providerType != providerType'));
assert(manager.includes('draft.providerType == providerType ? draft : nil'));
assert(manager.includes('submissionGeneration == PPProSessionCoordinator.shared.sessionGeneration'));
assert(source.includes('sessionGeneration == session.sessionGeneration'));
for (const lang of ['ar', 'en']) {
  const strings = fs.readFileSync(path.join(__dirname, '../PurePetsPro', lang+'.lproj/Localizable.strings'), 'utf8');
  for (const track of ['Pharmacy', 'Vet']) {
    for (const [,field] of source.matchAll(/trackText\("(\w+)"/g)) {
      const key = 'ProApply_'+track+'_'+field;
      assert.equal(strings.split('"'+key+'" = "').length, 2, lang+' must define '+key+' once');
    }
  }
}
console.log('PASS independent Pharmacy and Vet routing, drafts, credentials, plans, corrections and localization contracts');

for (const key of ['profile_setup', 'operating_hours', 'payout_account']) {
  assert(status.includes('"' + key + '"') && manager.includes('@"' + key + '"'));
}
for (const old of ['profileCompleted','operatingHoursSet','payoutAccountLinked','firstItemAdded']) assert(!status.includes(old));
for (const item of ['profile.profileVersion', 'profile.ownerUID', '@"partnerId": profileID', '@"expectedVersion": @(version)',
                   'data[@"profileVersion"]','data[@"partnerId"]','data[@"checklistKey"]','session.sessionGeneration']) {
  assert(manager.includes(item), item);
}
assert(manager.includes('PPProviderTypeIsEnabledInProApp(type) && type != PPProviderTypeOrganization'));
for (const item of ['profile.effectiveSubscriptionStatus() == "active"', 'profile.isReadyForActivation()',
                   'state.initialDataAuthoritative', 'reconcileChange(using: latest)', 'profile.profileVersion >= version',
                   'PPProviderSubscriptionStudioView(selectedProfileID: route.id', 'PPProSessionTransitionWillBeginNotification',
                   'generation == observationGeneration', '.accessibilityReduceMotion']) assert(status.includes(item), item);
console.log('PASS profile-scoped setup, selected activity corrections and server receipt checks');

const scene = fs.readFileSync(path.join(__dirname,'../PurePetsPro/SceneDelegate.m'),'utf8');
for (const item of ['isAddressedToUID:owner requiresRecipient:YES', 'isEqual:@"partner_application"',
                    'contextID isEqual:identifier', 'detail.focusedApplicationID = identifier',
                    'detail.suppressAutoDashboardTransition = YES', 'pp_handlePartnerLifecyclePayload:pendingPartner']) {
  assert(scene.includes(item), item);
}
assert(route.includes('self.hostingController.focusedApplicationID = self.focusedApplicationID'));
assert(status.includes('$0.applicationID == identifier') && status.includes('changesRequestedCard(application)'));
console.log('PASS addressed partner applications resolve against the latest owner state');

const team = status.slice(status.indexOf('private struct PPTeamMember:'));
const billing = onboarding('PPProviderSubscriptionStudioView.swift');
assert(status.includes('PPPartnerTeamSheet(uid: boundUID)') && billing.includes('PPPartnerTeamSheet(uid: boundUID, profileID: selectedProfileID)'));
assert(!team.includes('.collection(') && !team.includes('.addSnapshotListener'));
for (const item of ['httpsCallable("partnerTeamCommand")', 'reply.contractVersion == 1',
  '"commandId": id, "expectedVersion": version', '["accept", "decline"].contains(action)',
  '["invite", "change"].contains(action)', 'member.version > change.version',
  'member.role == change.role', 'member.branchId == change.branch', 'member.memberUid == change.member',
  'role != "finance_viewer" || branchId.isEmpty', 'row.memberUid == uid',
  'row.isOwner || (team.isEmpty && locations.isEmpty)', 'PPProSessionTransitionWillBeginNotification',
  'epoch == token', 'submit(uncertain)', 'reply.nextCursor', 'reply.nextBranchCursor',
  'if let payments = summary.pending', 'currency(code: balance.currency)', 'if summary.truncated']) {
  assert(team.includes(item), item);
}
const teamRoles = ['owner','manager','inventory_staff','fulfillment_staff','finance_viewer'];
const teamActions = ['invite','accept','decline','change','suspend','remove'];
const teamKeys = new Set([...team.matchAll(/\bt\("(\w+)"\)/g)].map(m => m[1]));
for (const key of teamRoles.concat(teamActions)) {
  assert(team.includes('"'+key+'"'));
  teamKeys.add(key);
  teamKeys.add(key+'Hint');
}
for (const key of ['active','suspended','invited','removed','failed','conflict','denied','uncertain','more','moreBranches']) teamKeys.add(key);
for (const lang of ['en', 'ar']) {
  const strings = fs.readFileSync(path.join(__dirname, '../PurePetsPro', lang+'.lproj/Localizable.strings'), 'utf8');
  for (const key of teamKeys) assert.equal(strings.split('"PartnerTeam_'+key+'" = "').length, 2, lang+' '+key);
}
console.log('PASS team entry points, session isolation, callable-only roles, versions, retries, paging and bilingual labels');
