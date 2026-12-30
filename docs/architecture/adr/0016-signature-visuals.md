# ADR 0016 — One Signature Visual per Category

**Status:** Accepted
**Date:** 2026-12-22
**Amends:** [ADR 0011](0011-native-premium-redesign.md). The panels, tabs, Overview grid and Settings stay as they are.

## Context

Two full redesigns (branch `feature/quiet-redesign`, ADRs 0013 to 0015) were rejected by the project owner, who asked for the existing design with light changes and more variety between categories. In the existing design every Overview tile was the same line graph, and every panel opened with a number over a line.

## Decision

1. Each category gets one picture, drawn both on its Overview tile and at the top of its Now page: memory cells, GPU columns, a heat strip, fan dials, disk activity bars, a battery. The battery sits beside the percentage, because a row of its own only repeated it. CPU and Network keep the line graph.
2. The line graphs of the other categories stay on their Details and History tabs.
3. Pictures use fixed scales, so an idle Mac looks idle.
4. Temperature, fans and power are read every 6 seconds while every panel is closed, and at the refresh setting while one is open. Temperature is the most expensive reading.
5. Category labels in the menu bar are cached outlines. The former text drawing crashed once inside CoreText; the cause was not proven.

6. App lists name the outermost `.app` that owns a process, so helpers count toward their app. CPU, memory, GPU, disk and battery each list their own busiest apps, sampled only while such a panel is open.
7. Memory status follows macOS memory pressure only. Swap in use at normal pressure is ordinary and no longer changes any color.
8. Menu bar graphs use a fixed scale, rings carry their category symbol, and the battery shows its charge. A `cells` style draws one column per CPU core, or a memory grid.
9. Settings has no Appearance page. Widget color lives in Menu Bar. The two start-page settings are gone, because panels already reopen on the last page viewed.
10. Status items are named after their widget. Unnamed items made macOS restore positions by creation number, so the widgets changed places at every launch. A new order from Settings recreates the items under new names; Cmd-drag still works as before.
11. A value appears once per page. The thermal spectrum, the fan sliders, the GPU engine bars and the storage legend repeated numbers already on screen, so they are gone.
12. Overview names the busiest apps, and Temperature and Fans list them as the likely cause. The process sampler therefore also runs while one of those three is open.
13. The footer no longer says "Updated · every 2 s" (ADR 0011). It shows one fact per popover: connection and latency, load, available memory, GPU memory, the hour's peak temperature or fan speed, Wi-Fi signal, SSD wear, battery health. It is blank on a page that already lists that value, and still says "Paused" when paused.

## Consequences

- Readings per app for GPU, disk and energy, the CPU clock and SSD health come from undocumented or private interfaces. When one is missing its row or list hides.
- A stored `"appearance"` Settings page opens Menu Bar.

- With every panel closed, temperature, fan and battery widgets, and temperature alerts, can be up to 6 seconds behind.
- The heat strip averages readings per time slot, because they are not evenly spaced.
