import SwiftUI
import iStatsCore

/// What moves between the memory and the SSD, and how macOS holds the memory (`part1.js`, Details).
struct MemoryDetails: View {
    @StateObject private var feed: MemoryDetailsFeed
    @Environment(\.isChartPaused) private var isPaused

    private static let destination = MemoryCards.destination

    init(coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        _feed = StateObject(wrappedValue: MemoryDetailsFeed(coordinator: coordinator, preferences: preferences))
    }

    var body: some View {
        VStack(spacing: Cutaway.Space.cardGap) {
            if let reading = feed.reading {
                swap(reading)
                PanelCard(destination: Self.destination, title: "How memory is held") {
                    VStack(spacing: 0) {
                        ForEach(reading.rows, id: \.name) { DetailRow(destination: Self.destination, name: $0.name, value: $0.value, term: $0.term) }
                    }
                }
            }
        }
        .background(WindowSight { feed.setSeen($0) })
    }

    private func swap(_ reading: MemoryDetailsReading) -> some View {
        let colors = Cutaway.colors(for: Self.destination)
        let onAccent = Cutaway.color(
            light: CutawayPalette.textOnAccent(for: Self.destination, dark: false), dark: CutawayPalette.textOnAccent(for: Self.destination, dark: true))
        let used = ChartInk.second.color(for: Self.destination, isPaused: isPaused)
        return PanelCard(destination: Self.destination, title: "Swap", term: .swap, note: reading.swap) {
            HStack(spacing: 10) {
                box("Memory", text: onAccent) {
                    $0.fill(ChartInk.accent.color(for: Self.destination, isPaused: isPaused))
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Text("\(reading.out ?? "—") out").cutaway(Cutaway.Typography.smallNumber)
                        SwapArrow().stroke(lineWidth: 1).frame(width: 34, height: 8)
                    }
                    HStack(spacing: 4) {
                        SwapArrow().stroke(lineWidth: 1).frame(width: 34, height: 8).scaleEffect(x: -1)
                        Text("\(reading.back ?? "—") back").cutaway(Cutaway.Typography.smallNumber)
                    }
                }
                .foregroundStyle(colors.secondTextOnCard).lineLimit(1).minimumScaleFactor(0.85)
                .frame(width: 122, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(reading.out ?? "no reading") to the SSD, \(reading.back ?? "no reading") back to memory")
                box("SSD", text: colors.text) {
                    $0.fill(LinearGradient(
                        stops: [.init(color: used, location: reading.swapShare), .init(color: colors.track, location: reading.swapShare)],
                        startPoint: .leading, endPoint: .trailing))
                }
            }
            .padding(.top, 4)
        }
    }

    private func box(_ name: String, text: Color, fill: (RoundedRectangle) -> some View) -> some View {
        Text(name).cutaway(Cutaway.Typography.bodyStrong).foregroundStyle(text)
            .frame(maxWidth: .infinity).frame(height: 44)
            .background(fill(RoundedRectangle(cornerRadius: Cutaway.Radius.swapBox, style: .circular)))
    }
}

/// To the right, 34 x 8 (`part1.js`).
private struct SwapArrow: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: 4))
        path.addLine(to: CGPoint(x: 30, y: 4))
        path.addLines([CGPoint(x: 26, y: 1), CGPoint(x: 30, y: 4), CGPoint(x: 26, y: 7)])
        return path
    }
}
