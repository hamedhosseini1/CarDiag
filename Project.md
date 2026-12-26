# ParsDiag — Project

ParsDiag is a Persian OBD-II diagnostics app for Android, iOS, macOS, and Windows, with a PWA/web version in `docs/`. The product name is **ParsDiag** everywhere; no former name or trace of it should remain in code, UI, docs, or assets.

## Current release

- **v1.0.0** is released for all platforms (Android, iOS, macOS, Windows) on the GitHub Releases page.
- Download sizes shown on the landing page (`docs/index.html`) must match the actual v1.0.0 release assets:
  - Android APK: 8.86 MB
  - iOS IPA: 1.22 MB
  - macOS DMG: 2.14 MB
  - macOS ZIP: 1.69 MB
  - Windows ZIP: 113.33 MB
- Minimum macOS version: **macOS 13**.

## Icons and screenshots

- App icons are unified across all platforms, including the in-app Android icon; use the same unified icon everywhere, with no old icon variants.
- Screenshots have been refreshed to the current UI and unified icon.
- Landing page screenshots use their correct display sizes, and landing download sizes match the release assets listed above. Re-check both whenever screenshots or release assets change.

## PWA / web (`docs/`)

- The PWA mobile experience is Android-like in layout and behaviour.
- Connecting is kept simple: a simple connect flow, without extra steps.
- Vercel serves the site with the root directory set to `docs/`.
- After landing/PWA changes, redeploy on Vercel manually; do not assume an automatic redeploy happened.

## Android CI

- Android CI (`.github/workflows/android.yml`) runs `:ParsDiagAndroid:assembleDebug :ParsDiagAndroid:testDebugUnitTest`, aligned with the Release workflow's android job, with retries for transient network failures.
- Root `build.gradle` lists Google's Maven Central mirror (`https://maven-central.storage-download.googleapis.com/maven2`) before `mavenCentral()` because `repo.maven.apache.org` rate-limits GitHub Actions runners with HTTP 429; `mavenCentral()` stays as fallback.
- Known debt: `lintDebug` currently fails with 19 pre-existing lint errors in app code (for example `MissingPermission`, `ExportedReceiver`, `InlinedApi`). CI does not gate on lint until those are fixed in app code; do not hide new lint issues behind this.

## Working rules

- Batch related fixes together and build/release once for the batch; do not run a new Release build for every small fix.
- Do not run the Release workflow unless a release build is explicitly requested.
- **Every change must update `Project.md` and `Agents.md`** in the repo root so both always reflect the current state, decisions, and rules.
