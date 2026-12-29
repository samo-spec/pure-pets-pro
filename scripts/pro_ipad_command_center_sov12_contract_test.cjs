const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = 'PurePetsPro/AdminCore/Auth/PPProLoginSurfaceController.swift';
const source = fs.readFileSync(path, 'utf8');
function slice(s, a, b) { const i=s.indexOf(a), j=s.indexOf(b,i+1); assert(i>=0 && j>i, a); return s.slice(i,j); }
const phone = s => slice(s, 'private var phoneContent: some View {', '// MARK: iPad (Regular Width)');
// The phone now has its own approved shift layout. The iPad must keep its
// adaptive workspaces and share the same authorized action as the phone.
const brief = phone(source);
for (const token of ['commandBar', 'sectionOrder', 'homeSection(section)', 'subscriptionCard',
  '.safeAreaInset(edge: .bottom', 'pinAction', '!isAccessibilitySize', 'shiftAction']) {
  assert(brief.includes(token), 'missing phone behavior: ' + token);
}
assert(!brief.includes('padDesk('));
assert(source.includes('Image("homeHeroDog")'));
assert(source.includes('current.id == item.id, current.routeTag == item.routeTag'));
assert(source.includes('activate(item.routeTag)'));
const routing = slice(source, 'private var content: some View {', '// MARK: iPhone');
assert.match(routing, /UIDevice.current.userInterfaceIdiom == .pad/);
const pad = slice(source, 'private var padContent: some View {', 'private var subscriptionCard: some View');
for(const token of ['GeometryReader', 'providerFocus(item)', 'shiftAction', 'padHeader', 'padLensDeck', 'padAttentionDesk', 'padWorkspaceDesk', 'padDeliveryDesk', 'padSubscriptionDesk', 'isAccessibilitySize', 'selectLens(', 'activate(capability.routeTag)', 'scope.activeCapabilities', 'scope.idleCapabilities', 'showsDeliverySection', 'subscriptionCard', 'attentionBand', 'deliverySection']) assert(pad.includes(token), token);
assert(!pad.includes('.frame(width: 380)'));
assert(pad.includes('snapshot.subscriptionCard'));
assert(pad.includes('accessibilityAddTraits'));
console.log('PASS iPad routing, sections, route reuse, adaptive width, separate iPhone and iPad shift layouts');
