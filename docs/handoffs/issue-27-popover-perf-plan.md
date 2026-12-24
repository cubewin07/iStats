# Plan — Issue #27: Reduce CPU, GPU, and Power Spike While Popover Is Open

- **Issue:** https://github.com/cubewin07/iStats/issues/27 (`bug`)
- **Scope:** Strictly popover/panel open & switching performance (CPU, GPU, `WindowServer`, and Energy Impact). Does **not** include Issue #28 (*Energy timeline*).

---

## Intent

Eliminate the sustained CPU, GPU, `WindowServer`, and power spike observed whenever an `iStats` category panel (transient or pinned) is open or switching categories, while preserving background PR #11 energy efficiency, Instrument visual fidelity (ADR 0009 / ADR 0010 / ADR 0011), and all threading/privacy invariants (ADR 0002 / ADR 0006).

---

## Current code

Verified against the repository on `feature/popover-and-widget-redesign`:

- **`LiveChart` 60 Hz redraw & offscreen render passes** — `iStats/UI/Instrument/LiveChart.swift`
  - `LiveChart.frameInterval(isPinnedNonKey:)` (`L1892–1894`) drives `TimelineView` (`L1949–1966`) at `1/60 s` (transient/key) or `1/30 s` (pinned non-key), even on slow `5m`/`15m` History charts (`1.15 pt/s` and `0.38 pt/s`) or when `timeline.edge` has already caught up to `targetEdge`.
  - `ChartModel.StepCacheKey` (`L405–416`) includes raw `now: TimeInterval`, causing a cache miss on every tick and re-running `resolveSeries(...)` (`L569–659`), `visibleSlice`, and `updateScales` 60×/sec.
  - `ChartRenderer.buildSeriesGeometry(...)` (`L895–951`) re-solves Fritsch–Carlson splines (`LiveChartMath.smoothSegments`) and rebuilds `strokePath` + `fillPath` every frame; `L929` calls `timeline.value(at: headTimestamp, points: sliced)` → `ChartTimeline.interpolateValue` (`Sources/iStatsCore/LiveChartMath.swift:438`), which runs a second full `O(N)` spline solve per series per frame just to get the head bead's Y position.
  - Every frame opens an outer `context.drawLayer` for `applyLeadingFadeMask` (`L1396–1417`, `L2293`, `L2425`, `L2526`), and Dark Mode opens a nested `context.drawLayer` with `.blur(radius: 3.0)` per series (`L1101–1116`) — up to 3 offscreen render targets × 60 FPS = 180 offscreen GPU passes/sec on stacked/mirrored charts.
  - Unscoped `NSWindow.didBecomeKeyNotification` / `didResignKeyNotification` observers (`L2055–2060`) fire on every window focus change app-wide.
- **Translucent panel & `PanelScaffold` compositing** — `iStats/App/MetricPanel.swift`, `iStats/UI/Panels/PanelScaffold.swift`
  - `MetricPanel` (`L63–65`) is a transparent, shadowed `NSPanel` over `PanelBackgroundView` (`NSGlassEffectView` on macOS 26+ or `NSVisualEffectView` with `.behindWindow` / `.active` at `L284–287`, even for pinned non-key panels).
  - `PanelScaffold` (`L777–785`) unconditionally attaches a `.mask(...)` to the `ScrollView` even when `bodyFits == true` (solid black no-op mask still incurring an offscreen compositing pass around the entire panel body).
- **Secondary continuous animations**
  - `TurbineView` (`iStats/UI/Instrument/Kit/TurbineShape.swift:135–145`): independent `1/60 s` `TimelineView` per spinning fan rebuilding `TurbineShape.path(in:)` (40 trig ops) every frame.
  - `PowerFlowView` (`iStats/UI/Instrument/Kit/PowerFlowView.swift:53–160`): `1/30 s` `TimelineView` wraps both `Canvas` and `.overlay` containing all three `powerNode` views, reconstructs static tracks every frame, and never pauses when all flow edges are `nil`/`0`.
  - `BatteryGlyph` (`iStats/UI/Instrument/Kit/BatteryGlyph.swift:67–83, 117–138`): `.repeatForever(autoreverses: false)` drives Core Animation at 60–120 Hz continuously while charging, uses `.mask(...)`, and lacks `.onChange(of: isCharging)`.
