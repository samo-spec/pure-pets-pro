// Source-only guardrails. Runtime authorization and retries belong to Infra and the native test matrix.
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(__dirname, '..', 'PurePetsPro');
const read = name => fs.readFileSync(path.resolve(root, name), 'utf8');
const onboarding = name => read('ProviderOnboarding/PP' + name);
const adoption = name => read('AdminCore/AdoptSection/PP' + name + '.swift');
const gate = read('AppManager.m');
const manager = onboarding('ProviderApplicationManager.m');
const form = onboarding('OrganizationApplication.swift');
const workspace = adoption('OrganizationWorkspace');
const review = adoption('OrganizationCase');
const store = adoption('AdoptProStore');
const editor = adoption('AdoptProEditSheet');
const route = read('NotificationsSection/NotificationManager+Targets.m');
const project = read('../PurePetsPro.xcodeproj/project.pbxproj');
const contains = (source, ...terms) => {
  for (const term of terms) assert(source.includes(term), 'Missing ' + term);
};

contains(onboarding('ProviderApplicationManager.h'), 'PPProviderTypeDeliveryCompany = 5', 'PPProviderTypeOrganization = 6');
contains(manager, 'return @"organization"', 'isEqualToString:@"organization"', 'ownsActiveOrganization',
  'organizationPlanFromDictionary', 'draft.providerType == PPProviderTypeOrganization', 'canApplyForOrganization');
contains(gate, 'bootstrapFunctionsForStagedSlot', 'session.activeFunctions', '@"organization_access"',
  'session.sessionGeneration', 'workspaceAvailable', 'ownerApproved', 'recoveryOnly', 'application.review', 'listing.manage');
const intent = onboarding('ProviderApplicationStatusViewController.m');
const picker = onboarding('BecomePartnerStudioSheet.swift');
contains(gate, 'request != self.organizationRequest', 'self.organizationCompletions', 'couldApply != self.canApplyForOrganization');
contains(manager, 'addObserver:token selector:@selector(organizationAccessChanged:)', 'removeObserver:self name:@"PPProOrganizationAccessChanged"');
contains(intent, 'sessionGeneration != PPProSessionCoordinator.shared.sessionGeneration', 'organizationAccessWithCompletion:',
  'checkingOrganization = NO', 'latestState = state', 'type == PPProviderTypeOrganization ? error : nil');
assert.match(intent, /!state\.initialDataAuthoritative\) return;[\s\S]*checkingOrganization\) return;[\s\S]*state\.eligibleProviderTypes[\s\S]*initWithState:state/);
contains(picker, 'providerType: .organization', 'orgText("activity")', 'orgText("activityHint")',
  'eligibleTypes.contains($0.providerType)', 'if activeType == .organization', 'PPOrganizationApplicationView(onBack:');
