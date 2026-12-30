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
