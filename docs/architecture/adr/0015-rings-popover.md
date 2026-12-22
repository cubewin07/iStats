# ADR 0015 — Rings Popover, Quiet Menu Bar and Three-Tab Settings

**Status:** Accepted
**Date:** 2026-12-22
**Supersedes:** the popover layout of [ADR 0014](0014-rewind-single-timeline.md) (decisions 1 and 4). Its fixed scales, playhead, background app recording and privacy rules stay.

## Context

The shared timeline put seven gray graphs on one surface. The project owner found it unappealing and chose rings over a tile grid and a plain list.

## Decision

1. **Home is three rings**, CPU outside, then memory and GPU, with the hottest sensor as a number in the middle. Network, disk, battery and the busiest app are one line each.
2. **A ring means a share of a whole.** Network traffic has no maximum, so it never gets a ring.
3. **Choosing a ring or a row opens that metric** in the same window at the same size: its ring, a few facts, its history, and the apps using it. The playhead lives in that history.
4. **Color names the metric.** A ring, bar or value turns orange or red only when it is a problem.
5. **New installs get one quiet menu bar item**: a CPU trace while all is well, the problem's name ("Memory 92%") once it has lasted 10 seconds. A click then opens that metric. Existing users keep their widgets.
6. **Settings has three tabs.** Menu Bar edits the widgets in a mock menu bar. Alerts are sentences, each drawn on this Mac's own history with the number of times it would have fired. General holds the rest, including the former About page.
7. **First run is one screen**: the idea, a menu bar style, open at login. Seeing it again changes nothing unless a style is picked.

## Consequences

- Home shows the present only; the past is one click away.
- Metrics can no longer be compared on one time axis.
- The alert count comes from one-minute averages, so it is approximate for rules shorter than a minute. Disk space and single sensors are not recorded and show their current reading instead.
- Categories can be turned off but not reordered: the rings have fixed places.
- Category labels in the menu bar are cached outlines. Laying them out as attributed strings on every redraw crashed once inside CoreText. The cause was not proven, so this lowers the exposure rather than explaining it.
