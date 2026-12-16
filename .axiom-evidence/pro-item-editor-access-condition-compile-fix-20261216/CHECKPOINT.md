# Checkpoint — Pro Item Editor AccessConditions Compile Fix

**Date:** 2026-12-16  
**Status:** One-line source correction applied; targeted source and enum-import checks passed. Full Pro build remains unrun.

## Cause

PPProviderMarketItem.condition is an NSInteger and correctly uses the persisted numeric pair 1 / 2. PetAccessory.condition is a typed Objective-C NS_ENUM(NSInteger, AccessConditions). The Variant Studio bridge assigned raw Swift Int literals to the typed enum property.

## Fix

In PurePetsPro/MarketSection/PPItemEditorHeroView.swift, line 2244 now maps the selected Boolean to the imported enum cases:

- New → .new (AccessConditionsNew, raw value 1)
- Used → .used (AccessConditionsUsed, raw value 2)

accessoryDraft.isNew continues to be set from the same selected value. The existing product model, save payload (condition / isNew), DTO, conversion code, Variant Studio callback, and backend contract were not changed.

## Verification

- Exact enum import probe with the installed Swift 6.4.2 compiler: PASS.
- Targeted git diff --check: PASS.
- Task-only diff: exactly one line changed.
- Full Xcode build / unit tests / device run: NOT RUN. The existing handoff requires the explicit ios pro invocation before running the Pro build workflow.
- Firebase / backend deployment: NONE.

## Preservation

- baseline/PPItemEditorHeroView.swift is the exact pre-fix file snapshot.
- implementation-only.patch contains only this one-line correction.
- source-hashes.json records baseline and current SHA-256 values.
- No reset, clean, checkout, or unrelated source changes were performed.
