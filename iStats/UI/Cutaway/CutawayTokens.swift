import AppKit
import SwiftUI
import iStatsCore

/// Colours, type and sizes of the Cutaway interface (ADR 0019, `docs/phases/phase-10-cutaway/design.md` §5 to §7).
public enum Cutaway {

    // MARK: - Development switch

    static let launchArgument = "-iStatsCutaway"

    /// The boards draw letters as thin as they are. macOS thickens light letters, most of all on displays with 1x, and
    /// SwiftUI has no way to turn that off for one text. Core Graphics reads the preference once in a process, with the
    /// first text, and only what is stored counts: it does not see `UserDefaults.register`. So the value is there for the
    /// one letter drawn here and then gone again. It is a preference of iStats alone, touches no other app, and a choice
    /// that the user made goes before it. Call it before there is any text.
    static func drawLettersAsOnTheBoards() {
        let key = "AppleFontSmoothing" as CFString, app = kCFPreferencesCurrentApplication
        // 0 may be that of another copy which starts at the same moment.
        if let chosen = CFPreferencesCopyAppValue(key, app) as? Int, chosen != 0 { return }
        CFPreferencesSetAppValue(key, 0 as CFNumber, app)
        _ = letterInk(white: true)
        CFPreferencesSetAppValue(key, nil, app)
        CFPreferencesAppSynchronize(app)
    }

    /// How much of a small picture a letter fills. Thickened letters fill more.
    static func letterInk(white: Bool) -> Double {
        let side = 24
        guard let context = CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let data = context.data else { return 0 }
        context.setFillColor(gray: white ? 0 : 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        let letter = NSAttributedString(string: "m", attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: white ? NSColor.white : .black])
        context.textPosition = CGPoint(x: 5, y: 7)
        CTLineDraw(CTLineCreateWithAttributedString(letter), context)
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        return (0..<side * side).reduce(0.0) { sum, pixel in
            let level = Double(bytes[pixel * 4]) / 255
            return sum + (white ? level : 1 - level)
        }
    }

    /// Read once. The old interface stays the default until task 10.23.
    public static let isEnabled = isRequested(arguments: ProcessInfo.processInfo.arguments)

    static func isRequested(arguments: [String]) -> Bool {
        guard let index = arguments.firstIndex(of: launchArgument), index + 1 < arguments.count else { return false }
        return arguments[index + 1].uppercased() == "YES"
    }

    // MARK: - Sizes

    public enum Space {
        /// From the panel's side to a card.
        public static let cardInset: CGFloat = 14
        public static let cardGap: CGFloat = 10
    }

    public enum Radius {
        public static let panel: CGFloat = 18
        public static let picture: CGFloat = 28
        public static let card: CGFloat = 24
        public static let tabs: CGFloat = 17
        public static let bottomBar: CGFloat = 27
        public static let strip: CGFloat = 21
        public static let explanation: CGFloat = 14
    }

    public enum Size {
        public static let panelWidth: CGFloat = 420
        public static let panelHeight: CGFloat = 788
        public static let header: CGFloat = 46
        public static let tabs: CGFloat = 34
        public static let bottomBar: CGFloat = 54
        /// The circle of a selected item in the bottom bar.
        public static let barItem: CGFloat = 42
        public static let strip: CGFloat = 42
        public static let headerButton: CGFloat = 28
    }

    // MARK: - Type

    /// Views use these, never a literal size. Digits are tabular wherever they change.
    public enum Typography {
        /// The large numbers and their units. The boards show them in the plain design, because the browser that drew them has no
        /// rounded one, and that is what was approved.
        fileprivate static let numbers = Font.Design.default

        public struct Style: Sendable {
            public let size: CGFloat
            public let weight: Font.Weight
            public let design: Font.Design
            public let isTabular: Bool
            /// Space between letters in points, for `.tracking`.
            public let tracking: CGFloat

            /// What the boards take away between the letters of every text that has no tightness of its own.
            fileprivate static let boardTracking: CGFloat = -0.08

            /// - Parameter tightness: Nil for the spacing of the boards.
            fileprivate init(
                _ size: CGFloat, _ weight: Font.Weight = .regular, design: Font.Design = .default,
                tabular: Bool = false, tightness: CGFloat? = nil
            ) {
                self.size = size
                self.weight = weight
                self.design = design
                self.isTabular = tabular
                self.tracking = tightness.map { -size * $0 } ?? Self.boardTracking
            }

            public var font: Font {
                let font = Font.system(size: size, weight: weight, design: design)
                return isTabular ? font.monospacedDigit() : font
            }
        }

