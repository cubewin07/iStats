# ADR 0017 — Behavior on Other People's Macs

**Status:** Accepted
**Date:** 2026-12-22
**Amends:** [ADR 0002](0002-threading-and-scheduling-model.md) (cadence), [ADR 0012](0012-github-self-updater.md) (update checks and signing), [ADR 0016](0016-signature-visuals.md) (background cadence).

## Context

The app worked for its author, who builds and restarts it often. A review of what happens when someone else installs it and leaves it running for weeks found gaps that daily development hides.

## Decision

1. **Windows are freed when closed.** The Settings window used to stay alive and gained memory on every reading.
2. **Nobody looking means slower readings.** While the display is asleep or another user is logged in, every category is read every 30 seconds or slower. Readings do not stop, so history and alerts keep working overnight.
3. **Only measured time counts toward an alert.** A gap of more than 150 seconds between readings restarts the wait.
4. **macOS decides about the login item.** One the user removed in System Settings is not put back. It is registered again only for a new or moved copy of the app, because macOS can lose track of those.
5. **The newest copy wins.** At launch, iStats asks older running copies to quit.
6. **Updates are looked for all day and shown quietly.** An hourly timer runs the check when 24 hours have passed. A pending update shows a dot on the ⋯ button and a menu item, plus one silent notification per version if notifications are already allowed. Silent checks never replace a downloaded update.
7. **Releases use the hardened runtime.** `scripts/sign-app.sh` signs the app and rejects a bundle that allows debugging or lacks an architecture. Developer ID signing and notarization run when their secrets exist. Without them the app is signed ad hoc.

## Consequences

- Without a paid Apple Developer account, macOS blocks the first launch until the user clicks Open Anyway. The README explains how.
- Opening a debug build quits an installed copy. Pass `-iStatsUseScratchDefaults YES` to run one beside it.
- History has fewer points for the time the display was asleep.
