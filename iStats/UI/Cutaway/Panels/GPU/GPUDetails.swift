import SwiftUI
import iStatsCore

/// The parts of the graphics chip and what it can do (`part1.js`, Details).
struct GPUDetails: View {
    @StateObject private var feed: GPUDetailsFeed

    private static let destination = GPUCards.destination

    init(coordinator: MetricsCoordinator) {
        _feed = StateObject(wrappedValue: GPUDetailsFeed(coordinator: coordinator))
    }

    var body: some View {
        VStack(spacing: Cutaway.Space.cardGap) {
            if let reading = feed.reading {
                card("Engines", term: .gpuEngines, reading.engines)
                if !reading.device.isEmpty { card("This GPU", term: nil, reading.device) }
            }
        }
        .background(WindowSight { feed.setSeen($0) })
    }

    private func card(_ title: String, term: MetricTerm?, _ rows: [GPUDetailsReading.Row]) -> some View {
        PanelCard(destination: Self.destination, title: title, term: term) {
            VStack(spacing: 0) {
                ForEach(rows, id: \.name) { DetailRow(destination: Self.destination, name: $0.name, value: $0.value, copies: $0.copies) }
            }
        }
    }
}
