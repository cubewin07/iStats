import SwiftUI
import iStatsCore

/// What the Charger tab says about a charger. Rows without a value are left out; nothing is guessed.
struct ChargerWords: Equatable {
    struct Row: Equatable { let name: String, value: String }

    let title: String
    /// "52.7" of a charger of 70 W.
    let arriving: String?
    let ofSize: String?
    let share: Double?
    let verdict: (title: String, text: String)?
    let isTooWeak: Bool
    let whereItGoes: [Row]
    let connection: [Row]

    static func == (a: Self, b: Self) -> Bool {
        a.title == b.title && a.arriving == b.arriving && a.ofSize == b.ofSize && a.share == b.share && a.verdict?.title == b.verdict?.title
            && a.verdict?.text == b.verdict?.text && a.isTooWeak == b.isTooWeak && a.whereItGoes == b.whereItGoes && a.connection == b.connection
    }

    init(_ charger: ChargerReading, verdict: ChargerVerdict?) {
        func usable(_ value: Double?) -> Double? { value.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil } }
        let size = usable(charger.sizeWatts), arriving = usable(charger.arrivingWatts)
        title = size.map { "\(Int($0.rounded())) W charger" } ?? charger.name ?? "Charger"
        self.arriving = arriving.map { String(format: "%.1f", $0) }
        ofSize = arriving == nil ? nil : size.map { "of \(Int($0.rounded())) W in use" } ?? "W arriving"
        share = arriving.flatMap { arriving in size.flatMap { $0 > 0 ? min(1, arriving / $0) : nil } }
        isTooWeak = verdict == .tooWeak
        let split = charger.split

        if let verdict, let title = verdict.title, let sentence = verdict.sentence {
            var text = sentence
            if verdict == .tooWeak {
                let helping = split.map { -$0.batteryWatts } ?? charger.batteryWatts.map { -$0 }
                let missing = helping.flatMap { $0 >= ChargerVerdictTracker.helpingWatts ? "the battery adds the missing \(BatteryReading.watts($0))" : nil }
                // A charger may give less than its size for other reasons, such as its cable.
                let givesAll = (share ?? 0) >= 0.9
                text = missing.map { givesAll ? "It gives all it can, and \($0)." : $0.prefix(1).uppercased() + $0.dropFirst() + "." } ?? sentence
            }
            self.verdict = (title, text)
        } else {
            self.verdict = nil
        }

        whereItGoes = split.map { split in
            let into = max(0, split.batteryWatts)
            // One decimal always: these numbers are added up. A battery that helps gives its part of what the Mac uses.
            func watts(_ value: Double) -> String { String(format: value < 99.95 ? "%.1f W" : "%.0f W", value) }
            let running = split.batteryWatts < 0 ? min(split.macWatts, arriving ?? split.macWatts) : split.macWatts
            let isResting = into < ChargerVerdictTracker.helpingWatts
            let battery: String
            switch verdict {
            case .plenty(.full) where isResting: battery = "0 W, it is full"
            case .plenty(.onHold) where isResting: battery = "0 W, charging is on hold"
            case .tooWeak, .notYet: battery = isResting ? "0 W, nothing is left over" : watts(into)
            default: battery = isResting ? "0 W" : watts(into)
            }
            return [Row(name: "Running the Mac", value: watts(running)), Row(name: "Into the battery", value: battery)]
        } ?? []

        let offers = charger.offers ?? []
        var rows: [Row] = []
        if charger.isWireless == true { rows.append(Row(name: "Type", value: "Wireless")) } else if !offers.isEmpty {
            rows.append(Row(name: "Type", value: "USB-C Power Delivery"))
        }
        func pair(_ volts: Double?, _ amps: Double?, _ digits: Int) -> String? {
            let parts = [usable(volts).map { Self.number($0, digits) + " V" }, usable(amps).map { Self.number($0, 2) + " A" }].compactMap { $0 }
            return parts.isEmpty ? nil : parts.joined(separator: ", ")
        }
        if let agreed = pair(charger.agreedVolts, charger.agreedAmps, 0) { rows.append(Row(name: "Agreed", value: agreed)) }
        if let now = pair(charger.arrivingVolts, charger.arrivingAmps, 1) { rows.append(Row(name: "Arriving now", value: now)) }
        // Fractions differ a little between the menu and what was agreed.
        let others = offers.filter { offer in charger.agreedVolts.map { abs(offer.volts - $0) > 0.5 } ?? true }
        if !others.isEmpty {
            var volts: [String] = []
            for offer in others where volts.last != Self.number(offer.volts, 0) { volts.append(Self.number(offer.volts, 0)) }
            let list = volts.formatted(.list(type: .and).locale(Locale(identifier: "en_GB"))) + " V"
            let most = isTooWeak ? offers.map { $0.volts * $0.amps }.max().map { ", \(Int($0.rounded())) W at most" } ?? "" : ""
            rows.append(Row(name: "Can also supply", value: list + most))
        }
        connection = rows
    }

    /// 20, 3.5 and 19.9: no zeros at the end.
    static func number(_ value: Double, _ digits: Int) -> String {
        var text = String(format: "%.\(digits)f", value)
        if text.contains(".") { while text.hasSuffix("0") { text.removeLast() } }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }

    /// "70 W, USB-C" for a charger that is gone.
    static func kind(_ charger: ChargerReading) -> String? {
        let size = usableSize(charger).map { "\(Int($0.rounded())) W" }
        let type = charger.isWireless == true ? "wireless" : charger.offers?.isEmpty == false ? "USB-C" : nil
        let words = [size, type].compactMap { $0 }.joined(separator: ", ")
        return words.isEmpty ? charger.name : words
    }

    private static func usableSize(_ charger: ChargerReading) -> Double? { charger.sizeWatts.flatMap { $0 > 0 ? $0 : nil } }
}

