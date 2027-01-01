# ADR 0018 — Live Alerts

**Status:** Accepted
**Date:** 2026-12-24
**Amends:** [ADR 0017](0017-production-behavior.md) (alerts).

## Context

An alert was only a banner. If macOS blocked banners, rules were not evaluated at all. Once a banner was gone, nothing in the panel said the problem was still there. All five alert categories were observed even with every alert off. A failed reading counted the previous value again.

## Decision

1. **Going on and announced are separate.** `AlertRuleState.activeSince` says since when a condition holds. The cooldown only holds back banners.
2. **Evaluating does not need permission.** The panel shows alerts even when macOS blocks banners. Permission is checked again when iStats becomes active, when the Notifications page opens, and before each banner.
3. **Only enabled alerts are observed.** Categories without an enabled alert have no subscription. Nothing is observed while alerts are off or sampling is paused.
4. **One log.** `MetricsCoordinator.alertLog` (`AlertLog`, at most 20 records, in memory only per ADR 0006) feeds the panel and Settings. It is written when an alert begins, ends or is hidden, not on every reading.
5. **The panel says what is up.** A ribbon in the category's panel, one on Overview, and a dot on the category's icon. Hiding a ribbon lasts until the alert's next banner. A full battery gets a ribbon but no dot.
6. **A failed reading ends an alert.** So does changing its limit, turning it off, or pausing. If the condition is still there later, the panel shows it again without a second banner.

## Consequences

- A value that returns within 15 minutes, before its next banner is due, continues its previous record.
- Alerts are gone when iStats quits. A banner in Notification Center stays after the condition clears.
