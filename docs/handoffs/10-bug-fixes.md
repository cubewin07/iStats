# Fixes after Gate 4

Role: implementor. Date: 2027-01-01. Branch `claude/cutaway-bug-fixes-d31e27`, on `160011c`. Not pushed. Findings 1 to 42 are those of [`10-bug-hunt.md`](./10-bug-hunt.md).

**All 42 are fixed.** Three new faults were found and fixed (43 to 45).

## 1. Needs a decision or your attention

1. **Large numbers use the plain system typeface.** The boards show it; `design.md` section 6 and plan D4 say rounded. The board wins. To go back, change one line: `Cutaway.Typography.numbers`.
2. **Fans: the bright part has a new meaning.** On the board it is what the last hour used. Now it is everything measured on this Mac since iStats started, and the rest is dashed, as the owner was offered. The text below "Reading the chart" therefore differs from the board.
3. **One text that no board has:** the row "Channel" in Network > Connection. It pushes the cards below it 28 pt down. It was not in the list of things to take out, so it stays.
4. **The disk can say 76% in the panel and 77% in the bar below it.** That is the owner's decision of 2026-12-31 (space that macOS can clear counts as used in the bar). It still looks like a contradiction when both stand on one screen.

## 2. Every finding

"Board" means: the app's window and the board side by side with board data, light and dark, and the places of the texts measured. "Real" means: the same window with the readings of this Mac. "Test" names a test in `CutawayWindowTests` unless another class is given.

| # | Finding | State | Commit | How checked |
|---|---|---|---|---|
| 1 | Torn cards | Fixed, also for `LayeredPicture` and `HeatLayer` | `fb2cbdd` | Board, real, `testCardsStayWholeWhenTheListGrowsAndScrolls` (fails with the old drawing) |
| 2 | Holes in the app minute | Fixed: a 30 s average counts for all of its 30 s | `a7c49e7` | Board, real, `AppStackTests.testReadingsOverThirtySecondsFillTheMinute` |
| 3 | "<0.01…" | Fixed: "0 W" for what rounds to nothing | `024827f` | Board, real, `testTheLongestValueOfEveryColumnFits` |
| 4 | Heavy text | Fixed. **The first fix (`a5c4583`) had no effect**, see section 4 | `8c30579` | Ink measured, `testLightLettersAreNotThickened`, `testLettersOfAWindowAreNotThickened` |
| 5 | Idle fans | Fixed: the board's curve, bright where measured, dashed where it is an estimate. See section 4 | `8e13840` | Board, real (first minute, and after 8 minutes with fast fans), `FanCurveTests`, `FanCurveFeedTests`, `FanPlotTests`, `testThePictureOfRealFans`, `testPeaksMoveNeitherTheMarkerNorTheCurve` |
| 6 | Curve through the limits | Fixed; zones at 36% and 69% of the range | `d39eaa8`, `703ea06` | Board, real, `testNoTextOfTheFanPictureTouchesTheLine` (also with the curve of finding 5) |
| 7 | Network contradicts itself | Fixed: "Checking" when the last answer is older than 20 s | `9a5c187` | Board, real |
| 8 | CPU sentence | Fixed: sentence and rows use the same seconds | `a7c49e7` | Board, real, `testThePartsOfAPanelSayTheSame` |
| 9 | Rows not by size | Fixed: largest first; the order changes at most every 6 s | `a7c49e7`, `d39eaa8` | Board, real, test as 8 |
| 10 | Two totals for memory | Fixed: the total of the blocks, and the card says what it includes | `b9b23e2` | Board, real, test as 8 |
| 11 | Everything else hardly visible | Fixed | `a7c49e7` | Board, real |
| 12 | GPU curves | Fixed | `a7c49e7`, `3ce10f4` | Board, real |
| 13 | "Now" is not the headline | Fixed: the same watts, or the row is called "Lately" | `3ce10f4` | Board, test as 8 |
| 14 | Range outside its bar | Fixed: the scale grows to the next ten; "Hot spot on the chip" | `3ce10f4` | Board, real (107° on a scale to 110°) |
| 15 | Empty icons | Fixed | `024827f` | Real |
| 16 | Line touches "plugged in" | Fixed | `3ce10f4` | Real (full, plugged in) |
| 17 | Line under "Charge" | Fixed | `3ce10f4` | Real (100%) |
| 18 | "Goo…" on Overview | Fixed: cut at a word, or left out | `3ce10f4` | Board, real |
| 19 | Names cut | Fixed: more room, cut in the middle | `024827f` | Board, real |
| 20 | Wrong explanation | Fixed: "Busiest Apps" has its own | `3ce10f4` | Window, both modes |
| 21 | "↓ 17" | Fixed: always MB/s, "↓ 0.02" | `9a5c187` | Board, real |
| 22 | 23 interfaces | Fixed: only those that mean something (5 here) | `9a5c187` | Board, real |
| 23–28, 30 | Places of headings, headlines, rows, History | Fixed | `bcc8d32`, `b6f22c0` | Board, `testEveryTextIsWhereTheBoardHasIt` |
| 29, 31, 32 | Places on Battery > Health, Temperature, Volumes | Fixed | `3ce10f4` | As above |
| 33 | Sizes of the blocks | Fixed | `b9b23e2`, `b6f22c0` | Board, real |
| 34 | Doubled text while a tab changes | Fixed: the cards move with the edge of the picture and no longer fade into each other | `10ff81d` | Series of window pictures |
| 35 | Lanes too strong | Fixed | `3ce10f4` | Board |
| 36 | Order on Overview | Fixed: memory counts twice, graphics do not count | `3ce10f4` | Board |
| 37 | Settings, search words | Fixed | `346110c` | Board |
| 38 | "Left Fan" | Fixed | `d39eaa8` | Board, real |
| 39, 40 | Zeros, search words | Fixed; "0" under Disk stays as on the board | `024827f` | Board |
| 41 | "0 B/s out" | Fixed | `b9b23e2` | Board, real |
| 42 | Switch that cannot be used | Fixed | `346110c` | Window, all pages, both modes |

