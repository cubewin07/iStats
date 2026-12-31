import Foundation

/// Colours of the Cutaway panels (ADR 0019). Exact values and formulas: `docs/phases/phase-10-cutaway/design.md` §7.
public enum CutawayPalette {

    /// The light that fills a panel, and the accent everything else is mixed from.
    public struct Light: Equatable, Sendable {
        public let base: RGBColor
        public let left: RGBColor
        public let upperRight: RGBColor
        public let below: RGBColor
        public let accent: RGBColor

        fileprivate init(_ base: UInt32, _ left: UInt32, _ upperRight: UInt32, _ below: UInt32, accent: UInt32) {
            self.base = RGBColor(rgb: base)
            self.left = RGBColor(rgb: left)
            self.upperRight = RGBColor(rgb: upperRight)
            self.below = RGBColor(rgb: below)
            self.accent = RGBColor(rgb: accent)
        }
    }

    /// `.overview` is also the light of the Settings window.
    public static func light(for destination: PanelDestination, dark: Bool) -> Light {
        switch destination {
        case .overview:
            return dark ? Light(0x10131C, 0x35426F, 0x4B3768, 0x1E4B5E, accent: 0xAEBBE8)
                        : Light(0xEBEEF6, 0xC2CEF2, 0xE2D4F6, 0xC2E4EF, accent: 0x3A4468)
        case .category(.cpu):
            return dark ? Light(0x130C33, 0x5A3BDE, 0x7A3FD0, 0x26359C, accent: 0xB4A2FF)
                        : Light(0xEDE8FF, 0xB9A6FF, 0xE3CCFF, 0xBFD4FF, accent: 0x5A3DF0)
        case .category(.memory):
            return dark ? Light(0x052420, 0x0B7266, 0x197553, 0x14507E, accent: 0x58DCC7)
                        : Light(0xE2F6F1, 0x8AE2D2, 0xC6F1CF, 0xB2DDFB, accent: 0x0A7F70)
        case .category(.gpu):
            return dark ? Light(0x2A0719, 0xB01F68, 0xA63E3A, 0x5A2596, accent: 0xFF8CC5)
                        : Light(0xFFE9F3, 0xFFABD4, 0xFFD3BF, 0xE0C9FF, accent: 0xC81F78)
        case .category(.thermal):
            return dark ? Light(0x260D08, 0xA83A18, 0x9A5214, 0x6E1B40, accent: 0xFF9F6B)
                        : Light(0xFFF0E3, 0xFFC79A, 0xFFE3A6, 0xFFC6C6, accent: 0xC4430E)
        case .category(.fan):
            return dark ? Light(0x081A26, 0x19628A, 0x19797F, 0x283D81, accent: 0x7FCDF3)
                        : Light(0xE6F1F8, 0xA9D6F1, 0xC3ECEE, 0xC9D4F8, accent: 0x1B72A1)
        case .category(.network):
            return dark ? Light(0x071430, 0x2251C6, 0x1774AF, 0x4532A7, accent: 0x8BB8FF)
                        : Light(0xE4EEFF, 0x9FC5FF, 0xBDE7FF, 0xD0C9FF, accent: 0x1D62DF)
        case .category(.disk):
            return dark ? Light(0x061E0E, 0x176B31, 0x3E6819, 0x0C5448, accent: 0x79DD93)
                        : Light(0xE3F6E7, 0xA0E4AF, 0xD6F2AE, 0xAFE8DB, accent: 0x25803B)
        case .category(.power):
            return dark ? Light(0x121D06, 0x4A6D0C, 0x5E6414, 0x185C30, accent: 0xC6E55E)
                        : Light(0xF3F8DA, 0xD2EC80, 0xFBE796, 0xB9ECB6, accent: 0x4B7D0C)
        }
    }

    /// Every colour of one panel in one mode. Translucent roles carry their alpha.
    public struct Skin: Equatable, Sendable {
        /// The colour below the three glows.
        public let base: RGBColor
        public let accent: RGBColor
        public let text: RGBColor
        public let secondTextOnCard: RGBColor
        public let secondTextOnLight: RGBColor
        public let card: RGBColor
        /// Lit edge of a card, like that of a control, and its soft shadow. The shadow is clear in dark mode.
        public let cardEdgeTop: RGBColor
        public let cardEdgeRing: RGBColor
        public let cardShadow: RGBColor
        /// Opaque, for sheets that slide over a panel.
        public let solidCard: RGBColor
        /// Behind bars and meters.
        public let track: RGBColor
        /// The time range control and the "Find an app" field.
        public let controlFill: RGBColor
        /// Second text on `controlFill`: ranges that are not selected, and the field's text.
        public let controlText: RGBColor
        public let selectedTab: RGBColor
        public let selectedRange: RGBColor
        /// Lit edge of the control and of the selected tab and range: a 1 pt line along the top inside a 1 pt ring.
        /// Clear in light mode.
        public let controlEdgeTop: RGBColor
        public let controlEdgeRing: RGBColor
        public let hairline: RGBColor
        /// The three largest apps of a chart, largest first.
        public let appTones: [RGBColor]
        /// "Everything else" in a chart.
        public let quietTone: RGBColor
        /// The filled circle of the bottom bar.
        public let selectedItem: RGBColor
        public let selectedItemText: RGBColor
        /// Tinted parts in Overview and the Settings map.
        public let tile: RGBColor
        /// The filled button, such as "Resume" (`BTN` and `BTNFG` in `theme.js`).
        public let button: RGBColor
        public let buttonText: RGBColor
        /// Opaque, behind the help (`SHEET`).
        public let sheet: RGBColor

        public init(for destination: PanelDestination, dark: Bool) {
            let light = CutawayPalette.light(for: destination, dark: dark)
            let accent = light.accent
            let white = PaletteContrast.white
            let ink = RGBColor(rgb: 0x0B0B14)
            self.base = light.base
            self.accent = accent
            if dark {
                text = accent.mixed(with: white, by: 0.93)
                secondTextOnCard = accent.mixed(with: white, by: 0.76)
                secondTextOnLight = accent.mixed(with: white, by: 0.76)
                card = white.withAlpha(0.075)
                cardShadow = ink.withAlpha(0)
                solidCard = light.base.mixed(with: white, by: 0.12)
                track = white.withAlpha(0.13)
                controlFill = card
                controlText = secondTextOnCard
                selectedTab = white.withAlpha(0.08)
                selectedRange = white.withAlpha(0.06)
                controlEdgeTop = white.withAlpha(0.14)
                controlEdgeRing = white.withAlpha(0.05)
                cardEdgeTop = controlEdgeTop
                cardEdgeRing = controlEdgeRing
                hairline = white.withAlpha(0.12)
                appTones = [white, accent.mixed(with: light.base, by: 0.24), accent.mixed(with: light.base, by: 0.5)]
                quietTone = accent.mixed(with: light.base, by: 0.6)
                selectedItem = white
                // White needs the deep light-mode accent for the text on it.
                selectedItemText = CutawayPalette.light(for: destination, dark: false).accent.mixed(with: ink, by: 0.72)
                tile = accent
                button = white
                buttonText = accent.mixed(with: ink, by: 0.8)
                sheet = light.base.mixed(with: white, by: 0.07)
            } else {
                text = accent.mixed(with: ink, by: 0.8)
                secondTextOnCard = accent.mixed(with: RGBColor(rgb: 0x34343F), by: 0.66)
                secondTextOnLight = accent.mixed(with: RGBColor(rgb: 0x15151D), by: 0.62)
                card = white.withAlpha(0.62)
                cardEdgeTop = white.withAlpha(0)
                cardEdgeRing = white.withAlpha(0.75)
                cardShadow = accent.mixed(with: ink, by: 0.3).withAlpha(0.36)
                solidCard = light.base.mixed(with: white, by: 0.72)
                track = accent.withAlpha(0.13)
                controlFill = track
                controlText = secondTextOnLight
                selectedTab = white
                selectedRange = white
                controlEdgeTop = white.withAlpha(0)
                controlEdgeRing = white.withAlpha(0)
                hairline = text.withAlpha(0.12)
                appTones = [accent, accent.mixed(with: white, by: 0.44), accent.mixed(with: white, by: 0.7)]
                quietTone = accent.mixed(with: RGBColor(rgb: 0x8E8E9E), by: 0.66).mixed(with: white, by: 0.42)
                selectedItem = accent
                selectedItemText = white
                tile = CutawayPalette.lightTile(for: destination) ?? accent
                button = accent.mixed(with: ink, by: 0.72)
                buttonText = white
                sheet = light.base.mixed(with: white, by: 0.6)
            }
        }
    }

