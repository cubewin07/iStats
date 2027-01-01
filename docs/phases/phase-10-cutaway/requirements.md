# Phase 10 — Cutaway — Requirements

Each row is a feature of the design in [`design.md`](./design.md). **Data** says whether the reading exists today: *ready*, *derive* (new maths on existing readings) or *new* (new reading or storage).

## R1 Every popover

| Id | Feature | Data | Task |
|---|---|---|---|
| R1.1 | Detailed live picture on the light of its category, tabs, scrolling cards, bottom bar. The picture shrinks on other tabs | ready | 10.9 |
| R1.2 | Bottom bar: Overview and each enabled category, each with a live reading and an alert dot | ready | 10.9 |
| R1.3 | Header: pause, Settings, pin, more menu with the update dot and Quit | ready | 10.9 |
| R1.4 | Paused, turned off, waiting for a first reading and unavailable each look different and say why | ready (#38) | 10.9, 10.21 |
| R1.5 | Alert ribbon with an action and Hide | ready (ADR 0018) | 10.9 |
| R1.6 | Explanations behind "i" buttons, searchable help, shortcuts | ready (`MetricGlossary`) | 10.9 |
| R1.7 | Existing shortcuts keep working: ⌘1 to ⌘9, ← →, ⌘C, ⌘P, ⌘W, ⌘, and ⌘Q | ready | 10.9 |
| R1.8 | History over 1 min, 5 min, 15 min, 1 hour and 24 hours, with scrubbing and lowest, average, highest and now | ready | 10.10 |
| R1.9 | Light and dark | — | 10.8 |

## R2 Apps

| Id | Feature | Data | Task |
|---|---|---|---|
| R2.1 | Table of all apps with CPU, memory, GPU, disk and power; search and sort | new (full list) | 10.4, 10.11 |
| R2.2 | App card: five readings over time, helper processes, uptime, one-line verdict | new | 10.4, 10.5, 10.11 |
| R2.3 | Quit, Force Quit with Option, Show in Finder, Activity Monitor. System apps say why they cannot be quit | new | 10.11 |
| R2.4 | Reads and writes per app, separately | new (split the counter) | 10.4 |
| R2.5 | Memory growth in the last hour | new | 10.5, 10.6 |

## R3 Panels

| Id | Panel | Features | Data | Task |
|---|---|---|---|---|
| R3.1 | CPU | Chip with each core's last minute; smooth stacked app chart; work, load and clusters | derive, plus the efficiency clock (new) | 10.7, 10.12 |
| R3.2 | Memory | Four packages with cells by kind; one hour of pressure; app blocks by size with growth; swap and page details | derive; pressure history new | 10.5, 10.13 |
| R3.3 | GPU | Renderer and tiler minute; pipeline; a curve per app; engines, device, displays, resets | derive; engine history new | 10.5, 10.13 |
| R3.4 | Temperature | Heat on the named parts of **the Mac you own** (MacBook, mini, Studio and others); scale; what warmed it up; sensor list | history per part and machine name new | 10.5, 10.7, 10.14 |
| R3.5 | Fans | Speed against heat as a heat-coloured line across noise zones; both fans with their range; heat by app; separate histories | curve new | 10.6, 10.14 |
| R3.6 | Battery | Watts in use as the headline; flow between charger, Mac and battery; charge with forecast; power split; time gained by quitting; sleep blockers; health; charging and full views | derive | 10.6, 10.15 |
| R3.6a | Charger | Size and name, watts arriving, verdict (strong enough, plenty, too weak), into the Mac and into the battery, agreed and arriving volts and amps, other voltages, plugged in since; the last charger when none is connected; accessories | new | 10.7, 10.15 |
| R3.7 | Network | Mirrored traffic; route; response time; good enough for; connection details; interfaces; copy address | response history new | 10.5, 10.16 |
| R3.8 | Disk | Drives; read and write per app; purgeable; volumes with eject; health | purgeable new | 10.7, 10.16 |
| R3.9 | Overview | Opened Mac with live parts; one-sentence summary; apps against five readings | derive | 10.17 |

## R4 Settings

| Id | Feature | Data | Task |
|---|---|---|---|
| R4.1 | Search, large headings, fill-in sentences, the opened Mac as the category map | ready | 10.18 |
| R4.2 | Basics: refresh, Low Power Mode pause, start at login, Dock icon, updates, units, reset | ready | 10.18 |
| R4.3 | About: update, privacy, diagnostics, welcome tour | ready | 10.18 |
| R4.4 | Menu bar: preview, add, remove, reorder, presets, colour, gallery | ready | 10.19 |
| R4.5 | Category pages: watch switch, widgets, options, default history range, alerts | ready | 10.19 |
| R4.6 | Alerts: sentence rules, last hour against the limit, test, repeat, recent log | replay new | 10.6, 10.20 |

## R5 Qualities

| Id | Requirement | Task |
|---|---|---|
| R5.1 | An open panel uses at most 3% of one core at one reading per second, 4% on History (`testOpenPanelCost`, release build). While the pointer moves over a chart, up to 6% is accepted | 10.12 to 10.17, 10.24 |
| R5.2 | Background app reading adds at most 0.1% of one core on average | 10.0, 10.5 |
| R5.3 | Text contrast is at least 4.5 to 1 in both modes, also on a full picture; no text below 11 pt in panels | 10.3, 10.8 |
| R5.4 | Everything works by keyboard and VoiceOver; Reduce Motion and Increase Contrast are respected | 10.21 |
| R5.5 | Works without fans, without a battery, and on a display 800 pt tall | 10.21 |
| R5.6 | Saved preferences survive: widgets, order, alerts, units, last tabs and pinned positions | 10.9, 10.23 |
| R5.7 | The display system spends no more GPU time on an open panel than on empty glass in the same run | 10.2, 10.24 |
| R5.8 | Memory, drawing time and opening time stay within the limits in [`design.md`](./design.md) §4 | 10.2, 10.3, 10.24 |
| R5.9 | An open panel draws nothing between readings | 10.2, 10.24 |

## R6 Honest numbers

The interface must not claim more than iStats knows.

1. "Today" and longer ranges begin when iStats started. Charts show the gap as empty.
2. Battery forecast, time gained and time to full are estimates and say "about".
3. Noise zones come from fan speed. iStats does not listen.
4. "Good enough for" is judged from delay, loss and the speeds seen so far. It is not a speed test, and says "Not seen yet" when there is no evidence.
5. "What warmed it up" shows two things that happened together. It says "around the same time", not "because".
6. Shares by app cover the processes iStats may read. The remainder is always shown.
7. The fan curve shows only speeds this Mac actually reached. Beyond them the line is dashed.
8. The drawings are illustrations. They follow the layout of this family of Mac, and an "i" says that it is not this exact model.
9. "Last charger" and "plugged in at" cover only the time iStats has been running. If the charger was connected before that, it says "since iStats started".

## R7 Finish

| Id | Requirement | Task |
|---|---|---|
| R7.1 | Every part in [`design.md`](./design.md) §2 has the finish of its reference board: light, depth, structure and clear space behind text | 10.1 to 10.3 |
| R7.2 | The owner approved each drawing before its panel was built | 10.1 to 10.3 |
| R7.3 | Every fill, line and lamp comes from a reading and has a number beside it | 10.12 to 10.17 |
| R7.4 | Any number of cores, fans and drives can be shown | 10.2, 10.3, 10.12 to 10.17 |
| R7.5 | Fixed detail is drawn once per opening, never again with a reading | 10.2, 10.3 |
| R7.6 | All drawings are original: no Apple logos, no traced photos | 10.1, 10.3 |
| R7.7 | The whole app was refined as one product after everything worked | 10.22 |
