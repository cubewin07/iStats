# Summary — Rules for later Cutaway tasks, written early

## Done
- Eight pure files in `iStatsCore`, from the task files of 10.9, 10.10, 10.11, 10.13, 10.15 and 10.18. No views, no system calls, no existing file changed.
- Missing or impossible input gives nil, an empty result or an explicit "unknown". Product limits are named constants with a comment, and guesses say so.

## What each task can use

| Task | Use | Still to do there |
|---|---|---|
| 10.9 | `StageLayout(for:tab:availableHeight:hasStrip:hasBattery:hasFans:)`: `picture`, `cards`, `pictureScale`, `height`. `PanelMetrics.current(isCutaway:)`: size, radius, `height(for:)` | `CutawayTabs` and the new `PopoverTab` cases. `StageLayout` needs no edit for them: every tab but Now, and Sensors on Temperature, keeps only the headline. `Instrument.Size` still holds the old numbers a second time |
| 10.10 | `SmoothCurve(points:longestGap:bucketSeconds:)`: `runs`, each with points and segments; `height(at:)`; `segments(_:)` for charts that are not about time. `ScrubModel`: `point`, `step` (arrow keys), `leave`, `reading(in:longestGap:)` | Scaling to the screen, a dot for a run of one reading, the charts |
| 10.11 | `AppQuitPolicy.refusal(for:ownPID:)`: nil means the app may be quit; otherwise a reason with its sentence | `AppQuitter`, which must compare the start time before it quits anything, and the views |
| 10.13 | `MemoryCells(sample)`: `cells`, `package(0...3)`, and bytes and cells per kind | The picture |
| 10.15 | `ChargerVerdictTracker.record(_:at:)` and `verdict`, with title, sentence and `needsAttention` | Keep one tracker beside `chargerSessions` in `MetricsCoordinator` and feed it every power reading. The rule that hides the split when watts disagree by more than 10% is not written |
| 10.18 | `SettingsSearchIndex.search(_:hasBattery:)`: entries with title, page and an `Option` to point at | A page that scrolls to an `Option`. See "When Settings changes" |

## Choices the tasks left open

| Topic | Choice |
|---|---|
| Lower panels | The picture shrinks to half its drawing, then the cards get lower, down to 110 pt. Below that only the headline stays. At 560 pt every picture is still there, also with an alert. **Both numbers are guesses:** no board shows a low panel |
| Full heights | From the boards: CPU 384, Memory 322, GPU 348, Temperature 430, Fans 380 (424 without fans), Network 372, Disk 330, Battery 377 (372 without one), Overview 446 |
| Lowest panel | 422 pt, where every headline, a strip and the smallest cards fit |
| A gap | More than three intervals without a reading, as in the older charts. The caller passes the time, because a series can be read at two speeds |
| Many readings | `bucketSeconds` keeps the lowest and highest reading of each stretch. Stretches follow the clock, so old parts do not wobble |
| Curve | The one from the drawings, not `LiveChartMath.smoothSegments`: that one bends sharply at some peaks (295 of 2,000 random points; the new one at none). The older charts still use it |
| Scrubbing | In a gap the moment is the time pointed at and has no reading. A moment stays where it is while time goes on, and has no reading once it is older than the series |
| Two charts | `ScrubModel` remembers which chart the pointer is on, so a late "left" from the first chart does not cancel the second |
| Who can be quit | Any app bundle of the user, also one without a Dock icon. Tools such as `node` are refused: they have no Quit and could lose work without asking |
| Another account | Recognised only for an app in an `Applications` folder. Otherwise the sentence says "macOS or another account" |
| Memory cells | 4 × 36 for every size, as on the board. Memory that macOS counts under no kind gets free cells; `bytes` stays as read |
| Helping battery | At least 1 W out of the battery, **a guess**; or 200 mA if the watts are unknown, as in `PowerStateVariant` |
| The minute | Starts again after any reading without help, another charger, or 75 s of silence, such as sleep |
| Verdict words | "Full" and "on hold" are both "Plenty", with a different sentence, as in `design.md` §8 |
| Search | Every word must match the start of a word. The page name counts, so "disk history" finds one result |

## When Settings changes
- The index describes today's options and pages. 10.18 to 10.20 should update titles that change. The presets are not in it, because they are only in the welcome tour today; 10.19 adds them.
- `testEveryPreferenceIsCovered` fails when a preference is added and nobody has decided whether people can search for it.

## Files changed
- `Sources/iStatsCore/{StageLayout,PanelMetrics,SmoothCurve,ScrubModel,AppQuitPolicy,MemoryCells,ChargerVerdict,SettingsSearchIndex}.swift` — new
- `Tests/iStatsCoreTests/` — new, the same names plus `Tests`

## Tests run
Skipped, because other sessions build at the same time: `PanelControllerLifecycleTests`, `PanelRenderTests`, `PerformancePassTests`, `testAppListsCostLittleWhileAPanelIsOpen` and benchmarks.

- `swift test --scratch-path /tmp/istats-build-rules --filter iStatsCoreTests --skip 'PanelControllerLifecycleTests|PanelRenderTests|PerformancePassTests|testAppListsCostLittle|Bench'` — core 676 (69 new), 0 failures
- The same with `--skip-build --filter iStatsTests` — app 534, 0 failures
- `swift build -c release --scratch-path /tmp/istats-build-rules` — passed

## Not done / follow-ups
- Not checked: anything on screen, a real weak charger, and the Xcode project, which was not built because nothing outside the package changed.
- For 10.10: in a stack, smooth each boundary from the added-up values. Two smooth boundaries that come very close can still cross by a hair between readings.

## Docs touched
- This file only. `docs/progress.md` is left to the orchestrator.