    private static func lightTile(for destination: PanelDestination) -> RGBColor? {
        guard let category = destination.category else { return nil }
        switch category {
        case .cpu: return RGBColor(rgb: 0x7F63FF)
        case .memory: return RGBColor(rgb: 0x1CC4AD)
        case .gpu: return RGBColor(rgb: 0xF4549F)
        case .thermal: return RGBColor(rgb: 0xFF8A4C)
        case .fan: return RGBColor(rgb: 0x33A6E4)
        case .network: return RGBColor(rgb: 0x4389FF)
        case .disk: return RGBColor(rgb: 0x3FC86B)
        case .power: return RGBColor(rgb: 0xA6D330)
        }
    }

    // MARK: - Alerts and explanations

    /// The strip above the tabs while an alert is going on (the Disk board in `part2.js`). The same on every panel.
    public struct AlertStrip: Equatable, Sendable {
        /// From the left to the right.
        public let from: RGBColor
        public let to: RGBColor
        public let ring: RGBColor
        public let text: RGBColor
        public let button: RGBColor
        public let buttonText: RGBColor

        public init(dark: Bool) {
            let white = PaletteContrast.white
            from = dark ? RGBColor(rgb: 0xFF823C).withAlpha(0.26) : RGBColor(rgb: 0xFFD9BD)
            to = dark ? RGBColor(rgb: 0xFF823C).withAlpha(0.16) : RGBColor(rgb: 0xFFE7D3)
            ring = white.withAlpha(dark ? 0.1 : 0.7)
            text = RGBColor(rgb: dark ? 0xFFE0C9 : 0x6E2C05)
            button = RGBColor(rgb: dark ? 0xFFC29A : 0xA3440C)
            buttonText = dark ? RGBColor(rgb: 0x3A1604) : white
        }
    }

    /// The dot on an item of the bottom bar.
    public static func alertDot(dark: Bool) -> RGBColor { RGBColor(rgb: dark ? 0xFF9A5C : 0xE0560F) }

    /// The dark card behind an "i" (`POP`), and "Typical: …" on it. Its other text is white.
    public static func explanation(dark: Bool) -> RGBColor { RGBColor(rgb: dark ? 0x343C43 : 0x14181C) }
    public static let explanationTypical = RGBColor(rgb: 0xF2D48A)

    /// Behind the pin while the panel is pinned.
    public static let pinned = RGBColor(rgb: 0x7F7F7F).withAlpha(0.3)

    // MARK: - CPU cores

    /// Light inside a core, from the top of a full cell to its bottom (`g1` in `part1.js`).
    public static func cpuCoreFill(dark: Bool) -> [(position: Double, color: RGBColor)] {
        let stops: [(UInt32, Double)] = dark
            ? [(0xFFFFFF, 0.72), (0xC3B2FF, 0.42), (0x9A84FF, 0.16)]
            : [(0x7A5CFF, 0.85), (0x8B70FF, 0.5), (0xA994FF, 0.22)]
        return zip([0, 0.55, 1], stops).map { (position: $0, color: RGBColor(rgb: $1.0).withAlpha($1.1)) }
    }

    /// The clear cell of a core, on a card.
    public static func cpuCoreCell(dark: Bool) -> RGBColor { PaletteContrast.white.withAlpha(dark ? 0.07 : 0.4) }
    public static func selectedCPUCoreCell(dark: Bool) -> RGBColor { PaletteContrast.white.withAlpha(dark ? 0.1 : 0.86) }
    /// The name in a core's cell ("E4"). The second text would have only 4.05 to 1 on the brightest spot in dark mode.
    public static func cpuCoreName(dark: Bool) -> RGBColor {
        let skin = Skin(for: .category(.cpu), dark: dark)
        return dark ? skin.text : skin.secondTextOnLight
    }
    /// Clear in light mode, where the cell itself turns white.
    public static func selectedCPUCoreRing(dark: Bool) -> RGBColor { PaletteContrast.white.withAlpha(dark ? 0.6 : 0) }

    // MARK: - Memory and GPU (task 10.3)

    /// The dot of a kind of memory, and the lower end of its cells (`T` in `part1.js`).
    public static func memoryKind(_ kind: MemoryCells.Kind, dark: Bool) -> RGBColor {
        switch kind {
        case .apps: return RGBColor(rgb: dark ? 0x7FF0DC : 0x0A8A79)
        case .wired: return RGBColor(rgb: dark ? 0x86C6FF : 0x3E86E0)
        case .compressed: return RGBColor(rgb: dark ? 0xFFCB7A : 0xEE9A1C)
        case .cached: return RGBColor(rgb: dark ? 0x2F8378 : 0x7CCFC1)
        case .free: return RGBColor(rgb: dark ? 0x1A4540 : 0xFFFFFF)
        }
    }

    /// From the top of a cell to its bottom (`chip` in `part1.js`). Free cells are almost clear.
    public static func memoryCell(_ kind: MemoryCells.Kind, dark: Bool) -> [(position: Double, color: RGBColor)] {
        if kind == .free {
            let clear = PaletteContrast.white.withAlpha(dark ? 0.07 : 0.7)
            return [(0, clear), (1, clear)]
        }
        let color = memoryKind(kind, dark: dark)
        return [(0, color.mixed(with: PaletteContrast.white, by: dark ? 0.12 : 0.16)), (1, color)]
    }

    /// Cells of the kinds that are not selected (`iso` in `part1.js`).
    public static let quietMemoryOpacity = 0.16
    /// Behind the name of the selected kind.
    public static func selectedMemoryKind(dark: Bool) -> RGBColor { PaletteContrast.white.withAlpha(dark ? 0.16 : 0.7) }

