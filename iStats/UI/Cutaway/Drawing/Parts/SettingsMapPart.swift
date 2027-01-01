import SwiftUI
import iStatsCore

/// The Mac in the sidebar of Settings: the parts of the Overview picture, smaller, each a button for its page. Measures
/// are those of the boards `A-Settings`, `-Air`, `-Mini`, `-Studio` and `-iMac`, drawn by `nset.js`.
///
/// The Mac is kept and drawn again only when a category is turned on or off. The ring around the chosen part and the
/// lamps are live. It has no ground of its own: the light of the window lies below it.
struct SettingsMapArt: PictureArt {
    let places: SettingsMapPlaces
    /// The others lose their colour.
    var watched = Set(MetricCategory.allCases)

    var isOpaque: Bool { false }
    var id: String { "settings-map-\(places.id)-\(watched.map(\.rawValue).sorted().joined(separator: ","))" }

    func drawBack(_ painter: Painter) {
        let map = places.map, isDark = painter.isDark, finish = CutawayPalette.OpenedCase(dark: isDark, isMap: true)
        painter.context.saveGState()
        defer { painter.context.restoreGState() }
        painter.context.translateBy(x: SettingsMapPlaces.origin.x, y: SettingsMapPlaces.origin.y)

        if let stand = map.stand?.cgPath(y: { $0 }) {
            painter.fill(stand, finish.stand)
            painter.stroke(stand, finish.standEdge, width: 1)
        }
        painter.card(map.outline.frame, radius: map.outline.radius, of: .overview)
        for port in map.ports { painter.fill(Painter.rounded(port, port.height / 2), finish.port) }
        if let camera = map.camera { painter.fill(CGPath(ellipseIn: camera, transform: nil), finish.port) }
        if let hinge = map.hinge {
            painter.within(CGPath(rect: hinge, transform: nil)) {
                painter.fill(Painter.rounded(CGRect(x: hinge.minX, y: hinge.minY - 6, width: hinge.width, height: hinge.height + 6), 3), finish.hinge)
            }
        }
        if let pipe = map.heatPipe, let area = map.heatPipeArea(fanCount: places.fanCount) {
            painter.faint(if: !watched.contains(.fan)) {
                painter.within(CGPath(rect: area, transform: nil)) { painter.stroke(pipe.path.cgPath(y: { $0 }), finish.heatPipe, width: pipe.width, cap: .round) }
            }
        }

        for fan in places.fans {
            painter.faint(if: !watched.contains(.fan)) {
                painter.openedFan(fan, finish: finish, hasTrack: false)
                let radius = fan.radius - places.fanDiscInset
                painter.fill(
                    CGPath(ellipseIn: CGRect(x: fan.center.x - radius, y: fan.center.y - radius, width: 2 * radius, height: 2 * radius), transform: nil),
                    finish.fanNumber)
            }
        }
        for category in [MetricCategory.network, .thermal, .cpu, .gpu, .memory, .disk, .power] {
            guard let part = map.part(category) else { continue }
            let rect = part.pane.frame
            painter.faint(if: !watched.contains(category)) {
                painter.tintedPart(rect, radius: part.pane.radius, tint: .init(CutawayPalette.OpenedPart(category, dark: isDark).tile, dark: isDark))
                painter.within(Painter.rounded(rect, part.pane.radius)) { drawTexture(category, in: rect, painter) }
            }
        }
    }

    /// What the part does, too weak to be read as a value.
    private func drawTexture(_ category: MetricCategory, in rect: CGRect, _ painter: Painter) {
        switch category {
        case .memory, .disk:
            let color = category == .memory ? CutawayPalette.mapMemoryCell : CutawayPalette.mapDiskCell
            for y in stride(from: rect.minY, to: rect.maxY, by: 10) {
                for x in stride(from: rect.minX, to: rect.maxX, by: 10) {
                    painter.cell(CGRect(x: x + 1.2, y: y + 1.2, width: 7.6, height: 7.6), radius: 2.2, color: color)
                }
            }
        case .network where places.hasBattery:
            let line = Self.path("M0 38C14 36 20 30 32 32C44 34 52 41 64 37C76 33 84 26 100 31", in: rect, width: 100)
            painter.stroke(line, CutawayPalette.mapTrafficLine(dark: painter.isDark), width: 1.3)
        case .power where places.hasBattery:
            let line = "M0 52C30 46 60 34 90 26C130 14 160 30 196 34L248 60"
            painter.fill(Self.path(line + "V72H0Z", in: rect, width: 248), CutawayPalette.mapChargeFill(dark: painter.isDark))
            painter.stroke(Self.path(line, in: rect, width: 248), CutawayPalette.mapChargeLine(dark: painter.isDark), width: 1.3)
        default: break
        }
    }

