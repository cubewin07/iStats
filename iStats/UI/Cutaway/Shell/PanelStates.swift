import SwiftUI
import iStatsCore

/// A card in the area below the tabs. Without a title it is only its content.
struct PanelCard<Content: View>: View {
    let destination: PanelDestination
    var title: String?
    var term: MetricTerm?
    var note: String?
    /// In place of the note, such as a legend.
    var trailing: AnyView?
    @ViewBuilder let content: Content

    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let colors = Cutaway.colors(for: destination)
        VStack(alignment: .leading, spacing: 4) {
            if let title {
                HStack(spacing: 4) {
                    Text(title).cutaway(Cutaway.Typography.cardTitle).foregroundStyle(colors.text).accessibilityAddTraits(.isHeader)
                    if let term { ExplainButton(term: term, color: colors.text) }
                    Spacer(minLength: 8)
                    if let trailing {
                        trailing
                    } else if let note {
                        Text(note).cutaway(Cutaway.Typography.small)
                            .foregroundStyle(contrast == .increased ? colors.text : colors.secondTextOnCard)
                    }
                }
                .lineLimit(1)
                .frame(minHeight: 22)
            }
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CardGround(destination: destination, radius: Cutaway.Radius.card))
    }
}

/// The filled and the quiet button of the frame.
struct PillButton: View {
    let title: String
    let fill: Color
    let text: Color
    var height: CGFloat = 28
    var inset: CGFloat = 15
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).cutaway(Cutaway.Typography.smallStrong).foregroundStyle(text).lineLimit(1).fixedSize()
                .padding(.horizontal, inset).frame(height: height)
                .background(Capsule(style: .circular).fill(fill))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Paused, or an alert that is going on.
struct StripView: View {
    let destination: PanelDestination
    let strip: PanelStrip
    let resume: () -> Void
    let act: (PanelStrip.Alert.Action) -> Void
    let hide: ([AlertKind]) -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let colors = Cutaway.colors(for: destination)
        Group {
            switch strip {
            case .paused(let text):
                HStack(spacing: 9) {
                    PartIcon.pause.view(.strip)
                    line(text)
                    PillButton(title: "Resume", fill: colors.button, text: colors.buttonText, action: resume)
                }
                .foregroundStyle(colors.text)
                .frame(maxHeight: .infinity)
                .padding(EdgeInsets(top: 0, leading: 15, bottom: 0, trailing: 7))
                .background(CardGround(destination: destination, radius: Cutaway.Radius.strip))
            case .weakCharger(let text):
                let tint = CutawayPalette.AlertStrip(weakChargerDark: colorScheme == .dark)
                HStack(spacing: 9) {
                    PartIcon.warn.view(.alert)
                    line(text)
                }
                .foregroundStyle(Color(tint.text))
                .frame(maxHeight: .infinity)
                .padding(.horizontal, 15)
                .background {
                    Capsule(style: .circular)
                        .fill(LinearGradient(colors: [Color(tint.from), Color(tint.to)], startPoint: .leading, endPoint: .trailing))
                        .overlay(Capsule(style: .circular).strokeBorder(Color(tint.ring), lineWidth: 1))
                }
            case .alert(let alert) where alert.isProblem:
                let tint = CutawayPalette.AlertStrip(dark: colorScheme == .dark)
                content(alert, icon: .warn, text: Color(tint.text), button: Color(tint.button), buttonText: Color(tint.buttonText))
                    .background {
                        Capsule(style: .circular)
                            .fill(LinearGradient(colors: [Color(tint.from), Color(tint.to)], startPoint: .leading, endPoint: .trailing))
                            .overlay(Capsule(style: .circular).strokeBorder(Color(tint.ring), lineWidth: 1))
                    }
            case .alert(let alert):
                content(alert, icon: .check, text: colors.text, button: colors.button, buttonText: colors.buttonText)
                    .background(CardGround(destination: destination, radius: Cutaway.Radius.strip))
            }
        }
        .frame(height: Cutaway.Size.strip)
        .padding(EdgeInsets(top: 6, leading: 14, bottom: 2, trailing: 14))
        .accessibilityElement(children: .contain)
    }

    private func line(_ text: String) -> some View {
        Text(text).cutaway(Cutaway.Typography.bodyMedium).lineLimit(2).lineSpacing(-1)
            .frame(maxWidth: .infinity, alignment: .leading).help(text)
    }

    private func content(_ alert: PanelStrip.Alert, icon: PartIcon, text: Color, button: Color, buttonText: Color) -> some View {
        HStack(spacing: 8) {
            icon.view(.alert)
            line(alert.text).accessibilityLabel((alert.isProblem ? "Alert: " : "") + alert.text)
            PillButton(title: "Hide", fill: .clear, text: text, inset: 9) { hide(alert.kinds) }
            if let action = alert.action {
                PillButton(title: Self.title(action), fill: button, text: buttonText, inset: 13) { act(action) }
            }
        }
        .foregroundStyle(text)
        .frame(maxHeight: .infinity)
        .padding(EdgeInsets(top: 0, leading: 15, bottom: 0, trailing: 7))
    }

    private static func title(_ action: PanelStrip.Alert.Action) -> String {
        switch action {
        case .show: return "Show"
        case .open(let quick): return quick.title
        }
    }
}

