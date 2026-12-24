# Plan — Issue #28: Energy Timeline (Which Apps Used Battery or Ran Hot)

- **Issue:** https://github.com/cubewin07/iStats/issues/28 (`enhancement`, `cross-repo`)
- **Cross-repo reference:** `cubewin07/macos-video-wallpaper#6` (*Battery- and heat-aware playback*) — verified from `packaging/Info.plist` & `Package.swift`:
  - `CFBundleIdentifier`: `io.github.cubewin07.macos-video-wallpaper`
  - Executables: `VideoWallpaper` (app), `vwall` (CLI), `render-bench` (dev bench)
  - `LSUIElement = true`
- **Prerequisite:** Ship **Issue #27** first (or at minimum its optimized two-pass `ProcessSampler` and event-driven `NSWorkspace` app map) so background energy sampling stays virtually free (`< 0.01%` average CPU) and opening the timeline view never spikes `WindowServer`.

---

## Intent

Provide a multi-hour history view showing battery level, thermal pressure, and top energy-consuming apps per minute bucket — with the user's video wallpaper process explicitly tagged — so the user can answer *"what drained my battery this afternoon?"* and measure before/after savings from `macos-video-wallpaper#6`, while keeping the monitor cheap and respecting ADR 0002 (no main-thread OS calls) and ADR 0006 (privacy/retention decision gated first).

---

## Current code

- `Sources/iStatsCore/MetricsStore.swift` holds short 60-sample category ring buffers and 900-sample (15m @ 1s) scalar trend buffers strictly in memory (ADR 0006).
- `Sources/iStatsCore/SampleScheduler.swift` runs coalesced `.utility` background loops per cadence key (`toleranceRatio = 0.15`) for the 8 `MetricCategory` samplers.
- `Sources/iStatsCore/Models.swift` already models `PowerSample` (charge, state, watts), `ThermalSample` (`ThermalPressure` with `Comparable` severity rank + peak °C), `GPUSample` (utilization), and `ProcessInfoItem` / `ProcessSample`.
- `iStats/Sampling/ProcessSampler.swift` reads `proc_listpids` + `proc_pid_rusage(RUSAGE_INFO_V4)` only when foreground CPU/Memory demand is active.
- `iStats/UI/Panels/PowerPanel.swift` and `TemperaturePanel.swift` expose `Now · Health/Sensors · History` tabs (`HistoryPage` covers `1m · 5m · 15m` only).
- **Missing:** ADR 0012 retention decision, `rusage_info_v6` non-root counter spike, pure energy-impact math & wallpaper tagging in `iStatsCore`, coarse 60 s background energy sampling on `SampleScheduler`, 24 h 1-minute bucket ring buffer (and optional opt-in disk store), and `EnergyTimelineView`.

---

## Approach

### Step 0 — Decide ADR 0006 Retention Policy & Run `rusage_info_v6` Spike *(Gate Before Code)*

#### 0A. ADR 0006 Decision (`docs/architecture/adr/0012-energy-timeline-retention.md`)
ADR 0006 holds all telemetry strictly in memory. Choose one of the two options and record it in **ADR 0012** before writing storage code:

| Aspect | Option 1 — In-Memory 24 h Ring Buffer *(Recommended v1)* | Option 2 — Opt-In Local History *(Amends ADR 0006)* |
|--------|----------------------------------------------------------|-----------------------------------------------------|
| **Horizon** | Up to **24 h** (`1,440` × 1-minute buckets), resets on quit | **24 h / 3 d / 7 d** across restarts (`10,080` max buckets) |
| **Memory** | `~675 KB` (`1,440 × ~470 B`) inside `MetricsStore` | Same in-memory cache + bounded local file (`~1–4 MB`) |
| **ADR 0006 impact** | **None** (stays strictly in memory; ADR 0012 records rationale) | **Amends ADR 0006**: off by default, retention cap, explicit "Clear History" button, `0600` perms, `isExcludedFromBackup = true`, excluded from `DiagnosticsReport`, zero network |
| **Engineering path** | Cleanest & fastest to ship; can layer Option 2 later via a storage protocol with zero model/UI rewrite | Adds `EnergyTimelinePersistence` + Settings toggle/retention/delete UI |

