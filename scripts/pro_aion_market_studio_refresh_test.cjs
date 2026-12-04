const fs=require('node:fs'),assert=require('node:assert/strict');
const read=p=>fs.readFileSync('PurePetsPro/'+p,'utf8');
const editor=read('MarketSection/PPItemEditorHeroView.swift'),catalog=read('MarketSection/PPProviderMarketInventoryReinventionView.swift'),scene=read('SceneDelegate.m');
const checks=[
['editor exposes measured completion',()=>assert.match(editor,/ProgressView\(value: completionProgress\)/)],
['editor jump rail identifies selection',()=>assert.match(editor,/accessibilityAddTraits\(selectedWorkbenchSection == section \? \.isSelected : \[\]\)/)],
['catalog overview uses balanced two-column grid',()=>assert.match(catalog,/GridItem\(\.flexible\(\), spacing: 8\), GridItem\(\.flexible\(\), spacing: 8\)/)],
['publishing feedback remains server-state driven',()=>{assert.match(editor,/if isSaving \{\s*savingHUDOverlay/);assert.match(editor,/guard !isSaving/)}],
['workspace curtain uses integrated branded orbit',()=>{assert.match(scene,/PPProTransitionOrbitView/);assert.match(scene,/UIAccessibilityIsReduceMotionEnabled/)}],
['privacy remains opaque',()=>{assert.match(scene,/curtain.opaque = YES/);assert.match(scene,/curtain.backgroundColor = \[UIColor ppBackground\]/)}]
];let fail=0;for(const [n,c] of checks){try{c();console.log('PASS',n)}catch(e){fail++;console.log('FAIL',n)}}console.log((checks.length-fail)+'/'+checks.length+' passed');process.exitCode=fail?1:0;
