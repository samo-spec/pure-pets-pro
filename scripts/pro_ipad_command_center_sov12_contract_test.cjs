const assert = require('node:assert/strict');
const fs = require('node:fs');
const cp = require('node:child_process');
const path = 'PurePetsPro/AdminCore/Auth/PPProLoginSurfaceController.swift';
const source = fs.readFileSync(path, 'utf8');
const head = cp.execFileSync('git', ['show', 'HEAD:' + path], {encoding:'utf8',maxBuffer:8*1024*1024});
function slice(s, a, b) { const i=s.indexOf(a), j=s.indexOf(b,i+1); assert(i>=0 && j>i, a); return s.slice(i,j); }
const phone = s => slice(s, 'private var phoneContent: some View {', '// MARK: iPad (Regular Width)');
assert.equal(phone(source), phone(head), 'iPhone composition must be unchanged');
const routing = slice(source, 'private var content: some View {', '// MARK: iPhone');
assert.match(routing, /UIDevice.current.userInterfaceIdiom == .pad/);
const pad = slice(source, 'private var padContent: some View {', 'private var subscriptionCard: some View');
for(const token of ['GeometryReader', 'padHeader', 'padLensDeck', 'padAttentionDesk', 'padWorkspaceDesk', 'padDeliveryDesk', 'padSubscriptionDesk', 'isAccessibilitySize', 'selectLens(', 'activate(capability.routeTag)', 'scope.activeCapabilities', 'scope.idleCapabilities', 'showsDeliverySection', 'subscriptionCard', 'attentionBand', 'deliverySection']) assert(pad.includes(token), token);
assert(!pad.includes('.frame(width: 380)'));
assert(pad.includes('snapshot.subscriptionCard'));
assert(pad.includes('accessibilityAddTraits'));
console.log('PASS iPad routing, sections, route reuse, adaptive width, unchanged iPhone composition');
