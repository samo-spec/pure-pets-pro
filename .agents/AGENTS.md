# Rules

- **Do Not Run Local Xcode Builds or Tests**: Never make a local Xcode test or local test build (e.g. using `xcodebuild` targeting local simulators or Mac). If you want to test, only test on the connected real device (iPhone 13 Pro Max), or do not run any local Xcode builds at all.

## Mandatory iOS build authority — Xcode only

For every iOS build, rebuild, clean build, test build, archive, signing/export, install-and-run workflow, use Apple Xcode exclusively (Xcode IDE or its official `xcodebuild` tool). Use Xcode's native project/workspace, scheme, configuration and destination. Never substitute SwiftPM CLI builds, direct `swiftc` compilation, third-party build systems, remote/cloud build services, or other build wrappers. If Xcode is unavailable or fails, stop and report the blocker; do not fall back to another build system. This rule applies to Users, Pro, Admin and all future iOS targets, all agents and delegated tasks. Android builds are unaffected.
