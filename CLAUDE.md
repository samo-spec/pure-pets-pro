# CLAUDE.md — Pure Pets Project Brain Satellite: Provider Pro iOS

This repository is the provider/professional iOS application for Pure Pets (`pure-pets-49199`).

## Brain Boot Contract
1. For cross-repository context, locate sibling `PurePetsProjects` and read `AGENTS.md` and `docs/agent/INDEX.md`.
2. `pure-pets-infra` is authoritative for backend schema, rules, Cloud Functions, and lifecycle.
3. Machine pointer: `project-brain.json`.

## Pro Architecture
- Objective-C UIKit with provider role/permission managers and biometric gates.
- Provider domains: delivery, veterinary, pharmacy, services, fulfillment, marketplace, onboarding, adoption, notifications.
- Execution policy: Connected physical device (iPhone 13 Pro Max) only. Never simulator.
- Arabic primary (RTL) / English secondary (LTR).

## Mandatory iOS build authority — Xcode only

For every iOS build, rebuild, clean build, test build, archive, signing/export, install-and-run workflow, use Apple Xcode exclusively (Xcode IDE or its official `xcodebuild` tool). Use Xcode's native project/workspace, scheme, configuration and destination. Never substitute SwiftPM CLI builds, direct `swiftc` compilation, third-party build systems, remote/cloud build services, or other build wrappers. If Xcode is unavailable or fails, stop and report the blocker; do not fall back to another build system. This rule applies to Users, Pro, Admin and all future iOS targets, all agents and delegated tasks. Android builds are unaffected.
