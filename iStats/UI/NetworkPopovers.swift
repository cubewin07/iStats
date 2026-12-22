import SwiftUI
import iStatsCore

private func networkVerdict(_ reading: LiveReading<NetworkSample>) -> MetricVerdict {
    VerdictEvaluator.evaluateNetwork(reading.sample, unit: reading.networkUnit, standard: reading.byteStandard)
}

private extension LiveReading where Value == NetworkSample {
    var formatter: NetworkFormatter { NetworkFormatter(unit: networkUnit, standard: byteStandard) }
}

// MARK: - Overview

struct NetworkPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore
    var sample: NetworkSample?

    var body: some View {
        LivePopover(
            .network, coordinator: coordinator, preferences: preferences, sample: sample,
            verdict: networkVerdict
        ) { reading in
            NetworkSummaryView(
                sample: reading.sample,
                history: reading.history,
                networkUnit: reading.networkUnit,
                byteStandard: reading.byteStandard,
                refreshInterval: reading.interval
            )
        }
    }
}

// MARK: - Bandwidth Bars

/// Current speed measured against the fastest speed seen in the window.
struct NetworkBarsPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        LivePopover(
            .network, title: "Bandwidth", coordinator: coordinator, preferences: preferences,
            verdict: networkVerdict
        ) { reading in
            VStack(alignment: .leading, spacing: 12) {
                NetworkConnectionLine(sample: reading.sample)
                rateMeter(
                    "Download", current: reading.sample.totalBytesInPerSec,
                    points: reading.history.trend { $0.totalBytesInPerSec },
                    color: PopoverPalette.series1, formatter: reading.formatter
                )
                rateMeter(
                    "Upload", current: reading.sample.totalBytesOutPerSec,
                    points: reading.history.trend { $0.totalBytesOutPerSec },
                    color: PopoverPalette.series2, formatter: reading.formatter
                )
            }
            .popoverCard()

            NetworkTrendCard(history: reading.history, interval: reading.interval, formatter: reading.formatter)
            NetworkTotalsRow(sample: reading.sample, formatter: reading.formatter)
        }
    }

    private func rateMeter(
        _ label: String, current: Double, points: [TrendPoint], color: Color, formatter: NetworkFormatter
    ) -> some View {
        let peak = max(points.map(\.value).max() ?? 0, current)
        return MeterRow(
            label,
            value: formatter.rate(current),
            detail: peak > 0 ? "Recent peak \(formatter.rate(peak))" : "No traffic recently",
            fraction: peak > 0 ? current / peak : 0,
            color: color
        )
    }
}

// MARK: - Duplex History

struct NetworkDuplexHistoryPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        LivePopover(
            .network, title: "Traffic History", coordinator: coordinator, preferences: preferences,
            verdict: networkVerdict
        ) { reading in
            HStack(alignment: .top, spacing: 12) {
                NetworkRateReadout(
                    label: "Download", symbol: "arrow.down",
                    value: reading.formatter.rate(reading.sample.totalBytesInPerSec), color: PopoverPalette.series1
                )
                NetworkRateReadout(
                    label: "Upload", symbol: "arrow.up",
                    value: reading.formatter.rate(reading.sample.totalBytesOutPerSec), color: PopoverPalette.series2
                )
            }
            .popoverCard()

            NetworkTrendCard(
                history: reading.history, interval: reading.interval,
                formatter: reading.formatter, height: 96
            )
            NetworkTotalsRow(sample: reading.sample, formatter: reading.formatter)
        }
    }
}

// MARK: - Diagnostics

/// Everything needed to answer "is it me or the network?".
struct NetworkDiagnosticsPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        LivePopover(
            .network, title: "Network Diagnostics", coordinator: coordinator, preferences: preferences,
            verdict: networkVerdict
        ) { reading in
            NetworkConnectionLine(sample: reading.sample)
                .popoverCard()

            if let wifi = reading.sample.wifiDetails {
                WiFiCard(wifi: wifi)
            }

            if reading.sample.hasConnectionDetails {
                NetworkAddressCard(sample: reading.sample)
            } else {
                PopoverEmptyState(
                    systemName: "wifi.slash",
                    title: "No network address",
                    message: "This Mac does not have an IP address right now. Check Wi-Fi or the cable."
                )
            }

            let interfaces = reading.sample.activeInterfaces
            if !interfaces.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    PopoverSectionHeader("Interfaces", trailing: "\(interfaces.count)")
                    NetworkInterfaceList(interfaces: interfaces, formatter: reading.formatter)
                }
            }
        }
    }
}

private struct WiFiCard: View {
    let wifi: WiFiLinkTelemetry

    private var channel: String? {
        guard let channel = wifi.channel else { return wifi.band }
        return wifi.band.map { "\(channel) (\($0))" } ?? "\(channel)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            MeterRow(
                "Wi-Fi signal",
                value: wifi.signalPercent.map(Double.init).map(PopoverFormat.percent),
                detail: wifi.qualityRating,
                fraction: wifi.signalPercent.map { Double($0) / 100 },
                color: PopoverPalette.series1
            )
            if let rate = wifi.txRate, rate > 0 {
                KeyValueRow("Link speed", value: "\(Int(rate.rounded())) Mbps")
            }
            if let channel = channel {
                KeyValueRow("Channel", value: channel)
            }
            if let rssi = wifi.rssi {
                KeyValueRow("Signal strength", value: "\(rssi) dBm")
            }
            if let snr = wifi.snr {
                KeyValueRow("Signal over noise", value: "\(snr) dB")
            }
        }
        .popoverCard()
    }
}
