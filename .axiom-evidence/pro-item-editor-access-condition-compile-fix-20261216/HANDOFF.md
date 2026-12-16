# Handoff — Pro Item Editor AccessConditions Compile Fix

## Target
Pure Pets Pro iOS only:
PurePetsPro/MarketSection/PPItemEditorHeroView.swift

## Current state
The compile error at line 2244 is corrected. accessoryDraft.condition now receives .new or .used, the imported cases of AccessConditions, rather than an Int.

## Preserve
- Keep the PPProviderMarketItem numeric condition values 1/2.
- Keep isNew synchronized with the selected condition.
- Keep the New/Used editor selection and explicit-selection validation.
- Do not change Admin, consumer app, DTO, Firebase callable, or backend behavior.
- Preserve all unrelated dirty files and AXO artifacts.

## Validation boundary
- Swift 6.4.2 Objective-C NS_ENUM import/typecheck probe: PASS.
- Actual PetAccessory.h + iOS Simulator SDK typecheck: PASS.
- Targeted git diff --check: PASS.
- One-line implementation-only patch and exact baseline are saved in this folder.
- Full Pro Xcode build, tests, and device verification: NOT RUN. Run only after the user invokes ios pro.

## Files
- baseline/PPItemEditorHeroView.swift
- implementation-only.patch
- source-hashes.json
- AccessConditionsEnumProbe.h
- AccessConditionsEnumProbe.swift
- swift-typecheck.txt
- ActualPetAccessoryEnumProbe.swift
- actual-header-swift-typecheck.txt
- CHECKPOINT.md