    /// The dots of the two steps (`TI` and `RE` in `part1.js`).
    public static func gpuTiler(dark: Bool) -> RGBColor { RGBColor(rgb: dark ? 0xFFC79E : 0xF08A3C) }
    public static func gpuRenderer(dark: Bool) -> RGBColor { RGBColor(rgb: dark ? 0xFF9ACC : 0xD0257F) }

    /// Lit cells of the screen, from its top to its bottom (`gp1` and `gp2` in `part1.js`).
    public static func gpuRendererCells(dark: Bool) -> [(position: Double, color: RGBColor)] {
        let hex: [UInt32] = dark ? [0xFFFFFF, 0xFFA9D3, 0xC9488C] : [0xE0409A, 0xEE62AE, 0xF79CCB]
        return zip([0, 0.5, 1], hex).map { (position: $0, color: RGBColor(rgb: $1)) }
    }
    public static func gpuTilerCells(dark: Bool) -> [(position: Double, color: RGBColor)] {
        let hex: [UInt32] = dark ? [0xFFE0BC, 0xFFA97C] : [0xF08A3C, 0xF9B07A]
        return zip([0, 1], hex).map { (position: $0, color: RGBColor(rgb: $1)) }
    }
    /// A cell of the screen that is not lit.
    public static func gpuDarkCell(dark: Bool) -> RGBColor { PaletteContrast.white.withAlpha(dark ? 0.07 : 0.62) }

    // MARK: - Tinted parts

    /// A frosted part in its own colour (`glass` in `fin.js`), lit from the upper left.
    public struct PartTint: Equatable, Sendable {
        public let from: RGBColor
        public let to: RGBColor
        public let shadow: RGBColor
        public let edgeTop: RGBColor
        public let edgeRing: RGBColor

        public init(_ color: RGBColor, dark: Bool) {
            let white = PaletteContrast.white
            if dark {
                let deep = color.mixed(with: RGBColor(rgb: 0x101018), by: 0.3)
                from = deep.withAlpha(0.52)
                to = deep.withAlpha(0.3)
                shadow = deep.withAlpha(0)
                edgeTop = white.withAlpha(0.22)
                edgeRing = white.withAlpha(0.07)
            } else {
                from = color.mixed(with: white, by: 0.74)
                to = color.mixed(with: white, by: 0.5)
                shadow = color.mixed(with: RGBColor(rgb: 0x000000), by: 0.45).withAlpha(0.5)
                edgeTop = white.withAlpha(0)
                edgeRing = white.withAlpha(0.6)
            }
        }
    }

    // MARK: - Heat

    /// Colour of a temperature on the fan curve and the heat map (`STOPS` in `art.js`). Clamped at both ends.
    public static func heat(celsius: Double, dark: Bool) -> RGBColor {
        let stops = heatStops(dark: dark)
        guard let upper = stops.firstIndex(where: { $0.celsius >= celsius }) else { return stops[stops.count - 1].color }
        guard upper > 0 else { return stops[0].color }
        let a = stops[upper - 1], b = stops[upper]
        return a.color.mixed(with: b.color, by: (celsius - a.celsius) / (b.celsius - a.celsius))
    }

    public static func heatStops(dark: Bool) -> [(celsius: Double, color: RGBColor)] {
        let hex: [UInt32] = dark
            ? [0x2C3E63, 0x3F5F78, 0x7F7A5E, 0xC08A3E, 0xEE8A34, 0xF25A2A, 0xE0304A]
            : [0xBFD8F2, 0xCFE3E6, 0xEBE6BE, 0xFFDC8A, 0xFFB55C, 0xFF7A3D, 0xEE3F4E]
        return zip([28, 34, 39, 44, 51, 58, 70], hex).map { ($0, RGBColor(rgb: $1)) }
    }

    /// The temperature scale bar, positions 0 to 1 (`SCALE` in `art.js`).
    public static func heatScale(dark: Bool) -> [(position: Double, color: RGBColor)] {
        let colors = heatStops(dark: dark).map(\.color)
        let end = RGBColor(rgb: dark ? 0xFF5C8A : 0xA8123A)
        return Array(zip([0, 0.09, 0.16, 0.22, 0.28, 0.36, 0.45, 0.60, 0.86], [colors[0]] + colors + [end]))
            .map { (position: $0.0, color: $0.1) }
    }

    // MARK: - Shape of the light

    /// An ellipse fading evenly from its centre to nothing at its radius. All values are shares of the panel's size.
    public struct Glow: Equatable, Sendable {
        public let color: RGBColor
        public let centerX: Double
        public let centerY: Double
        public let radiusX: Double
        public let radiusY: Double
    }

    /// Topmost first, over `Light.base` (`glowOf` in `theme.js`). `wide` is the Settings window.
    public static func glows(for destination: PanelDestination, dark: Bool, wide: Bool = false) -> [Glow] {
        let light = CutawayPalette.light(for: destination, dark: dark)
        func glow(_ color: RGBColor, _ x: Double, _ y: Double, _ rx: Double, _ ry: Double) -> Glow {
            Glow(color: color, centerX: x, centerY: y, radiusX: rx, radiusY: ry)
        }
        if wide {
            return [glow(light.left, 0.08, 0.24, 0.70, 0.62),
                    glow(light.upperRight, 1.00, 0.00, 0.60, 0.60),
                    glow(light.below, 0.88, 0.96, 0.70, 0.60)]
        }
        return dark
            ? [glow(light.left, 0.26, 0.33, 0.86, 0.42),
               glow(light.upperRight, 1.00, 0.14, 0.70, 0.40),
               glow(light.below, 0.84, 0.82, 0.90, 0.46)]
            : [glow(light.left, 0.22, 0.32, 0.90, 0.46),
               glow(light.upperRight, 0.96, 0.12, 0.80, 0.44),
               glow(light.below, 0.90, 0.78, 0.90, 0.50)]
    }

    /// Colour of the light at a point, as shares of the panel's width and height.
    public static func lightColor(for destination: PanelDestination, dark: Bool, wide: Bool = false, x: Double, y: Double) -> RGBColor {
        glows(for: destination, dark: dark, wide: wide).reversed()
            .reduce(light(for: destination, dark: dark).base) { below, glow in
                let distance = hypot((x - glow.centerX) / glow.radiusX, (y - glow.centerY) / glow.radiusY)
                return glow.color.withAlpha(max(0, 1 - distance)).composited(over: below)
            }
    }
}

// MARK: - Battery, Network and Disk pictures (10.3c)

/// Exact copies from `part3.js`, `part4.js` and `art.js` in `reference/source`.
extension CutawayPalette {
    public typealias Stop = (position: Double, color: RGBColor)

    private static func stops(_ from: UInt32, _ fromAlpha: Double, _ to: UInt32, _ toAlpha: Double) -> [Stop] {
        [(0, RGBColor(rgb: from).withAlpha(fromAlpha)), (1, RGBColor(rgb: to).withAlpha(toAlpha))]
    }

    // MARK: Battery (`part4.js`)

