# Phase 10 — Cutaway — Plan

**Status:** see [`docs/progress.md`](../../progress.md).
**Files:** [`design.md`](./design.md) (the look, the panels, the energy rules) · [`reference/`](./reference/) (the drawings, their recipe and their source) · [`kickoff.md`](./kickoff.md) (running it with an orchestrator) · [`requirements.md`](./requirements.md) (every feature, its data and its task) · [`tasks.md`](./tasks.md)
**ADR:** 0019, written in task 10.0. Numbers 0013 to 0015 belong to the closed branch `feature/quiet-redesign`; do not reuse them.

## 1. Goal

Open iStats and see your own Mac, opened up and finely drawn, with live readings inside its parts. Every popover and the Settings window change, in light and dark. No current feature is lost, and an open panel costs no more energy than today's.

The [canvas](https://claude.ai/artifact/H48fmpxgZ7WhpGLfbuckVx) from 2026-12-30 is the target for content, layout **and** finish. The app must look at least as detailed and polished as it does there.

![Every panel, dark](./reference/drawings-dark.jpg)

*Drawings with sample readings. The light version is in [`reference/drawings-light.jpg`](./reference/drawings-light.jpg).*

## 2. The idea: draw the detail once

Rich drawings are usually expensive because they are redrawn with every reading. Here, each picture has three layers:

1. **Back:** the light, cards, case, frames and cells. Drawn once when the panel opens, then kept as an image.
2. **Live:** only what a reading changes, such as the last minute in each core.
3. **Front:** edges that catch the light. Also drawn once.

The frosted look is painted, not blurred live, so it costs nothing while the panel is open.

So the detail should add almost no running cost: the app only touches the thin live layer when a reading arrives. Everything is drawn by code: no image files, sharp on every display, any number of cores.

**Not measured yet.** An earlier test on an M4 Pro, with two kept images and one changing mask over 12 cores, used 0.20% of one core in the app. Its window was off screen, so the work of the display system is unknown. Task 10.2 measures the real drawings on a real screen before other panels depend on them.

## 3. What stands between the code and the design

| Gap | Today | Task |
|---|---|---|
| Detailed parts | Everything is drawn with flat shapes, and redrawn as a whole | 10.1 to 10.3 |
| App data | `rankProcesses` keeps five apps per metric, adds reads and writes together and forgets helper processes | 10.4 |
| App history | Apps are read only while certain panels are open (`startProcessDemand`) | 10.0, 10.5 |
| Readings over time | `ScalarSeriesKey` has 12 series; none per temperature part, or for memory pressure, response time or GPU engines | 10.5 |
| Purgeable space | `DiskSampler` counts it as used, so `DiskPanel` can never show it | 10.7 |
| Cluster clocks | `CPUFrequencyReader` reads the performance cluster only | 10.7 |
| Charger | `PowerSampler` reads the charger's watts and name and the system's watts. Agreed and arriving volts and amps, power into or out of the battery, and when it was plugged in are missing | 10.7 |
| Which Mac this is | `hw.model` is read only for the diagnostics report, and on Apple silicon it is a bare "Mac16,8" | 10.7 |
| Panel size | 352 pt wide, up to 640 pt tall, glass. The design is 420 × 788 and solid | 10.8, 10.9 |
| Actions | Nothing can quit an app | 10.11 |
| Settings | `NavigationSplitView` with grouped forms | 10.18 to 10.20 |

## 4. Before starting: the open pull requests

Work happens on `feature/cutaway`, which was made from #40 with #39 merged in, so it does not have to wait for `main`. Later changes to these pull requests must be merged into it. They land in this order:

```
#15 <- #34 <- #35 <- #36 <-+- #38 <- #39
                           +- #40 (this branch)
```

- **#39 is required.** It has the cost benchmark `testOpenPanelCost` and moves endless motion out of SwiftUI.
- **#38 is required.** It adds limits per temperature part and the paused and turned-off states.
- #39 and #40 conflict only in `docs/progress.md` (checked with `git merge-tree` on 2026-12-30).
- **#37 cannot be combined with this phase.** It rebuilds the older popovers from `main`. Close it, or keep it and drop this phase.
- Issue #28 (energy timeline) can later extend the history that 10.5 builds. It stays a separate feature.

Task 10.1 only makes drawings for the reference. It needs none of these.

## 5. How quality is protected

The owner sees the work four times. Work that depends on a gate waits for it.

| Gate | After | What the owner sees | It decides |
|---|---|---|---|
| **1. Drawings** | 10.1 | The canvas, plus the cases it does not show yet: MacBook Air, iMac, many cores, a weak charger | Whether the finish is right, before any Swift is written |
| **2. Live** | 10.2 | The CPU picture running on real readings on the owner's Mac, with its energy cost | Whether the layers work and look the same as the drawing |
| **3. Pilot** | 10.12 | The complete CPU panel | The frame, type, charts and behaviour |
| **4. Refinement** | 10.22 | Everything, on the owner's Mac | What still gets polished before release |

Every panel is compared side by side with its reference picture before it counts as done. "Simpler than the drawing" is a defect, not a matter of taste.

## 6. Decisions for the owner

Task 10.0 records these in ADR 0019. Work can start with the recommendation in each row.

| # | Question | Recommendation | Why |
|---|---|---|---|
| D1 | How are the detailed parts drawn? | By code, in three layers, with the fixed ones kept as images | Sharp at every size, works from macOS 13, and does nothing between readings. The owner prefers illustration to photo-like pictures |
| D2 | Which Macs are drawn? | One outline per family: MacBook Pro, MacBook Air, Mac mini, Mac Studio, iMac. Any number of cores. An unknown Mac gets the outline that fits what it has | The owner wants to recognise their own Mac. One per exact model could never be complete. An "i" says that it is an illustration |
| D3 | Read app usage while panels are closed? | Yes, slowly and in memory only. Every 30 seconds, measured in 10.0 at 0.053% of one core | Without it, growth and "what warmed it up" start empty each time |
| D4 | Which typeface? | **Answered:** the system typeface. Large numbers were to be rounded; since Gate 4 they are plain, as on the boards | Part of the Glow finish the owner chose. No font file, no licence to ship |
| D5 | Replace glass with solid panels? | Yes | The drawings need it, and 10.0 measured it cheaper: an empty solid panel adds 2.7 to 2.9 points of WindowServer GPU time, empty glass 4.4 to 6.7 |
| D6 | Offer Quit and Force Quit? | Yes, for the user's own apps. Force Quit needs the Option key and a confirmation | The main new action |
| D7 | Remember the learned fan curve and the last charger after quitting? | No | They are telemetry, and ADR 0006 keeps telemetry in memory |

## 7. Stages

| Stage | Tasks | Result |
|---|---|---|
| A Look | 10.0 to 10.3 | Decisions, approved drawings, a measured drawing kit, all parts in Swift |
| B Data | 10.4 to 10.7 | Every number the design needs, tested. Nothing looks different yet |
| C Shell | 10.8 to 10.11 | Colours, type, frame, charts, app table and app card |
| D Panels | 10.12 to 10.17 | CPU as the pilot, then the rest, then Overview |
| E Settings | 10.18 to 10.20 | New Settings window |
| F Finish | 10.21 to 10.24 | Other Macs, refinement, switch-over, report |

```
10.0 -+-> 10.1 -[Gate 1]-> 10.2 -[Gate 2]-> 10.3 parts ---------+
      |                                                         |
      +-> 10.4 -> 10.5 -> 10.6 --+                              |
      +-> 10.7 ------------------+                              v
      +-> 10.8 -> 10.9 -> 10.10 -+-> 10.11 ----------------> 10.12 CPU
                                                                |
                                                            [Gate 3]
                                                                |
                               10.13, 10.14, 10.15, 10.16 <-----+
                                          |
                                          v
                                   10.17 Overview --+
   10.8 + 10.6 + 10.3 -> 10.18 -> 10.19 -> 10.20 ---+-> 10.21 -> 10.22 -[Gate 4]-> 10.23 -> 10.24
```

10.9 also needs the layered picture from 10.2. Parts in 10.3 are finished one at a time: 10.12 needs only the CPU, and each later panel needs its own part. 10.13 to 10.16 do not depend on each other. All edit `project.pbxproj`, so land them one at a time.

New views live in `iStats/UI/Cutaway/` and appear only with the launch argument `-iStatsCutaway YES` until 10.23, so the app stays releasable throughout.

## 8. Facts every task must respect

- Files added or deleted under `iStats/` or `Tests/iStatsTests` also need `iStats.xcodeproj/project.pbxproj` edits. `Sources/iStatsCore` and `Tests/iStatsCoreTests` do not.
- Commands:
  - `swift test --scratch-path /tmp/istats-build`
  - `swift build -c release --scratch-path /tmp/istats-build`
  - `xcodebuild -scheme iStatsApp -configuration Debug build` (on this machine the `iStats` scheme reported success without updating the app)
  - `xcodebuild test -scheme iStatsApp -destination 'platform=macOS'`
- macOS 13 minimum, Swift 6 strict concurrency.
- No sysctl, Mach, IOKit or SMC on `@MainActor`. A failed reading becomes `Availability.unavailable(reason:)`. Counters go through `RateMath`. Telemetry stays in memory. Fans stay read-only.
- The energy rules in [`design.md`](./design.md) §4 are requirements, not advice.
- Each task ends with its own commit, passing tests and `docs/handoffs/10-<task>-summary.md`.

## 9. Risks

| Risk | What to do |
|---|---|
| The app looks simpler than the drawings | The recipe gives exact values, each part is compared with its reference picture, and Gates 2 to 4 look for it |
| Detail costs more on screen than expected | 10.2 measures the display system too, and compares two ways of drawing the live layer. Transitions go first; the fixed detail stays |
| Detail makes numbers hard to read | Texture fades behind text. A test measures contrast on the actual pixels with every part full |
| Too much detail at 1x, or on small parts | Lines thinner than a pixel are left out at 1x. Overview uses larger cells than the panels |
| Light and shadow drift apart between parts | All of it lives in `Finish.swift`. A lint forbids gradients and shadows elsewhere in the drawing folder |
| The wrong Mac is drawn | The family comes from the name macOS gives the machine. Unknown names fall back to what the Mac has. Tested with recorded names |
| Charger details differ between chargers and Macs | Every value is optional, and a row without a reading is left out |
| People take the drawing literally | An "i" says that it is an illustration. Each fill, line and lamp has a number beside it |
| Background app reading costs battery | Measured in 10.0 before anything depends on it |
| 788 pt does not fit a small display | The picture shrinks first, then the cards scroll. Tested at 1280 × 800 |
| Two interfaces side by side for a while | Only bug fixes go into the old one |

## 10. Out of scope

Photo-like pictures, 3D models and turning the Mac by hand. Controlling fans (ADR 0004). Saving history to disk (ADR 0006). Network use per app (iStats has no source for it). The issue #28 timeline. New menu bar widget drawings. Translations. A new app icon.
