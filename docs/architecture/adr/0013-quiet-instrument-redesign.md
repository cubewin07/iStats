# ADR 0013 — "Quiet Instrument": Overview-First Popover, One Page per Category

**Status:** Accepted
**Date:** 2026-12-22
**Supersedes parts of:** [ADR 0008](0008-purpose-driven-widgets-and-tabbed-popovers.md) (tabbed popovers), [ADR 0009](0009-instrument-design-language-and-glass-panels.md) (panel anatomy, category accents), [ADR 0011](0011-native-premium-redesign.md) (icon strip, footer, page switcher, Settings sidebar, category identity color).
**Preserves:** [ADR 0004](0004-privilege-and-fan-control.md) (fans stay read-only), [ADR 0006](0006-telemetry-privacy-no-persistence.md) (history stays in memory), [ADR 0010](0010-time-domain-chart-engine-and-synchronized-panel-motion.md) (chart engine).

## Context

A panel stacked up to eight layers before its content, eight categories times three tabs made about 24 pages, and Settings had 13 sidebar entries, eight of them near-identical. The question the app should answer is "is my Mac OK, and if not, who is causing it?" in one glance and at most one click.

## Decision

1. **Overview is home.** A one-line verdict and one row per category. A row drills into its page; a menu bar widget opens its page directly. No icon strip, footer or tabs.
2. **One page per category:** how much, why, who. Specs sit in one collapsed disclosure.
3. **Seven destinations.** Fans merge into Thermals. The `fan` category, sampler and widgets stay.
4. **Monochrome by default.** Color means status or the single chart accent.
5. **Settings has four tabs:** General, Menu Bar, Alerts, About. Widgets may be combined into one status item.
6. **Longer history.** One-minute min/max/mean buckets give 1 h and 24 h ranges, in memory only.
7. **Preferences schema v3** drops tab memory and maps the fan destination to Thermals.

## Private and undocumented data sources

All run without privileges, off the main actor, and hide their rows when unavailable.

| Data | Source | Risk |
|------|--------|------|
| System watts | SMC key `PSTR` | Key meaning is not documented; range-checked |
| Performance core clock | IOReport (`libIOReport.dylib`, resolved with `dlsym`) and the `pmgr` clock table | Private library |
| GPU use per app | `AppUsage.accumulatedGPUTime` on accelerator user clients | Undocumented registry key |
| SSD health | NVMe SMART log through the `NVMeSMARTLib` IOKit plug-in | Interface not in the public SDK |
| Accessory batteries | `BatteryPercent` on HID event services | Undocumented key; not verified on hardware |

CPU package watts from IOReport read zero on an M4 Pro, even under load, so they are not shown. Per-app network use has no public API and is not shown.

## Options considered

- **Keep the icon strip:** always one click to any page, but nine buttons and no summary.
- **Privileged helper for `powermetrics`:** richer power data, rejected by ADR 0004's no-privilege posture.

## Consequences

- Any private source can disappear in a macOS update; the page then shows less.
- Category colors no longer identify pages.
- `popover` settings stored on menu bar items (`openingTab` and similar) are now ignored.