> **Architecture note:** Keep `EnergyTimelineStore` behind a small optional storage protocol (`EnergyTimelineStorage? = nil`) so Option 1 ships with zero disk I/O and Option 2 plugs in cleanly with no model or UI rewrite.

#### 0B. Hardware API Spike — Verify Non-Root `rusage_info_v6` Fields
Inspecting the macOS SDK `<sys/resource.h>` confirms `rusage_info_v6` (`RUSAGE_INFO_V6`, macOS 13+) exposes:
- `ri_user_time`, `ri_system_time` (total Mach ticks)
- `ri_user_ptime`, `ri_system_ptime` (Apple Silicon **P-core** Mach ticks)
- `ri_pkg_idle_wkups`, `ri_interrupt_wkups` (package idle wakeups — key for detecting video/timer wakeups like `VideoWallpaper`)
- `ri_diskio_bytesread`, `ri_diskio_byteswritten`
- `ri_billed_energy`, `ri_serviced_energy`, `ri_energy_nj`, `ri_penergy_nj` (nanojoules)

Run a brief non-root CLI spike on Apple Silicon calling `proc_pid_rusage(pid, RUSAGE_INFO_V6, ...)` against `self`, a GUI app, and `VideoWallpaper` to verify which of `ri_energy_nj` / `ri_billed_energy` / `ri_user_ptime` / `ri_pkg_idle_wkups` are populated vs zeroed without root. Record findings in ADR 0012.

---

### Step 1 — Pure Domain Models, Energy Math, Tagging & Bucket Aggregator (`iStatsCore`)

Keep all data structures, counter-delta math, tagging, and aggregation pure and unit-tested in `Sources/iStatsCore/` (zero OS calls, zero `AppKit` imports).

1. **Models (`Sources/iStatsCore/EnergyTimelineModels.swift`):**
   - `EnergyAttributionSource`: `.hardwareNanojoules` (when `delta(ri_energy_nj)` is non-zero on host) vs `.estimatedImpact` (Activity-Monitor-style weighted proxy from CPU/P-core, idle wakeups, and disk I/O).
   - `ProcessTag`: `.videoWallpaper` (label `"Wallpaper"`, symbol `"play.rectangle.on.rectangle"`), extensible without schema breakage.
   - `AppEnergyEntry`: `id` (`bundleID ?? normalizedExecutableName`), `displayName`, `bundleID`, `representativePID`, `energyScore`, `energySharePercent`, `cpuSeconds`, `pCoreSeconds?`, `idleWakeupsPerSec`, `diskBytesPerSec`, `source`, `tag?`.
   - `EnergyTimelineBucket`: epoch-aligned minute `id` (`floor(ts / 60) * 60`), `startDate`, `durationSeconds` (`60.0`), `batteryChargePercent?`, `batteryChargeDelta?`, `batteryState?`, `systemPowerWatts?`, `thermalPressure?` (worst severity rank in bucket), `peakTempCelsius?`, `gpuUtilizationPercent?`, `totalEnergyScore`, `topApps: [AppEnergyEntry]` (top 5 **plus** any active tagged process like `VideoWallpaper` even outside top 5), `taggedAppSummary: [ProcessTag: AppEnergyEntry]`.
   - `EnergyTimelineRange`: `.oneHour` (`"1h"`), `.sixHours` (`"6h"`), `.twentyFourHours` (`"24h"`) — plus `.sevenDays` only if Option 2 persistence is chosen.
