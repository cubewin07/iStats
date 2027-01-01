import SwiftUI
import iStatsCore

/// Now: where the power goes, and what would make the battery last longer (`part4.js`).
struct BatteryNow: View {
    let reading: BatteryPanelReading
    @ObservedObject var model: BatteryPanelModel
    let isPaused: Bool

    var body: some View {
        whereItGoes
        if let help = reading.help { WeakHelpCard(help: help) }
        if reading.battery.isPlugged {
            if let outlook = reading.outlook { OutlookCard(outlook: outlook, macWatts: reading.battery.macWatts) }
        } else if let gains = reading.gains {
            QuitCard(gains: gains, hasApps: reading.appWatts != nil, model: model, isPaused: isPaused)
        }
        if let blockers = reading.blockers {
            PlainCard { AwakeRow(blockers: blockers) }
        }
    }

    private var whereItGoes: some View {
        let shares = reading.battery.shares
        return PanelCard(
            destination: BatteryCards.destination, title: BatteryCards.title, term: .appEnergy, note: shares.map { BatteryReading.watts($0.totalWatts) + " in all" }
        ) {
            if let shares {
                let parts = Self.parts(shares)
                ScaleBar(destination: BatteryCards.destination, parts: parts, format: BatteryReading.watts).padding(.top, 2)
                HStack(spacing: 15.5) {
                    ForEach(parts, id: \.name) { part in
                        ShareKey(destination: BatteryCards.destination, ink: part.ink ?? .everythingElse, name: part.name, value: BatteryReading.watts(part.value))
                    }
                }
                .padding(.top, 3)
            } else {
                CardText(text: reading.battery.isPlugged
                    ? "This charger or Mac does not say what the Mac itself uses."
                    : "macOS is not reporting what your Mac uses.")
            }
        }
    }

    /// A part without a reading is counted in the rest and not named.
    static func parts(_ shares: PowerShares) -> [ScaleBar.Part] {
        [shares.cpuWatts.map { .init(name: "CPU", value: $0, ink: .tone(0)) }, shares.gpuWatts.map { .init(name: "GPU", value: $0, ink: .tone(1)) },
         .init(name: "Screen and the rest", value: shares.restWatts, ink: .everythingElse)].compactMap { $0 }
    }
}

/// A card without a title.
struct PlainCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(CardGround(destination: BatteryCards.destination, radius: Cutaway.Radius.card))
    }
}

// MARK: - Quitting apps

private struct QuitCard: View {
    let gains: QuitGains
    let hasApps: Bool
    @ObservedObject var model: BatteryPanelModel
    let isPaused: Bool

    var body: some View {
        let nameWidth = QuitRow.nameWidth(gains.rows.map(\.app.name))
        PanelCard(destination: BatteryCards.destination, title: "What quitting an app buys you", note: gains.rows.isEmpty ? nil : "About, at least") {
            if gains.rows.isEmpty {
                CardText(text: hasApps ? "Quitting an app would not make the battery last noticeably longer."
                    : isPaused ? "Paused before the apps were read." : "Reading what the apps use…")
            } else {
                VStack(spacing: 0) {
                    ForEach(gains.rows) { row in
                        QuitRow(
                            row: row, largest: gains.rows.map(\.watts).max() ?? 1, nameWidth: nameWidth, isSelected: model.selection.contains(row.id),
                            canSelect: model.canSelect(row)
                        ) {
                            model.toggle(row)
                        }
                    }
                }
                if let note { CardText(text: note, isSmall: true).padding(.top, 2) }
                if !gains.selected.isEmpty { quit.padding(.top, 5) }
            }
            if !model.requests.isEmpty { reports.padding(.top, 5) }
        }
    }

    /// What the numbers leave out, once somebody is about to rely on them.
    private var note: String? {
        if !model.asksToQuit.isEmpty { return "\(model.asksToQuit.count == 1 ? "It" : "Each") can still ask about unsaved work." }
        let graphics = gains.rows.filter(\.usesMuchGraphics).map(\.app.name)
        let base = "If everything else stays the same."
        guard !graphics.isEmpty else { return gains.selected.isEmpty ? nil : base }
        return base + " \(Self.list(graphics)) also \(graphics.count == 1 ? "uses" : "use") the GPU a lot, so quitting buys more."
    }