Answers 5 and 7 (units of the boards, History on 15 minutes) are in `11ca63f`. Nothing is stored for them, and a choice of the user stays. Answer 6 is done as written.

### New findings

| # | Where | What was wrong | State |
|---|---|---|---|
| 43 | Memory > Now, "Pressure" | The note said "In use, last hour"; board "Last hour" | Fixed, `b9b23e2` |
| 44 | App card | While it slid in, its icon and list already stood in their places over the text below | Fixed, `10ff81d` |
| 45 | Charts | In the test window a chart did not react to the pointer. **Not proven for the real app**, where AppKit may ask for the areas by itself | Fixed, `e4fc398`, `testAChartListensAsSoonAsItIsShown` |

## 3. Numbers

**Places of texts**, board against window, 2,681 texts in each mode on all panels, tabs and Macs:

| | Same place | 1 pt | More than 1 pt | Cannot be compared |
|---|---|---|---|---|
| Light | 1,629 | 540 | 8 | 504 |
| Dark | 1,627 | 551 | 8 | 495 |

"Cannot be compared" are texts whose words or values differ in the samples. **About one in five was therefore not measured.**

The eight in each mode: six stand beside a value of another width in the sample (Battery plugged in: 1.9 W; Battery weak: GPU, 6.8 W; CPU with 32 cores: Idle and 5 min in Details, "now" on History), and "4.7 W" on Battery > History, twice, where the measurement found another number.

Other exceptions: the last row of cores in CPU > Details is 12 pt lower, because the sentence below "Waiting line" stays; below "Channel" in Network > Connection everything is 28 pt lower.

Settings, 127 texts on the four pages that have a board: one is more than 1 pt away in each mode ("Dark", 2 pt), 38 (light) and 35 (dark) could not be compared.

**Weight of text**, ink in the app divided by ink on the board, at 1x: light text 1.04, 1.05 and 1.02 for regular, medium and semibold (before: 1.43, 1.39, 1.32); dark text 0.96, 0.97 and 0.95 (before: 1.12, 1.11, 1.06). Both displays here are 1x, so **2x was not measured**.

**Processor**, 40 seconds for each panel and tab in a release build with test data that changes, share of one core: highest 2.35% (Temperature with 33 sensors; limit 3%), highest on a History tab 2.24% (Network; limit 4%), Fans 1.50%, 1.41% in Details and 1.69% on History. Closed: 0.05%. This counts the interface only, not the reading of the sensors. The computer was in normal use meanwhile.