2. **Pure Energy Impact Math (`Sources/iStatsCore/EnergyImpactMath.swift`):**
   - Follow `RateMath` counter-delta semantics: `deltaWallSec <= 0`, counter reset/wrap, or `startAbsTime` mismatch (PID reuse) → `0.0`, never negative.
   - `RawProcessEnergySnapshot`: `pid`, `startAbsTime`, `name`, `bundleID`, `totalCpuNs`, `pCoreCpuNs`, `pkgIdleWakeups`, `diskReadBytes`, `diskWriteBytes`, `energyNanojoules`, `timestamp`.
   - Primary scoring when `deltaEnergyNJ > 0`: `milliwatts = (deltaEnergyNJ / 1e6) / deltaWallSec` (`.hardwareNanojoules`).
   - Fallback scoring (`.estimatedImpact`): E-core CPU % (`weight 1.0`), P-core CPU % (`weight 2.5` when available; else total CPU % `weight 1.5`), package idle wakeups/s (`weight 0.04`), disk I/O MB/s (`weight 0.25`).
   - Group child/helper processes by `bundleID` (matching `ProcessRanking`) and group tagged wallpaper binaries (`VideoWallpaper` + `vwall`) under one logical entry.
   - `EnergyImpactMath.aggregate(buckets:)`: sums per-app energy across `1h / 6h / 24h`, computes battery % drained (summing only negative discharge intervals), thermal-pressure minutes (`>= .fair`, `>= .serious`), and dedicated **Tagged Process Cost** summary.
3. **Process Tagging (`Sources/iStatsCore/ProcessTagMatcher.swift`):**
   - Pure `ProcessTagMatcher.tag(bundleID:executableName:) -> ProcessTag?`:
     - Matches `bundleID == "io.github.cubewin07.macos-video-wallpaper"` (case-insensitive)
     - OR executable fallback `["VideoWallpaper", "vwall", "render-bench"]` (handles unbundled CLI / `swift run` launches where `bundleID == nil`).
4. **Epoch-Aligned 1-Minute Bucket Aggregator (`Sources/iStatsCore/EnergyTimelineAggregator.swift`):**
   - Folds live `PowerSample`, `ThermalSample`, `GPUSample`, and periodic per-app energy snapshots into fixed wall-clock 1-minute epochs (`floor(t / 60) * 60`).
   - Handles sleep/wake gaps cleanly: if `now - lastBucketStart > 120 s`, closes the prior bucket and leaves an explicit gap with no fabricated interpolation.

---

### Step 2 — Low-Cost Background Energy Sampling on `SampleScheduler`

1. **`ProcessEnergySampler` (`iStats/Sampling/ProcessEnergySampler.swift`):**
   - Runs off the main thread using `proc_listpids` + `proc_pid_rusage(pid, RUSAGE_INFO_V6, ...)` with runtime fallback to `RUSAGE_INFO_V4` if `V6` returns `EINVAL`.
   - Reuses Issue #27's optimizations: pre-allocated scratch buffers (`pids`, `nameBuf`, `pathBuf`), two-pass lazy `proc_name`/`proc_pidpath` resolution (resolving only top-N winners + tagged/uncached PIDs keyed by `(pid, startAbsTime)`), and the event-driven `NSWorkspace` GUI app map (zero periodic `@MainActor` polling).
   - Degrades cleanly to `Availability.unavailable(reason:)` if `proc_listpids` fails or all PIDs are denied.
2. **Coalesced scheduling (`Sources/iStatsCore/SampleScheduler.swift` & `iStats/App/MetricsCoordinator.swift`):**
   - Keep `MetricCategory` strictly the 8 user-facing categories (preserving `CategoryIdentity`, `WidgetCatalog`, and the 9-button header strip budget in ADR 0011).
   - Add a lightweight coalesced auxiliary background sampler hook on `SampleScheduler` running at a **60 s** cadence (or **30 s** when on battery / thermal pressure `>= .fair`) at `.utility` QoS with `toleranceRatio = 0.15`, automatically obeying `start()`, `stop()`, pause, and Low Power Mode auto-pause (`< 0.008%` average CPU).
   - Wire `MetricsCoordinator` to feed existing `PowerSample` / `ThermalSample` / `GPUSample` batches + 60 s `ProcessEnergySnapshot` into `EnergyTimelineAggregator`, append completed buckets to `MetricsStore`, and bump a lightweight `energyTimelineVersion: UInt64` at most once per minute.

---

### Step 3 — Storage (`MetricsStore` + Optional Opt-In Local Persistence)

1. **In-memory 24 h ring buffer (`Sources/iStatsCore/MetricsStore.swift`):**
   - Add `energyTimelineBuffer: RingBuffer<EnergyTimelineBucket>` with `defaultEnergyTimelineCapacity = 1440` (24 h of 1-minute buckets; `~675 KB` max footprint).
   - Add `energyTimelineBuckets(for range: EnergyTimelineRange, referenceDate: Date = Date()) -> [EnergyTimelineBucket]` and `clearEnergyTimeline()`.