/// The empty shapes of a card until its first reading.
struct WaitingCard: View {
    let destination: PanelDestination
    let tab: PopoverTab

    var body: some View {
        // The card that is about to come, where a panel names it. Later panels add theirs.
        let card: (title: String, term: MetricTerm?)? = switch (destination, tab) {
        case (.category(.cpu), .overview): (CPUNow.title, .cpuUsage)
        case (.category(.memory), .overview): (MemoryNow.title, .memoryPressure)
        case (.category(.gpu), .overview): (GPUNow.title, nil)
        case (.category(.power), .overview): (BatteryCards.title, .appEnergy)
        case (.category(.power), .health): ("Health", .maxCapacity)
        case (.category(.thermal), .overview): (TemperatureNow.title, .thermalState)
        case (.category(.fan), .overview): (FansNow.title, nil)
        case (.category(.network), .overview): (NetworkNow.title, .latency)
        case (.category(.network), .detail): (NetworkConnectionCards.title, nil)
        case (.category(.disk), .overview): (DiskNow.title(.si), nil)
        case (.category(.disk), .health): (DriveHealthCards.title, .ssdWear)
        case (.category(.fan), .detail): (FanDetails.title, .fanRpmRange)
        default: nil
        }
        PanelCard(destination: destination, title: card?.title ?? "Waiting for the first reading", term: card?.term) {
            WaitingShapes(destination: destination)
        }
    }
}

/// A chart and four rows without anything in them.
struct WaitingShapes: View {
    let destination: PanelDestination

    var body: some View {
        let track = Cutaway.colors(for: destination).track
        VStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 14, style: .circular).fill(track).frame(height: 86).padding(.bottom, 13)
            ForEach([92, 118, 74, 104] as [CGFloat], id: \.self) { width in
                HStack(spacing: 9) {
                    RoundedRectangle(cornerRadius: 5, style: .circular).fill(track).frame(width: 20, height: 20)
                    Capsule().fill(track).frame(width: width, height: 12)
                    Spacer(minLength: 0)
                    Capsule().fill(track).frame(width: 38, height: 12)
                }
                .frame(height: 29)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Why there are no readings, and what helps.
struct EmptyStateCard: View {
    let destination: PanelDestination
    let state: PanelEmptyState
    /// False while paused before the first reading: "Resume" is in the strip already.
    let isUnavailable: Bool
    let openSettings: () -> Void
    let tryAgain: () -> Void
    let copyDiagnostics: () -> Void

    var body: some View {
        let colors = Cutaway.colors(for: destination)
        PanelCard(destination: destination, title: state.title) {
            Text(state.reason).cutaway(Cutaway.Typography.body).lineSpacing(3).foregroundStyle(colors.secondTextOnCard)
                .fixedSize(horizontal: false, vertical: true)
            if state.offersSettings {
                PillButton(title: "Open Settings…", fill: colors.button, text: colors.buttonText, height: 32, inset: 16, action: openSettings)
                    .padding(.top, 6)
            } else if isUnavailable {
                MissingReadingButtons(destination: destination, tryAgain: tryAgain, copyDiagnostics: copyDiagnostics).padding(.top, 6)
            }
        }
    }
}

/// What helps when macOS does not report a reading.
struct MissingReadingButtons: View {
    let destination: PanelDestination
    let tryAgain: () -> Void
    let copyDiagnostics: () -> Void

    @State private var didCopy = false

    var body: some View {
        let colors = Cutaway.colors(for: destination)
        HStack(spacing: 7) {
            button("Try Again", colors.button, colors.buttonText, tryAgain)
            button(didCopy ? "Copied" : "Copy Diagnostics", colors.track, colors.text) {
                copyDiagnostics()
                didCopy = true
            }
        }
    }

    private func button(_ title: String, _ fill: Color, _ text: Color, _ action: @escaping () -> Void) -> some View {
        PillButton(title: title, fill: fill, text: text, height: 32, inset: 16, action: action)
    }
}

extension MetricsCoordinator {
    /// Puts the report about missing readings on the clipboard.
    func copyDiagnostics() {
        let availability = categoryAvailability
        Task {
            let report = await Task.detached { DiagnosticsReport.current(availability: availability).render() }.value
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(report, forType: .string)
        }
    }
}
