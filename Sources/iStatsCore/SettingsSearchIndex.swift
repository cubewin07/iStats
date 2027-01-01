import Foundation

/// Finds options in Settings by their name or by other words for them.
public enum SettingsSearchIndex {
    /// One option, so that its page can point at it.
    public enum Option: Hashable, Sendable {
        /// A page itself.
        case page(SettingsSection)
        // General
        case launchAtLogin, showDockIcon, automaticUpdates
        case pauseMonitoring, pauseInLowPowerMode, refreshInterval
        case temperatureUnit, networkUnit, storageUnit
        case motion, reset
        // Menu bar
        case yourWidgets, menuBarPresets, addWidgets, menuBarColor
        // One per category
        case monitor(MetricCategory), widgets(MetricCategory), historyRange(MetricCategory)
        case widgetName(MetricCategory), onlyOneWidget(MetricCategory)
        case widgetSensor, widgetLayout(MetricCategory), fanControl
        case networkInterface, temperatureAlertSensor, diskAlertVolume
        // Alerts
        case showAlerts, alertRepeat, testAlert, recentAlerts
        case alert(AlertKind), criticalMemoryOnly
        // About
        case checkForUpdates, privacy, sourceCode, reportProblem, acknowledgements, diagnostics, welcome
    }

    public struct Entry: Sendable, Equatable, Identifiable {
        public var id: Option { option }
        public let option: Option
        public let title: String
        public let section: SettingsSection
        /// Other words people use for it.
        let words: String
        /// The usual name of an alert, whose title is the beginning of its sentence. It counts as much as the title.
        let name: String?

        init(_ option: Option, _ title: String, _ section: SettingsSection, _ words: String, name: String? = nil) {
            self.name = name
            self.option = option
            self.title = title
            self.section = section
            self.words = words
        }
    }

    /// Everything that can be found, in the order of the sidebar. A Mac without fans has no page for them.
    public static func entries(hasBattery: Bool = true, hasFans: Bool = true) -> [Entry] {
        SettingsSection.allSections(hasBattery: hasBattery).filter { hasFans || $0 != .category(.fan) }.flatMap { section -> [Entry] in
            [Entry(.page(section), section.pageTitle(hasBattery: hasBattery), section, pageWords(section))]
                + options(on: section, hasBattery: hasBattery)
        }
    }

    /// The options that match every word of `query`, best first. Words may be unfinished, and case and accents do not
    /// matter. Empty without a word to look for.
    public static func search(_ query: String, hasBattery: Bool = true, hasFans: Bool = true) -> [Entry] {
        let query = tokens(query)
        guard !query.isEmpty else { return [] }

        func matches(_ words: [String]) -> Bool {
            query.allSatisfy { part in words.contains { $0.hasPrefix(part) } }
        }
        return entries(hasBattery: hasBattery, hasFans: hasFans).enumerated().compactMap { index, entry -> (Int, Int, Entry)? in
            let title = tokens(entry.title), names = [title] + [entry.name].compactMap { $0.map(tokens) }
            if names.contains(query) { return (0, index, entry) }
            if names.contains(where: { $0.joined(separator: " ").hasPrefix(query.joined(separator: " ")) }) { return (1, index, entry) }
            if names.contains(where: matches) { return (2, index, entry) }
            // The page counts too, so "disk history" finds the right one of eight.
            let page = tokens(entry.section.pageTitle(hasBattery: hasBattery))
            return matches(title + tokens(entry.words) + page) ? (3, index, entry) : nil
        }
        .sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map(\.2)
    }