**Tests**, on the code of `8e13840`: 843 tests of the core and 1,404 of the app, 0 failures, including `CutawayMatrixTests`. `SystemIntegrationTests` crashes when it runs alone (`DockIconManager.swift:35`, no `NSApp`; not touched here) and passes together with `PanelRenderTests`; it is not in the 1,404.

**Builds:** `iStatsApp` in Debug and Release, and the release build of the package, succeed here with Xcode 27.

## 4. Decisions in the code

- **Smoothing (4).** Core Graphics reads the preference `AppleFontSmoothing` once in a process, and does not see `UserDefaults.register`. So iStats stores it for itself, draws one letter and removes it, within the same call at launch. Nothing stays stored, no other app is touched, and a choice of the user goes first. It is done only with the new interface. The letters of the menu bar pieces then also become thinner.
- **Fans (5).**
  - *Shape.* Where nothing was measured, the line is the board's S-curve, scaled to this fan's range (without a range, the board's fan). It begins at the last measurement without a jump and bends back to the board's curve within 20 degrees. It never falls.
  - *What counts.* The curve learns from the average heat of the last minute and the speed at its end, and only after a whole minute. Each step of 2 degrees follows its **last two minutes**. This goes beyond the order: with real readings the fans of this Mac needed about three minutes at 100° to speed up, and a plain average kept the marker near 2,800 RPM while they ran at 5,311. Now both agree after a few minutes. The price: "usual" means how the fans answered lately, not on average since the start.
  - *Falling readings.* Where it was hotter and the fans were slower, the steps share their average.
  - *Learning.* It ends after five steps (10 degrees) or five minutes. Before, a Mac that stayed at one heat would have said "Learning" for hours.
  - *Marker.* It stands at the minute's heat, like "Now, at 58°". The headline is the real reading, and Details says that Temperature shows the heat of the moment. Both numbers can be seen in one window (96° in the bar, 98° in the picture).
  - *First minute.* Until something is measured, the dashed line goes through the present reading, so it can still move.
  - *Scale.* The slowest and the fastest speed have the board's places, so the zones are always at y 177 and 224. Faster than the range is at the top, a fan at rest at the bottom.
  - While the fans are speeding up, marker and reading differ for a short time; the sentence then says "faster than usual".
- **No smoothing of the temperature** anywhere else. The hot spot may still jump; the sentence says where it is.
- **Overview.** The waves are a little fainter behind text in dark mode: the GPU number had a contrast of 4.45 at 100%.
- **Memory blocks.** A low block leaves out its icon when the name would be cut beside it.
- **Fans, low panel.** Where three names have no room, their places give way; a limit is left out rather than put on the line.
- The places of the texts of the boards are in `Tests/iStatsTests/BoardTexts.swift` for 17 pages. Take them from the boards again when a board changes.

## 5. What was not checked

- The owner's running copy and the real menu bar. iStats was never opened.
- The open "…" menu: a menu of macOS cannot be photographed from the test. Its entries were read in the code, and Help was opened with "?".
- The fan curve over hours of normal use. The longest look at real readings was about 8 minutes.
- Resizing by hand, pinning, dragging menu bar pieces, a Settings window of 900 × 620.
- Real states this Mac was not in: on battery, charging, fans that stand still or are loud, tight memory, Ethernet, an external drive, an alert. They were seen with board data only.
- Increase Contrast, Reduce Transparency and Reduce Motion beyond the existing tests; macOS 13; Xcode 26.6.
- The live pictures show KiB and MiB in some places, because the test window made its own settings; the call at launch that sets the units was not seen in a running app.

## 6. To change in other documents

- `design.md` section 6 and plan D4: large numbers in the plain typeface, not rounded.
- `design.md` line 247: zones at 36% and 69% of the range (3,000 and 4,500 RPM for 1,350 to 5,900).
- `design.md`, **Fans**: "The bright stretch is what the last hour used" becomes "was measured on this Mac; the dashed part is an estimate". The heat of the marker is the average of the last minute.
- `design.md`: the temperature scale ends at 105° or at the next ten above a hot spot; History opens on 15 minutes; a tab change moves the cards and does not fade them.
- `progress.md`: the 42 findings are fixed; Gate 4 again.

Pictures, board on the left: `/tmp/istats-fixes/boards/`. Real readings: `/tmp/istats-fixes/real-data/` (not for the repository). `/tmp` does not survive a restart. In those of Temperature, "Memory —" was a trial that was taken back: a part without a sensor has no number (`design.md` line 244).
