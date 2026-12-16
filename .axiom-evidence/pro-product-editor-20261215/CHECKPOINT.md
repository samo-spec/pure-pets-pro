# AXO Checkpoint — Pure Pets Pro Product Editor

**Date:** 2026-12-15  
**Mission:** Rebuild the Pure Pets Pro iOS product editor from four supplied screenshots and add New / Used condition control.  
**Current AXO phase:** Competition complete; synthesis remains pending.  
**Status:** FOCUSED NEW / USED CONTROL REPAIR APPLIED; FULL REDESIGN REMAINS BLOCKED/UNVERIFIED.

## Current decision

The strongest static layout hypothesis is **Adaptive Progressive Product Studio** (progressive-studio):
- Product media and identity are the first visual anchor.
- New / Used is immediately below the product name and independent of stock and publication.
- A compact four-domain rail provides direct access without an exclusive wizard.
- Secondary commerce, taxonomy and visibility groups can begin as concise summaries.
- One persistent Save action remains.
- iPad uses an editing canvas with a live customer preview/summary rail.

This is a provisional selection from six static HTML concept renders, not native UI validation or certification.

## Verified AXO evidence

- Plan digest: 82f69587523cd2da773213717dc607c61af71cff474673e57b4de46a139d29b9
- Request digest: fb033f9f276758baae17c538affa021a571bb4e9decaae0d09d0e07fec59563d
- Verified phases: inspect, context, explore, art-direction, prototype, competition.
- Verified artifacts: 18.
- Candidate concepts: product-canvas, guided-steps, adaptive-preview, card-assembly, compact-sheet, progressive-studio.
- Static prototype viewport: 390×844; same content/state/scale across all six candidates.
- Additional adaptation captures: 1024×768 iPad RTL light and 390×844 RTL dark.

## Critical source contract

- Existing backend create/update callables already accept and persist condition and isNew.
- Existing consumer model normalizes Used when condition == 2 OR isNew == false.
- The focused repair now adds both fields to the Pro model and the owner-only provider inventory DTO allowlists.
- The Pro model tracks whether the DTO actually supplied condition data. Until the DTO deployment is approved, existing records with missing fields remain unselected and require an explicit New/Used choice; the editor never guesses.
- Required pair:
  - New: condition = 1, isNew = true
  - Used: condition = 2, isNew = false
- No new collection, callable, Firestore schema, rules, indexes or direct client write is required.
- The provider DTO source change is not deployed; existing-item hydration from the live callable requires an approved backend deployment.

## Implementation blockers

1. evaluateInventionPortfolio remains BLOCKED/UNVERIFIED: no source-bound Sovereign quality packet or Supreme packet; no concept is eligible because native/interaction/accessibility/motion/performance dimensions remain unverified.
2. No independent specialist/reviewer runtime is available; the six concepts and comparison were produced in sequential host-model passes.
3. Infra functions require Node 22; the active shell is Node 26.7.0 and no Node 22 installation was found in inspected standard paths. Do not switch/install runtimes silently and do not run backend tests under Node 26.
4. Xcode build/test/preview remains user-owned. No explicit current-turn authorization for an agent to build/test through the Xcode GUI was given.
5. HTML/Chrome prototypes are layout comparison only, not SwiftUI rendering, native behavior, VoiceOver, motion, performance or physical-device proof.

## Source status

- Pro HEAD: d71f70b7a706d17e9865144113ef06721f04b52c
- Infra HEAD: c9b5b028056919c1ad08f19f32acc99d302bac2e
- Umbrella HEAD: 7f739725c64981c95912fbcdd195874cd9f3568d
- Pro source changes: `PPItemEditorHeroView.swift`, `PPProviderMarketItem.h`, `PPProviderMarketItem.m`, and Arabic/English `Localizable.strings`.
- Infra source changes: `functions/providerMarketplace.js` and `functions/tests/providerInventoryIsolation.test.js` only.
- Existing unrelated dirty Pro AXO artifacts, Pods/lock/project configuration and workspace state were preserved; no reset or clean was run.
- No Admin or consumer app source changes.
- No Firebase mutation or deployment.

## Next

1. Visually inspect the product editor on SAM iPhone and exercise New/Used create, edit, Variant Studio, save and reload paths.
2. Run `providerInventoryIsolation.test.js` under Node 22; the active shell is Node 26.7.0, so the backend test remains unrun.
3. Deploy the updated provider inventory DTO only after explicit approval; no Firebase deployment was performed.
4. Continue AXO synthesis and the Sovereign quality/Supreme gates before any broader editor redesign. This focused control repair does not certify the full redesign.