        public static let mainNumber = Style(62, .semibold, design: numbers, tabular: true, tightness: 0.035)
        /// The main number of the Temperature panel.
        public static let mainNumberCompact = Style(56, .semibold, design: numbers, tabular: true, tightness: 0.035)
        /// "RPM" or "GB" beside the main number.
        public static let mainUnit = Style(22, .medium, design: numbers, tightness: 0.01)
        /// "%" or "W" beside the main number.
        public static let mainUnitSymbol = Style(32, .medium, design: numbers, tightness: 0.01)
        /// The reading above a History chart.
        public static let chartNumber = Style(22, .semibold, design: numbers, tabular: true, tightness: 0.035)
        public static let panelTitle = Style(14, .semibold)
        public static let cardTitle = Style(13, .semibold)
        public static let body = Style(13)
        public static let bodyStrong = Style(13, .semibold)
        /// Tabs and strips.
        public static let bodyMedium = Style(13, .medium)
        /// A term in the explanations.
        public static let helpTitle = Style(14, .semibold)
        public static let bodyNumber = Style(13, .medium, tabular: true)
        /// The percentage in a tall or a low core cell.
        public static let coreNumber = Style(17, .semibold, tabular: true)
        public static let coreNumberSmall = Style(14, .semibold, tabular: true)
        public static let small = Style(12)
        public static let smallStrong = Style(12, .semibold)
        public static let smallNumber = Style(12, tabular: true)
        /// The smallest text allowed anywhere: readings in the bottom bar.
        public static let smallest = Style(11, .medium, tabular: true)
        /// IP addresses and other identifiers.
        public static let identifier = Style(13, design: .monospaced)

        // Symbols. The boards draw them 16, 18 and 14 pt high; these sizes give the same height.
        public static let headerIcon = Style(12, .medium)
        // Memory and GPU (task 10.3), from `part1.js`
        /// The percentage of a step in the GPU picture.
        public static let stepNumber = Style(16, .semibold, tabular: true)
        /// What a step does, such as "sorts shapes".
        public static let stepNote = Style(11)

        static let all = [
            mainNumber, mainNumberCompact, mainUnit, mainUnitSymbol, chartNumber, panelTitle, cardTitle,
            body, bodyStrong, bodyMedium, helpTitle, bodyNumber, coreNumber, coreNumberSmall, small, smallStrong, smallNumber, smallest, identifier,
            headerIcon,
        ]
    }

    // MARK: - Colours

    public static func colors(for destination: PanelDestination) -> Colors {
        Colors(
            lightSkin: CutawayPalette.Skin(for: destination, dark: false),
            darkSkin: CutawayPalette.Skin(for: destination, dark: true)
        )
    }

    /// The roles of `CutawayPalette.Skin` as colours that follow light and dark mode, such as `colors.text`.
    @dynamicMemberLookup
    public struct Colors: Sendable {
        fileprivate let lightSkin: CutawayPalette.Skin
        fileprivate let darkSkin: CutawayPalette.Skin

        public subscript(dynamicMember role: KeyPath<CutawayPalette.Skin, iStatsCore.RGBColor>) -> Color {
            Color(nsColor: Cutaway.dynamic(light: lightSkin[keyPath: role], dark: darkSkin[keyPath: role]))
        }

        /// The three largest apps of a chart, largest first.
        public var appTones: [Color] {
            zip(lightSkin.appTones, darkSkin.appTones).map { Color(nsColor: Cutaway.dynamic(light: $0, dark: $1)) }
        }
    }

    static func color(light: iStatsCore.RGBColor, dark: iStatsCore.RGBColor) -> Color {
        Color(nsColor: dynamic(light: light, dark: dark))
    }

    static func dynamic(light: iStatsCore.RGBColor, dark: iStatsCore.RGBColor) -> NSColor {
        NSColor(name: nil) { appearance in
            let color = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: color.alpha)
        }
    }
}

// MARK: - Battery, Network and Disk pictures (10.3c)

/// Sizes of the boards that no style above has.
extension Cutaway.Typography {
    /// The two speeds of the Network picture (`big` in `part3.js`) and their unit.
    static let trafficNumber = Style(48, .semibold, design: numbers, tabular: true, tightness: 0.035)
    static let trafficUnit = Style(15, .medium)
    /// The charge inside the battery (`num(pn, 38)` in `part4.js`) and the time beside it.
    static let chargeNumber = Style(38, .semibold, design: numbers, tabular: true, tightness: 0.035)
    static let chargeTime = Style(16, .semibold)
    /// The name of a drive, its sizes, and the read and write speeds with their unit (`part3.js`).
    static let driveName = Style(14, .semibold)
    static let driveSize = Style(17, .semibold)
    static let driveRate = Style(21, .semibold, design: numbers)
    static let driveRateUnit = Style(12, .semibold, design: numbers)