2. **Optional opt-in disk persistence *(only if ADR 0012 selects Option 2)*:**
   - `iStats/Persistence/EnergyTimelineDiskStore.swift`: off by default (`preferences.persistEnergyTimeline = false`), atomic versioned JSON/NDJSON under `~/Library/Application Support/iStats/energy-timeline-v1.json`, written on a `.utility` queue every 5 min + on quit, `0600` permissions, `isExcludedFromBackup = true`, retention pruning (`1 / 3 / 7` days), explicit **"Clear Energy History"** button in Settings → Battery/Power (and automatic file deletion when toggled off), excluded from `DiagnosticsReport`, zero network transmission.

---

### Step 4 — Energy Timeline UI (`EnergyTimelineView`)

Follow ADR 0011 (`352 × 560 pt` panel shell, one-value-once, ≥ 10 pt text) and Issue #27 perf discipline (**zero 60 Hz `TimelineView`s** — pure static `Canvas` redrawing only on 1-minute bucket updates or pointer scrub).

1. **Entry points:**
   - **Primary:** `PowerPanel` (`History` tab) — add a mode toggle between live short-term `HistoryPage` (`1m · 5m · 15m`) and `EnergyTimelineView` (`1h · 6h · 24h`, plus `7d` if Option 2).
   - **Cross-link:** `TemperaturePanel` — when thermal pressure reached `>= .fair` in the active timeline, show a compact action row (*"Inspect hot periods in Energy Timeline →"*) swapping to `.category(.power)` on `.history` (Timeline mode) focused on the hottest bucket.
2. **`EnergyTimelineView` (`iStats/UI/Panels/EnergyTimelineView.swift`):**
   - **Header controls:** `SegmentedControl` for `1h · 6h · 24h` + optional **`Wallpaper`** `FilterChip` when `VideoWallpaper` appears in any bucket.
   - **Synchronized two-track static `Canvas` (`~136 pt` + `14 pt` clock-time axis):**
     - *Track 1 (84 pt):* Thermal pressure background bands (`.nominal` transparent, `.fair` amber, `.serious` orange, `.critical` red, with pattern/border fallback for `accessibilityDifferentiateWithoutColor`) + battery `%` line (or system watts on desktops), charging baseline markers, and clean sleep gaps.
     - *Track 2 (44 pt):* Time-aligned per-bucket app energy bars with a stacked highlight segment for tagged processes (`VideoWallpaper`).
     - `.onContinuousHover` + click-to-pin bucket crosshair.
   - **Summary & Top Apps section:**
     - Range mode: `Battery Δ`, `Hot Time`, `Wallpaper Share` strip + top 5 energy apps (`ProcessIconCache` icon, energy share bar, CPU + wakeups/s subtitle, **`Wallpaper`** pill badge) + pinned trailing row for `VideoWallpaper` if active below rank #5.
     - Scrubbed bucket mode: clock minute (`14:15`), battery % & watts, thermal state & peak °C, and that bucket's top apps.
   - **Empty / Unavailable states:** `InsetEmptyState` explaining 1-minute collection cadence (and retention mode), or `.unavailable(reason:)` if process rusage is denied.

---

### Step 5 — Cross-Repo Wallpaper Tagging (`macos-video-wallpaper#6`)

- Purely local matching via `ProcessTagMatcher` (`io.github.cubewin07.macos-video-wallpaper`, `VideoWallpaper`, `vwall`, `render-bench`) — zero IPC or network coupling (ADR 0006).
- Add glossary entries in `Sources/iStatsCore/MetricGlossary.swift` explaining Energy Impact, Idle Wakeups, P-core vs E-core time, and that Metal/VideoToolbox GPU draw is reflected in aligned system GPU % and system watts alongside per-process CPU/wakeup counters.

---

## Files

