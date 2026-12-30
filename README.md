<p align="center">
  <img src="iStats/Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png" width="128" height="128" alt="iStats app icon: a small beige computer glancing sideways">
</p>

<h1 align="center">iStats</h1>

<p align="center">A system monitor that lives in the macOS menu bar.</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-13.0%2B-blue?style=flat-square&logo=apple" alt="macOS 13.0+">
  <img src="https://img.shields.io/badge/Swift-6.0-orange?style=flat-square&logo=swift" alt="Swift 6.0">
  <img src="https://img.shields.io/badge/License-MIT-green?style=flat-square" alt="MIT License">
</p>

iStats shows how your Mac is doing: processor, memory, graphics, temperature, fans, network, disk and battery. Put the readings you care about in the menu bar and click one for the details.

It is a learning project, written in Swift 6 with AppKit and SwiftUI and no third-party packages. It runs on macOS 13 and later, on Apple silicon and Intel.

## Install

There is no published release yet, so for now you [build it yourself](#build-and-run). Once there is one:

1. Download `iStats-v….zip` from [Releases](https://github.com/cubewin07/iStats/releases) and open it.
2. Drag iStats to your Applications folder, then open it from there.
3. If macOS says it cannot check the app, open System Settings → Privacy & Security, scroll down and click **Open Anyway**. This happens because releases are not notarized by Apple yet. You only do it once.

iStats checks for updates by itself. When there is one, the ⋯ button in the panels shows a dot, and you choose when to install it.

To remove iStats, turn off **Open at login** in Settings, quit it, and move it to the Trash.

## What it does

### Menu bar widgets

Each widget is its own menu bar item. Add, remove and reorder them in Settings, or hold ⌘ and drag them in the menu bar.

| Style | Shows |
| :--- | :--- |
| Value | A number, such as CPU % or free space |
| Dual | Two rates, such as upload and download |
| Bar | A level, such as memory in use |
| Cells | One column per CPU core, or a memory grid |
| Ring | A share of the total, with the category symbol inside |
| Graph | Recent history |
| Glyph | A picture that carries the reading, such as the battery |

Not every category offers every style. Widgets can match the menu bar text, take color only when a value needs attention, or always keep their own color.

### Panels

Overview puts every category on one page and names the busiest apps. Each category also has its own panel, with a current view, a details page and a history from the last minute to the last 24 hours. A panel can be pinned so it stays open.

| Category | What you see | Where it comes from |
| :--- | :--- | :--- |
| **CPU** | Total, user and system load, each core, load average, clock speed, busiest apps | `host_processor_info`, `sysctl`, IOReport |
| **Memory** | Use by type, memory pressure, swap activity, busiest apps | `host_statistics64`, `sysctl`, memory pressure events |
| **GPU** | Load by engine, memory in use, temperature, power, busiest apps | `IOAccelerator`, Metal, AppleSMC |
| **Temperature** | Every sensor found, thermal pressure, the likely cause | AppleSMC, `IOHIDEventSystemClient` |
| **Fans** | Speed and limits of each fan, with the heat and load behind it (read-only) | AppleSMC |
| **Network** | Upload and download rates, totals, latency, Wi-Fi signal, addresses | `getifaddrs`, CoreWLAN, Network framework |
| **Disk** | Space on each volume, read and write rates, SSD health, busiest apps | `statfs`, `IOBlockStorageDriver`, NVMe SMART |
| **Battery** | Charge, time left, health, cycles, power use, charger, accessories, busiest apps | `IOPowerSources`, `AppleSmartBattery` |

What appears depends on your Mac. Some readings, including temperatures, fan speeds, CPU clock speed, SSD health and the per-app GPU, disk and energy lists, use undocumented macOS interfaces. If a reading is missing, iStats hides it or says it is unavailable.

| Shortcut | Action |
| :--- | :--- |
| ⌘1 to ⌘9 | Go to a page |
| ← → | Switch between Now, Details and History |
| ⌘P | Pin the panel |
| ⌘, | Open Settings |
| esc | Close |

### Alerts and settings

- **Alerts** for high CPU, memory, temperature or disk use, and for a low or full battery. They are off until you turn them on. You choose how long a condition must last before you hear about it, and the threshold where one applies.
- **Refresh rate** from 0.5 to 60 seconds (2 by default). With every panel closed, temperature, fans and power are read at most every 6 seconds to save energy. With the display asleep, everything is read at most every 30 seconds.
- **Pause** monitoring by hand, or automatically in Low Power Mode.
- **Units** for temperature, network rates and storage sizes.
- **Open at login**, and an optional Dock icon.

## Privacy

- **Readings stay in memory.** They are never written to disk or sent anywhere, and history is gone when you quit ([ADR 0006](./docs/architecture/adr/0006-telemetry-privacy-no-persistence.md)). Only your settings are saved.
- **No analytics and no account.**

iStats uses the network for two things:

- **Update checks.** At most once a day it asks GitHub for the latest release. You can turn this off in Settings → General. Updates are checked against a signature before they are installed ([ADR 0012](./docs/architecture/adr/0012-github-self-updater.md)).
- **Connection checks.** To measure latency and tell whether you are online, it opens and immediately closes a connection to `1.1.1.1`, or `8.8.8.8` if that is slow to answer. This happens while the Network panel is open, when your connection changes, and when traffic appears stalled. No data is sent over the connection.

## Build and run

You need Xcode 26 or later, because the panels use the macOS 26 glass effect. The app itself runs on macOS 13 and later.

Open `iStats.xcodeproj`, choose the **iStatsApp** scheme and run it. Or, from the command line:

```bash
xcodebuild -project iStats.xcodeproj -scheme iStatsApp -configuration Debug -derivedDataPath /tmp/istats-app build
open /tmp/istats-app/Build/Products/Debug/iStats.app
```

iStats appears in the menu bar, not the Dock.

### Tests

```bash
# All package tests
swift test --scratch-path /tmp/istats-build

# One suite
swift test --scratch-path /tmp/istats-build --filter RateMathTests

# App tests through Xcode
xcodebuild test -project iStats.xcodeproj -scheme iStatsApp -destination 'platform=macOS'
```

Keep `--scratch-path`: building inside the project folder can fail with disk I/O errors.

### Release

Pushing a tag such as `v0.2.0` runs [`release.yml`](./.github/workflows/release.yml), which tests, builds, signs and publishes the app. It needs the `UPDATE_SIGNING_PRIVATE_KEY` secret.

To have Apple notarize releases, so that they open without a warning, join the Apple Developer Program and add these secrets:

| Secret | Value |
| :--- | :--- |
| `DEVELOPER_ID_CERTIFICATE` | Developer ID Application certificate, exported as `.p12` and base64 encoded |
| `DEVELOPER_ID_CERTIFICATE_PASSWORD` | Password of the `.p12` file |
| `NOTARY_KEY` | Contents of an App Store Connect API key (`.p8`) |
| `NOTARY_KEY_ID`, `NOTARY_ISSUER_ID` | The key's ID and issuer ID |

### App icon

The icon is drawn in code by [`scripts/make-app-icon.swift`](./scripts/make-app-icon.swift). Edit the colors or shapes there instead of the PNG files, then rebuild the app:

```bash
# Regenerate every size in AppIcon.appiconset
swift scripts/make-app-icon.swift

# Preview all sizes on light and dark without changing the app
swift scripts/make-app-icon.swift --preview /tmp/icon-preview.png
```

## How it works

```
Hardware and kernel APIs
        │
        ▼
Samplers              one per category, always off the main thread
        │
        ▼
iStatsCore            scheduler, in-memory history, rate math, alerts, settings
        │
        ▼
Menu bar and panels   AppKit status items and panels, SwiftUI content
```

A few rules hold everywhere:

- System calls never run on the main thread ([ADR 0002](./docs/architecture/adr/0002-threading-and-scheduling-model.md)).
- A missing sensor becomes `Availability.unavailable(reason:)`, not a crash or a made-up number ([ADR 0005](./docs/architecture/adr/0005-sandbox-and-entitlements.md)).
- Rates go through `RateMath`, so a counter that resets reads as zero instead of a spike.
- Fans are read-only ([ADR 0004](./docs/architecture/adr/0004-privilege-and-fan-control.md)).

### Project layout

```
Sources/iStatsCore/     Pure logic: models, scheduler, history, alerts, settings
iStats/
├── App/                App lifecycle, menu bar, panel windows, alerts, updates
├── Sampling/           One sampler per category, plus the hardware readers
└── UI/
    ├── MenuBar/        Widget drawing
    ├── Panels/         Overview, the eight category panels and history
    ├── Instrument/     Shared charts, gauges and motion
    ├── Settings/       Settings window
    └── Welcome/        First-run window
iStatsUpdater/          Helper that swaps in an update and relaunches the app
Tests/                  iStatsCoreTests and iStatsTests
scripts/                App icon, release packaging and update signing
docs/                   Specs, decisions, phase plans and reports
```

## Documentation

- [Progress](./docs/progress.md): what is done and what is next
- [Requirements](./docs/specs/requirements.md), [design](./docs/specs/design.md) and [tasks](./docs/specs/tasks.md)
- [Architecture decisions](./docs/architecture/adr/README.md)
- [Phase plans and reports](./docs/phases/README.md)
- [Build guide](./docs/guides/build-and-run.md), [glossary](./docs/guides/glossary.md) and [learning notes](./docs/guides/prerequisites-and-learning.md)

## License

[MIT](./LICENSE)
