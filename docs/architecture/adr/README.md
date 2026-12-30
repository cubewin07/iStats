# Architecture Decision Records (ADRs)

An ADR captures one significant decision: the context, the options considered, the choice, and the consequences. They are numbered and immutable — if a decision changes, add a new ADR that supersedes the old one rather than editing history.

## Format

Each ADR uses this structure:
- **Status** — Proposed / Accepted / Superseded by ADR-XXXX
- **Context** — the forces and constraints at play
- **Decision** — what we chose
- **Options considered** — alternatives and why they lost
- **Consequences** — the tradeoffs we now live with

## Index

| ADR | Title | Status |
|-----|-------|--------|
| [0001](0001-language-and-ui-stack.md) | Language and UI stack | Accepted |
| [0002](0002-threading-and-scheduling-model.md) | Threading and scheduling model | Accepted |
| [0003](0003-thermal-fan-data-source.md) | Thermal, fan, and GPU data sources | Accepted |
| [0004](0004-privilege-and-fan-control.md) | Privilege model and fan control | Accepted |
| [0005](0005-sandbox-and-entitlements.md) | App Sandbox and entitlements | Accepted |
| [0006](0006-telemetry-privacy-no-persistence.md) | Telemetry privacy / no persistence | Accepted |
| [0007](0007-per-category-menu-bar-items-and-popovers.md) | Per-category menu bar items and dedicated popovers | Accepted (Partially superseded by ADR 0008) |
| [0008](0008-purpose-driven-widgets-and-tabbed-popovers.md) | Purpose-driven widgets and tabbed category popovers | Accepted (Presentation layer superseded by ADR 0009) |
| [0009](0009-instrument-design-language-and-glass-panels.md) | "Instrument" design language and glass panels | Accepted (Chart engine, motion, and panel polish refined by ADR 0010; shell, footer, and page rules amended by ADR 0011) |
| [0010](0010-time-domain-chart-engine-and-synchronized-panel-motion.md) | Time-domain chart engine v3, synchronized panel motion, and Instrument 2 polish | Accepted |
| [0011](0011-native-premium-redesign.md) | Native-premium redesign: category identity, navigable popover, per-category Settings | Accepted |
| [0012](0012-github-self-updater.md) | GitHub self-updater, embedded relaunch helper, and release contract | Accepted |
| [0016](0016-signature-visuals.md) | One signature visual per category, and slower background reading of slow sensors | Accepted |
| [0017](0017-production-behavior.md) | Behavior on other people's Macs: memory, sleep, login item, updates, signing | Accepted |
| [0018](0018-live-alerts.md) | Live alerts | Accepted |
| [0019](0019-cutaway-redesign.md) | Cutaway redesign: drawn parts, solid panels, app history, quitting apps | Proposed |
