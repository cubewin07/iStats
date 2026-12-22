import Foundation

/// Hardware-aware starter presets for the menu bar (Task 9.8, used by onboarding in 9.11).
public enum MenuBarPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case quiet
    case balanced
    case everything

    public var id: String { rawValue }

    /// User-facing preset name.
    public var title: String {
        switch self {
        case .quiet: return "Quiet"
        case .balanced: return "Balanced"
        case .everything: return "Everything"
        }
    }

    /// Short description of the preset's footprint.
    public var summary: String {
        switch self {
        case .quiet: return "One small CPU graph. It names a problem when there is one."
        case .balanced: return "CPU, memory and network at a glance."
        case .everything: return "One widget for each part of your Mac."
        }
    }

    /// Produces valid, deduplicated menu bar widget configs tailored to the Mac's hardware.
    ///
    /// Omits Battery widgets when `hasBattery == false` and Fan widgets when `hasFans == false`.
    public func configs(hasBattery: Bool = true, hasFans: Bool = true) -> [MenuBarItemConfig] {
        switch self {
        // Quiet keeps the balanced widgets ready for when it is turned off.
        case .quiet, .balanced:
            return MenuBarItemConfig.defaultConfigs()

        case .everything:
            var items: [MenuBarItemConfig] = [
                MenuBarItemConfig(category: .cpu, style: .bar),
                MenuBarItemConfig(category: .memory, style: .bar),
                MenuBarItemConfig(category: .gpu, style: .bar),
                MenuBarItemConfig(category: .thermal, style: .glyph, source: .peak)
            ]
            if hasFans {
                items.append(MenuBarItemConfig(category: .fan, style: .glyph))
            }
            items.append(MenuBarItemConfig(category: .network, style: .throughput))
            items.append(MenuBarItemConfig(category: .disk, style: .throughput))
            if hasBattery {
                items.append(MenuBarItemConfig(category: .power, style: .glyph))
            }
            return items
        }
    }

    /// Static convenience returning hardware-aware configs for `preset`.
    public static func configs(for preset: MenuBarPreset, hasBattery: Bool = true, hasFans: Bool = true) -> [MenuBarItemConfig] {
        preset.configs(hasBattery: hasBattery, hasFans: hasFans)
    }

    /// Static convenience matching onboarding design naming (`MenuBarPreset.items(for:hasBattery:hasFans:)`).
    public static func items(for preset: MenuBarPreset, hasBattery: Bool = true, hasFans: Bool = true) -> [MenuBarItemConfig] {
        preset.configs(hasBattery: hasBattery, hasFans: hasFans)
    }
}