    /// Today's charge, from its highest point down (gradient `bf`).
    public static func chargeFill(dark: Bool) -> [Stop] {
        dark ? stops(0x8FB52E, 0.74, 0x54701A, 0.5) : stops(0xA6D330, 1, 0xD9EF97, 0.95)
    }
    /// The forecast (gradient `hat`).
    public static func forecastFill(dark: Bool) -> [Stop] {
        dark ? stops(0xC6E55E, 0.36, 0xC6E55E, 0.08) : stops(0xA6D330, 0.55, 0xA6D330, 0.2)
    }
    public static func chargeLine(dark: Bool) -> RGBColor { RGBColor(rgb: dark ? 0xE9FAA8 : 0x7FA814) }
    /// Ring of the marker at the current charge. In light mode it is the accent.
    public static func chargeMarkerRing(dark: Bool) -> RGBColor { RGBColor(rgb: dark ? 0x2B3A05 : 0x4B7D0C) }
    public static func chargeMarkerHalo(dark: Bool) -> RGBColor { PaletteContrast.white.withAlpha(dark ? 0.22 : 0.55) }
    /// The pole of the battery shell.
    public static func batteryPoleEdge(dark: Bool) -> RGBColor { PaletteContrast.white.withAlpha(dark ? 0.1 : 0.75) }
    /// Amber (`AM`), for a charger that is too weak and a link that is broken.
    public static func attention(dark: Bool) -> RGBColor { RGBColor(rgb: dark ? 0xFFB35C : 0xB4560A) }

    // MARK: Volumes of the Disk panel (`part3.js`)

    /// The bar of a drive that is nearly full.
    public static func nearlyFullBar(dark: Bool) -> RGBColor { RGBColor(rgb: dark ? 0xFF9A5C : 0xD8621C) }

    // MARK: Network (`part3.js`)

    /// The word "Down" (accent in dark mode) and "Up" (`UPT`).
    public static func downloadText(dark: Bool) -> RGBColor { RGBColor(rgb: dark ? 0x8BB8FF : 0x1450BD) }
    public static func uploadText(dark: Bool) -> RGBColor { RGBColor(rgb: dark ? 0xD3C2FF : 0x5B35C6) }
    /// The line itself; its glow has the accent.
    public static func downloadLine(dark: Bool) -> RGBColor { RGBColor(rgb: dark ? 0xA9C8FF : 0x1D62DF) }
    public static func uploadLine(dark: Bool) -> RGBColor { RGBColor(rgb: dark ? 0xCDB8FF : 0x7446EA) }
    /// Gradients `nd` and `nu`, both from top to bottom.
    public static func downloadFill(dark: Bool) -> [Stop] {
        dark ? stops(0x8BB8FF, 0.7, 0x8BB8FF, 0.06) : stops(0x1D62DF, 0.62, 0x1D62DF, 0.06)
    }
    public static func uploadFill(dark: Bool) -> [Stop] {
        dark ? stops(0xCDB8FF, 0.1, 0xCDB8FF, 0.6) : stops(0x7446EA, 0.1, 0x7446EA, 0.55)
    }

    /// The laptop, router and globe (`obj` in `art.js`). The same in both modes, except the waves.
    public enum RouteObject {
        public static let shadow = RGBColor(red: 0, green: 0, blue: 0, alpha: 0.18)
        public static let laptopBody = stops(0xEDF1F5, 1, 0x98A5B2, 1)
        public static let laptopScreen = stops(0x5E97F6, 1, 0x173F92, 1)
        public static let laptopFrame = RGBColor(rgb: 0x10161D)
        public static let laptopNotch = RGBColor(rgb: 0x7B8894)
        public static let laptopSheen = PaletteContrast.white.withAlpha(0.18)
        public static let routerBody = stops(0xFFFFFF, 1, 0xC3CDD8, 1)
        public static let routerLamp = RGBColor(rgb: 0x2F7BEA)
        public static func waves(dark: Bool) -> RGBColor { RGBColor(rgb: dark ? 0x9CC0FF : 0x2163D6) }
        public static let globe: [Stop] = [(0, RGBColor(rgb: 0xA9CBFF)), (0.5, RGBColor(rgb: 0x3F7FEA)), (1, RGBColor(rgb: 0x173F92))]
        public static let globeLines = PaletteContrast.white.withAlpha(0.5)
        public static let edge = PaletteContrast.white
    }

    // MARK: Disk (`part3.js`)

    /// Used space. An upright drive is filled from its darker end up, so it takes the stops in reverse.
    public static func usedSpace(dark: Bool, nearlyFull: Bool) -> [Stop] {
        switch (dark, nearlyFull) {
        case (false, false): return stops(0x55C479, 1, 0x8FE3A6, 1)
        case (false, true): return stops(0xFF9A5C, 1, 0xFFC49A, 1)
        case (true, false): return stops(0x30944E, 0.3, 0x288444, 0.5)
        case (true, true): return stops(0xC45A20, 0.36, 0xC45A20, 0.62)
        }
    }
    /// The lit end of the used space.
    public static func usedSpaceEdge(dark: Bool) -> RGBColor { PaletteContrast.white.withAlpha(dark ? 0.5 : 0.8) }
    /// Stripes on space that macOS can clear.
    public static func purgeableStripe(dark: Bool) -> RGBColor {
        dark ? RGBColor(rgb: 0x79DD93).withAlpha(0.4) : RGBColor(rgb: 0x25803B).withAlpha(0.3)
    }
    public static func writeLine(dark: Bool) -> RGBColor { RGBColor(rgb: dark ? 0xC4E07A : 0x4E9E2A) }
}

// MARK: - The opened Mac (10.3d)

/// Exact copies from `machine.js` and `tag` in `part2.js`. Everything is light over the heat, so most values are
/// white with some alpha.
extension CutawayPalette {
    public struct Machine: Sendable {
        /// Where nothing warms the case.
        public let ground: RGBColor
        /// Below the case, and below a fan that lies over another part.
        public let shadow: RGBColor
        public let fanShadow: RGBColor
        /// From the upper left to the lower right.
        public let rim: [Stop]
        public let port: RGBColor
        /// The iMac's stand.
        public let stand: RGBColor
        public let standEdge: RGBColor

        /// A part, a battery cell, and what only carries others, all with the same edge.
        public let part: RGBColor
        public let batteryCell: RGBColor
        public let quietPart: RGBColor
        public let partEdge: RGBColor

        public let line: RGBColor
        public let hinge: RGBColor
        public let batteryLight: RGBColor
        public let speaker: RGBColor
        public let trackpad: RGBColor
        public let innerFrame: RGBColor
        public let innerFrameEdge: RGBColor
        public let camera: RGBColor
        public let heatPipe: RGBColor
        public let heatPipeLight: RGBColor

        public let fanWell: RGBColor
        public let fanEdge: RGBColor
        public let blade: [Stop]
        public let hub: RGBColor
        public let hubEdge: RGBColor

        /// The fine line every 5 degrees.
        public let heatLine: RGBColor

        /// Names and temperatures on the Mac (`INKM`).
        public let text: RGBColor
        /// A name straight on the heat, without a pane. White in dark mode: `INKM` has a contrast of only 4.45 on a hot Mac mini.
        public let label: RGBColor
        public let tag: RGBColor
        public let tagEdge: RGBColor
        public let selectedTag: RGBColor
        public let selectedText: RGBColor
        public let selectedShadow: RGBColor

