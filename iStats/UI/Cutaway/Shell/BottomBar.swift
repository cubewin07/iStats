import SwiftUI
import iStatsCore

/// Every panel with its short reading. Watches its own numbers, so a new one never touches the rest of the panel.
struct BottomBar: View {
    let destination: PanelDestination
    let hasBattery: Bool
    @ObservedObject var feed: PanelFeed.Bar
    let select: (PanelDestination) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(feed.items.enumerated()), id: \.element.destination) { index, reading in
                BarItem(
                    reading: reading, panel: destination, shortcut: index < 9 ? index + 1 : nil, hasBattery: hasBattery
                ) { select(reading.destination) }
                .equatable()
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 6)
        .frame(height: Cutaway.Size.bottomBar)
        .background(CardGround(destination: destination, radius: Cutaway.Radius.bottomBar))
        .padding(EdgeInsets(top: 2, leading: 10, bottom: 10, trailing: 10))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Panels")
    }
}

/// Compares what it shows, so it stays untouched while its number stays the same.
struct BarItem: View, Equatable {
    let reading: BottomBarReading
    /// The panel it stands in, for the colours and the selected item.
    let panel: PanelDestination
    let shortcut: Int?
    let hasBattery: Bool
    let select: () -> Void

    @State private var isHovered = false
    @Environment(\.colorSchemeContrast) private var contrast

    private var isSelected: Bool { reading.destination == panel }

    nonisolated static func == (a: BarItem, b: BarItem) -> Bool {
        a.reading == b.reading && a.panel == b.panel && a.shortcut == b.shortcut && a.hasBattery == b.hasBattery
    }

    private var icon: PartIcon {
        switch reading.destination.category {
        case nil: return .grid
        case .cpu: return .cpu
        case .memory: return .memory
        case .gpu: return .gpu
        case .thermal: return .thermal
        case .fan: return .fan
        case .network: return .network
        case .disk: return .disk
        case .power: return hasBattery ? .battery : .bolt
        }
    }

    var body: some View {
        let colors = Cutaway.colors(for: panel)
        Button(action: select) {
            VStack(spacing: 3) {
                icon.view(.bar)
                Text(reading.text).font(Cutaway.Typography.smallest.font).tracking(-0.33).lineLimit(1).fixedSize().frame(height: 11)
            }
            .foregroundStyle(isSelected ? colors.selectedItemText : contrast == .increased ? colors.text : colors.secondTextOnCard)
            .frame(width: Cutaway.Size.barItem, height: Cutaway.Size.barItem)
            .background(Circle().fill(isSelected ? colors.selectedItem : isHovered ? colors.track : .clear))
            .overlay(alignment: .topTrailing) {
                if reading.alertCount > 0 {
                    Circle()
                        .fill(Cutaway.color(light: CutawayPalette.alertDot(dark: false), dark: CutawayPalette.alertDot(dark: true)))
                        .frame(width: 7, height: 7)
                        .padding(2)
                        .background(Circle().fill(isSelected ? colors.selectedItem : colors.solidCard))
                        .offset(x: -5, y: 1)
                }
            }
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(shortcut.map { "\(reading.name)  ⌘\($0)" } ?? reading.name)
        .accessibilityLabel(reading.spokenText)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
