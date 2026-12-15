# Pure Pets Project Brain Satellite — Pro iOS

This repository is a core Pure Pets platform repository. These instructions make the Project Brain active when Pro is opened independently.

## Brain Boot Contract

1. For cross-repository work, locate the sibling `PurePetsProjects` checkout when available and read the umbrella bootloader, governance, affected feature-map entry and security map when applicable.
2. If unavailable, use current Pro source as local truth and do not invent backend or consumer contracts.
3. `pure-pets-infra` is authoritative for Firebase schema, authorization, lifecycle and server mutation rules.
4. Do not recursively inspect every Pure Pets repository by default.

Machine pointer: `project-brain.json`.

## Local Authority

Pro is the provider/professional iOS surface for delivery, veterinary, pharmacy, services, fulfillment, provider marketplace, onboarding, adoption and notifications.

## Invariants

- Preserve existing Objective-C/UIKit/XLForm architecture and singleton service boundaries unless explicitly changing architecture.
- Preserve role/permission, ownership and provider-scope semantics.
- Sensitive mutations remain subject to backend validation/audit; client visibility is not authorization.
- Reuse current project components/localization before adding competing systems.
- Preserve Arabic RTL and English LTR behavior.
- Do not rename backend collections or bypass callable/server state transitions.

## Security & Approval

Never ingest `.env`, Firebase/service credentials, API keys, private keys, signing material or auth tokens into project memory. Canonical/historical memory never grants current deployment, production or destructive approval.

## Execution Boundary

The umbrella execution policy governs agent-run iOS verification when local docs contain build examples. Documentation does not itself authorize execution.

## Freshness

When the umbrella brain is available, compare this repository HEAD with the recorded Pro snapshot and inspect only task-relevant changed ranges on mismatch.

## Native design owner and UX command triggers

ORION v1.0 ABSOLUTE OMEGA is the default Pro iOS visual, interaction, motion, layout and accessibility design owner. For explicit `Apex UX` / `UXDesign Apex` requests, use the APEX protocol and mandatory opening in the umbrella `docs/agent/ux-protocols/TRIGGER_ROUTING.md`, invoking `$apex` for that task only. For explicit `Orion UX` requests, invoke `$orion`. This invocation-level selection does not change the default route. Preserve existing Objective-C/UIKit service ownership, provider identity, permission checks, Firebase contracts, navigation and project-brain governance. Backend mutations still route to Mission Control V3. Do not substitute a visual mock for native runtime evidence.

## Native Build/Run Routing — User-approved CLI shortcuts

**This section is authoritative and supersedes any earlier blanket Xcode-GUI-only prohibition, but only for the six named Pure Pets Debug rebuild/install/launch workflows.** An agent may execute a build only when the user explicitly invokes one of these shortcut names in the current turn. Do not open Xcode.app or Android Studio for these actions.

- `run ios users` → `$HOME/bin/run-ios-users`
- `ios admin` → `$HOME/bin/ios-admin`
- `ios pro` → `$HOME/bin/ios-pro`
- `android pro` → `$HOME/bin/android-pro`
- `android users` → `$HOME/bin/android-users`
- `android admin` → `$HOME/bin/android-admin`

Run the matching wrapper; do not reconstruct commands manually. The shared dispatcher uses `xcodebuild` + `devicectl` for iOS and Gradle + ADB for Android. Use the matching `.agents/skills/<shortcut>/SKILL.md` for the exact project target. `--dry-run` is non-executing; `--build-only` skips install/launch.

**Authorization boundary:** This covers Debug rebuild, install, and launch only. It does not authorize XCTest/UI tests, Android tests, archives, release signing/export, publishing, backend deployment, Firebase changes, or source edits. Generic requests to fix, audit, review, verify, or finish code do not automatically trigger a build.

**Execution safety:** Use a paired physical iPhone/iPad or authorized ADB device. If the device is unavailable or a command fails, report the blocker and preserve the log; never claim a build/install/launch step succeeded without its actual success result. Run one native build at a time. Do not clean, delete DerivedData/Gradle caches, or remove build databases. Apple provisioning updates require separate authorization.

All other iOS/iPadOS targets and workflows retain the existing Xcode GUI policy unless the user explicitly changes it.