    static func list(_ names: [String]) -> String { names.formatted(.list(type: .and).locale(Locale(identifier: "en_GB"))) }

    /// The question takes the place of the button, so that its answers are where the pointer is.
    @ViewBuilder
    private var quit: some View {
        let colors = Cutaway.colors(for: BatteryCards.destination), asked = model.asksToQuit
        if asked.isEmpty {
            WideButton(title: "Quit \(Self.list(gains.selected.map(\.app.name)))…", fill: colors.button, text: colors.buttonText) { model.askToQuit() }
        } else {
            HStack(spacing: 7) {
                WideButton(title: "Cancel", fill: colors.track, text: colors.text) { model.cancelQuit() }
                WideButton(
                    title: asked.count == 1 ? "Quit \(asked[0].name)" : asked.count == 2 ? "Quit Both" : "Quit All \(asked.count)",
                    fill: colors.button, text: colors.buttonText
                ) { model.confirmQuit() }
            }
        }
    }

    private var reports: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(model.requests) { request in
                if let report = request.report {
                    CardText(text: report.sentence(appName: request.name) + (report == .stillOpen ? ". It may be asking about unsaved work." : ""))
                }
            }
        }
    }
}

/// Across the card (`quit` in `part4.js`).
struct WideButton: View {
    let title: String
    let fill: Color
    let text: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).cutaway(Cutaway.Typography.bodyStrong).foregroundStyle(text).lineLimit(1).truncationMode(.middle)
                .padding(.horizontal, 14).frame(maxWidth: .infinity).frame(height: 34)
                .background(Capsule(style: .circular).fill(fill))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct QuitRow: View {
    let row: QuitGains.Row
    let largest: Double
    let nameWidth: CGFloat
    let isSelected: Bool
    let canSelect: Bool
    let toggle: () -> Void

    @Environment(\.openApp) private var openApp
    @Environment(\.isChartPaused) private var isPaused

    /// As narrow as on the board, or as wide as the longest name needs, up to a limit.
    static func nameWidth(_ names: [String]) -> CGFloat {
        min(96, max(46, (names.map { PointedText.width($0, Cutaway.Typography.bodyMedium) }.max() ?? 0).rounded(.up) + 1))
    }

    var body: some View {
        let colors = Cutaway.colors(for: BatteryCards.destination), gain = PanelSentences.timeGained(row.seconds) ?? "—"
        HStack(spacing: 0) {
            Button { openApp(row.id) } label: {
                HStack(spacing: 9) {
                    AppIcon(path: row.app.appPath, isSystem: false, side: 22).saturation(isPaused ? CutawayPalette.pausedCardSaturation : 1)
                    Text(row.app.name).cutaway(Cutaway.Typography.bodyMedium).foregroundStyle(colors.text).lineLimit(1)
                        .frame(width: nameWidth, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(row.app.name)
            .accessibilityLabel(row.app.name).accessibilityHint("Shows details")
            ShareBar(share: row.watts / largest).padding(.leading, 9)
            Text(String(format: "%.1f W", row.watts)).cutaway(Cutaway.Typography.appValue).foregroundStyle(colors.text)
                .lineLimit(1).fixedSize().frame(width: 48, alignment: .trailing)
            Button(action: toggle) {
                Text(gain).cutaway(Cutaway.Typography.gain).foregroundStyle(isSelected ? colors.selectedItemText : colors.text)
                    .lineLimit(1).fixedSize().frame(width: 82, height: 28)
                    .background(Capsule(style: .circular).fill(isSelected ? colors.selectedItem : colors.track))
                    .workingOutline(colors.text, works: canSelect)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!canSelect)
            .steppedBack(!canSelect, to: 0.5)
            .padding(.leading, 12)
            .help(canSelect ? help : "Together these apps are nearly all your Mac uses, so there is no honest forecast.")
            .accessibilityLabel("Without \(row.app.name), about \(gain.dropFirst()) longer")
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
        .frame(height: 31)
    }

    private var help: String {
        "About this much longer without \(row.app.name), if everything else stays the same." + (row.usesMuchGraphics ? " It also uses the GPU, which is not counted." : "")
    }
}

// MARK: - While plugged in

private struct OutlookCard: View {
    let outlook: UnpluggedOutlook
    /// The number at the top.
    let macWatts: Double?
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone

    var body: some View {
        let clock = PanelClock(locale: locale, timeZone: timeZone), start = outlook.rows.first.map { $0.emptyDate.addingTimeInterval(-$0.seconds) } ?? Date()
        let hasBusy = outlook.rows.contains { if case .busy = $0.moment { return true } else { return false } }
        let longest = outlook.rows.map(\.seconds).max() ?? 1
        PanelCard(destination: BatteryCards.destination, title: "If you unplug", note: "About") {
            VStack(spacing: 0) {
                ForEach(Array(outlook.rows.enumerated()), id: \.offset) { _, row in
                    line(row, longest: hasBusy ? longest : nil, isAlone: outlook.rows.count == 1, clock: clock, now: start)
                }
            }
        }
    }

    private func isLikeNow(_ watts: Double) -> Bool { macWatts.map { abs(watts - $0) <= max(0.5, $0 * 0.1) } ?? true }

    /// - Parameter longest: Set if the rows compare work at one charge; else they compare charges.
    private func line(_ row: UnpluggedOutlook.Row, longest: TimeInterval?, isAlone: Bool, clock: PanelClock, now: Date) -> some View {
        let colors = Cutaway.colors(for: BatteryCards.destination), percent = "\(Int(row.chargePercent.rounded()))%"
        let name: String, value: String
        switch row.moment {
        // The forecast takes the work of some minutes. Where that is not what the number at the top says, it is not "now".
        case .now: (name, value) = (isAlone ? "Now, at \(percent)" : isLikeNow(row.watts) || longest == nil ? "Now" : "Lately", percent)
        case .later(let date): (name, value) = ("At \(clock.time(date))", percent)
        case .whenFull(let date): (name, value) = ("When full, \(clock.time(date))", percent)
        case .busy(let app, let date): (name, value) = (app.map { "With \($0) busy" } ?? "As busy as at \(clock.time(date))", "")
        }
        let isBusyCard = longest != nil, share = longest.map { row.seconds / $0 } ?? row.chargePercent / 100
        let isNow = row.moment == .now && isLikeNow(row.watts)
        let number = isBusyCard ? BatteryReading.watts(isNow ? macWatts ?? row.watts : row.watts) : value
        // Within a day the time alone is clear, also after midnight.
        let end = row.emptyDate.timeIntervalSince(now) < 86_400 ? clock.time(row.emptyDate) : clock.moment(row.emptyDate, now: now)
        return HStack(spacing: 0) {
            Text(name).cutaway(Cutaway.Typography.bodyMedium).foregroundStyle(colors.text).lineLimit(1)
                .frame(width: isBusyCard ? 132 : isAlone ? 92 : 116, alignment: .leading).help(name)
            ShareBar(share: share)
            if !isAlone {
                Text(number).cutaway(Cutaway.Typography.bodyNumber).foregroundStyle(colors.secondTextOnCard).lineLimit(1).fixedSize()
                    .frame(width: 48, alignment: .trailing)
            }
            Text("until \(end)").cutaway(Cutaway.Typography.appValue).foregroundStyle(colors.text)
                .lineLimit(1).fixedSize().frame(minWidth: 82, alignment: .trailing)
        }
        .frame(height: 33)
        .accessibilityElement(children: .combine)
    }
}

private struct WeakHelpCard: View {
    let help: BatteryPanelReading.Help

    var body: some View {
        if help.chargerWatts != nil || help.app != nil {
            PanelCard(destination: BatteryCards.destination, title: "What would help") {
                VStack(spacing: 0) {
                    if let watts = help.chargerWatts { BatteryRow(name: "A charger of \(Int(watts)) W or more", value: "charges again") }
                    if let app = help.app {
                        BatteryRow(name: "Quitting \(app.name), \(BatteryReading.watts(app.watts))", value: "charges again")
                    }
                }
            }
        }
    }
}