    /// Stretched to the width of its part, as on the Air.
    private static func path(_ text: String, in rect: CGRect, width: CGFloat) -> CGPath {
        var place = CGAffineTransform(translationX: rect.minX, y: rect.minY).scaledBy(x: rect.width / width, y: 1)
        let path = SVGPath.path(text)
        return path.copy(using: &place) ?? path
    }
}

// MARK: - Places

struct SettingsMapPlaces: Equatable, Sendable {
    /// Room for the shadow and the ring. The sidebar is as wide as the picture.
    static let origin = CGPoint(x: 16, y: 8)

    /// The drawn family, never `macPro` or `unknown`.
    let family: MachineFamily
    let hasBattery: Bool
    /// Nil if not known.
    let fanCount: Int?
    let map: MachineMap

    init(_ family: MachineFamily, hasBattery: Bool, fanCount: Int? = nil) {
        self.family = family.drawn(hasBattery: hasBattery)
        self.hasBattery = hasBattery
        self.fanCount = fanCount
        map = .settings(family, hasBattery: hasBattery)
    }

    var id: String { "\(family.rawValue)-\(hasBattery)-\(fanCount.map(String.init) ?? "all")" }

    /// The Mac itself is 276 wide and 276 or 290 high.
    var size: CGSize { CGSize(width: map.size.width + 2 * Self.origin.x, height: map.size.height + Self.origin.y + 40) }

    var fans: [OverviewPlaces.Fan] {
        map.fans.prefix(max(0, fanCount ?? map.fans.count)).map { OverviewPlaces.Fan(center: $0.center, radius: $0.radius, isOnMap: true) }
    }

    /// The small disc behind the icon, from the edge of the fan.
    var fanDiscInset: CGFloat { family == .macMini || family == .macStudio ? 14 : 11 }

    /// From the edge of a part to its icon and name.
    func padding(_ category: MetricCategory) -> CGSize {
        switch (family, category) {
        case (.macMini, .thermal): return CGSize(width: 10, height: 8)
        case (.macMini, .power): return CGSize(width: 20, height: 11)
        case (.macStudio, .memory): return CGSize(width: 8, height: 8)
        case (.macStudio, .thermal): return CGSize(width: 13, height: 0)
        case (.macStudio, .power): return CGSize(width: 18, height: 0)
        case (.macBookAir, .network), (.macBookAir, .thermal), (.iMac, .network), (.iMac, .thermal): return CGSize(width: 13, height: 0)
        case (.macBookPro, .network), (.macBookPro, .thermal): return CGSize(width: 11, height: 0)
        case (.macBookPro, .memory), (.macBookAir, .memory), (.iMac, .memory): return CGSize(width: 7, height: 8)
        case (.macBookPro, .power), (.macBookAir, .power): return CGSize(width: 13, height: 11)
        case (.iMac, .power): return CGSize(width: 14, height: 8)
        default: return CGSize(width: 9, height: 8)
        }
    }
}

// MARK: - Content

/// Icons, names and what VoiceOver says. The picture and the gallery both use it.
struct SettingsMapContent {
    struct Item: Equatable, Identifiable {
        let id: String
        let category: MetricCategory
        let pane: OverviewPlaces.Pane
        let icon: PartIcon
        let iconRect: CGRect
        /// The second fan shows only its icon.
        let name: String?
        let nameRect: CGRect
        let live: SettingsMapLive
        let spoken: String
        let isSelected: Bool
        /// Only one fan takes the keyboard and VoiceOver.
        let isTwin: Bool
    }

    let art: SettingsMapArt
    let items: [Item]

