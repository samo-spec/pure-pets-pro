# Handoff — AXO Pure Pets Pro Product Editor

## Scope
Target only **Pure Pets Pro iOS** product editor. Do not modify Admin or consumer app. Keep the existing UIKit hosting controller, Objective-C bridge, Pro marketplace manager, Firebase callable boundary and all current product workflows.

## Baseline / worktree
- Pro repo: Pure Pets Pro IOS
- Branch: firecore/phase1-provider-stock-contract-2026-12-08
- HEAD: d71f70b7a706d17e9865144113ef06721f04b52c
- Infra branch: firecore/phase1-hardening-2026-12-08
- Infra HEAD: c9b5b028056919c1ad08f19f32acc99d302bac2e
- Existing dirty Pro changes include AXO evidence/prototypes, Pods/lock/project configuration and workspace state. Preserve all of them; do not reset or clean.
- Infra was clean before this repair; its only current changes are `functions/providerMarketplace.js` and `functions/tests/providerInventoryIsolation.test.js`.
- Focused source edits have been made as listed below.

## Files changed in the focused repair (2026-12-15)
1. `PurePetsPro/MarketSection/PPItemEditorHeroView.swift` — adds a visible New/Used selector immediately below the Arabic product name, New as the create default, edit-state seeding, an unselected safe state when the live DTO omits condition fields, preview state, explicit selection validation, draft fingerprint tracking and save payload fields. Variant Studio receives the selected condition without mutating the original inventory model.
2. `PurePetsPro/MarketSection/PPProviderMarketItem.h` and `.m` — adds `condition`, `isNew` and `hasCondition`; normalizes using the consumer rule (Used wins when `condition == 2` OR `isNew == false`); tracks missing DTO fields instead of guessing; maps both fields through dictionary serialization and `PetAccessory` conversion.
3. `PurePetsPro/ar.lproj/Localizable.strings` and `en.lproj/Localizable.strings` — adds the stock-independence helper copy.
4. `Pure Pets Infra/functions/providerMarketplace.js` — adds `condition` to the owner-only numeric inventory DTO allowlist and `isNew` to its boolean allowlist. No authorization, owner scoping, pagination, audit, stock, transaction, public DTO or rules behavior changed.
5. `Pure Pets Infra/functions/tests/providerInventoryIsolation.test.js` — asserts both New and Used pairs are preserved in the owner DTO and remain excluded from the public DTO.
6. `PPProviderMarketplaceManager.m` was not changed: its existing create/update path forwards the editor field dictionary unchanged, so both values already reach the supported callables.

## Existing contract
- `providerCreateMarketItem` and `providerUpdateMarketItem` already accept and persist `condition` and `isNew`; the Pro editor now sends both.
- `providerListInventoryV1` returns `providerInventoryDTO`; local source now includes both fields in the owner-only projection, but the deployed function has not been updated. Until deployment, existing Pro edit records with missing DTO fields remain unselected; save and Variant Studio require an explicit choice rather than guessing.
- Consumer `PetAccessory.m` uses Used when `condition == 2` OR `isNew == false`; the Pro model mirrors this exactly.
- New: `condition=1`, `isNew=true`. Used: `condition=2`, `isNew=false`.
- New/Used remains independent of quantity/noStock and `showInAppMarket`.
- Existing five-image limit, cover ordering, pricing/discounts, wholesale price, quantity, SKU, barcode, taxonomy, variants, visibility and save callbacks are unchanged.

## Design direction
Provisional **Adaptive Progressive Product Studio**. See:
- art-direction.json
- comparative-review.json
- prototype-index.json
- prototypes/progressive.png
- prototypes/progressive-ipad.png
- prototypes/progressive-dark.png

Six concept captures are in prototypes/; all six use the same 390×844 Arabic RTL light viewport and first-stage product state. These are static HTML renders, not native app screenshots.

## Required quality constraints
- Product-first hierarchy, one reading path, one Save action.
- Condition immediately after identity; 44pt minimum target; selected state not color-only.
- Keep condition separate from stock and visibility.
- Correct raw species icon identifiers such as cat_icon and falcon_icon to actual symbols/fallbacks.
- Phone: single-column, direct four-domain stage rail, progressive secondary summaries, sticky Save.
- iPad: editing column plus customer preview rail.
- Use existing PPDesignTokens and Beiruti fonts only.
- RTL/LTR and mixed-script numeric fields; Dynamic Type/AX5; VoiceOver; keyboard/IME; Reduce Motion.
- Preserve stable IDs for media/species/variants and async upload ordering.
- Loading, empty, error, retry, saving, success and duplicate-submit protection.

