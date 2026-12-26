# ParsDiag — Agents

Instructions for AI agents and contributors working on ParsDiag. Read `Project.md` for current project state; keep both files updated (see the last rule).

## Naming

- The product name is **ParsDiag** everywhere. Leave no trace of any former name in code, UI, docs, file names, or assets.
- Icons are unified across all platforms, including the in-app Android icon. Do not reintroduce old icon variants.

## Release state

- **v1.0.0** is released for all platforms (Android, iOS, macOS, Windows).
- Minimum macOS version is **macOS 13**; do not raise or lower it without updating `Project.md` and `Agents.md`.
- Screenshots are refreshed to the current UI/icon. When UI or icons change, refresh screenshots too.
- Landing page (`docs/index.html`) screenshot sizes must be correct, and download sizes must match the actual release assets (currently Android 8.86 MB, iOS 1.22 MB, macOS DMG 2.14 MB, macOS ZIP 1.69 MB, Windows 113.33 MB). Verify against the GitHub Releases page, not from memory.

## PWA / landing (`docs/`)

- Keep the PWA mobile experience Android-like and the connect flow simple.
- Vercel root directory is `docs/`. After landing/PWA changes, redeploy on Vercel manually and verify the live site; do not assume auto-redeploy.

## Android CI

- Android CI runs `:ParsDiagAndroid:assembleDebug :ParsDiagAndroid:testDebugUnitTest` (aligned with the Release android job), with retries. Do not switch it back to `./gradlew build` without fixing lint first.
- Known debt: `lintDebug` fails with 19 pre-existing lint errors in app code. Report them as known debt; fixing them is an app-code change, not a CI tweak. Do not add new lint errors.
- Keep Google's Maven Central mirror (`https://maven-central.storage-download.googleapis.com/maven2`) before `mavenCentral()` in root `build.gradle`; `repo.maven.apache.org` returns HTTP 429 to GitHub Actions runners.

## Build and release rules

- Batch related fixes together and do **one build** for the batch. Do not run a new Release build for every small fix.
- Never run the Release workflow unless a release build is explicitly requested.

## Documentation rule

- **Every change updates `Project.md` and `Agents.md`** in the repo root, in the same batch of work, so both always reflect the current state, decisions, and rules.