    init(places: SettingsMapPlaces, watched: Set<MetricCategory>, alerts: [MetricCategory: Int], selected: MetricCategory?) {
        art = SettingsMapArt(places: places, watched: watched)
        let origin = SettingsMapPlaces.origin, fans = places.fans
        func item(_ category: MetricCategory, _ id: String, _ pane: OverviewPlaces.Pane, _ icon: PartIcon, _ name: String?, _ iconRect: CGRect, _ nameRect: CGRect) -> Item {
            let count = alerts[category] ?? 0, isOn = watched.contains(category), isSelected = selected == category
            let words = ["\(category.displayName(hasBattery: places.hasBattery)) settings", isOn ? nil : "not watched", count == 0 ? nil : count == 1 ? "1 alert" : "\(count) alerts"]
            return Item(
                id: id, category: category, pane: pane, icon: icon, iconRect: iconRect, name: name, nameRect: nameRect,
                live: SettingsMapLive(pane: pane, isRound: category == .fan, isSelected: isSelected, hasLamp: count > 0 && name != nil),
                spoken: words.compactMap { $0 }.joined(separator: ", "), isSelected: isSelected, isTwin: name == nil)
        }
        items = MetricCategory.allCases.flatMap { category -> [Item] in
            if category == .fan {
                return fans.enumerated().map { index, fan in
                    let rect = fan.frame.offsetBy(dx: origin.x, dy: origin.y), size: CGFloat = index == 0 ? 22 : 30
                    // Icon and name together in the middle.
                    let top = index == 0 ? rect.midY - 19 : rect.midY - 15
                    return item(
                        .fan, "fan\(index)", .init(rect: rect, radius: fan.radius), .fan, index == 0 ? (fans.count == 1 ? "Fan" : "Fans") : nil,
                        CGRect(x: rect.midX - size / 2, y: top, width: size, height: size), CGRect(x: rect.minX, y: rect.midY + 5, width: rect.width, height: 14))
                }
            }
            guard let part = places.map.part(category) else { return [] }
            let rect = part.pane.frame.offsetBy(dx: origin.x, dy: origin.y), padding = places.padding(category), isRow = rect.height <= 50 && rect.width >= 100
            let left = rect.minX + padding.width
            return [item(
                category, category.rawValue, .init(rect: rect, radius: part.pane.radius), Self.icon(category, places.hasBattery), Self.name(category, places.hasBattery),
                CGRect(x: left, y: isRow ? rect.midY - 10 : rect.minY + padding.height, width: 20, height: 20),
                CGRect(x: left + (isRow ? 28 : 0), y: isRow ? rect.midY - 7 : rect.maxY - padding.height - 14, width: rect.maxX - left - (isRow ? 28 : 0), height: 14))]
        }
    }

    static func icon(_ category: MetricCategory, _ hasBattery: Bool) -> PartIcon {
        switch category {
        case .cpu: return .cpu
        case .gpu: return .gpu
        case .memory: return .memory
        case .thermal: return .thermal
        case .fan: return .fan
        case .network: return .network
        case .disk: return .disk
        case .power: return hasBattery ? .battery : .bolt
        }
    }

    private static func name(_ category: MetricCategory, _ hasBattery: Bool) -> String {
        switch category {
        case .cpu: return "CPU"
        case .gpu: return "GPU"
        case .memory: return "Memory"
        case .thermal: return "Heat"
        case .fan: return "Fans"
        case .network: return "Network"
        case .disk: return "Disk"
        case .power: return hasBattery ? "Battery" : "Power"
        }
    }
}

/// The ring around the chosen part and the lamp of a part with an alert.
struct SettingsMapLive: Hashable {
    let pane: OverviewPlaces.Pane
    let isRound: Bool
    let isSelected: Bool
    let hasLamp: Bool

    /// The ring lies around the part.
    var area: CGRect { pane.rect.insetBy(dx: -7, dy: -7) }

    var lamp: CGRect {
        if isRound {
            let reach = (pane.radius - 5) * 0.7071
            return CGRect(x: pane.rect.midX + reach - 5, y: pane.rect.midY - reach - 5, width: 10, height: 10)
        }
        // In a low part closer to the corner, away from the name.
        let isRow = pane.rect.height <= 50
        return CGRect(x: pane.rect.maxX - (isRow ? 14 : 18), y: pane.rect.minY + (isRow ? 4 : 9), width: 10, height: 10)
    }

