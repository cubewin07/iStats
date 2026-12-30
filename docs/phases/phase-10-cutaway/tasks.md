# Phase 10 — Cutaway — Tasks

**Goal:** replace every popover and the Settings window with detailed, live drawings of the Mac that cost little energy. Read [`plan.md`](./plan.md) first.

Do not tick these boxes. Status lives in [`docs/progress.md`](../../progress.md). At a **gate**, work that depends on it waits for the owner.

### Stage A — Look
- [ ] **10.0** [ADR 0019 and measurements](./tasks/10.0-adr-and-measurements.md). Settle the open decisions with measurements before anything is built on them.
- [ ] **10.1** [Reference drawings](./tasks/10.1-reference-drawings.md) · **Gate 1**. Have an approved drawing for everything the app must show, before any of it is written in Swift.
- [ ] **10.2** [The drawing kit, measured on a real screen](./tasks/10.2-drawing-kit.md) · **Gate 2**. Bring the finish of the drawings into Swift, and prove with the CPU picture that it is cheap to keep on screen.
- [ ] **10.3** [All parts](./tasks/10.3-all-parts.md). Draw every other part with the kit, ready for the panels that need them.

### Stage B — Data
- [ ] **10.4** [Full app data](./tasks/10.4-app-data.md). Give the interface every app, not only the top five, with reads and writes apart and the helper processes kept.
- [ ] **10.5** [History in memory](./tasks/10.5-history.md). Remember what the design draws over time: apps for an hour, and the missing series for temperature parts, memory pressure, response time and GPU engines.
- [ ] **10.6** [Calculations behind the pictures](./tasks/10.6-calculations.md). Put every estimate and layout rule in tested, pure code before a view uses it.
- [ ] **10.7** [Charger, machine, purgeable space and cluster clocks](./tasks/10.7-new-readings.md). Read the hardware values the design shows and iStats does not have.

### Stage C — Shell
- [ ] **10.8** [Colours, type and the development switch](./tasks/10.8-tokens-and-type.md). Bring the Cutaway colours and type into code with checks, and a way to see the new interface without shipping it.
- [ ] **10.9** [The panel frame](./tasks/10.9-panel-shell.md). Build the frame every panel shares: light, picture, tabs, cards, bottom bar, header and states.
- [ ] **10.10** [Charts and the History tab](./tasks/10.10-charts-and-history.md). Build the drawings that more than one panel uses, and History, in the finish of [`design.md`](./design.md) §1.
- [ ] **10.11** [App table, app card and quitting](./tasks/10.11-app-table-and-card.md). Answer what each app is doing, from any panel, and let the user stop it.

### Stage D — Panels
- [ ] **10.12** [CPU, the pilot panel](./tasks/10.12-cpu-panel.md) · **Gate 3**. Finish one panel completely, on real readings, so the owner can judge the design on a real Mac before the other panels follow.
- [ ] **10.13** [Memory and GPU](./tasks/10.13-memory-and-gpu-panels.md). Show what fills memory and what the GPU is drawing.
- [ ] **10.14** [Temperature and Fans](./tasks/10.14-temperature-and-fans-panels.md). Show where the Mac you own is hot, what was running at the time, and when the fans will be heard.
- [ ] **10.15** [Battery and Power](./tasks/10.15-battery-panel.md). Say how much power the Mac uses, what the charger gives, how long the battery will last and what would make it last longer.
- [ ] **10.16** [Network and Disk](./tasks/10.16-network-and-disk-panels.md). Show what the connection is doing and good for, and which app is using the drive.
- [ ] **10.17** [Overview](./tasks/10.17-overview-panel.md). The whole Mac at a glance, with a way into every part.

### Stage E — Settings
- [ ] **10.18** [Settings window, The basics and About](./tasks/10.18-settings-shell.md). Replace the Settings window with the sentence style and the opened Mac as its map.
- [ ] **10.19** [Menu bar and category pages](./tasks/10.19-menu-bar-and-category-pages.md). Let people see their menu bar while they arrange it, and find everything about a category on one page.
- [ ] **10.20** [Alerts](./tasks/10.20-alerts-page.md). Set alerts as sentences and see at once whether the limit makes sense.

### Stage F — Finish
- [ ] **10.21** [Other Macs and accessibility](./tasks/10.21-other-macs-and-accessibility.md). Make the design right on Macs and for people it was not drawn for.
- [ ] **10.22** [Refinement](./tasks/10.22-refinement.md) · **Gate 4**. Spend time only on quality, with everything working and in one place.
- [ ] **10.23** [Make Cutaway the default](./tasks/10.23-switch-over.md). Ship one interface: turn Cutaway on for everyone and delete the old one.
- [ ] **10.24** [Verification and report](./tasks/10.24-verification-and-report.md). Show with evidence that the phase does what it promised.

## Exit criteria

- The owner passed all four gates, and no part looks simpler than its reference board.
- Every row in [`requirements.md`](./requirements.md) works on a real Mac, or `report.md` says it was only simulated.
- Every limit in [`design.md`](./design.md) §4 is met on a real screen.
- Each reading was compared with its reference tool.
- Preferences from the previous version survive, and the old interface is deleted.
- Both test suites, the release build and the app build pass.
