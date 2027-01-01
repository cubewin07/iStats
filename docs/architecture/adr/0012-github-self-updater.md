# ADR 0012 — GitHub Self-Updater, Embedded Relaunch Helper, and Release Contract

**Status:** Accepted  
**Date:** 2026-12-14  
**Clarifies:** [ADR 0006](0006-telemetry-privacy-no-persistence.md) (read-only update checks carry zero telemetry)  
**Preserves:** [ADR 0002](0002-threading-and-scheduling-model.md) (no main-thread blocking), [ADR 0004](0004-privilege-and-fan-control.md) & [ADR 0005](0005-sandbox-and-entitlements.md) (non-sandboxed, unprivileged least-privilege posture)

---

## Context

`iStats` is distributed outside the Mac App Store as a non-sandboxed macOS menu bar application ([ADR 0005](0005-sandbox-and-entitlements.md)). Users need a simple, trustworthy way to check for new releases, download and verify updates, replace the running `.app` bundle safely, and relaunch `iStats` without manually downloading archives from GitHub.

At the same time:
- [ADR 0006](0006-telemetry-privacy-no-persistence.md) commits `iStats` to zero telemetry persistence or transmission.
- [ADR 0004](0004-privilege-and-fan-control.md) and [ADR 0005](0005-sandbox-and-entitlements.md) forbid root privilege escalation (`sudo`, `AuthorizationExecuteWithPrivileges`, or privileged root helpers).
- `iStats` currently builds with ad-hoc code signing (`CODE_SIGN_IDENTITY = "-"`), meaning we cannot rely solely on Developer ID / notarization checks yet and need an independent cryptographic authenticity guarantee for update archives.

## Decision

1. **Custom zero-dependency pipeline behind protocol boundaries**
   - Pure version parsing (`AppVersion`), GitHub Release DTOs/asset selection (`ReleaseManifest`), update evaluation & OS compatibility policy (`UpdateCheckPolicy`), and atomic bundle swapping (`BundleSwapper`) live in `iStatsCore` so they are unit-tested without network or AppKit.
   - `UpdateManager` (`iStats/App/UpdateManager.swift`) coordinates checking, downloading, verifying, staging, and launching the helper behind small `Sendable` protocols (`ReleaseFeedFetching`, `ArchiveDownloading`, `UpdateVerifyingAndStaging`, `UpdateInstalling`). This preserves a clean boundary if `Sparkle 2` is ever adopted later.
   - A tiny embedded CLI executable target (`iStatsUpdater`, built into `iStats.app/Contents/MacOS/iStatsUpdater`) handles post-quit bundle replacement and relaunch via `NSWorkspace`. Before spawning it, `UpdateManager` copies `iStatsUpdater` into the staging directory so the helper never runs from inside the `.app` bundle being replaced.

2. **Clarification of ADR 0006 (Privacy & Automatic Checks)**
   - Update checks issue read-only `GET` requests solely to `https://api.github.com/repos/cubewin07/iStats/releases/latest` and HTTPS GitHub Release asset URLs.
   - Requests transmit **zero** hardware specs, sensor readings, usage analytics, or user/device identifiers.
   - `PreferencesStore.automaticallyChecksForUpdates` defaults to `true`, throttled to at most once every 24 hours (`86_400` seconds) with `If-None-Match` (`ETag`) caching (`304 Not Modified` does not consume GitHub's 60 req/hr unauthenticated IP quota, and re-evaluates the cached release payload so pending updates are never masked). Users can disable automatic checks at any time in **Settings → General → Startup**.

3. **GitHub Release Artifact & Verification Contract**
   - **Tag format:** `v<major>.<minor>.<patch>` (matching `MARKETING_VERSION`). Drafts and prereleases are ignored by stable release selection.
   - **Required release assets:**
     1. `iStats-vX.Y.Z.zip` — created with `ditto -c -k --sequesterRsrc --keepParent iStats.app iStats-vX.Y.Z.zip` so symlinks, permissions, resource forks, and bundle signatures stay intact and extract to a single top-level `iStats.app`.
     2. `iStats-vX.Y.Z.zip.sha256` — created with `shasum -a 256` (`<64-hex>  <filename>`) for download integrity.
     3. `iStats-vX.Y.Z.zip.sig` — base64-encoded 64-byte **Ed25519** signature over the `.zip` bytes, signed in CI via `CryptoKit` using an offline private key stored in GitHub Actions Secrets (`UPDATE_SIGNING_PRIVATE_KEY`) and verified against the public key embedded in `iStats/Resources/Info.plist` (`iStatsUpdatePublicKey`).
   - **Multi-layer verification before bundle swap:**
     1. Byte-size check against the GitHub asset metadata (`size`).
     2. `CryptoKit.SHA256` digest check against `.sha256`.
     3. `CryptoKit.Curve25519.Signing.PublicKey` signature check against `.sig`.
     4. Extract via `/usr/bin/ditto -x -k` into a staging directory, then verify `Info.plist` (`CFBundleIdentifier == "com.istats.iStats"`, `CFBundleShortVersionString` matches the target release, and `LSMinimumSystemVersion` is supported on the host macOS version) and `/usr/bin/codesign --verify --deep --strict`.

4. **Least-Privilege Installation & Signing Posture**
   - Before quitting, `UpdateManager` checks `FileManager.default.isWritableFile` on the target `.app` parent directory. If the app is in a read-only location (e.g. a mounted DMG) or root-owned `/Applications`, it transitions to `.needsManualInstall` and offers **Reveal in Finder** rather than escalating privileges.
   - While `CODE_SIGN_IDENTITY = "-"` (ad-hoc signing), `codesign --verify --deep --strict` validates bundle integrity; when Developer ID signing, Hardened Runtime, and Apple notarization (`notarytool`) are enabled for public distribution, Team ID / designated requirement verification can be enforced alongside Ed25519.

## Options Considered

- **Custom `iStatsCore` + `UpdateManager` + `iStatsUpdater` (chosen):** Zero third-party dependencies (consistent with `AboutSettingsPage` acknowledgements), full Swift 6 testability in `iStatsCoreTests`/`iStatsTests`, and strong cryptographic verification via `CryptoKit` Ed25519.
- **Sparkle 2:** Industry-standard macOS updater with delta updates and built-in appcast/EdDSA tooling, but introduces a binary/SPM external dependency and `appcast.xml` management. Kept easy to swap in later via `ReleaseFeedFetching` / `UpdateVerifyingAndStaging` / `UpdateInstalling`.
- **SHA-256 checksum only (no Ed25519 signature):** Protects against transfer corruption, not against tampered release assets or compromised account/feed metadata. Rejected because `CryptoKit` Ed25519 adds minimal code for real authenticity.

## Consequences

- **Positive:**
  - Zero external packages; all version, manifest, policy, and atomic swap logic is pure and testable under `swift test`.
  - Automated CI packaging (`scripts/package-release.sh` + `.github/workflows/release.yml`) enforces the exact release contract on every `v*` tag.
  - Same-parent atomic backup + rollback in `BundleSwapper` guarantees users are never left without an installed `.app` if a move fails.
- **Negative / Tradeoffs:**
  - The Ed25519 private key (`UPDATE_SIGNING_PRIVATE_KEY`) must be securely backed up and stored in GitHub Actions Secrets; rotating or losing it requires users to update manually once to a build carrying the new public key.
  - Full `.zip` downloads rather than binary delta patches (acceptable given `iStats`'s small bundle size).
  - Unprivileged swaps cannot update root-owned `/Applications/iStats.app` automatically without user Finder drag-and-drop.