- **Foreground-only sampling & probes**
  - `CPUPanel` (`iStats/UI/Panels/CPUPanel.swift:147–152`) and `MemoryPanel` (`iStats/UI/Panels/MemoryPanel.swift:162–167`) call `coordinator.startProcessDemand()` on the outer panel (active even on `Details` and `History` tabs where `TopConsumersModule` is hidden).
  - `MetricsCoordinator.startProcessSamplingLoop()` (`iStats/App/MetricsCoordinator.swift:571–613`) hops to `@MainActor` every 2 s to snapshot `NSWorkspace.shared.runningApplications`.
  - `ProcessSampler.sample` (`iStats/Sampling/ProcessSampler.swift:52–114`) calls `proc_name` (256 B alloc) and `proc_pidpath` (4096 B alloc) for every non-GUI PID (~400–800 processes) every 2 s, even though `ProcessRanking` (`Sources/iStatsCore/ProcessRanking.swift:92–127`) only groups by `bundleID` (GUI apps) and sorts by CPU/memory + `pid`.
  - `NetworkConnectivityMonitor` (`iStats/Sampling/NetworkConnectivityMonitor.swift:90, 116–120, 214–231`) probes via TCP `NWConnection` every 5 s while the Network panel is open regardless of health or pinned non-key state, and does not cancel in-flight foreground probes on `setForegroundProbing(false)`.
- **Panel open/switch overhead & global mouse monitor**
  - `PanelController.presentTransient` (`iStats/App/PanelController.swift:158–170, 551–555`) builds the full SwiftUI hierarchy twice per open/switch (`measureHeight` via a throwaway `NSHostingController` before `panel.setSwiftUIContent`), and runs animated `setFrame(..., display: true)` (`L544, L582`).
  - `MenuBarController.startScrubbingMonitor` (`iStats/App/MenuBarController.swift:709–762`) runs global/local `.mouseMoved` and `.leftMouseDragged` monitors on `@MainActor`, iterating all `statusItems` and calling `window.convertToScreen(button.convert(...))` on every pixel of pointer motion anywhere on screen.

---

## Approach

### Step 0 — Baseline Profiling & Target Budgets
Capture a 30-second Release-build baseline on Apple Silicon (Light & Dark Mode) with Instruments (**Time Profiler**, **Core Animation / Metal System Trace**, **Energy Log**) + Activity Monitor (`iStats % CPU`, `WindowServer % CPU`) across:
1. Popover closed (idle baseline).
2. CPU panel open (`Now` tab, Dark Mode).
3. Network panel open (`Now` + `History 15m`).
4. Fan panel open (spinning fans).
5. Power panel open (charging).
6. Rapid category switching (5 switches in 3 s).

**Targets (single transient panel open, steady state):**
- `iStats` process CPU: `<= 1.5–2.0%`.
- `WindowServer` incremental CPU delta vs closed: `<= 3–5%`.
- Zero per-frame offscreen Gaussian blur passes; zero periodic `NSWorkspace.runningApplications` polling; zero `proc_name`/`proc_pidpath` syscalls for non-top ungrouped PIDs.

---

### Step 1 — `LiveChart` Pure Math & Adaptive Pacing (`iStatsCore`)
In `Sources/iStatsCore/LiveChartMath.swift`:
1. Add `ChartTimeline.isAdvancing(now:latestTimestamp:isScrubbing:) -> Bool`, `ChartTimeline.isCatchingUp: Bool`, and `ChartScaleState.isAnimating: Bool`.
2. Add pure `LiveChartFramePolicy.interval(windowDuration:isPinnedNonKey:isScaleAnimating:isCatchingUp:isAdvancing:) -> TimeInterval?` (`nil` = pause `TimelineView`):
   - Active scale spring or `0.25 s` post-scrub catch-up: `1.0 / 30.0` (30 Hz).
   - Live hero chart (`windowDuration <= 90 s`), key/transient: `1.0 / 20.0` (20 Hz; ~0.29 pt / ~0.58 Retina px per step at 347 pt / 60 s).
   - Live hero chart, pinned & non-key: `1.0 / 12.0` (12 Hz).
   - Extended history (`windowDuration > 90 s`): `1.0 / 4.0` (5m) or `1.0 / 2.0` (15m), or `nil` (paused) once timeline & scales settle between buckets.
   - Idle / settled (`!isAdvancing && !isScaleAnimating && !isCatchingUp`): `nil` (pause until next sample invalidates SwiftUI `mode`).