| Path | Create / edit | Why |
|------|---------------|-----|
| `docs/architecture/adr/0012-energy-timeline-retention.md` | Create | Record ADR 0006 retention choice (Option 1 vs Option 2) + `rusage_info_v6` spike results |
| `Sources/iStatsCore/EnergyTimelineModels.swift` | Create | `EnergyTimelineBucket`, `AppEnergyEntry`, `ProcessTag`, `EnergyAttributionSource`, `EnergyTimelineRange` |
| `Sources/iStatsCore/EnergyImpactMath.swift` | Create | Pure `RateMath`-safe counter-delta scoring, bundle grouping, and window aggregation |
| `Sources/iStatsCore/ProcessTagMatcher.swift` | Create | Pure matcher tagging `io.github.cubewin07.macos-video-wallpaper` / `VideoWallpaper` / `vwall` |
| `Sources/iStatsCore/EnergyTimelineAggregator.swift` | Create | Epoch-aligned 1-minute bucketing with sleep-gap handling and tagged-process retention |
| `Sources/iStatsCore/MetricsStore.swift` | Edit | Add `RingBuffer<EnergyTimelineBucket>` (1,440 buckets = 24 h) and query/clear methods |
| `Sources/iStatsCore/SampleScheduler.swift` | Edit | Add coalesced 60 s `.utility` auxiliary sampler hook obeying pause & Low Power Mode |
| `Sources/iStatsCore/MetricGlossary.swift` | Edit | Add glossary entries for Energy Impact, Idle Wakeups, and P-core attribution |
| `iStats/Sampling/ProcessEnergySampler.swift` | Create | Off-main-thread `proc_pid_rusage(RUSAGE_INFO_V6 / V4)` sampler reusing #27's lazy-name & scratch-buffer patterns |
| `iStats/App/MetricsCoordinator.swift` | Edit | Wire auxiliary 60 s energy sampling + `EnergyTimelineAggregator` into `MetricsStore`; publish `energyTimelineVersion` |
| `iStats/UI/Panels/EnergyTimelineView.swift` | Create | Two-track static `Canvas`, bucket scrubber, summary strip, and top-apps list with wallpaper badge |
| `iStats/UI/Panels/PowerPanel.swift` | Edit | Integrate `EnergyTimelineView` in `History` tab alongside `1m · 5m · 15m` live history |
| `iStats/UI/Panels/TemperaturePanel.swift` | Edit | Add cross-link to Energy Timeline when elevated thermal pressure occurred |
| `iStats/Persistence/EnergyTimelineDiskStore.swift` *(Option 2 only)* | Create *(if Option 2)* | Opt-in local persistence, retention pruning, `0600` + backup exclusion, clear action |
| `Sources/iStatsCore/PreferencesStore.swift` & `iStats/UI/Settings/CategorySettingsView.swift` *(Option 2 only)* | Edit *(if Option 2)* | Opt-in persistence toggle (off by default), retention picker, and "Clear Energy History" button |
| `iStats.xcodeproj/project.pbxproj` | Edit | Register new app & app-test Swift files (`objectVersion = 56`) |
| `Tests/iStatsCoreTests/EnergyTimelineTests.swift` | Create | Unit tests for `EnergyImpactMath`, `ProcessTagMatcher`, `EnergyTimelineAggregator`, and 24 h `MetricsStore` ring buffer |
| `Tests/iStatsTests/ProcessEnergySamplerTests.swift` & `EnergyTimelineViewTests.swift` | Create | Sampler degradation/PID-reuse tests, scheduler pause tests, and timeline view/scrub tests |

---

## Tests

```bash
swift build --scratch-path /tmp/istats-build
swift test  --scratch-path /tmp/istats-build --filter EnergyTimelineTests
swift test  --scratch-path /tmp/istats-build --filter MetricsStoreTests
swift test  --scratch-path /tmp/istats-build --filter SampleSchedulerCoalescingTests
swift test  --scratch-path /tmp/istats-build --filter ProcessEnergySamplerTests
swift test  --scratch-path /tmp/istats-build --filter EnergyTimelineViewTests
swift test  --scratch-path /tmp/istats-build
swift build -c release --scratch-path /tmp/istats-build
xcodebuild -scheme iStats -configuration Debug build
xcodebuild test -scheme iStatsApp -destination 'platform=macOS'
```

