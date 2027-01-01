# Bug hunt of the Cutaway interface

Role: examiner. Date: 2027-01-01. Base: `8050672`. Nothing in the app or its tests was changed.

## Read this first: what was looked at

**The owner's running copy was not seen.** Computer use refused access to iStats three times (by name, bundle id and path) as "not installed". The shell has no Accessibility or Screen Recording permission either. So its light and dark mode could not be switched, and nothing in it was clicked.

Everything below comes from method 2: the real panel window (`MetricPanel` with `PanelFactory.makePanelView(… cutaway: true)`) and the real Settings view, on screen, in a test process built from a copy outside the repository. The pictures are of the composited window, not `cacheDisplay`. Two kinds of data:

- **Board data:** the fixtures of the tests, compared with the boards.
- **Real data:** a `MetricsCoordinator` on this Mac, with throwaway preferences and no alerts.

Both displays of this Mac are 1x, so the pictures are 1x and so is what the owner sees. Positions are therefore known to 1 pt, not to half a point. App pictures were converted to sRGB before colours were compared.

**Text positions.** Each text of a board was searched in the app's picture of the same state. In light mode 975 of 1,433 texts were found (the others have other words or other sample numbers), and 311 of them, about a third, are at exactly the same place. Dark mode gives 985 and 315. "+2" below means 2 pt lower or further right than on the board.

Pictures are in `/tmp/istats-bugs/numbered/`, board on the left. They are not committed, because they show apps and addresses.

## 1. Findings, worst first

Severity: **broken**, **wrong** (says or shows something untrue, or clearly not the design), **misaligned**, **small**. "Proven" means measured, or reproduced with and without the cause. "Suspected" means read in the code only.