## Follow-up compile correction — 2026-12-16

- Fixed PPItemEditorHeroView.swift:2244: PetAccessory.condition is AccessConditions, not Int. Variant Studio now receives .new or .used; PPProviderMarketItem.condition remains numeric 1/2.
- isNew continues to be synchronized with the selected condition.
- Swift 6.4.2 Objective-C NS_ENUM import/typecheck probe: PASS; actual PetAccessory.h + iOS Simulator SDK typecheck: PASS; targeted git diff --check: PASS.
- Full Pro build and device launch were completed 2026-12-16 after the compile correction. `zsh -lic 'ios pro'` ran the local shortcut; `xcodebuild` reported `BUILD SUCCEEDED`; `devicectl` installed `Ali-Ahmed.PurePetsPro` on SAM iPhone (UDID `00008110-00046D640EB8401E`) and launched it. `devicectl device info processes --search PurePetsPro` confirmed the app process was running (PID 7988). Build log: `/Volumes/XCodeTemp/PurePetsCLI/Logs/ios-pro-20261216-013851.log`.
- Detailed baseline, one-line patch, hashes and follow-up handoff: .axiom-evidence/pro-item-editor-access-condition-compile-fix-20261216/.

## Edit-screen crash repair — 2026-12-16

- Recovered matching crash report at 01:44:03 from SAM iPhone; EXC_BAD_ACCESS/SIGSEGV at main-thread stack guard during Swift generic metadata demangling.
- App stack identifies `PPProviderMarketItemStudioScreen.selectedWorkbenchContent`, generic `workbenchGroup<A>`, `phoneErgonomicFlow`, and `body`; root cause isolated to deeply nested SwiftUI concrete view metadata during editor construction.
- Patched `PPItemEditorHeroView.swift`: type-erased each large workbench deck, replaced generic workbench group with non-generic AnyView-backed content, and type-erased phone flow. Existing layout, four sections, accessibility identifiers, and New/Used feature retained.
- `git diff --check`: PASS.
- `ios pro`: BUILD SUCCEEDED; installed and launched on SAM iPhone. Running process confirmed PID 8084. Binary UUID A9C532D3-20BC-32AB-A8B9-85E8E053731C. Log: `/Volumes/XCodeTemp/PurePetsCLI/Logs/ios-pro-20261216-014804.log`.
- Physical tap-through of Edit and editor sections remains pending; do not mark interaction verification complete until exercised. No Firebase deployment or Admin/consumer changes.
- Full evidence: `.axiom-evidence/pro-product-editor-20261215/CRASH_FIX_20261216.md`.

## New/Used retrieval defect — production source confirmed (2026-12-16)

- Screenshot state: product identity loads, but both condition choices are unselected. This corresponds to item.hasCondition == false and isNewCondition == nil.
- Traced the complete read path: providerListInventoryV1 → PPProviderMarketplaceManager.fetchInventoryPageForUID → PPProviderMarketItem.fromDictionary → seedFormFromItem.
- Downloaded and inspected the actual deployed providerListInventoryV1 source archive from the function's configured GCF source bucket. The deployed INVENTORY_NUMBER_FIELDS omits condition, and deployed INVENTORY_BOOL_FIELDS omits isNew. The owner DTO therefore strips both fields before the Pro client receives each product.
- Verified the deployed create/update write path already persists both fields (condition and isNew). The defect is isolated to the deployed owner inventory read projection; no Firestore record migration is indicated for products already saved with both fields.
- The existing local Infra fix already adds condition to the owner numeric allowlist and isNew to the owner boolean allowlist. The public listing DTO remains unchanged and excludes both fields.
- Regression test node --test tests/providerInventoryIsolation.test.js: 4 passed, 0 failed under host Node v26.7.0. Package contract specifies Node 22; no Node 22 runtime was found, so Node 22-specific validation remains pending.
- PRODUCTION DEPLOYMENT NOT PERFORMED. The only required production change is deployment of providerListInventoryV1 from the updated Infra source, after explicit user approval. No database migration, data mutation, rules change, or broad function deployment performed.
- Evidence: .axiom-evidence/pro-provider-condition-readback-20261216/deployed-dto-inspection.txt and deployed-source-archive.sha256.
