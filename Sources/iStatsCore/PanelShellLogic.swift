import Foundation

// Pure logic behind the popover shell (Task 9.3): key routing, footer copy, contextual quick actions and the
// Settings deep-link payload. Kept free of AppKit so SwiftPM tests cover it.

/// A key press reduced to the facts the shell cares about.
public struct PanelKeyInput: Sendable, Equatable {
    public var keyCode: UInt16
    /// `charactersIgnoringModifiers` of the event (Shift still applies, so `?` arrives as `?`).
    public var characters: String
    public var command: Bool
    public var control: Bool
    public var shift: Bool
    public var option: Bool

    public init(
        keyCode: UInt16,
        characters: String = "",
        command: Bool = false,
        control: Bool = false,
        shift: Bool = false,
        option: Bool = false
    ) {
        self.keyCode = keyCode
        self.characters = characters
        self.command = command
        self.control = control
        self.shift = shift
        self.option = option
    }
}

/// What a recognised shortcut asks the shell to do.
public enum PanelKeyAction: Sendable, Equatable {
    case close
    case unpin
    /// Key was recognised and swallowed on purpose (Esc on a pinned HUD).
    case noOp
    /// 0-based strip position: 0 is Overview, 1... are enabled categories.
    case selectDestination(Int)
    case nextDestination
    case previousDestination
    case previousPage
    case nextPage
    case togglePin
    case openSettings
    case quit
    case showGlossary
    case copy
}

public enum PanelKeyMap {
    public static let escapeKeyCode: UInt16 = 53
    public static let tabKeyCode: UInt16 = 48
    public static let leftArrowKeyCode: UInt16 = 123
    public static let rightArrowKeyCode: UInt16 = 124

    /// Maps a key press to a shell action, or `nil` when the key is not a shell shortcut
    /// (so it falls through to the responder chain). Space is deliberately unmapped.
    public static func action(for input: PanelKeyInput, isPinned: Bool) -> PanelKeyAction? {
        if input.keyCode == escapeKeyCode {
            return isPinned ? .noOp : .close
        }

        if input.control && !input.command && input.keyCode == tabKeyCode {
            return input.shift ? .previousDestination : .nextDestination
        }

        let chars = input.characters.lowercased()

        if input.command && !input.control {
            if chars.count == 1, let digit = Int(chars), (1...9).contains(digit) {
                return .selectDestination(digit - 1)
            }
            switch chars {
            case "p": return .togglePin
            case "w": return isPinned ? .unpin : .close
            case ",": return .openSettings
            case "q": return .quit
            case "c": return .copy
            default: return nil
            }
        }

        if !input.command && !input.control {
            switch input.keyCode {
            case leftArrowKeyCode: return .previousPage
            case rightArrowKeyCode: return .nextPage
            default: break
            }
            if chars == "?" || (chars == "/" && input.shift) {
                return .showGlossary
            }
        }
        return nil
    }
}

/// A contextual shortcut shown in the footer, the `⋯` menu and the warning ribbon.
public struct PanelQuickAction: Sendable, Equatable {
    public enum Target: Sendable, Equatable {
        case activityMonitor
        case systemSettings(String)
        /// The path of a file or a drive.
        case finder(String)
    }

    public let title: String
    public let systemImage: String
    public let target: Target

    public init(title: String, systemImage: String, target: Target) {
        self.title = title
        self.systemImage = systemImage
        self.target = target
    }

    public static let activityMonitorPath = "/System/Applications/Utilities/Activity Monitor.app"