3. Add `LiveChartMath.evaluateY(atX:segments:) -> Double?` for `O(1)`/`O(log N)` head-bead evaluation on already-solved `CubicSegment`s, eliminating the duplicate `smoothSegments` call in `ChartRenderer.buildSeriesGeometry`.

---

### Step 2 — `LiveChart` Two-Tier Caching & Offscreen-Pass Removal
In `iStats/UI/Instrument/LiveChart.swift`:
1. **Two-tier cache in `ChartModel`:**
   - **Series cache (`SeriesCacheKey` — excludes `now`):** keyed by `(modeKind, count, firstTimestamp, lastTimestamp, lastValue, sampleInterval, explicitWindow)`. Runs `resolveSeries(...)` once per incoming sample instead of every frame.
   - **Translation-invariant geometry cache (`GeometryCacheKey` — excludes `timeline.edge`):** keyed by `(seriesVersion, plotWidth, windowDuration, verticalRange)`. Because `x(t) = (W/window) * t + W * (1 - edge/window)` shifts uniformly with `edge`, Fritsch–Carlson tangents and paths are invariant between samples. Build `SeriesGeometry` (and `EnvelopePolygon`) once per sample at `anchorEdge` (with boundary margin `[anchorEdge - window - 2*interval, anchorEdge + 2*interval]`), cache `strokePath`, `fillPath`, `segments`, `minCurveY`, `maxCurveY`, and apply `context.translateBy(x: dx, y: 0)` on intermediate glide frames where `dx = -(plotWidth / windowDuration) * (edge - anchorEdge)`. Rebuild when a new sample arrives, `verticalRange` changes, or `abs(edge - anchorEdge) > sampleInterval`.
   - Evaluate `headPoint` via `LiveChartMath.evaluateY(atX:segments:)` instead of `timeline.value(at:points:)`.
2. **Remove nested `.blur(radius: 3.0)` offscreen `drawLayer` (`L1101–1116`):**
   - Replace with a zero-offscreen concentric stroke halo directly on `context` in Dark Mode (`colorScheme == .dark && colorSchemeContrast == .standard`): outer stroke `lineWidth: 6.5` at `0.055 * opacity`, mid stroke `lineWidth: 3.75` at `0.11 * opacity`, followed by the `1.75 pt` primary stroke.
3. **Eliminate full-canvas `drawLayer` for leading fade (`L1396–1417`, `L2293`, `L2425`, `L2526`):**
   - Clip `[fadeWidth, plotWidth]` (94% of area) and render directly to `context` with zero offscreen layer.
   - Open `context.drawLayer` only for the `20 × height` leading strip `[0, fadeWidth]` and only when the rendered curve actually extends into `x < fadeWidth` (17× fewer offscreen pixels; 0 offscreen passes while buffer is filling). *(A/B verify against `Canvas(rendersAsLayer: true)` + SwiftUI `.mask` in Instruments Metal System Trace and keep the lower-GPU variant.)*
4. **Layer isolation & scoped focus updates:**
   - Enable `Canvas(rendersAsLayer: true)` to keep chart dirty rects isolated.
   - Scope `NSWindow.didBecomeKeyNotification` / `didResignKeyNotification` handlers so they only update `@State isWindowKey` when the owning panel's key state actually changes.

---

### Step 3 — Panel Compositing & `PanelScaffold` Layer Hygiene
1. **`PanelScaffold.swift` (`L777–785`):** Omit `.mask(...)` on the `ScrollView` completely whenever `bodyFits == true` (apply top/bottom edge fade mask only when content overflows and scrolls).
2. **`MetricPanel.swift` (`L94–102`, `L220–303`):**
   - Retain a reference to the `NSVisualEffectView` (macOS 13–25 fallback) in `PanelBackgroundView`.
   - Use `.active` when transient; switch to `.followsWindowActiveState` when `isPinned == true` so pinned background HUDs stop forcing live behind-window blur when non-key.
   - Ensure stable rounded-rect layer masking so `WindowServer` caches window shadow bitmaps between frames.