    /// The time and charge pointed at, below the battery (`{{bt.lab}}`).
    static let smallNumberStrong = Style(12, .semibold, tabular: true)

    static let ofBatteryNetworkAndDisk = [
        smallNumberStrong,
        trafficNumber, trafficUnit, chargeNumber, chargeTime, driveName, driveSize, driveRate, driveRateUnit,
    ]
}

// MARK: - The opened Mac (10.3d)

/// Sizes of `tag` in `part2.js` and the labels in `machine.js`.
extension Cutaway.Typography {
    /// Name of a part on the Mac, also in a low pill.
    static let partName = Style(12, .medium)
    static let partNameSmall = Style(11.5, .medium)
    /// A name in a narrow part, such as the mini's storage.
    static let partNameNarrow = Style(12, .medium, tightness: 0.03)
    /// Temperature of a part, largest first: as large as fits.
    static let partNumbers = [24, 21, 17, 14].map { Style($0, .semibold, design: numbers, tabular: true, tightness: 0.02) }
    static let partNumberSmall = Style(13.5, .semibold, design: numbers, tabular: true, tightness: 0.02)
    static let batteryNumber = Style(14, .semibold, tabular: true)
    /// A part without a sensor, and the line above the Mac.
    static let machineLabel = Style(11, tightness: 0.018)
    static let machineCaption = Style(11)

    static let ofTheMac = [partName, partNameSmall, partNameNarrow, partNumberSmall, batteryNumber, machineLabel, machineCaption] + partNumbers
}

// MARK: - Overview and the Settings map (10.3f)

/// Sizes of `big`, `num`, `lab` and the fans in `part4.js` and `part5.js`.
extension Cutaway.Typography {
    /// The load, the amounts and the hottest part, largest first. A part takes the first that fits.
    static let openedNumbers = [34, 28, 26, 25, 22, 21, 19, 17, 16].map { Style($0, .semibold, design: numbers, tightness: 0.03) }
    /// The charge, and the watts of a Mac without a battery.
    static let openedCharge = Style(34, .semibold, design: numbers, tabular: true, tightness: 0.035)
    static let openedWatts = Style(26, .semibold, design: numbers, tabular: true, tightness: 0.035)
    static let openedWattsLow = Style(18, .semibold, design: numbers, tabular: true, tightness: 0.035)
    /// The app, "of 36 GB", "4.6 W" and "No reading".
    static let openedNote = Style(11)
    static let openedSpeed = Style(15, .semibold)
    static let openedSpeedNarrow = Style(14, .semibold)
    static let openedSpeedLow = Style(13, .semibold)
    static let openedDegrees = Style(17, .semibold, tabular: true)
    static let openedFan = Style(13, .semibold, tabular: true, tightness: 0.02)
    static let openedFanLow = Style(11, .semibold, tabular: true, tightness: 0.03)
    static let openedFanUnit = Style(11, tightness: 0.02)

    static let ofTheOpenedMac = openedNumbers + [
        openedCharge, openedWatts, openedWattsLow, openedNote, openedSpeed, openedSpeedNarrow, openedSpeedLow, openedDegrees,
        openedFan, openedFanLow, openedFanUnit,
    ]
}

extension Cutaway.Typography.Style: Equatable {}

// MARK: - App card (10.11)

extension Cutaway.Typography {
    /// The name on the app card and the sentence below it (`inspector` in `part0.js`).
    static let appName = Style(21, .semibold, tightness: 0.02)
    static let appVerdict = Style(14, .semibold)
    /// A reading on the app card, and its three buttons.
    static let appValue = Style(13, .semibold, tabular: true)
    static let appPartValue = Style(13, tabular: true)

    static let ofAppCard = [appName, appVerdict, appValue, appPartValue]
}

extension Cutaway.Radius {
    /// The upper corners of a card that slides over the panel.
    static let sheet: CGFloat = 28
}

// MARK: - Charts and History (task 10.10)

extension Cutaway.Typography {
    /// The time pointed at, below a chart of the apps (`stack` in `part0.js`), and the names of the channels.
    static let smallNumberMedium = Style(12, .medium, tabular: true)
    /// The value at the end of a row (`val` in `part0.js`) and of a pin in History.
    static let rowValue = Style(14, .semibold, tabular: true)
    /// The second number of a History chart with two lines.
    static let secondChartNumber = Style(13, .semibold)