        public init(dark: Bool) {
            func white(_ light: Double, _ dim: Double) -> RGBColor { PaletteContrast.white.withAlpha(dark ? dim : light) }
            let black = RGBColor(rgb: 0x000000), warm = RGBColor(rgb: 0xB0521A)
            ground = CutawayPalette.heat(celsius: 28, dark: dark)
            shadow = dark ? black.withAlpha(0.6) : warm.withAlpha(0.34)
            fanShadow = dark ? black.withAlpha(0.4) : warm.withAlpha(0.2)
            rim = [(0, white(1, 0.62)), (0.5, white(0.6, 0.2)), (1, white(0.9, 0.38))]
            port = dark ? RGBColor(rgb: 0x0E0604).withAlpha(0.8) : RGBColor(rgb: 0x5B3A28).withAlpha(0.55)
            stand = white(0.5, 0.12)
            standEdge = white(0.9, 0.3)
            part = white(0.46, 0.17)
            batteryCell = white(0.3, 0.1)
            quietPart = white(0.2, 0.07)
            partEdge = white(0.85, 0.3)
            line = white(0.7, 0.26)
            hinge = white(0.8, 0.3)
            batteryLight = white(0.9, 0.34)
            speaker = white(0.8, 0.3)
            trackpad = white(0.95, 0.4)
            innerFrame = white(0.16, 0.05)
            innerFrameEdge = white(0.5, 0.16)
            camera = white(0.9, 0.45)
            heatPipe = white(0.42, 0.14)
            heatPipeLight = white(0.6, 0.2)
            fanWell = white(0.3, 0.1)
            fanEdge = white(0.9, 0.36)
            blade = [(0, white(0.95, 0.6)), (1, white(0.3, 0.14))]
            hub = dark ? RGBColor(rgb: 0x5A3524).withAlpha(0.9) : white(0.92, 0)
            hubEdge = white(1, 0.4)
            heatLine = white(0.4, 0.16)
            text = RGBColor(rgb: dark ? 0xFFF3EA : 0x2B1408)
            label = RGBColor(rgb: dark ? 0xFFFFFF : 0x2B1408)
            tag = dark ? RGBColor(rgb: 0x281008).withAlpha(0.42) : white(0.5, 0)
            tagEdge = white(0.9, 0.34)
            selectedTag = white(0.9, 0.94)
            selectedText = RGBColor(rgb: 0x2B1408)
            selectedShadow = RGBColor(rgb: 0x3C1400).withAlpha(0.5)
        }
    }

    /// Edge of the temperature scale, and its marker. The same in both modes.
    public static let heatScaleEdge = PaletteContrast.white.withAlpha(0.4)
    public static let heatMarker = PaletteContrast.white
    public static let heatMarkerEdge = RGBColor(rgb: 0x000000).withAlpha(0.12)
    public static let heatMarkerShadow = RGBColor(rgb: 0x501400).withAlpha(0.45)
}

extension RGBColor {
    public init(rgb: UInt32) {
        self.init(
            red: Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255
        )
    }

    /// `fraction` of the way to `other`, rounded to 8 bits like `mix` in `theme.js`. Ignores alpha.
    public func mixed(with other: RGBColor, by fraction: Double) -> RGBColor {
        func channel(_ a: Double, _ b: Double) -> Double {
            ((a + (b - a) * fraction) * 255).rounded() / 255
        }
        return RGBColor(red: channel(red, other.red), green: channel(green, other.green), blue: channel(blue, other.blue))
    }

    public func withAlpha(_ alpha: Double) -> RGBColor {
        RGBColor(red: red, green: green, blue: blue, alpha: alpha)
    }

    /// The colour seen when this one lies over an opaque background.
    public func composited(over background: RGBColor) -> RGBColor {
        func channel(_ top: Double, _ bottom: Double) -> Double { top * alpha + bottom * (1 - alpha) }
        return RGBColor(
            red: channel(red, background.red),
            green: channel(green, background.green),
            blue: channel(blue, background.blue)
        )
    }
}

// MARK: - App table and app card (task 10.11)

extension CutawayPalette {
    /// The share of the largest app behind the number an app table is sorted by (`v.rows` in `part0.js`).
    public static func appShare(for destination: PanelDestination, dark: Bool) -> RGBColor {
        dark ? PaletteContrast.white.withAlpha(0.13) : light(for: destination, dark: false).accent.withAlpha(Double(0x2E) / 255)
    }

    /// The tile of a process that has no icon, from the top to the bottom (`ICO.macOS` in `appdata.js`).
    public static let plainAppIcon: [Stop] = [(0, RGBColor(rgb: 0x8895A1)), (1, RGBColor(rgb: 0x56626E))]

    /// Over the panel while an app card is open (`inspector` in `part0.js`).
    public static let scrim = RGBColor(rgb: 0x080B0E).withAlpha(0.45)
    public static let sheetShadow = PaletteContrast.black.withAlpha(0.35)
}

// MARK: - Charts (task 10.10)

extension CutawayPalette {
    /// A stretch of a line that needs attention, such as tight memory (`W1` in `pressure` of `part0.js`).
    public static func chartWarning(dark: Bool) -> RGBColor { RGBColor(rgb: dark ? 0xF2B24E : 0xD98A1F) }
    /// A slow answer on the response time (`part3.js`).
    public static func slowAnswer(dark: Bool) -> RGBColor { RGBColor(rgb: dark ? 0xFFC061 : 0xE08A12) }
    /// What is left of the colour of a card while iStats is paused (`pauseInit` in `part5.js`).
    public static let pausedCardSaturation = 0.3
}

extension RGBColor {
    /// `saturate()` of the drawings: 1 changes nothing, 0 is grey.
    public func saturated(by amount: Double) -> RGBColor {
        let grey = 0.213 * red + 0.715 * green + 0.072 * blue
        func channel(_ value: Double) -> Double { grey + (value - grey) * amount }
        return RGBColor(red: channel(red), green: channel(green), blue: channel(blue), alpha: alpha)
    }
}

// MARK: - Fans, and Power without a battery (10.3e)

extension CutawayPalette {
    // MARK: Fans (`fans` in `part3.js`, `fan` in `art.js`)

    /// The line from cool to hot (`HP`), as shares of the axis from 30 to 100 °C.
    public static func fanCurve(dark: Bool) -> [Stop] {
        let hex: [UInt32] = dark
            ? [0x5CC0FF, 0x45D6D8, 0x7EE3A6, 0xFFCB5C, 0xFF8A4C, 0xFF5C50] : [0x2C97E8, 0x17AEBE, 0x45BF86, 0xF2AE2A, 0xF5702F, 0xE23B3B]
        return Array(zip([0, 0.34, 0.45, 0.6, 0.78, 1], hex)).map { (position: $0.0, color: RGBColor(rgb: $0.1)) }
    }

    /// How strong the area below the line is, from the top of the picture to the bottom (`fmk`).
    public static func fanAreaFade(dark: Bool) -> [Stop] {
        let white = PaletteContrast.white
        return [(0, white.withAlpha(dark ? 0.6 : 0.62)), (0.55, white.withAlpha(dark ? 0.34 : 0.4)), (1, white.withAlpha(0))]
    }

    /// The strength of the light around the stretch in use.
    public static func fanGlow(dark: Bool) -> Double { dark ? 0.6 : 0.5 }