---

### Step 4 — Secondary Animations (`TurbineView`, `PowerFlowView`, `BatteryGlyph`)
1. **`TurbineView` (`iStats/UI/Instrument/Kit/TurbineShape.swift`):**
   - Add testable `TurbineView.frameInterval(isPinnedNonKey:)` returning `1/20 s` (key/transient) and `1/12 s` (pinned non-key).
   - Cache static blade geometry/rendering (precomputed `CGPath` keyed by `size`/`bladeCount` or static rasterized blade subview) so `TimelineView` ticks only rotate a cached graphic rather than recalculating 40 trig operations per tick.
2. **`PowerFlowView` (`iStats/UI/Instrument/Kit/PowerFlowView.swift`):**
   - Move `.overlay(HStack { powerNode × 3 })` and static inactive baseline tracks **outside** `TimelineView`.
   - Compute `hasActiveFlow` and pass `paused: motionPolicy != .full || !hasActiveFlow`.
   - Lower interval to `1/15 s` (key/transient) and `1/10 s` (pinned non-key).
3. **`BatteryGlyph` (`iStats/UI/Instrument/Kit/BatteryGlyph.swift`):**
   - Replace continuous 60–120 Hz `.repeatForever` Core Animation shimmer with an intermittent 15 Hz sweep (`1.2 s` sweep + `3.8 s` idle rest pause, paused when `!isCharging`, `motionPolicy != .full`, or pinned non-key).
   - Replace `.mask(RoundedRectangle(...))` with `.clipShape(RoundedRectangle(...))`.
   - Add `.onChange(of: isCharging)` so charging state transitions start/stop cleanly while open.

---

### Step 5 — Demand-Scoped & Optimized Foreground Sampling
1. **Tab-scoped process demand (`CPUPanel.swift:147–152`, `MemoryPanel.swift:162–167`):**
   - Move `.onAppear { coordinator.startProcessDemand() }` / `.onDisappear { coordinator.stopProcessDemand() }` from the outer panel onto `topConsumersModule` (mounted only on `Now` / `.overview`), stopping PID scans on `Details` and `History`.
2. **Event-driven GUI app map (`MetricsCoordinator.swift:571–613`):**
   - Populate `cachedRunningAppMap` once when `processDemandCount` transitions `0 → 1` and maintain it via `NSWorkspace.didLaunchApplicationNotification` / `didTerminateApplicationNotification` (unsubscribing when demand drops to `0`), eliminating periodic `@MainActor` `NSWorkspace.shared.runningApplications` polling.
   - Increase steady-state loop cadence from `2 s` to `max(3.0, preferencesStore.refreshInterval)` (and `5 s` when only pinned & non-key).
3. **Two-pass lazy name resolution & start-time cache (`ProcessSampler.swift:23–125`):**
   - Reuse stored scratch buffers (`pids`, `nameBuf`, `pathBuf`) under `lock`.
   - Pass 1: Call `proc_listpids` and `proc_pid_rusage(pid, RUSAGE_INFO_V4, &rusage)`. Populate `(name, bundleID)` from `effectiveAppMap` for GUI PIDs and `name: ""` for ungrouped non-GUI PIDs (zero `proc_name`/`proc_pidpath` syscalls in Pass 1).
   - Run `ProcessRanking.rankProcesses(...)` to select Top 5 CPU & Top 5 Memory (exact same grouping/tie-breaking behavior).
   - Pass 2: Resolve `proc_name`/`proc_pidpath` **only for the ≤ 10 winning non-GUI PIDs**, backed by a cache keyed by `(pid: Int32, startAbsTime: UInt64)` using `rusage.ri_proc_start_abstime` (immune to PID reuse, pruned to live PIDs each scan).