    func draw(with painter: Painter) {
        if isSelected {
            let skin = CutawayPalette.Skin(for: .overview, dark: painter.isDark)
            func outline(_ distance: CGFloat) -> CGPath { Painter.rounded(pane.rect.insetBy(dx: -distance, dy: -distance), pane.radius + distance) }
            painter.ring(outline(6), inside: outline(3), color: skin.text)
            painter.ring(outline(3), inside: outline(0), color: skin.solidCard)
        }
        if hasLamp { painter.fill(CGPath(ellipseIn: lamp, transform: nil), CutawayPalette.mapLamp) }
    }
}

// MARK: - Picture

struct SettingsMapPicture: View {
    let family: MachineFamily
    let hasBattery: Bool
    /// The fans this Mac has, if known. Without fans they are not drawn and not mentioned.
    var fanCount: Int?
    var watched = Set(MetricCategory.allCases)
    /// How many alerts go on in a category.
    var alerts: [MetricCategory: Int] = [:]
    /// Nil on a page that belongs to no part.
    let selected: MetricCategory?
    var cache: PictureCache = .shared
    var select: (MetricCategory) -> Void = { _ in }

    var body: some View {
        let places = SettingsMapPlaces(family, hasBattery: hasBattery, fanCount: fanCount)
        let content = SettingsMapContent(places: places, watched: watched, alerts: alerts, selected: selected)
        let items = content.items.inReadingOrder(\.live.area)
        LayeredPicture(art: content.art, size: places.size, ground: .clear, cache: cache) {
            ZStack(alignment: .topLeading) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    SettingsMapButton(item: item) { select(item.category) }
                        .equatable()
                        .place(item.live.area)
                        // The ring lies over the neighbours.
                        .zIndex(item.isSelected ? 1 : 0)
                        .accessibilitySortPriority(Double(items.count - index))
                }
            }
            .frame(width: places.size.width, height: places.size.height, alignment: .topLeading)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Parts of your Mac")
        }
    }
}

private struct SettingsMapButton: View, Equatable {
    let item: SettingsMapContent.Item
    let select: () -> Void

    nonisolated static func == (a: SettingsMapButton, b: SettingsMapButton) -> Bool { a.item == b.item }

    var body: some View {
        let area = item.live.area, pane = item.pane.rect.offsetBy(dx: -area.minX, dy: -area.minY)
        Button(action: select) {
            ZStack(alignment: .topLeading) {
                PictureLiveLayer(reading: item.live, area: area) { $0.draw(with: $1) }
                Group {
                    item.icon.view(size: item.iconRect.width, lineWidth: 1.7).place(item.iconRect.offsetBy(dx: -area.minX, dy: -area.minY))
                    if let name = item.name {
                        Text(name).cutaway(Cutaway.Typography.smallStrong).lineLimit(1)
                            .place(item.nameRect.offsetBy(dx: -area.minX, dy: -area.minY), alignment: item.category == .fan ? .center : .leading)
                    }
                }
                .foregroundStyle(Self.color(item.category))
            }
            .frame(width: area.width, height: area.height, alignment: .topLeading)
            .contentShape(Path(Painter.rounded(pane, item.pane.radius)))
        }
        .buttonStyle(.plain)
        .modifier(Unfocusable(isOn: item.isTwin))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.spoken)
        .accessibilityAddTraits(item.isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, select)
        .accessibilityHidden(item.isTwin)
    }

    private static func color(_ category: MetricCategory) -> Color {
        Cutaway.color(light: CutawayPalette.OpenedPart(category, dark: false).mapText, dark: CutawayPalette.OpenedPart(category, dark: true).mapText)
    }
}

/// Buttons take the keyboard as macOS is set up. Only the second fan never does.
private struct Unfocusable: ViewModifier {
    let isOn: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isOn { content.focusable(false) } else { content }
    }
}

// MARK: - Gallery

