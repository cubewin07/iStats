# ADR 0015 — Rings Popover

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

## Consequences

- Home shows the present only; the past is one click away.
- Metrics can no longer be compared on one time axis.