4. **Adaptive foreground network probing (`NetworkConnectivityMonitor.swift`, `PanelController.swift:268–270`):**
   - Keep `5.0 s` probe interval only while unreachable/degraded or before the first probe succeeds; back off to `15.0 s` once reachable & healthy (`30.0 s` when pinned & non-key).
   - In `setForegroundProbing(false)`, cancel any in-flight periodic foreground `activeRunner` so closing the Network panel immediately drops sockets/timers.

---

### Step 6 — Panel Open/Switch Sizing & Menu-Bar Scrubbing Monitor
1. **Single-pass SwiftUI build & sizing (`PanelController.swift:158–170, 551–587`, `MetricPanel.swift:170–179`):**
   - Remove the throwaway `NSHostingController` in `measureHeight(of:)`.
   - Inject `builtView` into the persistent `panel.hostingView` once via `panel.setSwiftUIContent(builtView)`, enforce `Instrument.Size.panelWidth`, and measure directly on `panel.hostingView` (`measureCurrentContentHeight()` via `fittingSize.height`, falling back to cached `lastKnownHeights[destination]`).
   - Deduplicate `onContentHeightChanged` during an active switch (`< 2.0 pt` delta or mid-switch) so `PanelContentHeightKey` doesn't stack a second `0.32 s` `setFrame` animation over `reposition`'s `0.30 s` animation.
   - Verify whether `setFrame(targetFrame, display: false)` during frame animation stays artifact-free on glass/blur backdrops.
2. **Cached & throttled menu-bar scrubbing monitor (`MenuBarController.swift:707–762`):**
   - Cache `(id, button, hitRect)` and the union `cachedScrubBandRect` on `startScrubbingMonitor()`, `syncStatusItems()`, and `NSApplication.didChangeScreenParametersNotification`.
   - In the global/local `.mouseMoved` monitor closure, exit immediately in `O(1)` if `!cachedScrubBandRect.contains(mouseLocation)` (rejecting ~99% of mouse movement with zero AppKit `convertToScreen` calls) and throttle in-band hit-tests to `30 ms`.
   - Keep `handleMouseMovedDuringScrubbing(to:)` directly callable for tests (refreshing cache if empty).

---

### Step 7 — Docs & ADR Sync
1. Add a dated amendment note to `docs/architecture/adr/0010-time-domain-chart-engine-and-synchronized-panel-motion.md` covering adaptive `LiveChart` frame pacing, translation-invariant spline caching, multi-stroke dark bloom, and 20 pt fade strip.
2. Append a Stage 5 section ("Popover Open Energy Optimization — Issue #27") to `docs/reports/energy-impact-and-optimization-audit.md` with before/after Instruments metrics.

---

## Files

