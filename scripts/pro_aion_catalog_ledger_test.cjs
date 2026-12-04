const assert=require('node:assert/strict'), fs=require('node:fs'),cp=require('node:child_process');
const path='PurePetsPro/MarketSection/PPProviderMarketInventoryReinventionView.swift';
const s=fs.readFileSync(path,'utf8');
const checks=[
 ['compact catalog ledger',()=>{assert.match(s,/private var catalogLedger/);assert.match(s,/private var catalogFilterRail/)}],
 ['search can be cleared',()=>assert.match(s,/viewModel\.searchText = ""[\s\S]{0,200}clearSearch/)],
 ['product state visible and accessible',()=>{assert.match(s,/private func productVisibility/);assert.match(s,/private func productStockStatus/);assert.match(s,/accessibilityValue\(Text\(String\(item.stock\)\)\)/)}],
 ['empty catalog has real add action',()=>assert.match(s,/if viewModel\.items\.isEmpty[\s\S]{0,450}viewModel\.create\?\(\)/)],
 ['stock and archive operations retain server commands',()=>{for(const a of ['stock','delta','archive','publish','duplicate'])assert.ok(s.includes('viewModel.execute("'+a+'"'));assert.match(s,/viewModel.requestArchive\(\[item.id\]\)/)}],
 ['verified server state is sole source',()=>{assert.match(s,/if viewModel.status == "ready"/);assert.match(s,/guard ready, !ids.isEmpty, Set\(ids\).isSubset/)}]
];let fail=0;for(const [n,c] of checks){try{c();console.log('PASS',n)}catch(e){fail++;console.log('FAIL',n)}}console.log((checks.length-fail)+'/'+checks.length+' passed');process.exitCode=fail?1:0;
