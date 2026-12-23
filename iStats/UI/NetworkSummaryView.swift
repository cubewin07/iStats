import SwiftUI
import iStatsCore

/// Network overview: speeds, connection, trend and each interface.
public struct NetworkSummaryView: View {
    public let sample: NetworkSample?
    public let history: [Sample<NetworkSample>]
    public let networkUnit: Units.NetworkUnit
    public let byteStandard: Units.ByteUnitStandard
    public let refreshInterval: TimeInterval

    public init(
        sample: NetworkSample? = nil,
        history: [Sample<NetworkSample>] = [],
        networkUnit: Units.NetworkUnit = .bytesPerSecond,
        byteStandard: Units.ByteUnitStandard = .iec,
        refreshInterval: TimeInterval = 2.0
    ) {
        self.sample = sample
        self.history = history
        self.networkUnit = networkUnit
        self.byteStandard = byteStandard
        self.refreshInterval = refreshInterval
    }

    public var body: some View {
        let formatter = NetworkFormatter(unit: networkUnit, standard: byteStandard)
        VStack(alignment: .leading, spacing: PopoverMetrics.sectionSpacing) {
            if let sample = sample {
                HStack(spacing: 12) {
                    NetworkPipesIllustrationView(sample: sample, size: CGSize(width: 40, height: 62))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 6) {
                        NetworkConnectionLine(sample: sample)
                        HStack(alignment: .top, spacing: 12) {
                            NetworkRateReadout(
                                label: "Download", symbol: "arrow.down",
                                value: formatter.rate(sample.totalBytesInPerSec), color: PopoverPalette.series1
                            )
                            NetworkRateReadout(
                                label: "Upload", symbol: "arrow.up",
                                value: formatter.rate(sample.totalBytesOutPerSec), color: PopoverPalette.series2
                            )
                        }
                    }
                }
                .popoverCard()

                NetworkTrendCard(history: history, interval: refreshInterval, formatter: formatter)

                if sample.hasConnectionDetails {
                    NetworkAddressCard(sample: sample)
                }

                let interfaces = sample.activeInterfaces
                if !interfaces.isEmpty {
                    CollapsibleSection(title: "Interfaces", count: interfaces.count) {
                        NetworkInterfaceList(interfaces: interfaces, formatter: formatter)
                    }
                }
            } else {
                PopoverEmptyState(systemName: MetricCategory.network.popoverIconName, title: "Waiting for the first network reading")
            }
        }
    }
}

// MARK: - Shared Network Pieces

/// Network rates and totals in the units chosen in Settings.
struct NetworkFormatter {
    let unit: Units.NetworkUnit
    let standard: Units.ByteUnitStandard

    func rate(_ bytesPerSecond: Double) -> String {
        Units.formatNetworkRate(bytesPerSecond, unit: unit, standard: standard, fractionDigits: 1)
    }

    func total(_ bytes: UInt64) -> String {
        Units.formatBytes(bytes, standard: standard, fractionDigits: 1)
    }
}

extension NetworkSample {
    var hasConnectionDetails: Bool {
        localIPv4 != nil || gatewayIPv4 != nil || primaryDNS != nil
    }

    /// Interfaces that carry the main connection or have moved any data.
    var activeInterfaces: [InterfaceThroughput] {
        interfaces
            .filter { $0.interfaceName == primaryInterface || $0.totalBytesIn > 0 || $0.totalBytesOut > 0 }
            .sorted { ($0.bytesInPerSec + $0.bytesOutPerSec) > ($1.bytesInPerSec + $1.bytesOutPerSec) }
    }

    /// Whether anything says the Mac is actually on a network.
    var isConnected: Bool {
        primaryInterface != nil || localIPv4 != nil
    }

    var connectionName: String {
        if let ssid = wifiDetails?.ssid, !ssid.isEmpty { return ssid }
        if let type = primaryType { return type.displayName }
        return isConnected ? "Connected" : "No active connection"
    }
}