| # | Where | Mode | What is wrong | Board or rule, and the app | How to see it | Cause | Severity |
|---|---|---|---|---|---|---|---|
| 1 | Every **Apps** tab, and **Disk > Now** | both | The card behind the content is torn: the top edge and round corners are missing or sit lower, a strip without a card runs through the list, or the card covers the search field. Owner's fault 1 | Board: one card, radius 24, from y 214. App, Memory > Apps scrolled: the card ends at y 594 and a new one starts at y 650. Disk > Now: the card starts under the tabs at y 372 without corners | Open Apps and wait for one or two readings, or scroll. Picture `01` | **Proven.** `Shell/CardGround.swift:188` overrides `draw(_:)` in a view that sets `layer.contents` itself (`:183`) with `layerContentsRedrawPolicy = .never` (`:154`). Because of the override AppKit replaces the stretched image by a backing store of its own, of the visible part only, and with `.never` that stays when the height changes. In a trial copy, `wantsUpdateLayer` returning true with an empty `updateLayer()` instead of `draw(_:)` gave one whole card, scrolled and not | broken |
| 2 | **CPU > Now**, "Busiest apps, last minute" | both | After opening: a thin sliver, a hole, then a vertical edge. Also several holes after a visit to Details or History. Owner's fault 2 | Board: an unbroken minute. App: see section 1a | Open CPU after a minute with all panels closed; or Now → History → Now. Picture `03` | **Proven**, section 1a. `App/MetricsCoordinator.swift` (`defaultProcessIntervals`, 2 s and 30 s), `Panels/CPU/CPUFeeds.swift:46`, `Charts/StackedMinute.swift:105-108`, `iStatsCore/AppStack.swift:106-118` | broken |
| 3 | Every **Apps** tab, Power column | both | Most rows say "<0.01…": the unit is cut off | Board: every value is whole, "0.02 W". Column 48 pt, 45 pt of it for text | Any Apps tab. Picture `05` | **Proven.** `Apps/AppTable.swift:229`: one line, at most 8% smaller, in a 48 pt column (`AppColumns.all`). "<0.01 W" does not fit | broken |
| 4 | All panels | dark, and white text on filled shapes in light | All text is heavier than drawn. Regular text looks medium, medium looks semibold | Boards use `-webkit-font-smoothing: antialiased` (`lib.js`) | Any dark panel. Picture `02` | **Proven.** macOS font smoothing thickens light text on 1x displays. With `AppleFontSmoothing = 0` in the process's own preferences the weight equals the board (picture `02b`, right). Nothing in `iStats/` sets it | wrong |
| 5 | **Fans > Now** | both | With this Mac's fans the picture is not the design: no S-curve, no hill of colour, a nearly flat line low in the chart. Owner's fault 3 | Section 2 | Open Fans. Picture `04` | **Proven**, section 2 | wrong |
| 6 | **Fans > Now**, zone limits | both | The curve and its glow run through "3,950 RPM" | Board: the curve is far from "3,000 RPM" wherever it is bright | Open Fans after some warm minutes. Picture `04` | **Proven** by the picture. `Drawing/Parts/FanPart.swift:62-67` places the names with regard to each other, and `:69` avoids only the disc of the marker, and only on the left | wrong |
| 7 | **Network > Now** | both | Three statements contradict each other: "10 ms now", "This network does not answer the checks", and "Online games ✓ nothing lost" beside "Video calls: Not measured" | Board: all from the same checks | Open Network more than 5 minutes after the last check; it lasts until the next check is in. Picture `06` | **Proven** in the code. With the panel closed there are no checks unless traffic stalls (`Sampling/NetworkConnectivityMonitor.swift:213-219`). `ResponseLog` forgets after 300 s (`iStatsCore/ResponseLog.swift:7`), so `sentence` is nil and `Panels/Network/NetworkFeeds.swift:81` says "does not answer"; `:69` still shows the old latency as "now". In the host the frequent checks that `PanelController.swift:302` turns on were missing, so how long it lasts in the app is not measured | wrong |
| 8 | **CPU**, sentence | both | "(App) does most of the work." while that app is at 98% and the rows add up to 376%. The headline says 14%, which is 168%. Another time the sentence named an app that was not among the rows | The number, the sentence and the rows should agree | Watch CPU > Now while an app starts. Picture `08`, third panel | **Proven** in the code. `iStatsCore/PanelSentences.swift:335`: the app's average over its last reading is compared with the whole CPU of this second. The name comes from the latest reading (`Drawing/Parts/ChipPart.swift:152`), the rows from the busiest of the minute (`AppStack.swift:100`). Up to 2 s of age is accepted in `design.md` section 8; a wrong sentence is not | wrong |
| 9 | **CPU > Now**, **Fans > Now**, **GPU > Now** | both | Rows and bar segments are not in order of size: 0.62 W above 4.2 W; 9% above 34% | Boards: largest first | Fans > Now while another app works. Picture `08` | **Proven.** `iStatsCore/AppStack.swift:102-104` sorts by tone, and tones stay with an app. Steady places are wanted in the chart, but the words "Busiest" and "Who makes the heat" promise an order | wrong |
| 10 | **Memory > Now**, "What is filling it" | both | The heading says "Apps, 9.5 GB", the blocks add up to 22.0 GB. "Others, 13.7 GB" is the largest block, larger than everything in the heading | Board: 6.2 + 3.1 + 2.4 + 1.3 + 2.8 = 15.8, as in the heading, and the largest app is large at the left with its line | Any Mac with swap in use. Picture `07` | **Proven** in the code. `Panels/Memory/MemoryFeeds.swift:104`: apps are counted with what they have compressed or swapped, the heading without (`:163-168`). The last sentence, "Part of it is compressed or on the SSD" (`:123`), is the only hint. Question 3 | wrong |
| 11 | **CPU > Now**, tone of everything else | dark | Hardly visible | Contrast with the card: board 1.17, app with board data 1.14, app with real data 1.02 to 1.06 | Picture `03` | **Proven** by measuring. `Charts/StackedMinute.swift:129-131`: the fill fades from 0.7 to 0.3 from the top of the shape. The cause of the lower real value is suspected: a low, wide shape shows mostly the faded part | wrong |
| 12 | **GPU > Now**, "Who is drawing" | both | The little curves have holes, and are flat lines at the foot of the row while all rows say 0% and the chip 10% | Board: three unbroken curves with 12%, 7%, 3% | Overview → GPU. Picture `09` | Holes **proven**: same as finding 2, `Panels/GPU/GPUFeeds.swift` (`GPUMinute.init`). That most of the load belongs to no app is suspected to be a limit of the reading; the card does not say so | wrong |
| 13 | **Battery > Now**, "If you unplug" | both | The row "Now" says 10.2 W; the headline says 7.1 W | Board: both 14.2 W | Plugged in and full, after a busy minute | Suspected: `iStatsCore/PowerPanelReading.swift:164` uses the draw of the forecast, which is smoothed, under the name "Now" | wrong |
| 14 | **Temperature**, all tabs | both | "60° to 116° since 14:20" above a bar that ends at 105°. The large number jumps from 72° to 60° within seconds while CPU and GPU stay at 54° | Board: a range inside the bar | Picture `15` | Range outside the bar **proven**. Whether a hot spot of 116° is real is unknown: `Sampling/ThermalSampler.swift:373` accepts up to 150°. Hot spots count by the owner's decision. Question 4 | wrong |
| 15 | **All lists of apps** | both, worst in light | Some parts of macOS get an empty white grid as icon; in light mode it can hardly be seen | Board: a grey tile with a symbol | MenuBarAgent, loginwindow, Notification Center | **Proven** by the picture. `Apps/AppIconCache.swift:118` takes what `NSWorkspace` gives, also the blank icon of a bundle without one. 10.22 took this for an effect of the tests; it happens with real apps | wrong |
| 16 | **Overview**, battery when full | both | The dotted line touches the words "plugged in" | Board: the words are clear of the line | Full and plugged in. Picture `10`, right | **Proven** by the picture. `Drawing/Parts/OverviewContent.swift:503` keeps the place of the words; the Battery panel moves them down | wrong |
| 17 | **Battery > History**, two charts | both | At 100% the line runs along the foot of "Charge, 0 to 100%" | Board: the line is at 78%, free of the label | Full battery. Picture `10`, second | **Proven** by the picture. `CutawayHistory.swift:212`: no room between the label and the top of the scale | wrong |
| 18 | **Overview**, CPU part | both | "Goo…" instead of the app's name | Board: "Xcode" | An app with a name longer than about 6 letters is busiest. Picture `10`, right | **Proven** by the picture; the place has about 30 pt beside "CPU" | wrong |
| 19 | **Apps** tabs, names | both | "Google Chro…", "Activity Moni…", and two different rows both called "Accessibility…" | Board names are short. The name has about 91 pt | Any Apps tab. Picture `05` | **Proven.** Five columns of 44, 53, 38, 47 and 48 pt leave no more (`Apps/AppTable.swift`, `AppColumns.all`). Fixing finding 3 by a wider column makes this worse | wrong |
| 20 | **CPU > Now**, explanation of "Busiest apps" | both | The "i" explains something else: "CPU Utilization. Percentage of total processor capacity spent running apps (User) and macOS kernel tasks (System) versus sitting Idle. … triggers alerts when enabled" | It should explain the chart: 100% is one core | Click the "i" | **Proven.** `iStatsCore/MetricGlossary.swift:99` | wrong |
| 21 | **Bottom bar**, Network | both | "↓ 17" means 17 KiB/s here and 17 MB/s at another moment | Board: "↓ 12" for 12 MB/s, also without a unit | Compare with the Network panel | **Proven** by the pictures. Question 5 | wrong |
| 22 | **Network > Connection**, "All interfaces" | both | 23 rows, most of them "Network, anpi0 – Idle", which mean nothing to a user | Board: 4 rows | Scroll down. | **Proven.** `Panels/Network/NetworkFeeds.swift:165` sorts and does not leave out | wrong |
| 23 | **All cards with a heading** | both | Headings are 1 pt lower, the next row 2 pt, and each card after the first another 1 to 2 pt | Board: heading row 20 pt, 4 pt below (`part0.js:107`). App: 22 and 4. GPU > Details: second card +3, its rows +4. Battery > Charger: last card +4 and +5 | Picture `12` | **Proven.** `Shell/PanelStates.swift:32` has `minHeight: 22`, the value of an older helper (`part0.js:18`) | misaligned |
| 24 | **All headlines** | both | The sentence is further right and its first line 1 pt lower | CPU and GPU +1, Battery +4, Memory +4, Fans +3 to +4; unit +2 to +3 | Any panel | Measured. Suspected: the widths of "." and "," in the rounded font. Numbers without them are not shifted ("334 GB free": unit 0, sentence +1). `Drawing/PictureHeadline.swift:54-90` | misaligned |
| 25 | **The "i" in card headings** | both | 3 pt further right | Battery > Health: 136 → 139 | Picture `12` | Suspected: `Shell/PanelStates.swift:20` has a gap of 4, the board 3, and the heading itself is wider | misaligned |
| 26 | **Fans > Now**, "Who makes the heat" | both | Bar and rows 6 pt lower | Bar 560 → 566, first row 582 → 588 | Picture `13` | **Proven.** 2 pt from finding 23, 4 pt from `.padding(.top, 4)` in `Panels/Fans/FanPanelCards.swift:88` (the margin that the board's heading row already has) | misaligned |
| 27 | **CPU > Now** | both | Chart, caption and rows 2 pt lower | Chart ends at 558 → 560, caption 563 → 565 | Picture `03` | **Proven**, finding 23 | misaligned |
| 28 | **Battery > Now** | both | "Where the power goes" ends 2 pt lower (509 → 511), the rows below +4 | as measured | | **Proven**, finding 23 | misaligned |
| 29 | **Battery > Health** | both | The first card is 3 pt shorter; what follows is 1 to 3 pt higher | Ends at 353 → 350 | | Suspected: fixed heights in `Panels/Battery/BatteryCharger.swift` or `BatteryCards.swift` | misaligned |
| 30 | **History**, all panels | both | Number 2 pt lower, the four values at the foot 1 to 2 pt higher, the card 2 pt shorter | Fans: ends at 594 → 592 | | Measured; `CutawayHistory.swift` | misaligned |
| 31 | **Temperature > Now** | both | Everything below the sentence is 4 pt lower; "now" stands 1 pt lower than "30 min ago" | Digits start at 682 and 684 on the board, at 686 and 689 in the app | Picture `15` | 2 pt from finding 23. Rest suspected: `Charts/Lanes.swift:117` and `ChartCaption` | misaligned |
| 32 | **Disk > Volumes** | both | Cards 90 pt high instead of 94 | 218 − 123 against 234 − 139, less the alert strip | | Measured; `Panels/Disk/DiskPanelCards.swift` | misaligned |
| 33 | **Memory > Now**, blocks | both | With the same numbers the blocks have other sizes: "Slack" 42 instead of 54 pt high, name and number tight | Text moved by up to 9 pt | Picture `16` | Measured. `iStatsCore/Treemap` divides in another way than the drawing | misaligned |
| 34 | **Changing tabs** | both | While the picture grows or shrinks (0.22 s) the words of the tabs and their bar are in different places, and both tabs' contents can be read on top of each other | `design.md` section 6 gives the 0.22 s, not the double text | CPU: Now → Apps. Picture `11` | Seen in two pictures taken 0.12 and 0.15 s after a click. Suspected: `Shell/CutawayPanel.swift:219`, the glass of the bar is an AppKit layer and follows at once | misaligned |
| 35 | **Temperature > Now**, lanes | both | The lane of a medium app is stronger than drawn | Light 232,172,150 → 217,133,108. Dark 160,95,93 → 204,127,102 | Picture `15` | **Proven.** `Charts/Lanes.swift:169`: 0.6 for a share above 0.25 | small |
| 36 | **Overview**, table | both | Other order with the same data: Xcode, Figma, Safari, WindowServer, Slack | Board: Xcode, Safari, Figma, Slack, WindowServer | `Main` | Measured; `iStatsCore/OverviewApps.swift` | small |
| 37 | **Settings**, all pages | both | Search words 2 pt further left; text about 1 pt lower | 55 → 53 | Picture `14` | Measured by eye at 1x | small |
| 38 | **Fans**, names | both | "Left Fan", "Right Fan" | Board: "Left fan" | Picture `04` | **Proven.** The name of the sensor as macOS gives it, `Panels/Fans/FanPanelCards.swift:180` | small |
| 39 | **Apps** tabs, zero | both | One row can say "0%", "0" and "0 W" | Board: "0" only under Disk | Picture `05` | `iStatsCore/AppText` | small |
| 40 | **Apps** tabs, search words | dark | Lighter than drawn | 200,224,220 → 215,247,242. (The darker words in light mode are a decision and are fine) | | Measured | small |
| 41 | **Memory > Details** | both | "0 B/s out" | Board: "0 KB/s out" | | Measured | small |
| 42 | **Settings**, category pages, "Show the name beside it" when it cannot be used | light worst | The knob and the track have nearly the same grey, so it does not look like a switch | No board shows this state | Settings > CPU, without a ring or a history in the menu bar | The switch is disabled in `Settings/CategoryPage.swift:185`. The look of the disabled state is suspected to come from `PillToggle` in `Settings/SentenceControls.swift` | small |

**At risk, not seen broken:** `Drawing/LayeredPicture.swift:99,108,119` and `Drawing/Parts/HeatLayer.swift:179,187,198` use the pattern of finding 1. Their size does not change while they are shown, so they did not tear. Fix them together.

### 1a. Finding 2: what is missing data and what is a drawing fault

- With every panel closed, apps are read every 30 s; while a panel needs them, every 2 s. So the minute before opening has one or two readings.
- A reading of 30 s is an average over those 30 s, but it is placed as one moment at its end (`AppStack.swift:106-118`). The measured time it covers is known (`AppGrid.Moment.start` and `.end`) and then dropped.
- `CPUFeeds.swift:46` calls every pause a gap that is too long for the 2 s rhythm. So that one moment stands alone and becomes the 3 pt bar of `StackedMinute.swift:105-108`. That is the **sliver**. Everything up to the first 2 s reading is the **hole**, and the first 2 s reading makes the **vertical edge**.
- **Missing data:** how the apps shared the time *within* those 30 s. Only when iStats was paused or the Mac slept is nothing known at all.
- **Drawing fault:** the average of each app over the 30 s is known, and so is the whole CPU for every second (`cpuHistory`). Almost none of the empty space is a real gap.
- How a real gap should look is decided: "Empty space, not a line at zero" (`design.md` section 10).
- Leaving Now for Details or History ends the 2 s readings, so every visit to another tab adds a hole.
- The same happens in GPU > Now. The app card was seen without holes.

## 2. Fans, part by part

Fans of this Mac: two, 2,317 to 7,826 RPM, at about 2,310 and 2,500 during the whole check. The boards show a fan of 1,350 to 5,900 RPM at 21% and 25% of its range. "Board data" is the app with the numbers of the board.

| Part | Board | App, board data | App, this Mac | Verdict |
|---|---|---|---|---|
| Headline | Unit at x 188, sentence at 248 | 190, 251 to 252, first line +1 | same | Finding 24 |
| Curve | S from 274 to 137, solid from edge to edge | Same shape; dashed where nothing was learned; flat at the top right | First minutes: no curve, "Learning how your fans react." Later: a line that stays between y 245 and 262, slightly wavy, dashed to the left | Dashes are rule R6.7. The flatness is real data: the fans hardly answer the heat. Question 1 |
| Area under the curve | From blue to red, the strongest thing in the picture | as the board | A band of about 60 pt | follows from the curve |
| Scale | 0 to 6,000 | 0 to 6,000 | 0 to 8,000. Idle is 29% of the height, so nothing below it is ever used | `iStatsCore/FanPlot.swift`, `top`. Question 1 |
| Bright stretch | 6 pt with a glow, about a quarter of the width | same | From about 57° to the right edge: nearly the whole line is "used", so it says nothing | The hottest sensor swings from 56° to 116° within minutes |
| Marker | Disc on the curve at 58° | same | On the curve. It jumps sideways by 10° to 20° between readings | Finding 14 |
| Zone lines | y 177 and 224 | 197 and 233 | 192 and 224 | Limits at 30% and 55% of the range are a decision, but they give 2,700 and 3,850 for the board's fan, where the board says 3,000 and 4,500. Question 2 |
| Zone limits, text | Dimmed where the area lies over them | Full strength over the area | Curve runs through "3,950 RPM" | Finding 6 |
| "You can hear them", "Quiet" | y 182, 229 | 202, 238 | 197, 230 | follow the lines |
| Axis | "100° CPU" | "100° peak", other texts +1 | same | decision in `design.md` |
| Line below | "Now, at 58°: 2,490 RPM", "Quiet" | same, number +2 | "Now, at 69°", while History says "CPU heat 54°" | Two different heats under one roof. Decided (hottest sensor), but nothing on the panel explains it |
| Tabs | y 388 to 422 | same | same | matches |
| Fan cards | Ring, name, speed, share | Numbers −1, rest within 1 pt | "Left Fan", "Right Fan"; the ring at 0% is empty | Findings 23 and 38 |
| "Who makes the heat", bar | y 560 to 568 | 566 to 574 | same | Finding 26 |
| Rows | Three rows, card ends at 677 | Fourth row "Everything else", card ends at 713 | Same, and not in order of size | R6.6 wants the rest shown; the board shows it only in the bar. Question 6. Finding 9 |
| Details, "Last 15 minutes" | 169 to 320 | 169 to 322 | The line starts late | Finding 23 |
| Details, "What each fan can do" | Two rows, 331 to 434 | Five rows, 333 to 522: each fan's share now, and "Control: By macOS" | same | Not on the board. `FanPanelCards.swift:180-181`. Question 6 |
| Details, labels | "Left, slowest to fastest" | "Left fan, slowest to fastest" | "Left Fan, slowest to fastest" | small |
| Details, "Reading the chart" | Whole, 587 to 691 | Starts at 677, its text is under the bottom bar | same | follows from the five rows |
| History | Two charts, card ends at 594 | 592, values at the foot −2 | Two nearly straight lines | Finding 30 |
| Fans Loud | 5,120 RPM, red | as the board, same offsets | could not be produced | |
| No fans | `A-Fans-None` | within 1 to 2 pt | not this Mac | matches |

**In short:** with the board's numbers the panel is close to the board. The large differences come from real data, and no board says how a Mac whose fans stay at their slowest speed should look.

## 3. What matches, and what was not checked

Matches: same parts, order, colours within 3 levels of 255 on the grounds, and only the offsets listed above.

| Panel | Seen with board data | Seen with real data | Matches the board |
|---|---|---|---|
| Overview | light, dark; Air, mini, Studio, iMac; first, paused, missing | light, dark | The Mac, all parts and their places (23 of 35 texts exact), other Macs, first and paused |
| CPU | 4 tabs, light, dark; first, paused | 4 tabs, both; paused; window 560 high | Chip, cells, tabs, Apps table positions, first state |
| Memory | 4 tabs, both | 4 tabs, both; scrolled | Packages, legend, pressure, Details |
| GPU | 4 tabs, both | 4 tabs, both | Chip, engines, three values |
| Temperature | 3 tabs, both; Air, mini, Studio, iMac | 3 tabs, both | The drawing of every Mac, its heat, the scale |
| Fans | 3 tabs, loud, no fans, both | 3 tabs, both | Section 2 |
| Network | 3 tabs, both | 3 tabs, both | Numbers, chart, route |
| Disk | 5 tabs, both | 5 tabs, both | Picture, Health |
| Battery, Power | Battery 5 tabs, charging, too weak, desktop | 5 tabs, full and plugged in | Flow, shell, charger cards |
| Settings | – | 12 pages light; The basics, Menu bar, Alerts, About, CPU and Fans dark, top of each page only | Compared with a board: Menu bar, The basics, Alerts (both modes) and Temperature (light). There: side bar, map, headings, cards; colours within 6 levels. The other pages have no board of their own and were only looked at |

Readings compared with macOS at about the same time: CPU 18.6% busy in `top`, 11 to 18% in the app; wired memory 3.6 GB in both; battery 100% in `pmset`; disk 74% used in `df` and the panel (76% in the bottom bar counts purgeable space, a decision).

Looks odd and is right: "Memory" without a number on the Temperature drawing (a part without a sensor has none), missing watts of the GPU as "—", 76% beside 74% for the disk, "+91" in the CPU rows, "since 14:20".

**Not checked:**

- The owner's running copy, and the real menu bar with its items. The widgets were only seen in Settings.
- Growing from Overview into a panel and back, and moving between panels in the bottom bar: that needs `PanelController`.
- Pointing at charts, cells and rows. Mouse movement sent to the test window had no effect.
- Typing in the searches, Help, the "…" menu, keyboard, resizing by hand, pinning.
- Dark pages of Settings for Memory, GPU, Temperature, Network, Disk and Battery; window 900 × 620; dragging pieces; `A-Settings-Air`, `-Mini`, `-Studio`, `-iMac`.
- The lower part of the Settings pages that scroll.
- `A-CPU-Many` with load (the sample of this check gave 0% for every core, so only its layout was seen), `A-GPU-Missing` as drawn (the sample lacked temperature and memory too), `A-Battery-Plugged` beside its board.
- Real states this Mac was not in: on battery, charging, loud fans, a tight memory, Ethernet, a VPN, external drives, an alert.
- Increase Contrast, Reduce Transparency, Reduce Motion; 2x displays; more than about 20 minutes of history; `netstat`.
- Whether findings 24, 29, 30 and 32 have other causes than named.

## 4. Why the tests missed the worst faults

| Fault | Why it was missed | What would have caught it |
|---|---|---|
| Torn card (1) | The matrix takes pictures with `cacheDisplay`, which calls `draw(_:)` again over the whole view. That hides what the window shows. And its lists do not change length | After layout and after a reading with more apps, check that the card's layer has the shared image as `contents` and no sublayer with a backing store. Or a window-server picture after the list has grown, scrolled and not |
| Holes in the chart (2) | The fixtures have a reading every second for 90 s. The gap test checks that a gap is empty, not that a 30 s reading fills 30 s | Two readings of 30 s, then some of 2 s: more than 90% of the width has a fill |
| Cut values (3, 19) | The smallest sample value is 0.02 W and the longest name "WindowServer" | For every column, the width of the longest text its formatter can give, measured against the column |
| Heavy text (4) | Off-screen bitmaps, most at 2x, have no smoothing | A window picture at 1x in dark mode, compared with the board's coverage of ink |
| Fans (5, 6) | The sample curve is the board's curve | A sample with this Mac's range and idle fans; no text may touch the line |
| Contradictions (7, 8, 10, 13) | Each card is tested alone | One test per panel that compares what its parts say about the same thing |
| Offsets (23 to 33) | The score of the matrix is an average over the picture, so 2 pt of a whole card passes | Compare the position of each text with the board; fail from 1 pt. `rects` can be read from the boards' page |

## 5. Order for the fixes

1. **Card layers:** 1, with `LayeredPicture` and `HeatLayer`. One small change, the largest effect. Then look again at every tab in a window.
2. **Text weight:** 4. Do it before measuring anything else, because it changes how every text looks.
3. **Headings and headline:** 23, 25, 26, 27, 28, then 24. `PanelStates.swift`, `PictureHeadline.swift`, `FanPanelCards.swift:88`. Measure again: 29 to 32 may change.
4. **App history:** 2, 11, 12 (`AppStack`, `CPUFeeds`, `GPUFeeds`, `StackedMinute`), then 8 and 9, which use the same stack.
5. **Apps table and icons:** 3, 19, 39, 40 (`AppTable`, `AppText`), 15 (`AppIconCache`).
6. **Network:** 7, 22 (`NetworkFeeds`), 21 after question 5.
7. **Fans:** 6, 38, then 5 after questions 1, 2 and 6.
8. **Memory:** 33, then 10 after question 3.
9. **Words on lines:** 16, 17, 18.
10. **Battery and Temperature:** 13, 31, 35, 14 after question 4.
11. **The rest:** 20, 29, 30, 32, 34, 36, 37, 41, 42.

## 6. Questions for the owner

1. **Fans that never leave their slowest speed.** The learned curve is then almost flat, as on this Mac. Should the picture show that, or the usual S-curve of such a fan as a guess? May the scale start at the slowest speed instead of 0?
2. **Zones of the fans.** `design.md` says 30% and 55% of the range, which gives 2,700 and 3,850 RPM for the fan on the board. The board says 3,000 and 4,500. Which one counts?
3. **"What is filling it".** Apps use 9.5 GB in memory, or 22 GB with what is compressed or on the SSD. Which total should the heading and the blocks use?
4. **Hot spots.** They count as the hottest sensor by your decision. They reach 116° and jump by 10° to 20° in seconds, and they move the Fans marker too. Keep them in the large number, calm them, or use the CPU as on the boards?
5. **Units.** "↓ 17" in the bottom bar has no unit, and the Disk column says "0.1 M" as on the board. Is that enough? New installations also use KiB and MiB, while the boards use KB and MB.
6. **More than the board shows.** Fans has the row "Everything else" and three more rows in Details; CPU Details has a sentence below the waiting line, Temperature > Sensors has "Warm from 75°, hot from 90°" and a "Last hour" line in its first card. They push other content down. Keep them?
7. **History opens on 1 minute,** the boards show 15 minutes. Which one should be the default?
8. **Menu bar pieces in Settings** look like the existing widgets ("CPU" above "13%", "TMP 64 °C"). The boards draw simpler ones ("34%", "58°"). Should the widgets follow the boards?
