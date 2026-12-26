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
assert.match(route, /type == PPProviderTypePharmacy \|\| type == PPProviderTypeVet\) \{\s*eligibleTypes = @\[@\(type\)\]/);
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