## Verification boundaries
- `git diff --check` passed in both Pro and Infra.
- `node --check` passed for the Infra source and regression test under Node 26.7.0 (syntax parse only; no test execution).
- `plutil -lint` passed for Arabic and English Pro localization files.
- The Infra regression test was not run because the functions package requires Node 22 and the active shell is Node 26.7.0.
- `ios pro` was invoked 2026-12-16. Full physical-device build succeeded; app installed and launched on SAM iPhone. `devicectl device info processes --search PurePetsPro` confirmed a running process (PID 7988). Bundle ID: `Ali-Ahmed.PurePetsPro`. Build log: `/Volumes/XCodeTemp/PurePetsCLI/Logs/ios-pro-20261216-013851.log`. No Xcode GUI was opened.
- No Firebase deployment, production mutation, Firestore rules/index change or schema migration.
- The owner DTO source change must be deployed with explicit approval before existing-item condition values can hydrate from the live `providerListInventoryV1` response.
- AXO OMEGA portfolio remains BLOCKED/UNVERIFIED for the broader editor redesign; this focused control repair is not native UI certification.

## Resume point
The focused New/Used control repair is in source and the latest PurePetsPro build is installed and running on SAM iPhone. Next safe steps: (1) deploy the additive provider DTO change only after explicit approval, (2) run `providerInventoryIsolation.test.js` under Node 22, and (3) visually inspect the editor on-device and exercise New/Used save + reload. For the broader redesign, resume AXO at **synthesis** using plan digest `82f69587523cd2da773213717dc607c61af71cff474673e57b4de46a139d29b9`; do not claim the full design gate is complete.

## Follow-up compile correction — 2026-12-16

- Fixed PPItemEditorHeroView.swift:2244: PetAccessory.condition is AccessConditions, not Int. Variant Studio now receives .new or .used; PPProviderMarketItem.condition remains numeric 1/2.
- isNew continues to be synchronized with the selected condition.
- Swift 6.4.2 Objective-C NS_ENUM import/typecheck probe: PASS; actual PetAccessory.h + iOS Simulator SDK typecheck: PASS; targeted git diff --check: PASS.
- Full Pro physical-device build, install and launch completed on 2026-12-16 after the compile correction. App process was confirmed running; visual inspection and editor-flow interaction testing are still pending.
- Detailed baseline, one-line patch, hashes and follow-up handoff: .axiom-evidence/pro-item-editor-access-condition-compile-fix-20261216/.

## Edit-screen crash repair — 2026-12-16

- Matching iPhone crash report recovered: `PurePetsPro-2026-12-16-014403.ips`. Main-thread stack-guard SIGSEGV occurs during Swift generic metadata demangling; app frames point to the generic SwiftUI workbench construction in `PPProviderMarketItemStudioScreen`.
- Repaired the excessive generic view graph in `PPItemEditorHeroView.swift` with AnyView boundaries for the phone flow, selected section and individual workbench decks; `workbenchGroup` is now non-generic. Preserved current UI and New/Used work.
- Static diff check passed. Full `ios pro` build succeeded; app installed and launched on SAM iPhone; process confirmed running (PID 8084). Build log: `/Volumes/XCodeTemp/PurePetsCLI/Logs/ios-pro-20261216-014804.log`.
- **Resume:** tap Edit on the installed device build. Confirm the editor opens; then test Listing, Commerce, Category, Publish, New/Used, save and reopen. If it crashes, collect the next .ips report before further edits. The UI interaction is not yet physically verified.
- Detailed diagnosis and validation: `.axiom-evidence/pro-product-editor-20261215/CRASH_FIX_20261216.md`.

## New/Used retrieval defect — confirmed root cause (2026-12-16)

- The item itself is retrieved. The New/Used values are missing from the response.
- Actual deployed providerListInventoryV1 source was downloaded from its GCF source archive and inspected. Its owner DTO omits both condition and isNew; this exactly explains the blank New/Used controls on reopening.
- The deployed create/update callable already writes both values. The Pro parser and edit seeding already restore them when present. No Pro UI patch is needed for this defect.
- The existing local Infra patch adds both fields to the owner-only DTO allowlists and the regression test asserts New and Used pairs while ensuring public DTO exclusion. Test result: 4/4 pass under Node v26.7.0; Node 22 runtime-specific validation remains pending because Node 22 is not installed on the host.
- Next action: after explicit user approval, deploy only providerListInventoryV1 from Pure Pets Infra. Do not deploy the whole functions codebase, do not change Firestore data, and do not alter the public listing DTO.
- After deployment: force-refresh Pro inventory, reopen the same saved product, verify New/Used restores correctly for both states, then change condition and repeat save → reload. Capture the callable response and editor screenshot as verification.
- Evidence: .axiom-evidence/pro-provider-condition-readback-20261216/.
