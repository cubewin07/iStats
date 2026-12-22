# ADR 0014 — "Rewind": One Surface, One Shared Timeline

**Status:** Accepted
**Date:** 2026-12-22
**Supersedes:** the popover and Settings layouts of [ADR 0013](0013-quiet-instrument-redesign.md) (Overview, one page per category, four Settings tabs). Its data sources, minute history and schema v3 stay.
**Preserves:** [ADR 0004](0004-privilege-and-fan-control.md), [ADR 0006](0006-telemetry-privacy-no-persistence.md).

## Context

People open a monitor because something just happened: the fans spun up or the Mac stuttered. The one-page-per-category popover showed the present on seven near-identical pages. It could not say which app was busy a few minutes ago, because apps were only sampled while the popover was open. Overview sparklines were scaled to their own maximum, so 2% CPU could look like 90%.

## Decision

1. **One surface.** Every metric is a lane on one time axis. There are no pages; a lane opens in place and the window keeps its height.
2. **Fixed scales.** Percent lanes run 0 to 100, heat 30 to 110 °C, network and disk use a fixed logarithmic scale. A lane never rescales to its own data.
3. **One playhead.** Pointing at the timeline moves every value, the summary and the app list to that moment.
4. **Color means a problem.** Bars are graphite and turn warm only where the value was a problem. CPU and GPU load is at most a warning; critical is reserved for memory pressure, heat and battery.
5. **Apps are recorded in the background**, every 30 seconds, and helpers are folded into the app that contains them. App CPU is shown as a share of the whole Mac so it can be compared with the CPU lane.
6. **Careful wording.** The summary names an app only when it accounts for more than half of the load.

## Privacy

The record of busy apps lives in memory for at most 24 hours. It is never written to disk or sent anywhere, quitting erases it, and the user can turn it off or clear it.

## Consequences

- Rewind is empty just after launch.
- Background app sampling costs CPU while the popover is closed; a test holds it to a budget.
- Processes that start and quit between two samples can be missed.
- WebKit content processes are matched to their app through `responsibility_get_pid_responsible_for_pid`, which is not in the public SDK. Without it they are listed on their own.
