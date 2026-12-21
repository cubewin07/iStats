import SwiftUI
import iStatsCore

/// The range a chart covers, and the data behind it at the right resolution.
@MainActor
struct PageHistory {
    let coordinator: MetricsCoordinator
    let range: HistoryTimeRange

    /// Short ranges read raw samples; long ranges read one-minute buckets.
    private var isLong: Bool { range.durationSeconds > 900 }
    private var bucketWidth: TimeInterval { range == .oneDay ? 720 : 60 }

    func single(_ key: ScalarSeriesKey, fixedMax: Double? = nil, floor: Double? = nil) -> LiveChartMode {
        if isLong {
            return .envelope(
                buckets: coordinator.store.longHistory(for: key, duration: range.durationSeconds, bucketWidth: bucketWidth),
                color: PageStyle.accent,
                domainFloor: floor,
                fixedMax: fixedMax
            )
        }
        return .single(
            points: coordinator.timedScalarHistory(for: key, duration: range.durationSeconds),
            color: PageStyle.accent,
            domainFloor: floor,
            fixedMax: fixedMax
        )
    }

    func mirrored(_ top: ScalarSeriesKey, _ bottom: ScalarSeriesKey, floor: Double) -> LiveChartMode {
        if isLong {
            return .mirroredEnvelope(
                top: coordinator.store.longHistory(for: top, duration: range.durationSeconds, bucketWidth: bucketWidth),
                bottom: coordinator.store.longHistory(for: bottom, duration: range.durationSeconds, bucketWidth: bucketWidth),
                topColor: PageStyle.accent,
                bottomColor: PageStyle.secondaryAccent,
                domainFloor: floor
            )
        }
        return .mirrored(
            points: coordinator.timedDualScalarHistory(primary: top, secondary: bottom, duration: range.durationSeconds),
            topColor: PageStyle.accent,
            bottomColor: PageStyle.secondaryAccent,
            domainFloor: floor
        )
    }

    func stacked(_ first: ScalarSeriesKey, _ second: ScalarSeriesKey) -> LiveChartMode {
        if isLong {
            // Envelopes cannot stack, so long ranges show the total of the two series.
            let a = coordinator.store.longHistory(for: first, duration: range.durationSeconds, bucketWidth: bucketWidth)
            let b = coordinator.store.longHistory(for: second, duration: range.durationSeconds, bucketWidth: bucketWidth)
            let total = zip(a, b).map {
                BucketPoint(timestamp: $0.timestamp, min: $0.min + $1.min, max: $0.max + $1.max, mean: $0.mean + $1.mean)
            }
            return .envelope(buckets: total, color: PageStyle.accent, fixedMax: 100)
        }
        return .stacked(
            points: coordinator.timedDualScalarHistory(primary: first, secondary: second, duration: range.durationSeconds),
            primaryColor: PageStyle.accent,
            secondaryColor: PageStyle.secondaryAccent,
            fixedMax: 100
        )
    }

    /// Seconds of data actually held for `key`, capped at the range.
    func covered(_ key: ScalarSeriesKey) -> TimeInterval {
        if isLong {
            let points = coordinator.store.longHistory(for: key, duration: range.durationSeconds, bucketWidth: 60)
            guard let first = points.first else { return 0 }
            return Date().timeIntervalSince1970 - first.timestamp
        }
        return coordinator.scalarTimeSpan(for: key, duration: range.durationSeconds)
    }
}

/// Chart with its range chips. Says "since launch" while the range is not yet full.
struct PageChart: View {
    let category: MetricCategory
    @ObservedObject var preferences: PreferencesStore
    let coordinator: MetricsCoordinator
    let key: ScalarSeriesKey
    var format: (Double) -> String
    let mode: (PageHistory) -> LiveChartMode

    @State private var scrub: ChartScrubState?

    var body: some View {
        let range = preferences.historyRange(for: category)
        let shown = HistoryTimeRange.pageRanges.contains(range) ? range : .oneMinute
        let history = PageHistory(coordinator: coordinator, range: shown)
        let isShort = history.covered(key) < shown.durationSeconds * 0.9

        VStack(alignment: .leading, spacing: Instrument.Space.s) {
            LiveChart(
                category: category,
                mode: mode(history),
                height: 64,
                sampleIntervalSeconds: preferences.refreshInterval,
                windowDuration: shown.durationSeconds,
                showLiveHead: shown.durationSeconds <= 900,
                valueFormatter: format,
                onScrubStateChange: { scrub = $0 }
            )

            HStack(spacing: Instrument.Space.xs) {
                if let scrub {
                    Text(readout(scrub))
                        .font(Instrument.Typography.micro)
                        .foregroundStyle(.secondary)
                } else if isShort {
                    Text("Since launch")
                        .font(Instrument.Typography.micro)
                        .foregroundStyle(.tertiary)
                }
                Spacer()
                ForEach(HistoryTimeRange.pageRanges) { option in
                    Button {
                        preferences.setHistoryRange(option, for: category)
                    } label: {
                        Text(option.rawValue)
                            .font(Instrument.Typography.micro)
                            .foregroundStyle(option == shown ? Color.primary : Color.secondary)
                            .padding(.horizontal, Instrument.Space.s)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.primary.opacity(option == shown ? 0.1 : 0)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Show last \(option.rawValue)")
                    .accessibilityAddTraits(option == shown ? .isSelected : [])
                }
            }
        }
    }

    private func readout(_ state: ChartScrubState) -> String {
        var parts = ["\(state.formattedPrimary) \(state.primaryUnit)".trimmingCharacters(in: .whitespaces)]
        if let second = state.secondaryReadout {
            parts.append("\(second.text) \(second.unit)".trimmingCharacters(in: .whitespaces))
        }
        parts.append(state.headlineText)
        return parts.joined(separator: " · ")
    }
}