/// Connection icon and name, with Wi-Fi quality when known.
struct NetworkConnectionLine: View {
    let sample: NetworkSample

    private var quality: String? {
        sample.wifiDetails?.qualityRating.map { "\($0) signal" } ?? sample.primaryInterface
    }

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: sample.isConnected ? (sample.primaryType ?? .other).iconName : "wifi.slash")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.secondary)
                .accessibilityHidden(true)
            Text(sample.connectionName)
                .font(PopoverFont.section)
                .foregroundColor(.primary)
                .lineLimit(1)
            Spacer(minLength: 4)
            if let quality = quality {
                Text(quality)
                    .font(PopoverFont.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A directional rate. The arrow carries the series color; the number stays in text ink.
struct NetworkRateReadout: View {
    let label: String
    let symbol: String
    let value: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(color)
                Text(label)
                    .font(PopoverFont.caption)
                    .foregroundColor(.secondary)
            }
            Text(value)
                .font(.system(size: 17, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundColor(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value)
    }
}

struct NetworkTrendCard: View {
    let history: [Sample<NetworkSample>]
    let interval: TimeInterval
    let formatter: NetworkFormatter
    var height: CGFloat = 56

    var body: some View {
        let series = [
            TrendSeries("Down", points: history.trend { $0.totalBytesInPerSec }, color: PopoverPalette.series1),
            TrendSeries("Up", points: history.trend { $0.totalBytesOutPerSec }, color: PopoverPalette.series2)
        ]
        TrendCard(
            "Traffic",
            series: series,
            range: TrendCard.autoRange(series, floor: 10_000),
            interval: interval,
            height: height,
            format: { [formatter] in formatter.rate($0) }
        )
    }
}

/// Addresses people look up and paste elsewhere. Click a row to copy it.
struct NetworkAddressCard: View {
    let sample: NetworkSample

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PopoverSectionHeader("Addresses", trailing: "Click to copy")
            CopyableRow("This Mac", value: sample.localIPv4)
            CopyableRow("Router", value: sample.gatewayIPv4)
            CopyableRow("DNS server", value: sample.primaryDNS)
        }
        .popoverCard()
    }
}

struct NetworkInterfaceList: View {
    let interfaces: [InterfaceThroughput]
    let formatter: NetworkFormatter

    var body: some View {
        BoundedList(count: interfaces.count, rowHeight: 36) {
            VStack(alignment: .leading, spacing: 9) {
                ForEach(interfaces, id: \.interfaceName) { interface in
                    HStack(spacing: 8) {
                        Image(systemName: interface.type.iconName)
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .frame(width: 16)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(interface.type.displayName) (\(interface.interfaceName))")
                                .font(PopoverFont.row)
                                .foregroundColor(.primary)
                                .lineLimit(1)
                            if let address = interface.ipv4Address {
                                Text(address)
                                    .font(PopoverFont.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        Spacer(minLength: 4)
                        VStack(alignment: .trailing, spacing: 1) {
                            Text("↓ \(formatter.rate(interface.bytesInPerSec))")
                            Text("↑ \(formatter.rate(interface.bytesOutPerSec))")
                        }
                        .font(PopoverFont.caption)
                        .foregroundColor(.primary)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(interface.type.displayName), \(interface.interfaceName)")
                    .accessibilityValue(
                        "Down \(formatter.rate(interface.bytesInPerSec)), up \(formatter.rate(interface.bytesOutPerSec))"
                    )
                }
            }
        }
        .popoverCard()
    }
}

/// Totals counted by the interfaces themselves.
struct NetworkTotalsRow: View {
    let sample: NetworkSample
    let formatter: NetworkFormatter

    var body: some View {
        StatTileRow {
            StatTile("Received", value: formatter.total(sample.totalBytesIn), swatch: PopoverPalette.series1)
            StatTile("Sent", value: formatter.total(sample.totalBytesOut), swatch: PopoverPalette.series2)
        }
    }
}