    /// Footer link, for example `Activity Monitor ↗`.
    public static func footer(for destination: PanelDestination, hasBattery: Bool = true) -> PanelQuickAction {
        switch destination.category {
        case .network?:
            return PanelQuickAction(title: "Network Settings ↗", systemImage: "network",
                                    target: .systemSettings("x-apple.systempreferences:com.apple.Network-Settings.extension"))
        case .disk?:
            return PanelQuickAction(title: "Storage ↗", systemImage: "internaldrive",
                                    target: .systemSettings("x-apple.systempreferences:com.apple.settings.Storage"))
        case .power?:
            return PanelQuickAction(title: hasBattery ? "Battery Settings ↗" : "Energy Settings ↗",
                                    systemImage: hasBattery ? "battery.100percent" : "powerplug",
                                    target: .systemSettings("x-apple.systempreferences:com.apple.preference.battery"))
        default:
            return PanelQuickAction(title: "Activity Monitor ↗", systemImage: "waveform.path.ecg", target: .activityMonitor)
        }
    }

    /// `⋯` menu entry.
    public static func menu(for destination: PanelDestination, hasBattery: Bool = true) -> PanelQuickAction {
        switch destination.category {
        case .network?:
            return PanelQuickAction(title: "Open Network Settings", systemImage: "network", target: footer(for: destination).target)
        case .disk?:
            return PanelQuickAction(title: "Open Storage Settings", systemImage: "internaldrive", target: footer(for: destination).target)
        case .power?:
            let base = footer(for: destination, hasBattery: hasBattery)
            return PanelQuickAction(title: hasBattery ? "Open Battery Settings" : "Open Energy Settings",
                                    systemImage: base.systemImage, target: base.target)
        default:
            return PanelQuickAction(title: "Open Activity Monitor", systemImage: "waveform.path.ecg", target: .activityMonitor)
        }
    }

    /// For a drive that is nearly full.
    public static func showInFinder(_ path: String) -> PanelQuickAction {
        PanelQuickAction(title: "Show in Finder", systemImage: "folder", target: .finder(path))
    }

    /// Button on a warning (or worse) ribbon: always a real action for the category.
    public static func ribbon(for category: MetricCategory) -> PanelQuickAction {
        switch category {
        case .power:
            return PanelQuickAction(title: "Battery Settings…", systemImage: "battery.100percent",
                                    target: .systemSettings("x-apple.systempreferences:com.apple.preference.battery"))
        case .disk:
            return PanelQuickAction(title: "Manage Storage…", systemImage: "internaldrive",
                                    target: .systemSettings("x-apple.systempreferences:com.apple.settings.Storage"))
        case .network:
            return PanelQuickAction(title: "Wi-Fi Settings…", systemImage: "wifi",
                                    target: .systemSettings("x-apple.systempreferences:com.apple.wifi-settings-extension"))
        case .cpu, .memory, .gpu, .thermal, .fan:
            return PanelQuickAction(title: "Open Activity Monitor", systemImage: "waveform.path.ecg", target: .activityMonitor)
        }
    }
}

/// Wording for paused sampling. macOS may have been the one to pause it.
public enum PanelPauseCopy {
    public static func message(isAutoPausedByLowPowerMode: Bool) -> String {
        isAutoPausedByLowPowerMode ? "Paused by Low Power Mode" : "Sampling paused"
    }
}

/// What a category panel shows in place of readings when there are none to show.
public struct PanelEmptyState: Sendable, Equatable {
    /// One line under the dash that stands in for the number.
    public let headline: String
    public let title: String
    public let reason: String
    public let offersSettings: Bool

    /// Nil when the panel has readings, or is about to get its first one.
    public static func resolve(
        displayName: String,
        isCategoryEnabled: Bool,
        availability: Availability?,
        isPaused: Bool
    ) -> PanelEmptyState? {
        if !isCategoryEnabled {
            return PanelEmptyState(
                headline: "Turned off",
                title: "\(displayName) Is Turned Off",
                reason: "Turn it on in Settings to see its readings.",
                offersSettings: true
            )
        }
        if case .unavailable(let reason) = availability {
            return PanelEmptyState(
                headline: reason, title: "\(displayName) Unavailable", reason: reason, offersSettings: false
            )
        }
        if isPaused, availability == nil {
            return PanelEmptyState(
                headline: "No reading yet",
                title: "No Reading Yet",
                reason: "Sampling was paused before the first reading. Resume to start.",
                offersSettings: false
            )
        }
        return nil
    }
}