    public static func fanMarkerHalo(dark: Bool) -> RGBColor { PaletteContrast.white.withAlpha(dark ? 0.2 : 0.6) }
    public static let fanMarkerShadow = RGBColor(rgb: 0x06222F).withAlpha(0.2)
    /// The middle of the marker, warm above 70 °C.
    public static func fanMarker(isHot: Bool) -> RGBColor { RGBColor(rgb: isHot ? 0xEA5A2B : 0x1B86C4) }

    /// One fan with its ring. `color` is the accent, or warm for a loud fan.
    public struct FanRing: Sendable {
        public let color: RGBColor
        public let track: RGBColor
        public let well: RGBColor
        public let blade: [Stop]
        public let hub: RGBColor
        public let hubEdge: RGBColor

        public init(isLoud: Bool, dark: Bool) {
            let white = PaletteContrast.white
            color = isLoud ? RGBColor(rgb: dark ? 0xFF9A63 : 0xC9471C) : CutawayPalette.light(for: .category(.fan), dark: dark).accent
            track = dark ? white.withAlpha(0.14) : RGBColor(rgb: 0x14283C).withAlpha(0.12)
            well = white.withAlpha(dark ? 0.08 : 0.75)
            blade = [(0, color.withAlpha(dark ? 0.95 : 0.85)), (1, color.withAlpha(dark ? 0.28 : 0.3))]
            hub = dark ? color.mixed(with: RGBColor(rgb: 0x0A1822), by: 0.72) : white
            hubEdge = (dark ? white : color).withAlpha(0.4)
        }
    }

    /// The hottest part on a Mac without fans (`A-Fans-None` in `part5.js`).
    public static func hottestTag(dark: Bool) -> RGBColor { PaletteContrast.white.withAlpha(dark ? 0.94 : 0.92) }

    // MARK: Power (`A-Power` in `part5.js`)

    /// CPU, GPU and the rest, each from the top of its layer to the bottom.
    public static func powerLayers(dark: Bool) -> [[Stop]] {
        let skin = Skin(for: .category(.power), dark: dark), end = dark ? 0.7 : 0.8
        return [
            [(0, skin.appTones[0]), (1, skin.appTones[0].withAlpha(end))], [(0, skin.appTones[1]), (1, skin.appTones[1].withAlpha(end))],
            [(0, skin.quietTone.withAlpha(dark ? 1 : 0.7)), (1, skin.quietTone.withAlpha(dark ? 0.6 : 0.3))],
        ]
    }

    /// The other layers while one is selected.
    public static let quietPowerLayer = 0.18
}

// MARK: - Overview and the Settings map (10.3f)

/// Exact copies from `part4.js`, `part5.js`, `nset.js` and the fan in `art.js`.
extension CutawayPalette {
    /// A part of the opened Mac in its category's colour.
    public struct OpenedPart: Sendable {
        /// The colour everything on the part is made from (`BR`).
        public let tile: RGBColor
        /// Names and numbers on it in Overview (`tx`), and in the Settings map.
        public let text: RGBColor
        public let mapText: RGBColor
        /// The last minute of CPU and GPU, and of the network.
        public let wave: [Stop]
        public let traffic: [Stop]
        /// How full Memory and Disk are, with the light on the upper edge.
        public let level: [Stop]
        public let levelEdge: RGBColor
        /// Watts by part on a Mac without a battery: CPU, GPU, the rest.
        public let watts: [RGBColor]
        public let wattsEdge: RGBColor

        /// - Parameters:
        ///   - isFront: The iMac. Its Memory and Power lie on brighter light, so their dark fills are weaker.
        ///   - isFaint: The same for every part whose fill lies behind small text, as on a low screen.
        public init(_ category: MetricCategory, dark: Bool, isFront: Bool = false, isFaint: Bool = false) {
            let isFront = isFront || isFaint
            let white = PaletteContrast.white, skin = Skin(for: .category(category), dark: dark), tile = skin.tile
            func fade(_ from: Double, _ to: Double) -> [Stop] { [(0, tile.withAlpha(from)), (1, tile.withAlpha(to))] }
            self.tile = tile
            text = dark ? white : skin.accent.mixed(with: RGBColor(rgb: 0x0B0B14), by: 0.74)
            mapText = dark ? white : skin.text
            wave = dark ? fade(0.5, 0.06) : fade(0.62, 0.12)
            traffic = dark ? fade(0.7, 0.1) : fade(0.5, 0.1)
            level = dark ? fade(isFaint || isFront && category == .memory ? 0.12 : 0.17, 0.05) : fade(0.34, 0.16)
            levelEdge = white.withAlpha(dark ? 0.4 : 0.8)
            watts = (dark ? (isFront ? [isFaint ? 0.05 : 0.06, 0.045, 0.03] : [0.1, 0.07, 0.03]) : [0.62, 0.4, 0.2]).map(tile.withAlpha)
            wattsEdge = white.withAlpha(dark ? 0.2 : 0.6)
        }
    }

    /// The case around the parts, and its fans.
    public struct OpenedCase: Sendable {
        public let hinge: RGBColor
        /// Also the camera.
        public let port: RGBColor
        public let speaker: RGBColor
        public let stand: RGBColor
        public let standEdge: RGBColor
        public let heatPipe: RGBColor

        /// The speed as an arc, the ring behind it, and the blades.
        public let fan: RGBColor
        public let fanTrack: RGBColor
        public let fanWell: RGBColor
        public let blade: [Stop]
        public let fanHub: RGBColor
        public let fanHubEdge: RGBColor
        /// Behind the speed.
        public let fanNumber: RGBColor
        public let fanNumberShadow: RGBColor

        public init(dark: Bool, isMap: Bool = false) {
            let white = PaletteContrast.white, ink = Skin(for: .overview, dark: dark).text
            func light(_ alpha: Double) -> RGBColor { white.withAlpha(alpha) }
            hinge = isMap ? ink.withAlpha(0.2) : dark ? light(0.2) : ink.withAlpha(0.16)
            port = dark ? light(0.3) : isMap ? RGBColor(rgb: 0x14181C).withAlpha(0.34) : ink.withAlpha(0.3)
            speaker = dark ? light(0.3) : ink.withAlpha(0.34)
            stand = light(dark ? 0.1 : 0.5)
            standEdge = light(dark ? 0.26 : 0.9)
            let thermal = Skin(for: .category(.thermal), dark: dark)
            heatPipe = isMap ? thermal.tile.withAlpha(0.3) : thermal.accent.withAlpha(dark ? 0.26 : 0.2)
            fan = dark ? Skin(for: .category(.fan), dark: true).accent : RGBColor(rgb: 0x2B93CC)
            fanTrack = dark ? light(0.14) : RGBColor(rgb: 0x14283C).withAlpha(0.12)
            fanWell = light(dark ? 0.08 : 0.75)
            blade = [(0, fan.withAlpha(dark ? 0.95 : 0.85)), (1, fan.withAlpha(dark ? 0.28 : 0.3))]
            fanHub = dark ? fan.mixed(with: RGBColor(rgb: 0x0A1822), by: 0.72) : white
            fanHubEdge = (dark ? white : fan).withAlpha(0.4)
            fanNumber = RGBColor(rgb: dark ? 0x123246 : 0xF4FAFE)
            fanNumberShadow = RGBColor(rgb: 0x001E32).withAlpha(0.35)
        }
    }

