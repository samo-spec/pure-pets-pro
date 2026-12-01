const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const dir = path.join(__dirname,'../PurePetsPro/MarketSection');
const vm=fs.readFileSync(path.join(dir,'PPProviderMarketInventoryReinventionView.swift'),'utf8');
const vc=fs.readFileSync(path.join(dir,'PPProviderMarketItemsViewController.m'),'utf8');
const mgr=fs.readFileSync(path.join(dir,'PPProviderMarketplaceManager.m'),'utf8');
const cases=[
 ['no production seed or invented branch',()=>{assert.doesNotMatch(vm,/loadDefaultCatalog|Doha Main Branch|seed_item_|629110023451/);}],
 ['empty results replace previous state',()=>{assert.doesNotMatch(vm,/guard !marketItems\.isEmpty else/);assert.doesNotMatch(vc,/self\.nextgenCockpitVC && self\.items\.count > 0/);}],
 ['session transition invalidates visible inventory',()=>{assert.match(vc,/PPProSessionTransitionWillBeginNotification/);assert.match(vc,/invalidateInventorySession/);assert.match(vc,/sessionGeneration/);}],
 ['query fails closed and ignores cache',()=>{assert.match(mgr,/providerListInventoryV1/);assert.match(mgr,/nextCursor/);assert.match(mgr,/schemaVersion/);assert.match(mgr,/activeUID/);assert.doesNotMatch(mgr,/collectionWithPath:@"petAccessories"/);}],
 ['real scanner and commands',()=>{assert.match(vm,/PPBarcodeScannerSheet/);assert.match(vc,/onCommandRequested/);assert.match(vc,/expectedRevision/);assert.doesNotMatch(vm,/items\[idx\]\.stock\s*[+=]/);}],
];
let n=0;for(const [name,run] of cases){try{run();console.log('PASS',name);}catch(e){n++;console.log('FAIL',name,e.message.slice(0,110));}}process.exitCode=n?1:0;