Behaviors that must be asserted:
- Counter reset, zero elapsed time, and PID reuse (`startAbsTime` mismatch) → `0.0` energy (never negative).
- Sleep gap (`> 120 s`) produces distinct buckets with no fabricated interpolation.
- `ProcessTagMatcher` tags both bundled (`io.github.cubewin07.macos-video-wallpaper`) and unbundled (`VideoWallpaper`, `vwall`) processes, and tagged active processes stay visible even if ranked below Top 5.
- Unavailable / permission-denied `proc_listpids` surfaces `Availability.unavailable(reason:)`.
- Pause sampling and Low Power Mode auto-pause halt the 60 s energy pass completely.
- *(If Option 2)* Persistence defaults to `false`, writes zero files when off, enforces retention pruning, and deletes on-disk history on clear.

---

## Validation against a reference tool

- **Tools:** macOS **Activity Monitor → Energy tab** (`Energy Impact`, `12 hr Power`, `Idle Wake Ups`), `sudo powermetrics --samplers tasks,battery,thermal -i 5000`, and Xcode **Instruments** (**Time Profiler** + **Energy Log**).
- **Pass criteria:**
  - Controlled 5-minute run with `VideoWallpaper` active vs paused + a 30 s CPU load (`yes > /dev/null`) matches Activity Monitor's top-3 energy ordering, aligns battery `%` and thermal pressure transitions to the minute bucket, and clearly reflects `VideoWallpaper`'s drop when paused.
  - 60 s background energy sampling adds `< 0.05%` average CPU and zero extra wakeups when paused; `EnergyTimelineView` open idle CPU stays `<= 1.0%`.
- **Record results in:** `docs/reports/energy-impact-and-optimization-audit.md` (or a dedicated Issue #28 validation section).

---

## Risks

- **GPU / VideoToolbox per-process attribution gap:** Non-root `proc_pid_rusage` may not capture full Metal/VideoToolbox decoder energy (which appears in system GPU % and total watts). Mitigate via Step 0B's spike, showing aligned `gpuUtilizationPercent` + `systemPowerWatts` per bucket, and labeling fallback scores transparently as *"Estimated Energy Impact"*.
- **Unprivileged root daemons:** `proc_pid_rusage` may return `EPERM` for root-owned daemons (`WindowServer`, `coreaudiod`). Surface `skippedCount` honestly without crashing or fabricating values.
- **24 h memory bound:** Cap `topApps` to 5 (+ active tagged entries) per bucket inside `RingBuffer<EnergyTimelineBucket>(capacity: 1440)` (~675 KB max).
- **Xcode `project.pbxproj` sync:** Every new file under `iStats/` and `Tests/iStatsTests/` must be added to `project.pbxproj`.

---

## Out of scope

- Sending events to **Pulse** or any network/IPC telemetry export (requires its own ADR 0006 decision).
- Popover 60 Hz / `WindowServer` performance fixes (tracked separately in `docs/handoffs/issue-27-popover-perf-plan.md`).
- Privileged root helper daemons for root-owned process inspection (ADR 0004/0005).

---

## Critical Files for Implementation

1. `docs/architecture/adr/0012-energy-timeline-retention.md` — First deliverable: decides ADR 0006 retention (Option 1 vs Option 2) and records the `rusage_info_v6` spike.
2. `Sources/iStatsCore/EnergyTimelineModels.swift`, `EnergyImpactMath.swift`, `ProcessTagMatcher.swift`, `EnergyTimelineAggregator.swift` — Pure core domain, `RateMath`-safe scoring, wallpaper tagging, and 1-minute epoch bucketing.
3. `Sources/iStatsCore/MetricsStore.swift` & `Sources/iStatsCore/SampleScheduler.swift` — 24 h ring buffer and coalesced 60 s `.utility` auxiliary scheduling.
4. `iStats/Sampling/ProcessEnergySampler.swift` & `iStats/App/MetricsCoordinator.swift` — Low-cost off-main-thread `rusage_info_v6` sampling and bucket assembly.
5. `iStats/UI/Panels/EnergyTimelineView.swift`, `iStats/UI/Panels/PowerPanel.swift`, & `iStats/UI/Panels/TemperaturePanel.swift` — Static two-track timeline chart, bucket scrubber, wallpaper slice highlight, and thermal cross-link.
