# Phase 10 — Cutaway — Design

Sources, strongest first: this file; the drawings on the [canvas](https://claude.ai/artifact/H48fmpxgZ7WhpGLfbuckVx), kept as pictures in [`reference/boards/`](./reference/boards/), one per board at 2x, such as `A-CPU.jpg` and `A-CPU-Dark.jpg`. The two overviews below are from before the last corrections; where they differ, the single boards count.

| Light | Dark |
|---|---|
| ![Every panel, light](./reference/drawings-light.jpg) | ![Every panel, dark](./reference/drawings-dark.jpg) |

## 1. The look: Glow

**In one sentence:** each panel is filled by the soft light of its category, with frosted parts and cards resting on it and live readings as the brightest thing in view.

The owner chose this finish on 2026-12-30 from three finishes of the CPU panel, and approved it on every panel and Settings page the same day. It is an **illustration, and a modern one**. These directions were turned down or passed over, so keep clear of them:

| Not this | Why |
|---|---|
| Photo-like render | Too realistic |
| Hardware detail: gold contacts, solder balls, screws, ribs, cables, thick copper | "Too mechanical", "feels like a cheap product" |
| Flat, soft glass tiles on a plain background | "Feels even cheaper" |
| Softening everything equally: grey type, washed-out gradients, a pale outline on every box | "Needs more polish" |
| Black glass parts on a dark stage above a separate sheet | "Not yet" |
| Quiet (one neutral surface) and Silicon (black chip on pure black or white) | Offered next to Glow and not chosen |

### Rules

1. **One light fills the whole panel.** Three wide, soft glows of related colours over one base. There is no separate stage and sheet, and no line between picture and details.
2. **Two materials.** Frosted *cards* hold text. Frosted *parts* hold readings and carry their own colour. Both catch the light on their upper edge. Never a frame inside a frame.
3. **Readings are the strongest thing in view.** The large number, the fill, the line. A glow fades evenly, without visible steps.
4. **Clear space behind text.** Nothing crosses a number or label, and labels never cover a part.
5. **Every line of data is a smooth curve** that passes through its last reading exactly and never overshoots. No jagged charts, no strips of blocks.
6. **Large, matching corners.** 28 pt on pictures, 24 on cards, 10 to 17 on parts inside them, full on tabs and pills.
7. **Every picture answers a question,** such as "will it get loud?" or "will the battery last?". Decoration that answers nothing is left out.
8. **Frosted is a look, not an effect.** It is a plain translucent fill with a light edge. Nothing is blurred live (§4).

### The finish, part by part

The shared shapes and values are in [`reference/recipe/`](./reference/recipe/): `theme.js` has the colours and the light, `fin.js` tinted tiles and glowing lines, `art.js` heat contours and fans, `machine.js` the five Macs, and `frame.js` the panel, cards, charts and app lists. The rest of each picture can be read from its board on the canvas. The recipe is there to read from when drawing in Swift. It is not app code.

| Part | How it is finished |
|---|---|
| **Light** | Three radial glows over a base colour, from the left, the upper right and below. Light mode is pale and clean, dark mode deep and saturated. A barely visible grain keeps gradients free of bands |
| **Card** | Light: white at 62% with a white edge and a soft shadow in the category colour. Dark: white at 7.5% with a lighter upper edge |
| **Tinted part** | The part's own colour, lit from the upper left. Used in Overview and the Settings map |
| **Chip** | One frosted pane. Each core is a clear cell filled by its own last minute |
| **Memory** | Four frosted packages with rounded cells. Free cells are almost clear |
| **GPU** | A frosted screen of rounded cells whose colour rises from soft to strong; three steps below each other |
| **Fan curve** | A clean line from edge to edge. Blue, teal, green, amber and red by heat. The stretch used in the last hour is thicker and glows |
| **Fan** | Swept blades of light on a soft well, a clear hub, a thin ring for the share of the range |
| **Opened Mac** | The real layout of the Mac you own, seen from above with its lid off (§8, Temperature) |
| **Heat** | Contours calculated through the sensor readings, softened, with a fine line every 5° |
| **Drive** | Frosted blocks filled by used space |
| **Battery** | A frosted shell, charge as light, forecast as a dotted line over a soft fade |
| **Route** | A small drawn laptop, router and globe |

### The details: calm, but not plain

- Every heading starts a card. There are no lines between rows; space separates them. A row lights up under the pointer.
- **One colour family per panel.** Apps in a chart are three tones of the category colour, with a quiet tone for everything else. A second colour appears only for a second meaning, such as upload.
- Amber and orange are kept for things that need attention.
- Every app row has an icon, also macOS and "Everything else", so names line up.
- **Type has one loud level and one quiet level.** The main number is large; its unit and the sentence beside it are clearly quieter.
- Tabs are one pill with a raised selected segment. Ranges use the same control.

### Details that make it feel expensive

- Everything lands on whole pixels, on 1x and 2x displays; half-point edges become one pixel at 2x and are left out at 1x. Large numbers are aligned by eye, not by their box.
- Numbers change at once and never shift their neighbours.
- **From Overview into a part:** the part you click grows into its panel's picture for 0.35 s, once, while the light changes colour. Going back reverses it. Switching between panels in the bottom bar is a 0.15 s fade.
- The moment you point at anything, everything in the panel shows that moment.
- A light tap on the trackpad marks "now" and the ends while scrubbing, if the system setting allows it.

## 2. What each picture shows

"Fixed" is drawn once and kept. "Live" is redrawn when its reading changes. The light behind every panel is fixed.

| Picture | Fixed | Live |
|---|---|---|
| **Overview** | Case, fan wells, frames of all parts, battery shell | Last minute in CPU and GPU, level in Memory and Disk, hottest marker, fan rings, charge and forecast, alert dot |
| **CPU** | Pane, cell of each core | The last minute in each core, percentages, the selected core |
| **Memory** | Four packages | Cells by kind; other kinds turn down when one is selected |
| **GPU** | Screen, three steps | Lit cells for the last minute of renderer and tiler, the percentage in each step |
| **Temperature** | The Mac: case, fans, parts, ports, battery cells | Heat contours under the parts, labels, marker on the scale |
| **Fans** | Zones, axis, wells and blades | The heat-coloured curve when it has learned something new; the bright stretch used in the last hour, marker, rings |
| **Network** | Laptop, router, globe | Mirrored traffic, the links and their labels |
| **Disk** | Drive frames | Used and purgeable space, read and write lines |
| **Battery** | Shell, charger and Mac cards | Where power flows and how much, charge, forecast, marker |
| **Settings map** | The Overview parts, smaller | Parts that are not watched lose their colour |

**Any chip can be drawn.** `DieLayout` places as many cores as the Mac has. The "i" says that the layout is an illustration.

**Fans and flowing power.** On the canvas the blades turn and the dots between charger, Mac and battery move all the time. In the app they stand still unless 10.2 shows that moving them stays inside the limits below. Rings, numbers and the direction of the line carry the reading either way.

## 3. How a picture reaches the screen

Each picture is three layers on top of each other:

| Layer | Content | Drawn |
|---|---|---|
| **Back** | The light, the cards and everything fixed below the reading | Once per size, mode and display scale, off the main thread, then kept as an image |
| **Live** | Only what the reading changes | When that reading arrives |
| **Front** | Edges and highlights that lie over a reading | Once, like the back |

That is why rich detail should cost almost nothing while the panel is open: two hundred lines or two are the same image.

| Piece | Where |
|---|---|
| Core layout, cells, heat contours and the outline of each Mac as plain geometry. Pure and tested | `Sources/iStatsCore/Drawing/` |
| The light, frosted card and tinted part, heat colours, grain and glow in one place | `iStats/UI/Cutaway/Drawing/Finish.swift` |
| One file per part, each with its back, live and front layer | `iStats/UI/Cutaway/Drawing/Parts/` |
| The three layers, and keeping and releasing their images | `iStats/UI/Cutaway/Drawing/{LayeredPicture,PictureCache}.swift` |

Everything is drawn by code. There are no image files, so it is sharp on every display and adds almost nothing to the app's size.

## 4. Energy rules

1. **Still until something changes.** With no new reading and no pointer movement, the app draws nothing. No timers, no repeating animations.
2. **Fixed parts are never redrawn** while a panel is open. Only its live layer changes, and only the part whose reading changed.
3. **One short transition per reading,** at most 0.25 s and 30 frames a second, and only on what changed.
4. **No live effects.** No blur, shadow or system glass at run time. The frosted look needs none: the light behind a card is already soft, so a translucent fill looks the same as a blurred one. Shadows and glow are drawn into the layers as plain gradients and strokes.
5. **Nobody looking, nothing drawn.** Covered window, sleeping display, another user, or paused.
6. **Low Power Mode, a hot Mac or Reduce Motion:** no transitions. The picture looks the same.
7. **Images are released** 30 seconds after the panel closes.
8. **Heat contours** are recalculated only when a sensor moved by at least 1 °C.

| Limit | Value | Compare with |
|---|---|---|
| App processor time, open panel, one reading a second | 3% of one core; 4% on History. Measured over 40 seconds: in short runs, opening the panel decides the result. While the pointer moves over a chart up to 6% (accepted at Gate 3) | 1 to 4% after #39 |
| Display system (WindowServer) for an open panel | No more GPU time than empty glass in the same run, over a still and a moving background | Measured in 10.0: glass adds 4.4 and 6.7 points, empty solid 2.7 and 2.9 |
| Reading apps in the background | 0.1% of one core | 0.053% every 30 s (10.0) |
| Drawing the back and front layers | 60 ms, off the main thread | — |
| From click to complete picture | 150 ms | — |
| Extra memory with a panel open | 40 MB, back to within 5 MB of before 60 s after closing | One full layer is about 3 MB at 2x |

If a panel misses a limit, remove its transition first, then simplify its live layer. The fixed detail is the last thing to cut, because it is not redrawn.

## 5. Panel

| Part | Size |
|---|---|
| Panel | 420 × 788 pt, corner radius 18, opaque |
| Header | 46 pt, drawn on the light |
| Picture | Fills the space above the tabs on Now; on other tabs only the headline stays. Temperature keeps its map on Sensors. Change takes 0.22 s, or none with Reduce Motion. The cards move with the edge of the picture and do not fade into each other |
| Tabs | One pill, 34 pt high, with a raised selected segment |
| Cards | 14 pt from the sides, radius 24, 10 pt apart; the area scrolls |
| Bottom bar | A floating frosted bar, 54 pt high with radius 27. Up to 9 items, icon above live reading. The selected item is a filled circle: the category colour in light mode, white in dark mode |

If the screen is shorter, the picture shrinks to its small size before the cards lose height.

**Tabs**

| Panel | Tabs |
|---|---|
| Overview | none |
| CPU, Memory, GPU | Now, Apps, Details, History |
| Temperature | Now, Sensors, History |
| Fans | Now, Details, History |
| Network | Now, Connection, History |
| Disk | Now, Apps, Volumes, Health, History |
| Battery | Now, Charger, Apps, Health, History (without a battery: Now, Apps, History) |

History opens on 15 minutes, as on the boards, until the user chooses another range.

## 6. Type

The system typeface everywhere, so the app feels native and needs no font file. Large numbers use the same plain design, as the approved boards show it (Gate 4, 2027-01-01; before: rounded). Letters are drawn without the font smoothing of macOS, which makes light text heavier than on the boards. Main number 62 pt semibold with tight spacing (56 on Temperature); its unit is clearly smaller and quieter. Card titles 13 to 14 semibold, body 13, small 12, smallest 11. Digits are tabular wherever they change. Identifiers such as IP addresses stay in SF Mono.

## 7. Colours

Text, lines and fills of a panel are mixed from its accent, so each panel stays in one family. The formulas are in `theme.js` (`skin`).

**The light**, light mode:

| Category | Base | Left | Upper right | Below | Accent |
|---|---|---|---|---|---|
| CPU | `#EDE8FF` | `#B9A6FF` | `#E3CCFF` | `#BFD4FF` | `#5A3DF0` |
| Memory | `#E2F6F1` | `#8AE2D2` | `#C6F1CF` | `#B2DDFB` | `#0A7F70` |
| GPU | `#FFE9F3` | `#FFABD4` | `#FFD3BF` | `#E0C9FF` | `#C81F78` |
| Temperature | `#FFF0E3` | `#FFC79A` | `#FFE3A6` | `#FFC6C6` | `#C4430E` |
| Fans | `#E6F1F8` | `#A9D6F1` | `#C3ECEE` | `#C9D4F8` | `#1B72A1` |
| Network | `#E4EEFF` | `#9FC5FF` | `#BDE7FF` | `#D0C9FF` | `#1D62DF` |
| Disk | `#E3F6E7` | `#A0E4AF` | `#D6F2AE` | `#AFE8DB` | `#25803B` |
| Battery | `#F3F8DA` | `#D2EC80` | `#FBE796` | `#B9ECB6` | `#4B7D0C` |
| Overview, Settings | `#EBEEF6` | `#C2CEF2` | `#E2D4F6` | `#C2E4EF` | `#3A4468` |

**The light**, dark mode:

| Category | Base | Left | Upper right | Below | Accent |
|---|---|---|---|---|---|
| CPU | `#130C33` | `#5A3BDE` | `#7A3FD0` | `#26359C` | `#B4A2FF` |
| Memory | `#052420` | `#0B7266` | `#197553` | `#14507E` | `#58DCC7` |
| GPU | `#2A0719` | `#B01F68` | `#A63E3A` | `#5A2596` | `#FF8CC5` |
| Temperature | `#260D08` | `#A83A18` | `#9A5214` | `#6E1B40` | `#FF9F6B` |
| Fans | `#081A26` | `#19628A` | `#19797F` | `#283D81` | `#7FCDF3` |
| Network | `#071430` | `#2251C6` | `#1774AF` | `#4532A7` | `#8BB8FF` |
| Disk | `#061E0E` | `#176B31` | `#3E6819` | `#0C5448` | `#79DD93` |
| Battery | `#121D06` | `#4A6D0C` | `#5E6414` | `#185C30` | `#C6E55E` |
| Overview, Settings | `#10131C` | `#35426F` | `#4B3768` | `#1E4B5E` | `#AEBBE8` |

| Role | Light | Dark |
|---|---|---|
| Text | accent mixed 80% to `#0B0B14` | dark accent mixed 93% to white |
| Second text, on a card | accent mixed 66% to `#34343F` | dark accent mixed 76% to white |
| Second text, on the light | accent mixed 62% to `#15151D` | dark accent mixed 76% to white |
| Second text, on the time range control and in the "Find an app" field | as on the light | as on a card |
| Card | white at 62% | white at 7.5% |
| Solid card, for sheets that slide over | base mixed 72% to white | base mixed 12% to white |
| Track | accent at 13% | white at 13% |
| Time range control and "Find an app" field | the track | the card, with its lit edge on the time range control |
| Selected tab | white | white at 8%, with the lit edge |
| Selected time range | white | white at 6%, with the lit edge |
| Lit edge | none | a line inside the top, white at 14%, and a 1 pt ring, white at 5% |
| Hairline | text colour at 12% | white at 12% |
| App tones 1, 2, 3 | accent, then 44% and 70% to white | white, then dark accent mixed 24% and 50% to the base |
| Fan curve and heat | `STOPS` and `SCALE` in `art.js` | the same |

Tiles in Overview and the Settings map use brighter hues in light mode (`BR` in `theme.js`) and the dark accents in dark mode.

An app keeps its tone while a panel is open, even when the ranking changes. Because the tones are close, every series is also named in the rows below its chart. Text uses text colours, never a series colour. Warnings always carry an icon or word as well as colour.

**Contrast is measured on the drawn pixels,** because text sits on a changing light. Text needs 4.5 to 1 and large numbers 3 to 1, on every tab, with every time range selected, and with an alert or a pause strip above the tabs (never both at once), except what is dimmed behind an open app card. The first check only covered the first tab of each board; on the others the picture is small and text lies on the brightest part of the light, where dark mode failed. The owner approved the corrected dark values above on 2026-12-30 (measurements: [`10-10.8-contrast-findings.md`](../../handoffs/10-10.8-contrast-findings.md)). In dark mode the names inside the core cells ("E4") use the main text colour, like the numbers, instead of the second one shown on the boards: on the brightest spot they had only 4.05 (approved at Gate 2). White text on a fill needs a deep fill: dark mode uses darker fills than the accents for this reason.

**Marks** such as lines and fills need 3 to 1 on a card. App tones 2 and 3, and accent marks in dark mode, are exempt where a label or row names them: they are steps of one colour, and the name and number carry the information. A mark without a label is not exempt. One more accepted exception: the light CPU accent directly on its light is 2.97 on the brightest spot.

## 8. Panels

**Overview.** The opened Mac. Its parts carry fan speeds, network traffic, CPU load with the busiest app, GPU load and watts, memory, disk space, the hottest part, and the battery with today's charge and forecast. A part with an alert carries the lamp. Every part opens its panel. Below it, one sentence that links to a problem, such as "All running well. Your Samsung T7 is nearly full." Then "Who is using what": a table of apps against CPU, memory, GPU, disk and power. Every cell shows the real number on a tint of the column's colour, stronger for a larger share; a cell without use stays empty. A click on a row opens the app card. There is no alert ribbon here: the sentence and the lamps tell it.

**CPU.** The chip: one cell per core, grouped by cluster, each drawing its own last minute and percentage. Selecting a core shows its cluster and clock. *Now:* the last minute stacked by app (top three and everything else; 100% is one core). Each row shows the change since a minute ago before its value, such as "+91". Scrubbing changes the rows. *Details:* apps, macOS and idle; load against the number of cores, with one sentence that says whether anything has to wait; clusters; a minute per core.

**Memory.** Four packages whose cells are Apps, Wired, Compressed, Cached and Free. Selecting a kind turns the others down. *Now:* one hour of memory in use, amber where macOS called the pressure tight, because macOS reports three levels of pressure and no percentage. Then apps as blocks sized by memory, with a badge such as "+0.8" for growth in the last hour. The first 10 minutes of an app do not count as growth. *Details:* swap in and out, wired, compressed, active, inactive. At least three apps have a name. If that draws them larger than their share, the card does not say that it is to scale.

**GPU.** The chip draws the last minute of renderer and tiler in lit cells. Beside it, Tiler → Renderer → Display; below, power, temperature and memory. *Now:* the last minute of each app as a small curve; graphics memory. *Details:* engines, device, displays, driver resets.

**Temperature.** The Mac you own, seen from above with its lid off, with heat contours under its parts. Each part carries its own name and temperature, such as "Memory 44°". Selecting a part selects the reading. Scale 20 to 105 °C, or to the next ten above a hotter hot spot, with each part's own warm and hot limits (#38), and the lowest and highest of the day (see "Words for time"). Hot spots on the chip count as the hottest sensor (owner, 2026-12-31): when one is hottest, the headline names it, no part is raised, and the warm and hot limits are left out, because they are for parts. *Now:* 30 minutes of heat above app activity on the same timeline.

| Mac | What the picture shows |
|---|---|
| MacBook Pro | Hinge at the top, a fan in each upper corner, the chip between them with memory at its sides, the ports at both edges, six battery cells around the trackpad, speakers down both sides |
| MacBook Air | Hinge at the top with the speakers beside it, the board as a strip below it, two wide battery cells, then two more beside the trackpad. No fans |
| Mac mini | A small square. The power supply is a board that spans the case at the back, one fan lies in its own layer over it, the chip in front of the fan, storage on the right, ports at the back and front |
| Mac Studio | Two large fans across the back, one wide chip ringed by memory, storage in the front corners |
| iMac | From the front, without its screen: a speaker chamber in each upper corner, the small board in the chin with a fan at each end, the stand below |
| Mac Pro | No drawing of its own for now. It gets the Mac Studio's picture and keeps its own name: `MachineFamily.drawn` returns `.macStudio` for `.macPro`. The Studio's picture has two fans, so if the Mac has more, it shows the two fastest and the Fans panel lists all of them |
| Unknown or future Mac | By what it has: a battery means the MacBook outline, no battery the mini outline. Only parts with a sensor are named |

The layouts are simplified. Positions follow the real machine; shapes do not copy it. A part without a sensor, such as the mini's power supply, has a name and no number.

**Fans.** Speed against heat, drawn as a line that turns from blue to red across the zones Quiet, You can hear them and Loud. The line has the S-curve of the board, scaled to the fan's own range (owner, 2027-01-01: "Like my design"). It is bright where it was measured on this Mac and dashed where it is an estimate. The marker always sits on the curve, at the average heat of the last minute, because fans do not answer short peaks; the number is the real reading. Pointing at the line reads "If it reaches 75°: about 4,200 RPM". The axis ends at "100° peak", because the heat is that of the hottest sensor. *Now:* both fans with a ring that shows how much of their range they use, then processor power by app. *History:* speed and heat as two charts.
- Zones start at 36% and 69% of the fan's own range, which gives 3,000 and 4,500 RPM for the board's fan of 1,350 to 5,900. Their lines are at the same height for every fan. Without a known range, use 3,000 and 4,500.

**Network.** Down and up numbers over five minutes of mirrored traffic on one scale. Scrubbing changes the numbers. The route is This Mac – Wi-Fi 88% – router – 14 ms – Internet. *Now:* response time with slow moments marked, "Good enough for" (video calls, online games, 4K video), session totals, local address with Copy. *Connection:* signal, noise, link speed, gateway, DNS, interfaces. The traffic of a VPN is counted once, in the port that carries it.

**Disk.** The startup drive's cells filled by used and purgeable space; external drives beside it; read and write with operations per second. *Now:* each app's reads and writes from the same starting line. *Volumes:* Finder and Eject. *Health:* wear, data written, hours, temperature. The percentages in the picture and on Volumes leave purgeable space out; the bottom bar, the menu bar and the alert count it as used (owner, 2026-12-31).

**Battery.** The headline is **what the Mac is using now, in watts**, with where it comes from and how long it lasts. Below it, the flow of power: charger → Mac → battery, with the watts on each line and the direction it runs. Then today's charge from left to right, continued as a dotted forecast; pointing reads any time.
- *Now:* "Where the power goes" (CPU, GPU, "Screen and the rest"), then "What quitting an app buys you", such as "+2 h 1 m"; selecting it redraws the forecast, with the first one as a thin line. The gains are "About, at least", because graphics are not counted. Quit is separate and asks first, because it can quit several apps at once. Then what keeps the Mac awake. While plugged in, "If you unplug" replaces the gains. With a charger that is too weak, "What would help" names a charger size or an app.
- *Charger, connected:* its name and size, when it was plugged in, watts arriving out of what it can give, and a verdict: "Strong enough", "Plenty" or "Too weak". Then where it goes (running the Mac, into the battery) and the connection: type, agreed volts and amps, arriving volts and amps, other voltages it offers.
- *Charger, not connected:* the last charger since iStats started: when it was unplugged, its size, how much it added, highest power. Accessories' batteries are listed here in both cases.
- *Charging* adds the time to full. *Full* says that the charger only runs the Mac.

| State | Flow | Verdict |
|---|---|---|
| On battery | battery → Mac | — |
| Charging | charger → Mac, charger → battery | Strong enough |
| Full, or on hold | charger → Mac | Plenty |
| Charger too weak | charger → Mac, **battery → Mac** | Too weak: the battery is helping. Amber, with an icon |

"Too weak" means that the battery gives power while a charger is connected, for at least a minute.

**App card.** Slides over any panel: icon, number of processes, uptime, one-line verdict, five readings over time, the processes inside it, and the actions.

**Words for time.** Readings are only in memory. A panel says "today" only if iStats has been reading since midnight, and otherwise since when, such as "since 09:12".

**Age of app rows.** Apps are read every 2 seconds and the rest every second, so app rows may be up to 2 seconds older than the number at the top.

**Power without a battery** shows watts by part as on the board `A-Power`, without the outline of the Mac. The outline belongs to Overview.

## 9. Settings

Window 1000 × 740 pt, at least 900 × 620, so that the map is never cut. Left: search, The basics, Menu bar, Alerts, the opened Mac as a map of the categories, About. Parts that are not watched lose their colour. Right: one page with a large heading and sentences whose values are pills, such as "Tell me when CPU stays above **90%** for **30 seconds**". The words on a pill have a contrast of at least 4.5 to 1; where an accent does not reach that, they get a little darker, or lighter in dark mode.

- **Menu bar:** a preview on a light or dark desktop, chips to remove and reorder, the presets Minimal, Everyday and Everything, colour, and a gallery whose cards say "Add" or "In your menu bar". The page says how wide the pieces are together. In dark mode the pieces of Memory, Disk, Fans and Battery are a little darker than drawn, so that white words reach 4.5 to 1. "Everyday" is the existing `balanced` preset with a new title.
- **Alerts:** each rule is a sentence. CPU, memory and temperature show the last hour against the limit and "Would have told you once in the last hour". Disk and battery show where things stand now. A limit is tried while it moves and stored when it is let go, so that no alert fires at a value on the way. The disks an alert is not about keep 95% of their colour (drawn: 85%), so that white words stay readable.
- The map is never the only way to a category: each part is a labelled button in reading order, and search finds every page.
- The map has the outline of the Mac you own. On a Mac mini, a Mac Studio and an iMac, Power takes the battery's place, and rules about the battery are left out. A MacBook Air has no fan part and no fan settings; its other parts are larger instead.

## 10. Other Macs and other moments

Approved boards: `Main-Air`, `Main-Mini`, `Main-Studio`, `A-Temperature-*`, `A-Fans-None`, `A-Power`, `A-CPU-Many`, `A-Battery-Weak`, `*-Missing`, `*-First`, `*-Paused`, `A-Settings-Mini`, `A-Settings-Studio`; and since Gate 2 `Main-iMac`, `A-Settings-Air`, `A-Settings-iMac`. There is no board for Intel without clusters, missing charger details, a gap in a range, or Increase Contrast; the text below decides.

| Case | What changes |
|---|---|
| No fans | Overview is drawn without fans, and the space goes to the chip. The Fans panel says this Mac cools itself without fans and links to Temperature |
| One fan | Centred in the mini's picture. A Mac with fewer fans than its picture (some MacBook Pro and iMac models have one) shows the fan it has in its place and leaves the other place empty |
| A fan that the picture does not show | An Intel MacBook Air has one. The picture stays without it; the Fans panel still lists it |
| No battery | Overview shows power by part in the battery's place, in the outline of this Mac. The panel is called Power: whole-system watts by part, no charge, no time gained. The bottom bar has no battery item and none for Power, so nothing is selected there while this panel is open; it opens from Overview |
| More than 16 cores | Smaller cells without percentages; pointing at a core shows it |
| No cluster information (Intel) | One group called Cores |
| Charger details missing | The rows without a reading are left out. Watts in use stay |
| Reading missing | That part stays empty, with "—" and the reason. Never 0 |
| First seconds | The fixed picture and "Taking the first reading" |
| Nothing recorded for part of a range | Empty space, not a line at zero |
| Paused | The parts keep their last reading, dimmed. A frosted bar above the tabs says "Paused at 14:32" with Resume. While it shows, it takes the place of an alert strip, and on Overview that of the sentence above the table. It is glass like the cards, never yellow: yellow is for warnings |
| Increase Contrast | Solid hairlines, no translucent text, an edge around cards, parts and controls that work |
| Reduce Transparency | Solid cards and parts |
| Differentiate Without Color | The second line in a History chart is dashed |
| VoiceOver | Reads the opened Mac row by row from the top |
| Reduce Motion | No resizing, moving in or transitions |