/// The Charger tab (`design.md` §8).
struct BatteryCharger: View {
    let reading: BatteryPanelReading
    @Environment(\.isChartPaused) private var isPaused
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone

    private var clock: PanelClock { PanelClock(locale: locale, timeZone: timeZone) }

    var body: some View {
        if reading.battery.isPlugged {
            // The session still knows a size or a name that the latest reading lacks.
            connected(ChargerWords(reading.connected?.charger ?? reading.sample.charger ?? ChargerReading(), verdict: reading.verdict))
        } else {
            notConnected
        }
        if !reading.sample.accessories.isEmpty {
            PanelCard(destination: BatteryCards.destination, title: "Other batteries") {
                rows(reading.sample.accessories.map { .init(name: $0.name, value: "\($0.percent)%") })
            }
        }
    }

    private func rows(_ rows: [ChargerWords.Row]) -> some View {
        VStack(spacing: 0) { ForEach(Array(rows.enumerated()), id: \.offset) { BatteryRow(name: $1.name, value: $1.value) } }
    }

    @ViewBuilder
    private func connected(_ words: ChargerWords) -> some View {
        let colors = Cutaway.colors(for: BatteryCards.destination)
        PanelCard(
            destination: BatteryCards.destination, title: words.title,
            note: reading.connected?.pluggedInAt.map { "Plugged in at \(clock.moment($0, now: reading.date))" }
        ) {
            if let arriving = words.arriving, let ofSize = words.ofSize {
                BigNumber(number: arriving, words: ofSize)
                if let share = words.share { ShareBar(share: share, height: 8).padding(.top, 5) }
            } else {
                CardText(text: "A charger is connected. It does not say how much is arriving.")
            }
            if let verdict = words.verdict {
                HStack(alignment: .top, spacing: 9) {
                    if words.isTooWeak {
                        PartIcon.warn.view(.alert)
                            .foregroundStyle(Cutaway.color(light: CutawayPalette.attention(dark: false), dark: CutawayPalette.attention(dark: true)))
                            .saturation(isPaused ? CutawayPalette.pausedCardSaturation : 1).padding(.top, 1)
                    }
                    (Text(verdict.title + ". ").font(Cutaway.Typography.bodyStrong.font) + Text(verdict.text).font(Cutaway.Typography.body.font))
                        .foregroundStyle(colors.text).boardLines().fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 6)
                .accessibilityElement(children: .combine)
            }
        }
        if !words.whereItGoes.isEmpty { PanelCard(destination: BatteryCards.destination, title: "Where it goes") { rows(words.whereItGoes) } }
        if !words.connection.isEmpty { PanelCard(destination: BatteryCards.destination, title: "The connection") { rows(words.connection) } }
    }

    @ViewBuilder
    private var notConnected: some View {
        PanelCard(destination: BatteryCards.destination, title: "No charger connected") {
            CardText(text: "Plug one in to see how much it can give, what is arriving, and whether it keeps up with your Mac.")
        }
        if let last = reading.last {
            PanelCard(
                destination: BatteryCards.destination, title: "Last charger",
                note: last.unpluggedAt.map { "Unplugged at \(clock.moment($0, now: reading.date))" }
            ) { rows(Self.last(last)) }
        }
    }

