import SwiftUI
import iStatsCore

/// What the work is, whether it has to wait, and how each part of the processor carries it (`part1.js`, Details).
/// What macOS does not report is left out, with its card if nothing else is in it.
struct CPUDetails: View {
    @StateObject private var feed: CPUDetailsFeed

    private static let destination = CPUCards.destination

    init(coordinator: MetricsCoordinator) {
        _feed = StateObject(wrappedValue: CPUDetailsFeed(coordinator: coordinator))
    }

    var body: some View {
        VStack(spacing: Cutaway.Space.cardGap) {
            if let reading = feed.reading {
                if let shares = reading.shares { work(shares) }
                if let load = reading.load, !reading.cores.isEmpty { waiting(load, cores: reading.cores.count) }
                if !reading.clusters.isEmpty { clusters(reading.clusters) }
                if !reading.cores.isEmpty { cores(reading) }
            }
        }
        .background(WindowSight { feed.setSeen($0) })
    }

    private func work(_ shares: CPUShares) -> some View {
        let parts: [(name: String, value: Int, ink: ChartInk, isUsed: Bool)] = [
            ("Apps", shares.apps, .accent, true), ("macOS", shares.macOS, .second, true), ("Idle", shares.idle, .everythingElse, false),
        ]
        return PanelCard(destination: Self.destination, title: "What the work is") {
            ScaleBar(
                destination: Self.destination, parts: parts.map { .init(name: $0.name, value: Double($0.value), ink: $0.isUsed ? $0.ink : nil) },
                format: { "\(Int($0))%" })
                // The key says the same.
                .accessibilityHidden(true)
            HStack(spacing: 15.5) {
                ForEach(parts, id: \.name) { ShareKey(destination: Self.destination, ink: $0.ink, name: $0.name, value: "\($0.value)%") }
            }
            .padding(.top, 5)
        }
    }

    private func waiting(_ load: LoadAverage, cores: Int) -> some View {
        let colors = Cutaway.colors(for: Self.destination)
        let values = [("1 min", load.oneMinute), ("5 min", load.fiveMinute), ("15 min", load.fifteenMinute)]
        return PanelCard(destination: Self.destination, title: "Waiting line", term: .loadAverage, note: cores == 1 ? "1 core" : "\(cores) cores") {
            LoadCells(load: load.oneMinute, cores: cores).equatable()
            HStack(spacing: 20.5) {
                ForEach(values, id: \.0) { name, value in
                    HStack(spacing: 2.5) {
                        Text(name).cutaway(Cutaway.Typography.body).foregroundStyle(colors.secondTextOnCard)
                        Text(value.isFinite ? String(format: "%.2f", value) : "—").cutaway(Cutaway.Typography.bodyStrong).foregroundStyle(colors.text)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.top, 7)
            if let words = PanelSentences.waitingLine(load.oneMinute, cores: cores) {
                Text(words).cutaway(Cutaway.Typography.small).foregroundStyle(colors.secondTextOnCard)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func clusters(_ clusters: [CPUDetailsReading.Cluster]) -> some View {
        let colors = Cutaway.colors(for: Self.destination)
        return PanelCard(destination: Self.destination, title: "Clusters", term: .peCores) {
            VStack(spacing: 0) {
                ForEach(clusters, id: \.name) { cluster in
                    HStack(spacing: 8) {
                        Text(cluster.name).cutaway(Cutaway.Typography.body).foregroundStyle(colors.secondTextOnCard)
                        Spacer(minLength: 8)
                        Text(cluster.value).cutaway(Cutaway.Typography.bodyNumber).foregroundStyle(colors.text)
                    }
                    .lineLimit(1)
                    .frame(height: 28)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func cores(_ reading: CPUDetailsReading) -> some View {
        let columns = Array(repeating: GridItem(.fixed(CoreMinute.width), spacing: 12), count: 4)
        return PanelCard(destination: Self.destination, title: "Every core, last minute") {
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(reading.cores) { CoreMinute(core: $0, end: reading.end).equatable() }
            }
            .padding(.top, -2)
        }
    }
}

/// One cell for each core, filled as far as there is work.
private struct LoadCells: View, Equatable {
    let load: Double
    let cores: Int
    @Environment(\.isChartPaused) private var isPaused

    nonisolated static func == (a: Self, b: Self) -> Bool { a.load == b.load && a.cores == b.cores }

    var body: some View {
        let ink = ChartInk.accent.color(for: CPUCards.destination, isPaused: isPaused), track = Cutaway.colors(for: CPUCards.destination).track
        HStack(spacing: cores > 12 ? 2 : 3) {
            ForEach(0..<cores, id: \.self) { index in
                let share = min(1, max(0, load - Double(index)))
                LinearGradient(
                    stops: [.init(color: ink, location: share), .init(color: track, location: share)], startPoint: .leading, endPoint: .trailing)
                    .clipShape(RoundedRectangle(cornerRadius: cores > 12 ? 4 : 6, style: .circular))
            }
        }
        .frame(height: 18)
        .accessibilityHidden(true)
    }
}

private struct CoreMinute: View, Equatable {
    static let width: CGFloat = 83

    let core: CPUDetailsReading.Core
    let end: TimeInterval

    nonisolated static func == (a: Self, b: Self) -> Bool { a.core == b.core && a.end == b.end }

    var body: some View {
        let colors = Cutaway.colors(for: CPUCards.destination)
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text(core.name).cutaway(Cutaway.Typography.small).foregroundStyle(colors.secondTextOnCard)
                Spacer(minLength: 2)
                Text(core.percent).cutaway(Cutaway.Typography.smallNumberStrong).foregroundStyle(colors.text)
            }
            .lineLimit(1)
            .frame(height: 16)
            MinuteArea(
                destination: CPUCards.destination, size: CGSize(width: Self.width, height: 20), points: core.minute, longestGap: 10,
                style: .coreLine, maximum: 100, end: end)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(core.fullName), \(core.percent)")
    }
}
