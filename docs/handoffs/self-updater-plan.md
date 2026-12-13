# Plan — GitHub Self-Updater & Embedded Relaunch Helper

## Intent

Add a zero-dependency, self-contained update pipeline that checks GitHub Releases for newer versions of `iStats`, downloads and cryptographically verifies the release archive, swaps the `.app` bundle via a tiny embedded Swift CLI helper (`iStatsUpdater`) after the app exits, and relaunches `iStats` cleanly — while keeping all version/manifest/policy logic pure in `iStatsCore`, respecting ADR 0002 (no main-thread blocking), ADR 0005 (non-sandboxed posture), and clarifying ADR 0006 (outbound `GET` checks contain zero telemetry).

---

## Current code

- `Package.swift` defines `iStatsCore` (pure domain), `iStats` (excluding `App/iStatsApp.swift`, `Resources`, `Assets.xcassets`), `iStatsCoreTests`, and `iStatsTests`.
- `iStats.xcodeproj/project.pbxproj` defines app target `iStats` and test target `iStatsTests` with `MARKETING_VERSION = 0.1.0`, `CURRENT_PROJECT_VERSION = 1`, `ENABLE_APP_SANDBOX = NO`, `ENABLE_HARDENED_RUNTIME = NO`, and `CODE_SIGN_IDENTITY = "-"`.
- `iStats/Resources/Info.plist` defines `CFBundleIdentifier` (`com.istats.iStats`), `CFBundleShortVersionString`, and `CFBundleVersion`.
- `iStats/UI/Settings/AboutSettingsPage.swift` already exposes `repositoryURL` (`https://github.com/cubewin07/iStats`) and reads `versionText` from `Bundle.main.infoDictionary`.
- `iStats/UI/Settings/GeneralSettingsPage.swift` hosts the `Startup` section (`Open at login`, `Show icon in the Dock`).
- `iStats/App/AppDelegate.swift` handles app launch setup and guards side effects from tests with `NSClassFromString("XCTestCase") == nil`.
- `iStats/App/LaunchAtLoginManager.swift` registers `SMAppService.mainApp`, which stays bound to the app bundle path + bundle ID across in-place bundle replacements.
- `Sources/iStatsCore/PreferencesStore.swift` stores user preferences via `Keys` + `UserDefaults`.
- **Missing:** Update ADR clarifying ADR 0006, pure version/manifest/policy/swapper types in `iStatsCore`, update preference keys, `UpdateManager` + injected protocols in `iStats/App/`, `iStatsUpdater` CLI target, Settings UI controls, and automated GitHub Release packaging workflow (`.zip` + `.sha256` + Ed25519 `.sig`).

---

## Approach

### Step 0 — ADR & Release Contract *(Gate Before Code)*

1. **Write ADR `001X-github-self-updater.md`** under `docs/architecture/adr/` (next free ADR number at implementation time):
   - Document why a custom `iStatsCore` + `UpdateManager` + embedded `iStatsUpdater` CLI helper was chosen over Sparkle 2 (zero external dependencies, full control, learning value), while keeping an `UpdateChecking` boundary so Sparkle 2 could still drop in later.
   - Clarify **ADR 0006** (`docs/architecture/adr/0006-telemetry-privacy-no-persistence.md`): update checks issue read-only `GET` requests to `api.github.com` / release asset URLs and never transmit machine specs, sensor readings, or identifiers.
   - Document the signing/distribution limitation while `CODE_SIGN_IDENTITY = "-"` (ad-hoc): Gatekeeper/quarantine behavior vs future Developer ID + Hardened Runtime + notarization.
2. **Lock the GitHub Release artifact contract:**
   - Tag format: `v<major>.<minor>.<patch>` (e.g. `v0.2.0`) matching `MARKETING_VERSION`.
   - Required release assets:
     - `iStats-vX.Y.Z.zip` created with `ditto -c -k --sequesterRsrc --keepParent iStats.app iStats-vX.Y.Z.zip` (preserves symlinks, resource forks, permissions, and bundle structure; extracts to a single top-level `iStats.app`).
     - `iStats-vX.Y.Z.zip.sha256` created with `shasum -a 256` (standard `<64-hex-chars>  <filename>` format) for download integrity.
     - `iStats-vX.Y.Z.zip.sig` (base64-encoded 64-byte Ed25519 signature over the `.zip` bytes) signed in CI with an offline private key stored in GitHub Actions Secrets and verified against the Ed25519 public key embedded in `iStats.app` for release authenticity.