    static func last(_ session: ChargerSession) -> [ChargerWords.Row] {
        var rows: [ChargerWords.Row] = []
        if let kind = ChargerWords.kind(session.charger) { rows.append(.init(name: "Charger", value: kind)) }
        if let added = session.chargeAdded {
            let time = session.pluggedInAt.flatMap { start in session.unpluggedAt.flatMap { PanelSentences.duration($0.timeIntervalSince(start)) } }
            rows.append(.init(name: "Added", value: "\(Int(added.rounded()))%" + (time.map { " in \($0)" } ?? "")))
        }
        if let highest = session.highestWatts, highest > 0 { rows.append(.init(name: "Highest power", value: BatteryReading.watts(highest))) }
        return rows
    }
}

/// A large number with words behind it.
struct BigNumber: View {
    let number: String
    let words: String

    var body: some View {
        let colors = Cutaway.colors(for: BatteryCards.destination)
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(number).cutaway(Cutaway.Typography.batteryCardNumber).foregroundStyle(colors.text).fixedSize()
            Text(words).cutaway(Cutaway.Typography.body).foregroundStyle(colors.secondTextOnCard)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
        // The drawing sets the number without room above and below it.
        .padding(.vertical, -3)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Health

struct BatteryHealth: View {
    let reading: BatteryPanelReading
    let unit: Units.TemperatureUnit

    /// Below this Apple advises a new battery.
    static let servicePercent = 80.0

    var body: some View {
        let sample = reading.sample, colors = Cutaway.colors(for: BatteryCards.destination)
        PanelCard(destination: BatteryCards.destination, title: "Health", term: .maxCapacity) {
            if let percent = Self.percent(sample) {
                BigNumber(number: "\(Int(percent.rounded()))%", words: "of its capacity when new." + (sample.condition.map { " Condition is \($0.lowercased())." } ?? "")).padding(.top, 2)
                VStack(alignment: .leading, spacing: 10) {
                    ShareBar(share: percent / 100, height: 8, ink: percent < Self.servicePercent ? .warning : .accent)
                        .overlay {
                            GeometryReader { proxy in
                                RoundedRectangle(cornerRadius: 1, style: .circular).fill(colors.text).frame(width: 2, height: 14)
                                    .offset(x: proxy.size.width * Self.servicePercent / 100 - 1, y: -3)
                            }
                        }
                    GeometryReader { proxy in
                        Text("Service advised below 80%").cutaway(Cutaway.Typography.small).foregroundStyle(colors.secondTextOnCard).fixedSize()
                            .offset(x: proxy.size.width * 0.57)
                    }
                    .frame(height: 14)
                }
                .padding(.top, 5)
                .accessibilityElement(children: .combine)
            } else {
                CardText(text: "macOS is not reporting how much this battery can still hold." + (sample.condition.map { " Condition is \($0.lowercased())." } ?? ""))
            }
            VStack(spacing: 0) {
                if let full = sample.currentMaxCapacity, full > 0 {
                    BatteryRow(name: "Full charge", value: sample.designCapacity.map { "\(Units.groupedCount(full)) of \(Units.groupedCount($0)) mAh" } ?? "\(Units.groupedCount(full)) mAh")
                }
                if let cycles = sample.cycleCount {
                    BatteryRow(name: "Cycles", value: sample.designCycleCount.map { "\(Units.groupedCount(cycles)) of \(Units.groupedCount($0))" } ?? Units.groupedCount(cycles), term: .cycleCount)
                }
            }
        }
        let now = Self.now(sample, celsius: reading.batteryCelsius, unit: unit)
        if !now.isEmpty {
            PanelCard(destination: BatteryCards.destination, title: "Right now") {
                VStack(spacing: 0) { ForEach(now, id: \.name) { BatteryRow(name: $0.name, value: $0.value) } }
            }
        }
    }

    /// A new battery can hold a little more than its design says.
    static func percent(_ sample: PowerSample) -> Double? { sample.healthPercentage.flatMap { $0.isFinite && $0 > 0 ? min(100, $0) : nil } }

    static func now(_ sample: PowerSample, celsius: Double?, unit: Units.TemperatureUnit) -> [ChargerWords.Row] {
        var rows: [ChargerWords.Row] = []
        if let volts = sample.voltageVolts, volts.isFinite, volts > 0 { rows.append(.init(name: "Voltage", value: String(format: "%.2f V", volts))) }
        if let milliamps = sample.amperageMilliAmps, milliamps.isFinite {
            let whole = Int(milliamps.rounded())
            rows.append(.init(name: "Current", value: whole == 0 ? "0 mA" : "\(Units.groupedCount(abs(whole))) mA \(whole > 0 ? "in" : "out")"))
        }
        if let celsius, celsius.isFinite {
            rows.append(.init(name: "Temperature", value: "\(Int((unit == .fahrenheit ? celsius * 9 / 5 + 32 : celsius).rounded()))°"))
        }
        return rows
    }
}