| Path | Create / edit | Why |
|------|---------------|-----|
| `Sources/iStatsCore/LiveChartMath.swift` | Edit | `LiveChartFramePolicy`, `isAdvancing`/`isCatchingUp`/`isAnimating` predicates, `evaluateY(atX:segments:)` |
| `iStats/UI/Instrument/LiveChart.swift` | Edit | Series + translation-invariant geometry cache, `O(1)` head bead, multi-stroke dark bloom, 20 pt fade strip, adaptive `TimelineView`, `Canvas(rendersAsLayer: true)` |
| `iStats/UI/Panels/PanelScaffold.swift` | Edit | Omit offscreen `ScrollView` `.mask` when `bodyFits == true` |
| `iStats/App/MetricPanel.swift` | Edit | Direct `measureCurrentContentHeight()` on persistent `hostingView`; `.followsWindowActiveState` for pinned non-key backdrop |
| `iStats/App/PanelController.swift` | Edit | Eliminate double-build `measureHeight`; cache destination heights; deduplicate switch resize animations |
| `iStats/App/MenuBarController.swift` | Edit | Cache status-item screen rects & union scrub band; O(1) early exit + 30 ms throttle |
| `iStats/UI/Instrument/Kit/TurbineShape.swift` | Edit | 20 Hz / 12 Hz pacing and cached static blade geometry |
| `iStats/UI/Instrument/Kit/PowerFlowView.swift` | Edit | Move static `powerNode` overlay & baseline tracks outside `TimelineView`; pause when idle; 15 Hz / 10 Hz pacing |
| `iStats/UI/Instrument/Kit/BatteryGlyph.swift` | Edit | Intermittent 15 Hz sweep replacing 60–120 Hz `.repeatForever`; `.clipShape` instead of `.mask`; `.onChange(of: isCharging)` |
| `iStats/Sampling/ProcessSampler.swift` | Edit | Two-pass lazy top-N `proc_name`/`proc_pidpath`, `(pid, startAbsTime)` cache, reusable scratch buffers |
| `iStats/App/MetricsCoordinator.swift` | Edit | Event-driven `NSWorkspace` launch/terminate app map; 3 s+ adaptive process cadence |
| `iStats/UI/Panels/CPUPanel.swift` | Edit | Scope `startProcessDemand()` / `stopProcessDemand()` to `topConsumersModule` |
| `iStats/UI/Panels/MemoryPanel.swift` | Edit | Scope `startProcessDemand()` / `stopProcessDemand()` to `topConsumersModule` |
| `iStats/Sampling/NetworkConnectivityMonitor.swift` | Edit | Adaptive healthy/degraded/pinned foreground probe intervals; cancel in-flight foreground probe on close |
| `Tests/iStatsCoreTests/LiveChartMathTests.swift` | Edit | Test `LiveChartFramePolicy`, `evaluateY`, and settled/animating predicates |
| `Tests/iStatsTests/SwiftUIViewsTests.swift` | Edit | Update `LiveChart.frameInterval` assertions; test series/geometry caching, `PowerFlowView` idle pause, `TurbineView.frameInterval` |
| `Tests/iStatsTests/ProcessSamplerTests.swift` | Edit | Verify top-N lazy name resolution, `startAbsTime` cache invalidation, and tab-scoped process demand |
| `Tests/iStatsTests/PanelControllerLifecycleTests.swift` | Edit | Assert single SwiftUI build on open/switch + accurate pre-open sizing |
| `Tests/iStatsTests/MenuBarControllerInteractionTests.swift` | Edit | Assert out-of-band cursor early exit and cached-rect scrubbing |
| `Tests/iStatsTests/NetworkConnectionHealthTests.swift` | Edit | Assert healthy foreground backoff (15 s), degraded retry (5 s), and close cancellation |
| `Tests/iStatsTests/PerformancePassTests.swift` | Edit | Benchmark cached glide frames vs full spline rebuilds; assert `<= 1.5%` chart / `<= 3.0%` total app CPU |
| `docs/architecture/adr/0010-time-domain-chart-engine-and-synchronized-panel-motion.md` | Edit | Amendment note for adaptive pacing & zero-offscreen bloom |
| `docs/reports/energy-impact-and-optimization-audit.md` | Edit | Stage 5 before/after Instruments benchmark table |

---

## Tests

```bash
swift build --scratch-path /tmp/istats-build
swift test  --scratch-path /tmp/istats-build --filter LiveChartMathTests
swift test  --scratch-path /tmp/istats-build --filter SwiftUIViewsTests
swift test  --scratch-path /tmp/istats-build --filter ProcessSamplerTests
swift test  --scratch-path /tmp/istats-build --filter CoordinatorBatchingTests
swift test  --scratch-path /tmp/istats-build --filter PanelControllerLifecycleTests
swift test  --scratch-path /tmp/istats-build --filter MenuBarControllerInteractionTests
swift test  --scratch-path /tmp/istats-build --filter NetworkConnectionHealthTests
swift test  --scratch-path /tmp/istats-build --filter PerformancePassTests
swift test  --scratch-path /tmp/istats-build
swift build -c release --scratch-path /tmp/istats-build
xcodebuild -scheme iStats -configuration Debug build
xcodebuild test -scheme iStatsApp -destination 'platform=macOS'
```

Key behaviors asserted:
- `LiveChartFramePolicy` returns expected intervals for 1m/5m/15m, pinned non-key, active scale/catch-up, and `nil` when settled.
- Translation-invariant cached `SeriesGeometry` matches freshly projected points within sub-pixel accuracy and invalidates on new samples or vertical range change.
- `ProcessSampler` handles PID reuse (`startAbsTime` mismatch), zero elapsed / counter reset (`RateMath` semantics → `0.0`), and unprivileged/unavailable PIDs gracefully.
- `PanelController.show` builds content once (no throwaway `NSHostingController`), preserves top-anchored clamping, and cleanly clears content on close.
- `NetworkConnectivityMonitor` cancels in-flight foreground probes on panel close while preserving instant `NWPathMonitor` disconnect transitions.

