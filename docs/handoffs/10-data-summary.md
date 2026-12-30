# Summary — Live data and app control for later Cutaway tasks, written early

## Done
- `AppQuitter` asks an app to quit; `AppIconCache` keeps the icons of the lists. Neither is used by a view yet.
- `MetricsCoordinator` feeds the charger verdict, the fan curve and the fastest download with every reading, also while panels are closed. No panel shows them yet.
- Nothing new is `@Published`. Everything stays in memory. Nothing new is logged. Fans stay read-only.

## What each task can use

| Task | Use | Still to do there |
|---|---|---|
| 10.11 | `AppQuitter.shared.quit(app) { report in … }` and `forceQuit`, from a `Task`. `report.sentence(appName:)` has the words. `canForceQuit(app)` says whether Force Quit may be offered | The button, the Option key, and the question before Force Quit. `forceQuit` does not ask the person |
| 10.11 | `AppIconCache.shared`: `loadedIcon(for:)` for the first frame, `await icon(for:)` otherwise | Call `startDemand()` in `onAppear` and `stopDemand()` in `onDisappear`, like `startProcessDemand()`. Without it nothing is kept. Icons for macOS and "Everything else" |
| 10.14 | `coordinator.fanCurve` | The picture. Pass the fan's range to `speed(at:fanRange:)` |
| 10.15 | `coordinator.chargerVerdict.verdict`; `charger.split` with `macWatts` and `batteryWatts` | The Charger tab. If `split` is nil, show the arriving watts alone |
| 10.16 | `ConnectionFitness(health:fastestDownload: coordinator.fastestDownload.bytesPerSecond)` | The card |

## Choices the tasks left open

| Topic | Choice |
|---|---|
| Force Quit | Refused until this running copy of the app was asked to quit normally. Holding Option at the first click must therefore still ask normally, or say "Ask Xcode to quit first." Task 10.11 can be read both ways; its test decides |
| Launch time | The start time from the kernel, read off the main thread, and it must be exactly the one in `AppUsage`. Not `NSRunningApplication.launchDate`: 104 of 123 running apps had none, three of them ordinary apps |
| Same app | The bundle ID must match, or the path if there is none. If only a helper of the app is left, nothing is quit |
| Waiting | Looks twice a second, for at most 10 seconds. An app that quits later is reported as still open; the lists show the truth |
| Icons | 26 pt at 2x, the largest in the lists, at most 200 (about 2 MB). The big icon of the app card needs its own size. Released 30 seconds after the last panel closes, as in `design.md` §4 |
| Icons off the main thread | One at a time. The AppKit header does not limit `icon(forFile:)` to the main thread, but does not promise safety either |
| Power split | A difference of exactly 10% of the arriving watts still counts as agreeing. `batteryWatts` is negative while the battery helps |
| Fan curve | The hottest of all sensors, the same number as the headline of Temperature, with the fastest fan. Both must start within 0.25 s, and each reading counts once |
| Fastest download | Only the connection in use, because the sum of all interfaces counts a VPN twice. The panel's total can be higher |
| Impossible jumps | Left out: more than 75 s since the last reading, a clock set back, a counter that fell, a changed connection, and anything above 10 Gbit/s |

## Limits
- A fast copy from a computer at home counts as a download. iStats cannot tell it from the internet.
- `fastestDownload` is not reset when the network changes, so "4K video" can stay good after moving to a slow one.
- A fan that cannot be read appears as 0 RPM (`FanSampler`, unchanged). If no fan can be read, the curve learns 0.
- Only the owner's Mac was used, with a full battery.

## Files changed
- `iStats/App/AppQuitter.swift`, `iStats/UI/Cutaway/Apps/AppIconCache.swift` — new
- `Sources/iStatsCore/{ChargerPowerSplit,FanCurveFeed,FastestDownload}.swift` — new
- `iStats/App/MetricsCoordinator.swift` — the three values
- `iStats.xcodeproj/project.pbxproj` — the two app files and three test files
- Tests: `AppQuitterTests`, `AppIconCacheTests`, `CoordinatorLiveDataTests`, and one file for each new core file

## Tests run
Left out, for the orchestrator: `PanelControllerLifecycleTests`, `PanelRenderTests`, `PerformancePassTests` and `testAppListsCostLittleWhileAPanelIsOpen`.

- `swift build --build-tests --scratch-path /tmp/istats-build-data`, then `xcrun xctest -XCTest <every other test>` on each of the two test bundles — core 723, app 559, 0 failures
- `xcodebuild test -scheme iStatsApp -configuration Debug -destination 'platform=macOS' -derivedDataPath /tmp/istats-dd-data`, same tests skipped — app 559, 0 failures
- `xcodebuild -scheme iStatsApp -configuration Debug -derivedDataPath /tmp/istats-dd-data build` — passed
- `swift build -c release --scratch-path /tmp/istats-build-data` — passed

## Cost with panels closed
- No new reading, timer or task. The quitter and the icon cache do nothing until a view calls them.
- Added work per reading, processor time with `-O`: fans 0.4 µs, charger 0.3 µs, download 0.1 µs. At one reading of each per second, that is under 0.0001% of one core.
- `testNothingExtraIsPublished` checks that a round of four readings still causes four updates.
- This is a calculation from measured parts. The running app was not measured.

## Live check
The real scheduler and samplers, one reading a second for 20 seconds, on a MacBook Pro 14-inch (M4 Pro):

| What | Result |
|---|---|
| Temperature and fans | 21 of 21 rounds paired, at most 7 ms apart, although 14 came in separate batches |
| Charger | 13.3 W arriving, 13.3 W used, 0 W into the battery: split shown, verdict "Plenty" |
| Fastest download | 1,239 KB/s; the sampler's own rate gave the same |

## Not done / follow-ups
- **No real app was asked to quit,** in a test or by hand. Task 10.11 has the check with TextEdit and an unsaved document.
- Not checked: a weak charger, charging, a real sleep and wake, a VPN, a Mac without fans, and memory after icons are released.

## Docs touched
- This file only. `docs/progress.md` is left to the orchestrator.