    static let ofCharts = [smallNumberMedium, rowValue, secondChartNumber]
}

// MARK: - Icons (10.3e)

extension Cutaway {
    /// How large an icon is, and how wide its lines are in its own square of 24: the two numbers of `ic` in `lib.js`.
    struct Icon {
        let size: CGFloat
        let lineWidth: CGFloat

        /// Pause, pin, more and close (`ibtn` in `part0.js`), and the larger Settings.
        static let header = Icon(size: 16, lineWidth: 1.6)
        static let headerSettings = Icon(size: 17, lineWidth: 1.7)
        static let bar = Icon(size: 18, lineWidth: 1.5)
        /// The strip that says "Paused", and an alert.
        static let strip = Icon(size: 16, lineWidth: 1.7)
        static let alert = Icon(size: 17, lineWidth: 1.7)
        static let info = Icon(size: 14, lineWidth: 1.7)
        static let search = Icon(size: 15, lineWidth: 1.7)
        static let unfold = Icon(size: 12, lineWidth: 2.2)

        /// On the grey tile of macOS and everything else (`icon` in `appdata.js`), and on the app card.
        static func onTile(side: CGFloat) -> Icon {
            side > 30 ? Icon(size: 32, lineWidth: 1.7) : Icon(size: (side * 0.72).rounded(), lineWidth: 2)
        }
    }
}

// MARK: - Fans, and Power without a battery (10.3e)

extension Cutaway.Typography {
    /// The speed on a fan's card (`card` in `part3.js`) and the watts of a part (`part5.js`).
    static let cardNumber = Style(20, .semibold, design: numbers, tabular: true, tightness: 0.02)
    /// "No fans" beside its sentence.
    static let mainWords = Style(46, .semibold, design: numbers, tightness: 0.035)

    /// A zone beside the fan curve (`zt` in `part3.js`).
    static let smallMedium = Style(12, .medium)

    static let ofFansAndPower = [cardNumber, mainWords, smallMedium]
}

// MARK: - Memory and GPU panels (10.13)

extension Cutaway.Typography {
    /// What an app uses, on its block (`treemap` in `part0.js`): the largest, the second, and all others.
    static let blockNumbers = [22, 15, 13].map { Style($0, .semibold, tabular: true, tightness: 0.01) }

    static let ofMemoryAndGPU = blockNumbers
}

extension Cutaway.Radius {
    static let memoryBlock: CGFloat = 12
    /// "Memory" and "SSD" in Details of the Memory panel (`part1.js`).
    static let swapBox: CGFloat = 14
}

/// Stands in for a Cutaway panel or window that is not built yet. Only seen with `-iStatsCutaway YES`.
struct CutawayPlaceholder: View {
    static let size = CGSize(width: Cutaway.Size.panelWidth, height: 160)

    let title: String
    let destination: PanelDestination

    var body: some View {
        let colors = Cutaway.colors(for: destination)
        VStack(alignment: .leading, spacing: Cutaway.Space.cardGap) {
            Text(title)
                .font(Cutaway.Typography.panelTitle.font)
                .foregroundStyle(colors.text)
            Text("Not built yet in the new interface.")
                .font(Cutaway.Typography.body.font)
                .foregroundStyle(colors.secondTextOnLight)
        }
        .padding(Cutaway.Space.cardInset)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(colors.base)
    }
}

// MARK: - Battery panel (task 10.15)

extension Cutaway.Typography {
    /// The time that quitting an app buys, on its button (`part4.js`).
    static let gain = Style(12, .semibold, tabular: true)
    /// The watts of the charger and the health of the battery (`part4.js`).
    static let batteryCardNumber = Style(34, .semibold, design: numbers, tabular: true, tightness: 0.03)

    static let ofBatteryPanel = [gain, batteryCardNumber]
}

// MARK: - Settings window (task 10.18)

/// Sizes of `nset.js`.
extension Cutaway.Typography {
    /// The heading of a page (`big`).
    static let pageTitle = Style(42, .semibold, tightness: 0.022)
    /// The sentences and the values in them (`say`).
    static let sentence = Style(18, .semibold, tightness: 0.015)
    /// Above a group of cards (`h2`).
    static let groupTitle = Style(14, .semibold)
    /// A page in the sidebar (`nav`).
    static let sidebarItem = Style(15, .semibold, tightness: 0.01)
    static let settingsSearch = Style(14)
    /// Longer text, such as what stays private.
    static let paragraph = Style(15)