    private static func tokens(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    // MARK: - The options

    private static func pageWords(_ section: SettingsSection) -> String {
        switch section {
        case .general: return "general preferences options startup units energy"
        case .menuBar: return "widgets icons status appearance top"
        case .notifications: return "notifications warnings limits banners"
        case .about: return "version help support information"
        case .category(let category): return words(for: category)
        }
    }

    private static func words(for category: MetricCategory) -> String {
        switch category {
        case .cpu: return "processor cores load chip usage"
        case .memory: return "RAM swap pressure"
        case .thermal: return "heat hot degrees sensors thermal"
        case .fan: return "RPM cooling noise speed"
        case .gpu: return "graphics video chip"
        case .network: return "internet wifi Wi-Fi ethernet download upload traffic"
        case .disk: return "storage drive SSD volume space"
        case .power: return "charge charger energy watts battery power"
        }
    }

    private static func options(on section: SettingsSection, hasBattery: Bool) -> [Entry] {
        switch section {
        case .general:
            return [
                Entry(.launchAtLogin, "Open iStats when I log in", section, "login start startup launch boot automatically"),
                Entry(.showDockIcon, "Show an icon in the Dock", section, "hide app"),
                Entry(.automaticUpdates, "Check for updates by itself", section, "automatically automatic upgrade new version"),
                Entry(.pauseMonitoring, "Pause everything now", section, "monitoring stop resume sampling turn off"),
                Entry(.pauseInLowPowerMode, "Pause in Low Power Mode", section, "battery saver energy save"),
                Entry(.refreshInterval, "Refresh every", section, "interval seconds speed rate sampling update often"),
                Entry(.temperatureUnit, "Temperature unit", section, "units celsius fahrenheit degrees °C °F"),
                Entry(.networkUnit, "Network speed unit", section, "units rate bits bytes MB/s Mbps megabits"),
                Entry(.storageUnit, "Storage unit", section, "units sizes disk memory binary decimal 1024 1000 GB GiB gigabytes"),
                Entry(.motion, "Motion and transparency", section, "animation reduce contrast accessibility"),
                Entry(.reset, "Reset all settings", section, "default defaults restore factory erase")
            ]
        case .menuBar:
            return [
                Entry(.yourWidgets, "Pieces in your menu bar", section, "your widgets order reorder move remove arrange preview drag width"),
                Entry(.menuBarPresets, "Start from Minimal, Everyday or Everything", section, "presets sets balanced ready made layout replace"),
                Entry(.menuBarColor, "Color them", section, "colour widget monochrome tint appearance black white"),
                Entry(.addWidgets, "Add more", section, "widgets gallery catalog new choose graph ring bar")
            ]
        case .category(let category):
            let name = category.displayName(hasBattery: hasBattery)
            var entries = [
                Entry(.monitor(category), "Watch \(name)", section, "monitor this turn on off enable disable hide show"),
                Entry(.widgets(category), "Show \(name) as", section, "widgets widget in the menu bar icon gallery add"),
                Entry(.widgetName(category), "Show the name beside \(name)", section, "label widget text"),
                Entry(.onlyOneWidget(category), "Keep only the first \(name) widget", section, "use one single remove others"),
                Entry(.historyRange(category), "\(name) history", section, "open on the last range minute minutes hour hours day panel")
            ]
            if category == .thermal {
                entries.append(Entry(.widgetSensor, "Follow a sensor", section, "source hottest peak widget which part"))
            }
            if category == .network || category == .disk {
                entries.append(Entry(.widgetLayout(category), "Put both speeds on one or two lines", section, "layout stacked single widget"))
            }
            if category == .fan {
                entries.append(Entry(.fanControl, "Fan speed is read only", section, "control change set automatically macOS"))
            }
            if category == .network {
                entries.append(Entry(.networkInterface, "Network connection to watch", section, "active interface adapter ethernet wifi vpn"))
            }
            if category == .thermal {
                entries.append(Entry(.temperatureAlertSensor, "Sensor of the alert", section, "source notification part which"))
            }
            if category == .disk {
                entries.append(Entry(.diskAlertVolume, "Disk of the alert", section, "target volume notification drive external which"))
            }
            return entries
        case .notifications:
            return [
                Entry(.showAlerts, "Show alerts", section, "notifications turn on off enable disable banners"),
                Entry(.alertRepeat, "Repeat an alert after", section, "no sooner than again cooldown wait delay often"),
                Entry(.testAlert, "Send a test", section, "try alert notification banner")
            ] + AlertKind.allCases.filter { hasBattery || $0.category != .power }.flatMap { kind -> [Entry] in
                let rule = Entry(.alert(kind), alertTitle(kind), section, "alert \(alertWords(kind)) limit threshold lasting repeat", name: kind.title)
                guard kind == .memory else { return [rule] }
                return [rule, Entry(.criticalMemoryOnly, "Only if macOS says critical", section, "alert memory pressure RAM serious")]
            } + [
                Entry(.recentAlerts, "Lately", section, "recent alerts past clear finished log history")
            ]
        case .about:
            return [
                Entry(.checkForUpdates, "Check for updates", section, "upgrade new version software release notes"),
                Entry(.privacy, "What stays private", section, "privacy data internet online tracking"),
                Entry(.reportProblem, "Report a problem", section, "links issues bug feedback GitHub help"),
                Entry(.sourceCode, "Source on GitHub", section, "links code website"),
                Entry(.acknowledgements, "Acknowledgements", section, "licences licenses credits thanks"),
                Entry(.diagnostics, "Copy diagnostics", section, "support report bug problem model"),
                Entry(.welcome, "Show the welcome tour again", section, "walkthrough introduction onboarding first setup")
            ]
        }
    }

    /// How the sentence of the alert begins.
    private static func alertTitle(_ kind: AlertKind) -> String {
        switch kind {
        case .cpu: return "Tell me if CPU stays above"
        case .memory: return "Tell me if memory stays above"
        case .temperature: return "Tell me if a sensor stays above"
        case .disk: return "Tell me if a disk is nearly full"
        case .batteryLow: return "Tell me if the battery drops to"
        case .batteryFull: return "Tell me when the battery is full"
        }
    }

    private static func alertWords(_ kind: AlertKind) -> String {
        switch kind {
        case .cpu: return "processor load busy"
        case .memory: return "RAM full running out"
        case .batteryLow: return "empty charge percent"
        case .batteryFull: return "charge unplug done"
        case .temperature: return "hot heat overheating degrees"
        case .disk: return "storage full nearly drive"
        }
    }
}