const registration = read('AppDelegate.m');
contains(registration, 'notificationScopes = @[@"provider.community", @"provider.chat"]', 'ppOrganizationOnly');
assert.match(registration, /if \(organizationOnly && [^{]+\) \{\s*notificationScopes = @\[@"provider\.community", @"provider\.chat"\];[^{}]*if \(AppMgr\.hasOrganizationOnboarding\) \{\s*notificationScopes = \[notificationScopes arrayByAddingObject:@"provider\.onboarding"\];/);
contains(read('SceneDelegate.m'), 'community/organization', 'provider.onboarding', 'isEqual:expectedID');
contains(route, 'caseChat', 'provider.chat', 'provider.community', 'controller.expectedOrganizationID', 'controller.openCaseChat');
contains(adoption('AdoptProApplicationsView'), 'expectedOrganizationID == id', 'organization_operator', 'scope.check()');
console.log('PASS typed plan, scoped membership, staged authentication, V2 case and status routes');

contains(form, 'PPProviderSubscriptionStudioView', 'expectedPlanHash', 'subscriptionPlanHash', 'termsAccepted',
  'reservedApplicationID', 'refreshed.summary.orgRows("documents")', 'draft.removeExpiredEvidence()', 'uploadIntents' , 'required.allSatisfy', 'organization_logo',
  '"reserve"', '"submit"', '"activate"', '"upload_document"', 'teamReady', '2 * 1024 * 1024', 'session.check()');
const draft = form.slice(form.indexOf('private struct PPOrganizationDraft'), form.indexOf('struct PPOrganizationApplicationView'));
assert(draft.includes('completeFileProtection') && draft.includes('isExcludedFromBackup'));
assert.doesNotMatch(draft, /var (line1|phone|email|privateCity|privateAddress|contactInfo|contentBase64)\b/);
assert.doesNotMatch(form + workspace + review, /downloadURL\(|Firestore\.firestore|Storage\.storage|create_or_get|print\(|NSLog\(/);
contains(store, 'idempotencyKey', 'request["protocolVersion"] = 1', 'stableCommandID(prefix: "org-v1"',
  'prepare["organizationId"]', 'finalize["organizationId"]', 'prepare["protocolVersion"] = 1', 'finalize["protocolVersion"] = 1',
  'prior?.organizationID == draft.organizationID', 'prior?.organizationProtocol == 1', 'payload["persistToPetProfiles"] = false',
  'saveAdoptionListingDraft', 'organizationEpoch', 'pendingMedia.values.forEach', 'featureDisabled');
contains(editor, 'draft.organizationID == organization.id', 'draft.species != .all', 'confirmedFacts', 'submitLinked(true)', 'organizationCorrection');
console.log('PASS consent, protected evidence, scoped photo upload, server drafts and listing revisions');

contains(workspace, 'organization_workspace', 'communityOrganizationMemberCommand', 'organization.manage',
  'record["recoveryOnly"]', 'organizationProtocol', 'item.orgString("organizationId") == selection.id',
  'item.orgString("status") == "draft"', 'request["cursor"]', 'token == revision', 'invalidateOrganizationScope()');
contains(review, 'member.canReview', 'item.orgString("organizationId") == organizationID', 'permittedActions',
  'expectedListingVersion', 'expectedVersion', 'appointmentRevision', 'TimeZone.current.identifier', 'start_handover',
  'record_release', 'listing.manage', 'released', 'held', 'report_handover_issue', 'chatHistoryAvailable', 'readOnly',
  'adoption_case', 'chatMessageCommand', 'nextCursor', 'unreadCount', 'session.current', 'request("read", readThrough: id)');
contains(workspace, 'selection.canReview', 'pageRows(page, selection: selection, chosen: "applications")',
  'rows = first + rows.filter', 'queueStale', 'reviewReply', 'caseReference');
contains(review, 'readBoundarySupported', 'readCandidate == candidate', 'bounds(of: .named("orgChatViewport"))',
  'fields["readThrough"] = readThrough', 'record.orgString("id")', 'text == submitted', 'suspendDraft()',
  'fields["expectedThreadId"] = threadID', 'incomingThread == threadID', 'discardStaleThread(error)',
  'threadID = nil', 'prior != member', 'reviewedMembership = nil',
  'draftVersion != next.application.version', 'latestReply(review.lastReply)', 'answer.orgString("prompt")',
  'eventTitle(event)', 'escalate_hold', 'caseReference', 'homeCheckPrivacy', 'minimumNote');
assert(review.indexOf('latestReply(review.lastReply)') < review.indexOf('controls(review)'));
assert.doesNotMatch(review, /payload\["homeCheckDetails"\][^\n]*"location"|unreadCount[^\n]*request\("read"/);
assert.match(review, /needsPlace: Bool \{ needsDate && selectedAction != "request_home_check" \}/);
console.log('PASS foreground queue, protected drafts, paired replies, event titles, home-check privacy and bounded visible reads');

assert.doesNotMatch(review + workspace, /confirm_receipt|import_adopted_pet|complete_handover|createChatThread/);
console.log('PASS paged queues, versioned review, release boundary, disputes and case-only messaging');

for (const name of ['PPOrganizationWorkspace', 'PPOrganizationCase', 'PPOrganizationApplication']) {
  contains(project, name + '.swift in Sources', 'path = ' + name + '.swift;');
}
const localized = language => {
  const data = read(language + '.lproj/Localizable.strings');
  const keys = [...data.matchAll(/^"OrgAdopt_(\w+)"\s*=\s*"(.+)";$/gm)].map(row => row[1]);
  assert.equal(keys.length, new Set(keys).size, 'Duplicate organization strings in ' + language);
  return keys.sort();
};
const ar = localized('ar');
assert.deepEqual(ar, localized('en'));
const literals = [...(picker + form + workspace + review + editor + adoption('AdoptProModels')).matchAll(/orgText\("(\w+)"\)/g)];
for (const key of [...literals.map(row => row[1]), 'owner','manager','reviewer','coordinator',
  'next_submit','next_correct','next_wait','next_active','next_term','next_activate','next_restricted',
  'pickup_proposed','pickup_reschedule_requested','pickup_accepted','pickup_handover','pickup_released',
  'pickup_completed','pickup_cancelled','record_release','report_handover_issue','schedule_meet_and_greet']) {
  assert(ar.includes(key), 'Missing organization localization ' + key);
}
console.log('PASS project source entries and Arabic/English parity for ' + ar.length + ' organization strings');

const studio = form.slice(form.indexOf('struct PPOrganizationApplicationView'));
assert.doesNotMatch(studio, /\bForm\s*\{/);
contains(studio, 'PPStudioStepBar(', '.safeAreaInset(edge: .bottom', 'case 0: plans(access)',
  'case 1: profile', 'case 2: privateDetails', 'default: review', 'identity(full: true)',
  '.privacySensitive()', 'PPPartnerNativeDocumentScanner', '.fileImporter(', 'PhotosPicker(',
  '.onReceive(NotificationCenter.default.publisher(for: .ppOrgTransition))', 'returnTo(2)',
  'url.user == nil', 'url.password == nil', 'draft.hash == plan.subscriptionPlanHash');
assert.match(studio, /private func abandonSession\(\)[\s\S]*?line1 = ""\s+privateCity = ""\s+email = ""\s+phone = ""/);
assert.match(studio, /guard accepted, !required\.isEmpty[\s\S]*?await recheck\(\)[\s\S]*?guard ready, stage == 3, accepted, let selected/);
contains(form, 'providerStatus', 'organizationStatus', 'verificationStatus', 'operationalState', 'termStatus',
  'next == "correct"', 'next == "term"', 'next == "activate"', 'next == "active"', 'next == "restricted"');
const studioFormats = language => {
  const data = read(language + '.lproj/Localizable.strings');
  return Object.fromEntries([...data.matchAll(/^"OrgAdopt_(studio\w+)"\s*=\s*"(.+)";$/gm)]
    .map(([, key, value]) => [key, (value.match(/%(?:\d+\$)?[d@]/g) || []).sort()]));
};
const formats = studioFormats('en');
assert.deepEqual(formats, studioFormats('ar'));
assert.deepEqual(formats.studioStep, ['%1$d', '%2$d']);
assert.deepEqual(formats.studioEdit, ['%@']);
assert.deepEqual(formats.studioExpiry, ['%@']);
console.log('PASS organization studio stages, verification boundary, account cleanup and bilingual placeholders');

// Organization cases have their own paged server results. Never scope a general page locally.
const scoped = workspace.slice(workspace.indexOf('private struct PPOrgListingApplications: View'),
    workspace.indexOf('private struct PPOrgMemberForm: View'));
contains(workspace, 'member.canReview, listing.status != .draft', 'listing.organizationID == member.id',
    '.navigationDestination(item: $listingQueue)', 'previous.organizationID == member?.id', 'listingQueue = nil',
    'if openTeamApplications', 'await reload(id: previous.organizationID, tab: "applications")',
    'row.item["hasUnreadMessages"] as? Bool == true');
contains(scoped, 'PPOrgAccess.load(session)', 'member.canReview, member.sections.contains("listings")',
    '"listingId": listing.listingID', 'if append, let after { after.apply(to: &request) }',
    'guard page.orgString("listingId") == listing.listingID', 'orgText("listingFilterUnavailable")',
    'orgText("allApplications")', 'items.allSatisfy', '$0.orgString("listingId") == listing.listingID',
    '$0.orgString("organizationId") == member.id', 'item.orgString("status") != "draft"',
    'item.orgString("applicantUid") != session.uid', 'applications: true, after: append ? after : nil', 'token == revision',
    'expectedListingID: listing.listingID', 'if value == .background { clear() }');
assert(scoped.indexOf('guard page.orgString("listingId")') < scoped.indexOf('rows.append(contentsOf:'));
contains(review, 'next.application.listingId != expectedListingID', 'case.question', 'case.chat', 'case.select',
    'orgText("formalQuestionHint")', '"chatPurpose"', '"previousReply"', 'orgText("request_questions")');
assert.doesNotMatch(review.slice(review.indexOf('var primaryAction'), review.indexOf('private func orgDate')), /"approve"/);
console.log('PASS per-pet pagination, role gates, pre-deployment fallback and distinct formal replies and messages');

const delegate = read('AppDelegate.m');
const scene = read('SceneDelegate.m');
const inbox = read('NotificationsSection/NotificationManager.m');
contains(delegate, 'isOrganizationCasePayload:payload forUID:targetUID',
    'return @{@"notificationId": notificationID, @"targetUid": targetUID, @"scope": scope};',
    'self.notificationV2LogoutBarrierActive', 'self.pp_unclaimedOrderReference = reference');
contains(inbox, 'getDocumentWithSource:FIRFirestoreSourceServer', 'doc.metadata.isFromCache',
    'doc.metadata.hasPendingWrites', 'model.targetUserID isEqualToString:uid',
    'isOrganizationCasePayload:meta forUID:uid');
contains(scene, 'kind == PPProNotificationTargetKindAdoptionApplication',
    'isOrganizationCasePayload:payload forUID:uid', 'pp_notificationEpochIsCurrent:epoch');
contains(route, 'targetActorKey', 'targetUid', 'organizationProtocol', 'contextId', 'contextType',
    'provider.chat.message', 'provider.community.update', 'controller.expectedListingID');
contains(adoption('AdoptProApplicationsView'), 'private let routeSession = PPOrgSession()', 'let scope = self.routeSession',
    'expectedListingID == application.orgString("listingId")', 'expectedOrganizationID == id', 'organization_operator');
console.log('PASS cold-start case envelope, server inbox ownership, session, listing and operator checks');

const paging = workspace.slice(workspace.indexOf('private struct PPOrgPageCursor'),
    workspace.indexOf('private enum PPOrgDestination'));
contains(paging, 'next != after?.id', 'page["hasMore"] as? Bool == true',
    'let value = page["nextCursorTime"] as? String', 'applications && value?.isEmpty == false ? value : nil',
    'request["cursor"] = id', 'if let time { request["cursorTime"] = time }');
assert.doesNotMatch(paging, /Double\(|Float\(|Date\(/);
assert.equal((workspace.match(/@State private var cursor: PPOrgPageCursor\?/g) || []).length, 2);
assert.equal((workspace.match(/if append, let after \{ after.apply\(to: &request\) \}/g) || []).length, 2);
contains(workspace, 'applications: chosen == "applications"', 'try PPOrgPageCursor(page: page, applications: true)',
    'cursor == after && chosen == section && selection == previous');
contains(scoped, 'if !preserveTail { cursor = next }', 'if let membership, membership != member',
    'resetPage()', 'cursor == after && member == membership');
assert.match(scoped, /if let membership, membership != member \{[^}]*resetPage\(\)[^}]*\}\s+let append/);
assert.match(scoped, /private func resetPage\(\) \{[^}]*membership = nil[^}]*rows = \[\][^}]*cursor = nil/);
console.log('PASS paired opaque application cursors, ID-only fallback, role changes and page reset');