    static let ofSettings = [pageTitle, sentence, groupTitle, sidebarItem, settingsSearch, paragraph]
}

extension Cutaway.Radius {
    static let settingsCard: CGFloat = 26
    /// The large card at the top of a page.
    static let settingsHero: CGFloat = 30
}

extension Cutaway {
    enum SettingsSize {
        static let window = CGSize(width: 1_000, height: 740)
        /// Low enough for small screens, and high enough for the whole map.
        static let smallestWindow = CGSize(width: 900, height: 620)
        static let sidebar: CGFloat = 308
        static let sidebarInset: CGFloat = 16
        static let sidebarItem: CGFloat = 42
        static let search: CGFloat = 38
        /// The room of the three window buttons above the search field.
        static let windowButtons: CGFloat = 42
        static let page = EdgeInsets(top: 28, leading: 32, bottom: 14, trailing: 32)
        /// Sentences are hard to follow when a wide window tears them apart from their switch.
        static let widestPage: CGFloat = 860
        static let cardInset: CGFloat = 22
        static let pill: CGFloat = 34
        static let button: CGFloat = 36
        static let toggle = CGSize(width: 40, height: 24)
    }
}

extension Cutaway.Icon {
    static let sidebar = Cutaway.Icon(size: 17, lineWidth: 1.7)
    static let pill = Cutaway.Icon(size: 14, lineWidth: 2.8)
}

// MARK: - Overview panel (task 10.17)

extension Cutaway.Typography {
    /// The sentence below the opened Mac, and its first part.
    static let overviewSentence = Style(14)
    static let overviewLead = Style(14, .semibold)
    /// The larger numbers of "Who is using what".
    static let overviewCellStrong = Style(11, .semibold, tabular: true)

    static let ofOverview = [overviewSentence, overviewLead, overviewCellStrong]
}

extension Cutaway {
    /// "Who is using what" (`matrix` in `part0.js`).
    enum OverviewTable {
        static let column: CGFloat = 46
        static let gap: CGFloat = 3
        static let row: CGFloat = 29
    }
}

// MARK: - Menu bar and category pages (task 10.19)

/// Sizes of `nset.js`.
extension Cutaway.SettingsSize {
    /// The preview: a desktop with its menu bar.
    static let desktop: CGFloat = 92
    static let menuBar: CGFloat = 34
    /// A widget with its cross, and a widget at the top of a category page.
    static let piece: CGFloat = 40
    static let stageButton: CGFloat = 30
    static let categoryTile: CGFloat = 42
    /// How much larger than in the menu bar a widget is on its card.
    static let galleryScale: CGFloat = 1.45
}

extension Cutaway.Radius {
    static let desktop: CGFloat = 16
    static let widgetCard: CGFloat = 22
    static let categoryTile: CGFloat = 13
}

extension Cutaway.Icon {
    static let menuBarSearch = Cutaway.Icon(size: 15, lineWidth: 2)
    static let removePiece = Cutaway.Icon(size: 14, lineWidth: 2.4)
    static let categoryTile = Cutaway.Icon(size: 21, lineWidth: 1.7)
    static let addWidget = Cutaway.Icon(size: 14, lineWidth: 2.6)
}

// MARK: - Alerts page (task 10.20)

/// Sizes of `nset.js`.
extension Cutaway.Typography {
    /// The limit in the sentence of an alert.
    static let limit = Style(18, .bold, tabular: true, tightness: 0.015)
    /// The words of a menu beside quiet words.
    static let quietPill = Style(13, .medium)
    /// What happened lately.
    static let happened = Style(15, .semibold)

    static let ofAlertsPage = [limit, quietPill, happened]
}

extension Cutaway.Radius {
    static let banner: CGFloat = 24
    static let alertChart: CGFloat = 10
    static let diskBar: CGFloat = 8
    static let happenedTile: CGFloat = 12
}

extension Cutaway.SettingsSize {
    static let alertChart: CGFloat = 64
    static let diskBar: CGFloat = 26
    static let limitSlider: CGFloat = 220
    static let sliderKnob: CGFloat = 16
    static let sliderTrack: CGFloat = 8
    static let quietPill: CGFloat = 30
    static let happenedTile: CGFloat = 38
}

extension Cutaway.Icon {
    static let quietPill = Cutaway.Icon(size: 12, lineWidth: 2.2)
    static let happened = Cutaway.Icon(size: 20, lineWidth: 1.7)
}