    /// The lamp of a part with an alert, and the ring around it.
    public static let partLamp = RGBColor(rgb: 0xF2722B)
    public static func partLampRing(dark: Bool) -> RGBColor { PaletteContrast.white.withAlpha(dark ? 0.25 : 0.8) }
    /// The lamp in the Settings map, which has no ring.
    public static let mapLamp = RGBColor(rgb: 0xFF8A3D)
    /// Below the marker of the hottest part.
    public static let hottestShadow = RGBColor(rgb: 0x501400).withAlpha(0.5)

    /// Today's charge and the forecast in the battery part (`obf` and `oha`).
    public static func partCharge(dark: Bool) -> [Stop] {
        let color = RGBColor(rgb: dark ? 0x8FB52E : 0xA6D330)
        return [(0, color.withAlpha(dark ? 0.6 : 0.95)), (1, color.withAlpha(dark ? 0.3 : 0.45))]
    }
    public static func partForecast(dark: Bool) -> [Stop] {
        let color = RGBColor(rgb: dark ? 0xC6E55E : 0xA6D330)
        return [(0, color.withAlpha(0.34)), (1, color.withAlpha(0.08))]
    }
    public static let partChargeHalo = PaletteContrast.white.withAlpha(0.4)

    /// What is left of the colour of a part that is turned off or not watched (`part.….o` in `nset.js`).
    public static let unwatchedOpacity = 0.38

    /// The small cells on Memory and Disk in the Settings map (`cells` in `art.js`).
    public static let mapMemoryCell = RGBColor(rgb: 0xD9FFF6).withAlpha(0.062)
    public static let mapDiskCell = RGBColor(rgb: 0xD9FFE6).withAlpha(0.074)
    public static func mapTrafficLine(dark: Bool) -> RGBColor {
        (dark ? PaletteContrast.white : light(for: .category(.network), dark: false).accent).withAlpha(0.35)
    }
    public static func mapChargeFill(dark: Bool) -> RGBColor {
        Skin(for: .category(.power), dark: dark).tile.withAlpha(dark ? 0.12 : 0.4)
    }
    public static func mapChargeLine(dark: Bool) -> RGBColor {
        (dark ? PaletteContrast.white : light(for: .category(.power), dark: false).accent).withAlpha(0.5)
    }

    /// The sidebar of the Settings window over its light, and the line on its right.
    public static func sidebar(dark: Bool) -> RGBColor { PaletteContrast.white.withAlpha(dark ? 0.035 : 0.34) }
    public static func sidebarEdge(dark: Bool) -> RGBColor { PaletteContrast.white.withAlpha(dark ? 0.06 : 0.6) }
}

// MARK: - Memory and GPU panels (10.13)

/// Exact copies from `treemap` in `part0.js`.
extension CutawayPalette {
    /// A block of an app, from its upper to its lower end at 165 degrees. The largest is the darkest in light mode and
    /// the lightest in dark mode; from the fourth on all are alike.
    public static func memoryBlock(_ index: Int, dark: Bool) -> [Stop] {
        let hex: [UInt32] = dark ? [0x0F7466, 0x0F675B, 0x105B52, 0x115048] : [0x077264, 0x0C7769, 0x127C6E, 0x188173]
        return memoryBlock(RGBColor(rgb: hex[min(max(index, 0), hex.count - 1)]), dark: dark)
    }
    /// The block of all other apps.
    public static func otherMemoryBlock(dark: Bool) -> [Stop] { memoryBlock(RGBColor(rgb: dark ? 0x2C4C4A : 0x5B7A78), dark: dark) }

    private static func memoryBlock(_ color: RGBColor, dark: Bool) -> [Stop] {
        [(0, color.mixed(with: PaletteContrast.white, by: 0.07)), (1, color.mixed(with: PaletteContrast.black, by: dark ? 0.14 : 0.1))]
    }

    public static let memoryBlockEdge = PaletteContrast.white.withAlpha(0.16)
    /// Under the pointer.
    public static let memoryBlockHover = PaletteContrast.white.withAlpha(0.1)
    /// The last hour of the largest app, on its block.
    public static let memoryBlockLine = PaletteContrast.white.withAlpha(0.6)
    public static let memoryBlockArea: [Stop] = [(0, PaletteContrast.white.withAlpha(0.2)), (1, PaletteContrast.white.withAlpha(0))]

    /// How much an app has grown.
    public static let growthBadge = RGBColor(rgb: 0xF6D58E)
    public static let growthBadgeText = RGBColor(rgb: 0x3D2A00)

    /// The text on a box filled with the accent (`ONFG` in `theme.js`).
    public static func textOnAccent(for destination: PanelDestination, dark: Bool) -> RGBColor {
        dark ? light(for: destination, dark: false).accent.mixed(with: RGBColor(rgb: 0x0B0B14), by: 0.72) : PaletteContrast.white
    }
}

// MARK: - Battery panel (task 10.15)

extension CutawayPalette.AlertStrip {
    /// The strip that says the charger is too weak (`amber` in `part5.js`). It has no button.
    public init(weakChargerDark dark: Bool) {
        let alert = Self(dark: dark), amber = RGBColor(rgb: 0xFFA03C)
        from = dark ? amber.withAlpha(0.3) : RGBColor(rgb: 0xFFD9A8)
        to = dark ? amber.withAlpha(0.17) : RGBColor(rgb: 0xFFE9CB)
        ring = alert.ring
        text = RGBColor(rgb: dark ? 0xFFE3C2 : 0x5E2E02)
        button = alert.button
        buttonText = alert.buttonText
    }
}

// MARK: - Settings window (task 10.18)

/// Exact copies from `nset.js`, unless a comment says otherwise.
extension CutawayPalette {
    /// The colour of the values in the sentences: blue, or that of a category on its own page (`BL`, `FL`, `pick`).
    public struct SettingsTint: Equatable, Sendable {
        public let text: RGBColor
        public let pill: RGBColor
        /// A switch that is on, with a white knob. The same in both modes.
        public let fill: RGBColor

        /// - Parameter category: Nil for the pages that belong to no category.
        public init(_ category: MetricCategory?, dark: Bool) {
            fill = category.map { CutawayPalette.light(for: .category($0), dark: false).accent } ?? RGBColor(rgb: 0x3556D8)
            let accent = category.map { CutawayPalette.light(for: .category($0), dark: dark).accent } ?? RGBColor(rgb: dark ? 0xA3B7FF : 0x3556D8)
            let pill = Skin(for: .overview, dark: dark).solidCard.mixed(with: accent, by: dark ? 0.2 : 0.13)
            // On the board some accents have only 3.9 to 1 on their pill. They get a little darker, or lighter in dark mode.
            let end = dark ? PaletteContrast.white : PaletteContrast.black
            text = stride(from: 0, through: 0.5, by: 0.02).lazy.map { accent.mixed(with: end, by: $0) }
                .first { $0.contrastRatio(with: pill) >= 4.5 } ?? end
            self.pill = pill
        }
    }

    public static func switchOff(dark: Bool) -> RGBColor { RGBColor(rgb: dark ? 0x4A5168 : 0xA9AFC4) }
    public static let switchKnob = PaletteContrast.white
    public static let switchKnobShadow = PaletteContrast.black.withAlpha(0.35)

