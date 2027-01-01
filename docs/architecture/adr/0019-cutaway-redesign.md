# ADR 0019 — Cutaway Redesign

**Status:** Accepted
**Date:** 2026-12-30
**Amends:** [ADR 0009](0009-instrument-design-language-and-glass-panels.md) (glass, type), [ADR 0011](0011-native-premium-redesign.md) (native-first Settings, header strip and footer, panel width, tabs), [ADR 0016](0016-signature-visuals.md) (signature visuals, reading apps only while a panel is open).
**Preserves:** ADRs [0002](0002-threading-and-scheduling-model.md), [0004](0004-privilege-and-fan-control.md), [0006](0006-telemetry-privacy-no-persistence.md), [0017](0017-production-behavior.md) and [0018](0018-live-alerts.md).

## Context

The owner found the panels and Settings below the finish they want and approved a new design, Cutaway in the Glow finish, on 2026-12-30. It draws each part of the Mac in detail, shows what apps did over the last hour, and lets people quit apps. That raises questions of energy, honesty and scope. They were measured on one Mac: MacBook Pro 14-inch, Nov 2024 (Mac16,8), M4 Pro, macOS 27.2.

## Decision

1. **Parts are drawn by code in three layers** (D1): back, live and front. Back and front are kept as images; only the live layer follows a reading. *Provisional until task 10.2 has measured it.*
2. **One outline per Mac family** (D2): MacBook Pro, MacBook Air, Mac mini, Mac Studio, iMac. An unknown Mac gets the outline that fits what it has. The panel says it is an illustration.
3. **Apps are read every 30 seconds while panels are closed** (D3), in memory only, and every 2 seconds while a panel needs them. Nothing is read while paused.
4. **The system typeface** (D4), with its rounded design for large numbers. No font is bundled.
5. **Solid panels replace glass** (D5).
6. **Quit and Force Quit for the user's own apps** (D6). Force Quit needs the Option key and a confirmation.
7. **The learned fan curve and the last charger are forgotten when iStats quits** (D7), as ADR 0006 requires.
8. **App power is processor power.** `energyWatts` leaves out graphics, so panels say "processor power" and never present it as everything an app uses. What iStats cannot read is shown as "everything else".
9. **Purgeable space** is `volumeAvailableCapacityForImportantUsage` minus the available space. It is read at most once a minute and only while a panel shows it.
10. **Energy rules.** The app draws nothing between readings. Fixed parts are not redrawn. Transitions last at most 0.25 s, and there are none in Low Power Mode, on a hot Mac or with Reduce Motion. No live blur, shadow or glass. Images are released 30 s after closing. Details and limits: [`design.md`](../../phases/phase-10-cutaway/design.md) §4.
11. **Display system limit.** An open panel costs WindowServer no more GPU time than empty glass in the same run, over a still and over a moving background. This replaces "at most half of glass", which even an empty solid panel misses over a still background.

## Measurements

**Reading apps in the background**, release build, about ten minutes each, some 790 processes:

| Every | Average, share of one core |
|---|---|
| 60 s | 0.027% |
| **30 s** | **0.053%** |
| 15 s | 0.101%, just over the 0.1% budget |
| 10 s | 0.149% |

One reading takes about 17 ms of processor time and the first one 36 ms. Reading each process is about 7 ms of that and graphics time per process about 4 ms.

**Empty panels**, WindowServer GPU time in points, mean of three alternating 10 s runs:

| Background | No panel | Glass | Solid | Glass adds | Solid adds |
|---|---|---|---|---|---|
| Still | 3.0 | 7.4 | 5.7 | 4.4 | 2.7 |
| Moving | 10.5 | 17.3 | 13.4 | 6.7 | 2.9 |

Other apps were drawing at the time. Solid was cheaper than glass in every round. WindowServer *processor* time showed no clear winner. The 23 points noted in pull request 39 were not reproduced.

**App power.** With four busy cores, readable processes added about 14.1 W while the Mac's own system power reading rose by 15.1 W, so about 93% was accounted for. That comparison is rough: system power covers the whole Mac and updated only once in the run. With the GPU at 16.8 W, the process causing it showed 0.01 W. 249 of about 790 processes belong to other users and cannot be read. *Open: the comparison with `powermetrics`, which the owner has to run.*

**Clocks.** The efficiency cluster can be read in the same call, with channel `ECPU` and table `voltage-states1-sram`. With every core busy it showed 2.59 GHz and the performance clusters 4.51 GHz, the top of their tables.

**Purgeable space.** 2.6 GB, then 4.0 GB an hour later, on a 494 GB startup volume. The lookup takes 18 to 29 ms of processor time, more than reading every app, hence decision 9. *Open: Finder's figure for comparison, and an external drive; none was connected.*

**Type.** All ten rounded digits are equally wide at 62 pt on macOS 27.2. *Open: macOS 13.*

## Options considered

- **Photo-like pictures of the parts.** Rejected by the owner, and they would not scale to every Mac.
- **Reading apps only while a panel is open.** Costs nothing, but growth and "what warmed it up" would start empty each time.
- **Reading every 15 seconds.** Twice the detail for twice the cost, at the edge of the budget on a fast Mac.
- **Keeping glass.** It costs more and changes with whatever is behind it, which the drawings cannot allow for.
- **Bundling Archivo.** The first drafts used it; the system typeface looks more at home on a Mac.

## Consequences

- An app that is busy for a few seconds between two background readings still counts, because the readings are running totals. One that starts and quits in between is missed.
- Timelines are coarser for the time no panel was open.
- The numbers describe one fast Mac. Task 10.24 measures the finished app again.
- Glass and the Instrument drawing code are removed in task 10.23, once every panel has moved.