---

## Validation against a reference tool

- **Tools:** Xcode **Instruments** (**Time Profiler**, **Core Animation / Metal System Trace**, **Energy Log**) + macOS **Activity Monitor** (`% CPU`, `% GPU`, `Energy Impact`, `WindowServer % CPU`) on a Release build (`swift build -c release` / Release scheme).
- **Pass criteria:**
  - Steady-state open CPU/Network/Fan/Power panel uses `<= 1.5–2.0%` `iStats` CPU and `<= 3–5%` incremental `WindowServer` CPU over closed baseline.
  - Zero per-frame Gaussian blur offscreen passes in Metal System Trace.
  - Visual check in Light Mode, Dark Mode, Increased Contrast, and Reduce Motion confirms smooth chart glide, intact 20 pt fade, Dark-Mode glow, turbine spin, power flow dashes, and crisp panel sizing.
- **Record results in:** `docs/reports/energy-impact-and-optimization-audit.md` (Stage 5).

---

## Risks

- **Translation-invariant geometry margin:** If `anchorEdge` drifts more than `sampleInterval` before a new sample arrives (e.g., 5 s refresh or paused state), boundary points could clip; mitigate by slicing `[anchorEdge - window - 2*interval, anchorEdge + 2*interval]` and rebuilding if `abs(edge - anchorEdge) > sampleInterval`.
- **Single-pass `hostingView.fittingSize` sizing:** On macOS 13–15, `NSHostingView.fittingSize` can lag until layout runs; explicitly call `layoutSubtreeIfNeeded()` with width fixed to `Instrument.Size.panelWidth`, fall back to cached `lastKnownHeights[destination]`, and keep `PanelContentHeightKey` as the live refinement channel.
- **20 pt fade strip seam:** Verify at 1× and 2× Retina scales that clipping `[0, 20]` and `[20, plotWidth]` leaves zero 1 px seam at `x = 20`.
- **Multi-monitor / notch menu-bar geometry:** Invalidate `cachedScrubBandRect` on `didChangeScreenParametersNotification` and `syncStatusItems()` so external display attach/detach never leaves stale hit rects.

---

## Out of scope

- **Issue #28** (*Energy timeline: which apps used battery or ran hot*) and any ADR 0006 persistence decision.
- Background sampling architecture (already optimized in PR #11 / Tasks 6.6–6.7).
- Privileged fan control (Phase 9F / ADR 0004).
- New telemetry disk persistence or network transmission (ADR 0006).

---

## Critical Files for Implementation

1. `iStats/UI/Instrument/LiveChart.swift` — Primary CPU/GPU/WindowServer hotspot (60 Hz redraws, per-frame spline solves, nested `.blur` + `drawLayer` passes).
2. `Sources/iStatsCore/LiveChartMath.swift` — Pure adaptive frame-interval policy, `O(1)` segment Y-evaluation, and settled/animating predicates.
3. `iStats/App/PanelController.swift` & `iStats/App/MetricPanel.swift` — Single-pass SwiftUI sizing (remove throwaway `NSHostingController`) and pinned backdrop state.
4. `iStats/UI/Panels/PanelScaffold.swift` — Remove redundant offscreen `ScrollView` `.mask` when `bodyFits == true`.
5. `iStats/UI/Instrument/Kit/TurbineShape.swift`, `PowerFlowView.swift`, & `BatteryGlyph.swift` — Rate-cap/pause panel animations and pull static overlays out of `TimelineView`.
6. `iStats/Sampling/ProcessSampler.swift` & `iStats/App/MetricsCoordinator.swift` — Lazy top-N name resolution, `(pid, startAbsTime)` cache, event-driven `NSWorkspace` map, and `Now`-tab-scoped demand.
7. `iStats/App/MenuBarController.swift` & `iStats/Sampling/NetworkConnectivityMonitor.swift` — Cached/throttled menu-bar scrubbing monitor and adaptive foreground TCP probe backoff.