/// Footer centre caption: "Paused", or one fact about the category that the page does not already show.
public enum PanelFooterCaption {
    public static func text(isPaused: Bool, fact: String?) -> String? {
        isPaused ? "Paused" : fact
    }
}

/// The footer fact of each popover. Every function returns nil when the reading is missing.
public enum PanelFooterFact {
    /// Whether `category` may show its fact on `page` without repeating a value from that page.
    public static func isShown(for category: MetricCategory, on page: PopoverTab) -> Bool {
        switch category {
        case .memory:
            return true
        case .thermal, .fan:
            // History has its own maximum.
            return page != .history
        case .cpu, .gpu, .network, .disk, .power:
            // Details lists the same reading.
            return page != .detail
        }
    }

    public static func overview(network: NetworkSample?) -> String? {
        guard let health = network?.connectionHealth, !health.isProbing else { return nil }
        switch health.status {
        case .connected:
            guard let latency = health.latencyMs, latency.isFinite else { return "Online" }
            return String(format: "Online · %.0f ms", latency)
        case .degraded:
            return "Bad connection"
        case .disconnected:
            return "Offline"
        }
    }

    public static func cpu(_ sample: CPUSample?) -> String? {
        sample?.loadAverage.map { String(format: "Load %.2f", $0.oneMinute) }
    }

    public static func memory(_ sample: MemorySample?, standard: Units.ByteUnitStandard) -> String? {
        guard let sample, sample.total > sample.used else { return nil }
        return "\(Units.formatBytes(sample.total - sample.used, standard: standard, fractionDigits: 1)) available"
    }

    public static func gpu(_ sample: GPUSample?, standard: Units.ByteUnitStandard) -> String? {
        guard let bytes = sample?.allocatedMemory ?? sample?.memoryUsed, bytes > 0 else { return nil }
        return "Memory \(Units.formatBytes(bytes, standard: standard, fractionDigits: 1))"
    }

    public static func thermal(hourPeakCelsius: Double?, unit: Units.TemperatureUnit) -> String? {
        guard let peak = hourPeakCelsius, peak.isFinite, peak > 0 else { return nil }
        return "1h peak \(Units.formatTemperature(peak, unit: unit, fractionDigits: 0))"
    }

    public static func fan(hourPeakRPM: Double?) -> String? {
        guard let peak = hourPeakRPM, peak.isFinite, peak >= 1 else { return nil }
        return "1h peak \(Units.groupedCount(Int(peak.rounded()))) RPM"
    }

    /// Wi-Fi signal, or the router address on a wired link.
    public static func network(_ sample: NetworkSample?) -> String? {
        guard let sample, sample.connectionHealth?.status != .disconnected else { return nil }
        if sample.primaryType == .wifi, let rating = sample.wifiDetails?.qualityRating {
            return "\(rating) signal"
        }
        return sample.gatewayIPv4.map { "Router \($0)" }
    }

    public static func disk(_ sample: DiskSample?) -> String? {
        sample?.health.map { "SSD \($0.percentageUsed)% worn" }
    }

    /// Battery health, or the accessory with the lowest charge on a Mac without a battery.
    public static func power(_ sample: PowerSample?) -> String? {
        guard let sample else { return nil }
        if sample.hasBattery {
            return sample.healthPercentage.map { String(format: "Health %.0f%%", min(100, $0)) }
        }
        return sample.accessories.min { $0.percent < $1.percent }.map { "\($0.name) \($0.percent)%" }
    }
}

/// Contract with the Settings window (Task 9.9): after `showPreferences()`, the shell posts
/// `iStats.openSettingsSection` with `userInfo["section"]` set to a category raw value or `"general"`.
public enum PanelSettingsLink {
    public static let notificationName = "iStats.openSettingsSection"
    public static let sectionKey = "section"
    public static let generalSection = "general"

    public static func section(for destination: PanelDestination) -> String {
        destination.category?.rawValue ?? generalSection
    }
}