---

### Step 1 — Pure Domain Logic & Swapper (`Sources/iStatsCore/`)

Keep all parsing, comparison, asset selection, policy rules, and `FileManager`-based bundle swapping in `iStatsCore` (zero `URLSession` or `AppKit` imports) so both `iStatsUpdater` and `iStatsCoreTests` can import them cleanly under `swift test --scratch-path /tmp/istats-build`:

1. **`AppVersion.swift`**:
   - `public struct AppVersion: Comparable, Hashable, Sendable, Codable`
   - Fields: `major: Int`, `minor: Int`, `patch: Int`, `prerelease: String?`, `build: Int?`.
   - `init?(parsing raw: String)`: strips optional leading `"v"`/`"V"`, trims whitespace, parses `major.minor[.patch]` (defaulting 2-part `"1.2"` patch to `0`), splits `-prerelease` and `+buildmeta`, rejects non-numeric/empty components.
   - `Comparable`: compares `(major, minor, patch)` numerically; a release with `prerelease != nil` sorts **before** the same `(major, minor, patch)` with `prerelease == nil` (SemVer precedence). Optional `build` breaks ties only when `major/minor/patch/prerelease` are equal.
2. **`ReleaseManifest.swift`**:
   - `Codable`, `Sendable` DTOs for GitHub’s `/repos/cubewin07/iStats/releases/latest` response:
     - `GitHubRelease`: `tagName` (`tag_name`), `name`, `body` (release notes), `htmlURL` (`html_url`), `isDraft` (`draft`), `isPrerelease` (`prerelease`), `publishedAt` (`published_at`), `assets`.
     - `GitHubReleaseAsset`: `name`, `browserDownloadURL` (`browser_download_url`), `size`.
   - `ReleaseSelection`: pure helper that validates `!isDraft && !isPrerelease`, parses `AppVersion` from `tagName`, locates the `.zip` archive asset, matching `.sha256` asset, and matching `.sig` asset, and rejects manifests missing any required asset.
   - `SHA256ChecksumParser`: parses standard `shasum -a 256` output (`<hex>  <filename>` or bare `<64-hex>`) and validates normalized lowercase 64-char hex.
   - `UpdateSignatureParser`: decodes base64-encoded 64-byte Ed25519 signature files (trimming whitespace/newlines) and rejects invalid lengths.