    /// The circles behind the icons of the sidebar, and that of Alerts.
    public static func sidebarIcon(dark: Bool) -> RGBColor { dark ? RGBColor(rgb: 0xC9D2EC) : PaletteContrast.white.withAlpha(0.85) }
    public static let sidebarAlertIcon = RGBColor(rgb: 0xF2D48A)
    public static let sidebarIconInk = RGBColor(rgb: 0x14181C)

    /// "Reset all settings…".
    public static func destructiveButton(dark: Bool) -> RGBColor { RGBColor(rgb: dark ? 0x4A211A : 0xF7DDD7) }
    public static func destructiveText(dark: Bool) -> RGBColor { RGBColor(rgb: dark ? 0xFFB4A2 : 0x9A2A12) }

    /// The card about updates on the About page, from the left to the right. The same in both modes.
    public static let updateCard = [RGBColor(rgb: 0x3556D8), RGBColor(rgb: 0x6B4BE0)]
    public static let updateButtonText = RGBColor(rgb: 0x2B3FA8)
    /// 20% on the board, where white text on it has only 3.9 to 1.
    public static let updateSecondButton = PaletteContrast.white.withAlpha(0.1)
    public static let updateTrack = PaletteContrast.white.withAlpha(0.25)
}

// MARK: - Overview panel (task 10.17)

extension CutawayPalette {
    /// The words in the sentence that open a panel.
    public static func sentenceLink(dark: Bool) -> RGBColor { RGBColor(rgb: dark ? 0xFFB083 : 0xA3440C) }

    /// A cell of "Who is using what" (`matrix` in `part0.js`): stronger for a larger share.
    public struct AppUse: Equatable, Sendable {
        public let fill: RGBColor
        /// Its number is a little bolder.
        public let isLarge: Bool

        /// - Parameter share: Of the largest cell in the column, 0 to 1. Nil without use.
        public init(_ category: MetricCategory, share: Double?, dark: Bool) {
            guard let share else {
                fill = PaletteContrast.white.withAlpha(dark ? 0.04 : 0.4)
                isLarge = false
                return
            }
            let strength = pow(min(1, max(0, share)), 0.8)
            fill = Skin(for: .category(category), dark: dark).tile.withAlpha(0.12 + (dark ? 0.18 : 0.46) * strength)
            isLarge = strength > 0.5
        }
    }
}

// MARK: - Menu bar and category pages (task 10.19)

/// Exact copies from `nset.js`.
extension CutawayPalette {
    /// Under white words: a widget that is in the menu bar (`t.w_…`, 0.5 in dark mode), its piece and its category (0.6).
    public static func widgetFill(_ category: MetricCategory, dark: Bool, strength: Double = 0.6) -> RGBColor {
        let skin = Skin(for: .category(category), dark: dark)
        // The drawing has 0.25 for all. The light tiles need more, or white words on them stay below 4.5 to 1.
        let shade: Double
        switch category {
        case .memory, .disk, .fan: shade = 0.36
        case .power: shade = 0.44
        default: shade = 0.25
        }
        return dark ? skin.tile.mixed(with: PaletteContrast.black, by: shade).withAlpha(strength) : skin.accent
    }

    /// The large card with the preview, at 150 degrees.
    public static func menuBarStage(dark: Bool) -> [RGBColor] {
        dark ? [PaletteContrast.white.withAlpha(0.09), PaletteContrast.white.withAlpha(0.09)] : [RGBColor(rgb: 0x34406E), RGBColor(rgb: 0x1D2340)]
    }
    /// Words on it, and its round buttons.
    public static let stageText = RGBColor(rgb: 0xD5DBF2)
    public static let stageButton = PaletteContrast.white.withAlpha(0.14)
    public static let stageSelectedText = RGBColor(rgb: 0x14181C)

    /// A desktop at 115 degrees, with the menu bar over it and the words in the bar.
    public static func desktop(dark: Bool) -> [Stop] {
        dark ? [(0, RGBColor(rgb: 0x14243F)), (0.5, RGBColor(rgb: 0x35406F)), (1, RGBColor(rgb: 0x8A5A78))]
            : [(0, RGBColor(rgb: 0xF3C9A5)), (0.45, RGBColor(rgb: 0xE88F7C)), (1, RGBColor(rgb: 0x7C6BB0))]
    }
    public static func desktopBar(dark: Bool) -> RGBColor { dark ? RGBColor(rgb: 0x0A0E16).withAlpha(0.5) : PaletteContrast.white.withAlpha(0.62) }
    public static func desktopText(dark: Bool) -> RGBColor { dark ? PaletteContrast.white : RGBColor(rgb: 0x14181C) }

    /// The ring of the card at the top of a category page, and the widgets on it.
    public static func heroRing(dark: Bool) -> RGBColor { PaletteContrast.white.withAlpha(dark ? 0.12 : 0.7) }
    public static func heroPiece(dark: Bool) -> RGBColor { PaletteContrast.white.withAlpha(dark ? 0.16 : 0.7) }
}

// MARK: - Alerts page (task 10.20)

/// Exact copies from `nset.js`, unless a comment says otherwise.
extension CutawayPalette {
    /// The card about banners that macOS does not show, at 95 degrees, its ring, words and button.
    public static func bannerCard(dark: Bool) -> [RGBColor] {
        let amber = RGBColor(rgb: 0xFFC85A)
        return dark ? [amber.withAlpha(0.32), amber.withAlpha(0.16)] : [RGBColor(rgb: 0xFFE3A1), RGBColor(rgb: 0xFFF0CD)]
    }
    public static func bannerRing(dark: Bool) -> RGBColor { PaletteContrast.white.withAlpha(dark ? 0.1 : 0.7) }
    public static func bannerText(dark: Bool) -> RGBColor { RGBColor(rgb: dark ? 0xFFEBC2 : 0x3A2A02) }
    public static func bannerButton(dark: Bool) -> RGBColor { RGBColor(rgb: dark ? 0xFFE3A1 : 0x3A2A02) }
    public static func bannerButtonText(dark: Bool) -> RGBColor { dark ? RGBColor(rgb: 0x3A2A02) : PaletteContrast.white }

    /// Behind the last hour.
    public static func alertChart(dark: Bool) -> RGBColor { dark ? PaletteContrast.black.withAlpha(0.16) : PaletteContrast.white.withAlpha(0.6) }
    /// "Still going on".
    public static func goingOnText(dark: Bool) -> RGBColor { RGBColor(rgb: dark ? 0xFF9E73 : 0xA8330F) }
    /// What is left of the fill of a disk that the alert is not about. The board has 0.85, where white words are too faint.
    public static let otherDisk = 0.95
    /// A menu beside quiet words (`at.sel`).
    public static func quietPill(dark: Bool) -> RGBColor { PaletteContrast.white.withAlpha(dark ? 0.12 : 0.75) }
    /// The empty part of a slider and its edge, as the browser draws them on the board.
    public static func sliderTrack(dark: Bool) -> RGBColor { RGBColor(rgb: dark ? 0x3B3B3B : 0xEFEFEF) }
    public static func sliderEdge(dark: Bool) -> RGBColor { RGBColor(rgb: dark ? 0x858585 : 0xB2B2B2) }
}