#if DEBUG
extension GalleryPart {
    static let settingsMap: GalleryPart = {
        let all = Set(MetricCategory.allCases), disk: [MetricCategory: Int] = [.disk: 1]
        // The Mac lies at 16, 259 in the window.
        let origin = CGPoint(x: 0, y: 259 - SettingsMapPlaces.origin.y)
        return GalleryPart(
            name: "settings", destination: .overview, size: SettingsMapPlaces(.macBookPro, hasBattery: true).size, boardOrigin: origin,
            cases: [
                mapCase("board", "A-Settings", .macBookPro, all, disk, nil),
                mapCase("0", "A-Settings", .macBookPro, [], [:], nil),
                mapCase("50", "A-Settings", .macBookPro, all, [:], .cpu),
                mapCase("100", "A-Settings", .macBookPro, all, disk, .power),
                mapCase("missing", "A-Settings", .macBookPro, all.subtracting([.gpu, .fan, .network, .disk]), [:], .gpu),
                mapCase("alerts", "A-Settings", .macBookPro, all, Dictionary(uniqueKeysWithValues: all.map { ($0, 2) }), .fan),
                mapCase("air", "A-Settings-Air", .macBookAir, all, disk, .cpu),
                mapCase("mini", "A-Settings-Mini", .macMini, all, disk, .fan),
                mapCase("studio", "A-Settings-Studio", .macStudio, all, disk, .power),
                mapCase("imac", "A-Settings-iMac", .iMac, all, disk, .fan),
                mapCase("mini-0", "A-Settings-Mini", .macMini, [], [:], nil),
                mapCase("studio-0", "A-Settings-Studio", .macStudio, [], [:], .network),
                mapCase("imac-0", "A-Settings-iMac", .iMac, [], [:], .thermal),
            ])
    }()

    /// The window behind the map, which the app draws itself.
    private struct WindowLight: PictureArt {
        let id = "settings-window"
        let origin: CGPoint
        func drawBack(_ painter: Painter) {
            painter.context.saveGState()
            painter.context.translateBy(x: -origin.x, y: -origin.y)
            painter.settingsLight(window: CGSize(width: 1_000, height: 740), sidebarWidth: 308)
            painter.context.restoreGState()
        }
    }

    private static let windowCache = PictureCache(keepSeconds: 600)

    private static func mapCase(
        _ name: String, _ board: String, _ family: MachineFamily, _ watched: Set<MetricCategory>, _ alerts: [MetricCategory: Int], _ selected: MetricCategory?
    ) -> GalleryCase {
        let hasBattery = family == .macBookPro || family == .macBookAir
        let light = WindowLight(origin: CGPoint(x: 0, y: 259 - SettingsMapPlaces.origin.y)), size = SettingsMapPlaces(.macBookPro, hasBattery: true).size
        let content = SettingsMapContent(places: .init(family, hasBattery: hasBattery), watched: watched, alerts: alerts, selected: selected)
        func fixed(_ painter: Painter) {
            light.drawBack(painter)
            content.art.drawBack(painter)
        }
        func ink(_ category: MetricCategory) -> (Bool) -> iStatsCore.RGBColor { { CutawayPalette.OpenedPart(category, dark: $0).mapText } }
        return GalleryCase(
            name: name, board: board,
            picture: { cache in
                AnyView(ZStack(alignment: .topLeading) {
                    LayeredPicture(art: light, size: size, ground: .clear, cache: windowCache) { EmptyView() }
                    SettingsMapPicture(family: family, hasBattery: hasBattery, watched: watched, alerts: alerts, selected: selected, cache: cache)
                })
            },
            ground: { painter in
                fixed(painter)
                for item in content.items.sorted(by: { !$0.isSelected && $1.isSelected }) { item.live.draw(with: painter) }
            },
            fixed: fixed,
            places: content.items.map(\.live.area),
            texts: content.items.flatMap { item in
                // An icon needs 3 to 1, like a large number.
                let icon = GalleryText(name: "\(item.id) icon", rect: item.iconRect, color: \.text, isLarge: true, ownColor: ink(item.category))
                guard let name = item.name else { return [icon] }
                let width = min(item.nameRect.width, Cutaway.Typography.smallStrong.width(of: name).rounded(.up) + 1)
                let x = item.category == .fan ? item.nameRect.midX - width / 2 : item.nameRect.minX
                return [icon, GalleryText(
                    name: "\(item.id) name", rect: CGRect(x: x, y: item.nameRect.minY, width: width, height: 14), color: \.text, ownColor: ink(item.category))]
            })
    }
}
#endif