3. **`UpdateCheckPolicy.swift`**:
   - Pure evaluation function `evaluateUpdate(current: AppVersion, release: GitHubRelease, skippedVersion: String?, includeSkipped: Bool) -> UpdateEvaluation` (`.upToDate`, `.available(AvailableUpdate)`, `.skipped(AppVersion)`, `.invalidRelease(reason:)`).
   - Pure OS compatibility check `isOSVersionSupported(minimumSystemVersion: String, current: OperatingSystemVersion) -> Bool` for validating `LSMinimumSystemVersion` before install.
   - Pure throttle helper `shouldPerformAutomaticCheck(isEnabled: Bool, now: Date, lastCheckDate: Date?, minimumInterval: TimeInterval = 86_400) -> Bool` (24-hour default to stay well under GitHub's 60 req/hr unauthenticated IP limit).
4. **`BundleSwapper.swift`** (Foundation-only `FileManager` abstraction, shared by `iStatsUpdater` and `iStatsCoreTests`):
   - Validates `stagedApp` exists and `targetApp.deletingLastPathComponent()` is writable.
   - Moves existing `targetApp` to a same-parent backup path (`.iStats.app.backup-<UUID>` so APFS rename is instant/atomic).
   - Moves `stagedApp` → `targetApp`.
   - On failure (including cross-volume move errors): rolls back `backup` → `targetApp` before throwing so the user is never left without an installed app.
   - On success: moves `backup` to Trash via `FileManager.default.trashItem` (falling back to `removeItem` if Trash fails).

---

### Step 2 — Preferences Persistence (`Sources/iStatsCore/PreferencesStore.swift`)

Add keys and `@Published` properties to `PreferencesStore`:
- `Keys.automaticallyChecksForUpdates` (`Bool`, default `true` or `false` — decide in ADR; `true` with 24 h throttle + `ETag` is standard, or `false` if strictly opt-in under ADR 0006)
- `Keys.lastUpdateCheckDate` (`Date?`)
- `Keys.lastUpdateETag` (`String?`)
- `Keys.skippedUpdateVersion` (`String?`)

Update `resetToDefaults()` to reset update preferences cleanly while leaving `lastUpdateETag` / `lastUpdateCheckDate` safe to clear.

---

### Step 3 — Embedded Helper Target (`iStatsUpdater/`)

Create a **top-level** `iStatsUpdater/` directory (outside `iStats/` so `Package.swift` does not try to compile a second entry point into the `iStats` SPM library target):

1. **`iStatsUpdater/UpdaterMain.swift`** (`@main`, macOS 13+, Swift 6.0, imports `iStatsCore`):
   - Logs with `Logger(subsystem: "com.istats.updater", category: "Install")`.
   - Parses CLI arguments: `--pid <pid>`, `--target <targetAppPath>`, `--staged <stagedAppPath>`, optional `--cleanup <stagingDirPath>`.
   - Waits for `parentPID` to exit (`kill(pid, 0) != 0 && errno == ESRCH`) with a bounded 15 s timeout (`Task.sleep(for: .milliseconds(100))`), aborting safely if the app never quits.
   - Calls `BundleSwapper.swap(stagedApp:into:)` from `iStatsCore`.
   - Relaunches the updated app via `NSWorkspace.shared.openApplication(at: targetURL, configuration: config)` (`createsNewApplicationInstance = true`).
   - Cleans up the temporary staging folder (any leftover staging copy of `iStatsUpdater` itself is also pruned on next app launch).
2. **Xcode Project Wiring (`iStats.xcodeproj/project.pbxproj`)**:
   - Add new macOS Command Line Tool target `iStatsUpdater` (deployment target 13.0, Swift 6.0) linked against `iStatsCore`.
   - On `iStats` target:
     - Add `iStatsUpdater` under **Target Dependencies**.
     - Add a **Copy Files** build phase: Destination = `Executables` (`Contents/MacOS`), check **Code Sign On Copy**, add `iStatsUpdater`.

---

### Step 4 — App Coordinator (`iStats/App/UpdateManager.swift`)

Design around small protocols so `iStatsTests` can exercise the entire state machine without hitting GitHub or quitting the test runner:

- **Protocols:**
  - `ReleaseFeedFetching`: performs `GET https://api.github.com/repos/cubewin07/iStats/releases/latest` with `Accept: application/vnd.github+json` and (on automatic background checks, or when a cached release is available) `If-None-Match: <etag>`. On `200`, decodes and caches the release + `ETag`. On `304 Not Modified` (counts 0 toward rate limit), re-evaluates the cached release against the current app version—never blindly returning `.upToDate` if a newer version was already discovered and not yet installed. Manual checks bypass `If-None-Match` if no cached release exists.
  - `ArchiveDownloading`: downloads `.zip`, `.sha256`, and `.sig` with progress callbacks off the main thread.
  - `UpdateVerifyingAndStaging`:
    1. Verifies downloaded `.zip` byte size matches `GitHubReleaseAsset.size`.
    2. Computes `CryptoKit.SHA256.hash` of downloaded `.zip` and compares against parsed `.sha256` file.
    3. Verifies `.sig` against the `.zip` bytes using `CryptoKit.Curve25519.Signing.PublicKey` embedded in `iStats.app` (authenticity check; rejects tampered releases even if GitHub release assets are modified).
    4. Unzips via `/usr/bin/ditto -x -k <zip> <stagingDir>`.
    5. Locates extracted `iStats.app`, reads its `Info.plist`, verifies `CFBundleIdentifier == "com.istats.iStats"`, verifies `CFBundleShortVersionString` matches the expected update version, checks `LSMinimumSystemVersion` against `ProcessInfo.processInfo.operatingSystemVersion` via `UpdateCheckPolicy.isOSVersionSupported`, and runs `/usr/bin/codesign --verify --deep --strict <stagedApp>` (plus Team ID / signing check once Developer ID signing is configured; configurable/bypassable only in explicit `#if DEBUG` ad-hoc builds if documented).
  - `UpdateInstalling`: checks `FileManager.default.isWritableFile(atPath: targetParent)` **before** quitting (if false, sets `.needsManualInstall(stagedURL: URL)` so UI can show `"Reveal in Finder"`). Otherwise copies `Bundle.main.url(forAuxiliaryExecutable: "iStatsUpdater")` into `<stagingDir>/iStatsUpdater` so the helper does not execute from inside the `.app` bundle being replaced, spawns that staged copy detached with `standardInput/Output/Error = FileHandle.nullDevice` (never calling `waitUntilExit()`), and triggers `NSApp.terminate(nil)`.
- **Single State Machine (`@MainActor ObservableObject`):**
  - `@Published private(set) var state: UpdateState`:
    `.idle`, `.checking`, `.upToDate(checkedAt: Date)`, `.available(AvailableUpdate)`, `.downloading(progress: Double)`, `.verifying`, `.readyToInstall(AvailableUpdate, stagedAppURL: URL)`, `.needsManualInstall(stagedAppURL: URL)`, `.failed(message: String)`.
  - Prune stale temporary staging directories on startup.

---

### Step 5 — Settings UI & Launch Integration

1. **`iStats/UI/Settings/AboutSettingsPage.swift`**:
   - Add an **Updates** section below the app header (or inside Support):
     - Status label driven by `UpdateManager.state` (`"Up to date"`, `"Version X.Y.Z is available"`, progress bar during download, inline error with retry).
     - `"Check for Updates…"` button, `"Download & Install"` / `"Install & Relaunch"` button, `"Skip This Version"` / `"View Release Notes"` sheet or disclosure.
     - If `.needsManualInstall(stagedAppURL)`: `"Reveal in Finder"` button (`NSWorkspace.shared.activateFileViewerSelecting([stagedAppURL])`) explaining the app folder requires admin approval.
2. **`iStats/UI/Settings/GeneralSettingsPage.swift`**:
   - Add `Toggle("Check for updates automatically", isOn: $store.automaticallyChecksForUpdates)` inside the `Startup` section.
3. **`iStats/App/AppDelegate.swift`**:
   - In `applicationDidFinishLaunching`, if `NSClassFromString("XCTestCase") == nil`, call `UpdateManager.shared.checkForUpdatesInBackgroundIfDue()` (which checks `UpdateCheckPolicy.shouldPerformAutomaticCheck` before making any network call).

---

### Step 6 — Release Packaging Script & GitHub Actions Workflow

Automate the Step 0 Release Contract so every tagged release produces identical, verified assets:

1. **`scripts/package-release.sh`** (runnable locally and in CI):
   - Takes a version tag (`vX.Y.Z`) and path to the built Release `iStats.app`.
   - Verifies `iStats.app/Contents/MacOS/iStatsUpdater` exists and `CFBundleShortVersionString` matches the tag.
   - Archives with `ditto -c -k --sequesterRsrc --keepParent iStats.app dist/iStats-vX.Y.Z.zip`.
   - Generates `dist/iStats-vX.Y.Z.zip.sha256` via `shasum -a 256`.
   - Signs `dist/iStats-vX.Y.Z.zip` with Ed25519 (using a small Swift/CryptoKit signing script reading the private key from `UPDATE_SIGNING_PRIVATE_KEY`) to emit `dist/iStats-vX.Y.Z.zip.sig`.
2. **`.github/workflows/release.yml`**:
   - Triggered on tag push `v*` (and manual `workflow_dispatch` for dry runs).
   - Runs on `macos-15`: runs `swift test --scratch-path /tmp/istats-build`, builds Release `iStats.app` via `xcodebuild`, runs `scripts/package-release.sh`, and creates/publishes the GitHub Release with `iStats-vX.Y.Z.zip`, `.sha256`, and `.sig` attached (plus Developer ID signing & `notarytool` notarization hooks once a Developer ID certificate is added to secrets).

---

## Files

| Path | Create / Edit | Why |
|------|---------------|-----|
| `docs/architecture/adr/001X-github-self-updater.md` | Create | Document architecture, helper design, signing posture, and ADR 0006 clarification |
| `Sources/iStatsCore/AppVersion.swift` | Create | Pure SemVer parsing & comparison |
| `Sources/iStatsCore/ReleaseManifest.swift` | Create | GitHub Release JSON DTOs, asset selector (`.zip`/`.sha256`/`.sig`), checksum & signature parsers |
| `Sources/iStatsCore/UpdateCheckPolicy.swift` | Create | Check throttling, skipped-version, OS compatibility & availability evaluation |
| `Sources/iStatsCore/BundleSwapper.swift` | Create | Atomic bundle swap with backup/rollback and Trash cleanup (shared by helper & tests) |
| `Sources/iStatsCore/PreferencesStore.swift` | Edit | Persist auto-check toggle, last check date, ETag, skipped version |
| `iStatsUpdater/UpdaterMain.swift` | Create | Helper CLI entry point: wait PID → `BundleSwapper` → `NSWorkspace` relaunch |
| `iStats/App/UpdateManager.swift` | Create | `@MainActor` state machine + `URLSession`/SHA-256 + Ed25519 verification/helper protocols |
| `iStats/App/AppDelegate.swift` | Edit | Launch-time background update check (guarded from `XCTestCase`) |
| `iStats/UI/Settings/AboutSettingsPage.swift` | Edit | Manual check, download progress, release notes, install & relaunch UI |
| `iStats/UI/Settings/GeneralSettingsPage.swift` | Edit | Automatic update check toggle under `Startup` |
| `iStats.xcodeproj/project.pbxproj` | Edit | Add `iStatsUpdater` target (linked to `iStatsCore`), dependency, Copy Files phase, new Swift files |
| `scripts/package-release.sh` | Create | Local & CI packaging script (`ditto --sequesterRsrc`, `.sha256`, Ed25519 `.sig`) |
| `.github/workflows/release.yml` | Create | Tag-triggered (`v*`) macOS release build, packaging, signing, and GitHub Release upload |
| `Tests/iStatsCoreTests/AppVersionTests.swift` | Create | SemVer parsing, `"v"` prefix, pre-release precedence, edge cases |
| `Tests/iStatsCoreTests/ReleaseManifestTests.swift` | Create | JSON decoding, draft/prerelease rejection, `.zip` + `.sha256` + `.sig` matching |
| `Tests/iStatsCoreTests/UpdateCheckPolicyTests.swift` | Create | 24 h throttle, skipped version, `LSMinimumSystemVersion`, up-to-date vs available cases |
| `Tests/iStatsCoreTests/BundleSwapperTests.swift` | Create | Atomic swap, rollback on failure, Trash cleanup in temp directory |
| `Tests/iStatsTests/UpdateManagerTests.swift` | Create | State machine transitions with mock feed, `304` with cached release, bad SHA-256 / Ed25519 sig, incompatible macOS, non-writable target |

---

## Tests

1. **Core pure & swapper tests (no network, no AppKit):**
   - `swift test --scratch-path /tmp/istats-build --filter AppVersionTests`
   - `swift test --scratch-path /tmp/istats-build --filter ReleaseManifestTests`
   - `swift test --scratch-path /tmp/istats-build --filter UpdateCheckPolicyTests`
   - `swift test --scratch-path /tmp/istats-build --filter BundleSwapperTests`
   - Assert `"0.10.0" > "0.2.0"`, `"1.0.0-beta.1" < "1.0.0"`, `"v0.2.0"` normalization, invalid tags returning `nil`, missing `.sha256` or `.sig` asset rejection, `LSMinimumSystemVersion` gating, `shouldPerformAutomaticCheck` boundaries, and `BundleSwapper` rollback on failed move.
2. **App state-machine tests:**
   - `swift test --scratch-path /tmp/istats-build --filter UpdateManagerTests`
   - `xcodebuild test -scheme iStatsApp -destination 'platform=macOS'`
   - Assert `304 Not Modified` re-evaluates cached release (never falsely marking a pending update as up to date), checksum or Ed25519 signature mismatch aborts before unzipping, incompatible `LSMinimumSystemVersion` aborts before swapping, and non-writable target enters `.needsManualInstall` instead of spawning helper.
3. **End-to-end helper verification (safe local dry run):**
   - Build `iStats.app` via `xcodebuild -scheme iStats -configuration Debug build`.
   - Copy `iStats.app` to `/tmp/Target/iStats.app` and `/tmp/Staged/iStats.app` (with bumped `CFBundleShortVersionString` in `Info.plist`).
   - Copy `/tmp/Target/iStats.app/Contents/MacOS/iStatsUpdater` to `/tmp/Staged/iStatsUpdater`, run a dummy process (`sleep 2 &`), and invoke `/tmp/Staged/iStatsUpdater --pid <pid> --target /tmp/Target/iStats.app --staged /tmp/Staged/iStats.app`.
   - Confirm `log stream --predicate 'subsystem == "com.istats.updater"'` logs success and the updated `/tmp/Target/iStats.app` launches.

---

## Risks

- **GitHub API rate limit (60 req/hr unauthenticated):** Mitigated via `If-None-Match` (`ETag` → `304` is free) and 24-hour automatic check throttling.
- **Ad-hoc signing (`CODE_SIGN_IDENTITY = "-"`):** Until distributed with a Developer ID certificate + Hardened Runtime + notarization, downloaded zips from GitHub may carry `com.apple.quarantine` if opened externally, and `codesign` identity checks must account for ad-hoc signatures during local dev vs strict Team ID checks in release builds.
- **Root-owned `/Applications/iStats.app`:** An unprivileged helper cannot overwrite a root-owned bundle; mitigated by checking `isWritableFile` before quitting and falling back to `"Reveal in Finder"`.
- **Ed25519 signing key management:** The private key must stay exclusively in GitHub Actions Secrets (`UPDATE_SIGNING_PRIVATE_KEY`) and never be committed to the repo; losing the private key requires shipping a manual update with a new embedded public key.
- **Cross-volume staging moves:** If `NSTemporaryDirectory()` and `targetApp` are on different volumes, `FileManager.moveItem` performs a copy-and-delete rather than an instant APFS rename; `BundleSwapper` rolls back `backup` → `targetApp` if the move fails mid-copy.
- **SwiftPM vs Xcode target split:** Keeping `iStatsUpdater/UpdaterMain.swift` outside `iStats/` prevents `Package.swift` from compiling a second `@main` into the `iStats` library target, while placing `BundleSwapper.swift` in `Sources/iStatsCore/` keeps it directly testable via `swift test`.

---

## Out of scope

- Differential/binary delta updates (full `.zip` download is sufficient given the small app size).
- Privileged root helper / `AuthorizationExecuteWithPrivileges` for `/Applications` (conflicts with ADR 0004/0005 least-privilege posture).
- Sparkle 2 integration or `appcast.xml` generation (keep `UpdateManager` protocol-based so Sparkle remains an easy future swap if ever needed).
- Pre-release / beta update channel selector UI (can be added later once stable releases are shipping).

---

## Critical Files for Implementation

- [`Sources/iStatsCore/PreferencesStore.swift`](../../Sources/iStatsCore/PreferencesStore.swift) — Add persisted update preferences (`automaticallyChecksForUpdates`, `lastUpdateCheckDate`, `lastUpdateETag`, `skippedUpdateVersion`).
- [`Package.swift`](../../Package.swift) — Keep `iStatsUpdater/` separate from `iStats/` so `swift test` stays clean.
- [`iStats.xcodeproj/project.pbxproj`](../../iStats.xcodeproj/project.pbxproj) — Add `iStatsUpdater` CLI target, target dependency, and Copy Files (`Executables`) embed phase.
- [`iStats/Resources/Info.plist`](../../iStats/Resources/Info.plist) — Source of `CFBundleShortVersionString`, `CFBundleVersion`, and `CFBundleIdentifier` (`com.istats.iStats`) checked during update evaluation and verification.
- [`iStats/App/AppDelegate.swift`](../../iStats/App/AppDelegate.swift) — Hook launch-time background update check with the `XCTestCase` guard.
- [`iStats/UI/Settings/AboutSettingsPage.swift`](../../iStats/UI/Settings/AboutSettingsPage.swift) — Primary UI for manual update checks, progress, release notes, and `"Install & Relaunch"`.
- [`iStats/UI/Settings/GeneralSettingsPage.swift`](../../iStats/UI/Settings/GeneralSettingsPage.swift) — Toggle for automatic background checks under `Startup`.
- [`docs/architecture/adr/0006-telemetry-privacy-no-persistence.md`](../architecture/adr/0006-telemetry-privacy-no-persistence.md) — Clarify via a new ADR that update checks are zero-telemetry `GET` requests.
