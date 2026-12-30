import SwiftUI
import iStatsCore

private struct ExplainKey: EnvironmentKey {
    static let defaultValue: @MainActor @Sendable (MetricTerm) -> Void = { _ in }
}

extension EnvironmentValues {
    /// Shows the explanation of a term at the bottom of the panel. The frame supplies it.
    var explain: @MainActor @Sendable (MetricTerm) -> Void {
        get { self[ExplainKey.self] }
        set { self[ExplainKey.self] = newValue }
    }
}

/// The "i" beside a title.
struct ExplainButton: View {
    let term: MetricTerm
    let color: Color
    @Environment(\.explain) private var explain

    var body: some View {
        let title = MetricGlossary.entry(for: term).title
        Button { explain(term) } label: {
            Image(systemName: "info.circle").font(Cutaway.Typography.infoIcon.font).foregroundStyle(color).opacity(0.62)
                .frame(width: 18, height: 18).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("About \(title)")
        .accessibilityLabel("About \(title)")
    }
}

/// What a reading means, over the cards. Dark in both modes, so it stands out from them.
struct ExplanationCard: View {
    let entry: GlossaryEntry
    let close: () -> Void

    var body: some View {
        let white = Color(PaletteContrast.white)
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.title).cutaway(Cutaway.Typography.helpTitle).foregroundStyle(white).accessibilityAddTraits(.isHeader)
                Text(entry.summary).cutaway(Cutaway.Typography.body).lineSpacing(3).foregroundStyle(white)
                Text("Typical: \(entry.typical)").cutaway(Cutaway.Typography.body).lineSpacing(3)
                    .foregroundStyle(Color(CutawayPalette.explanationTypical))
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: close) {
                Image(systemName: "xmark").font(Cutaway.Typography.infoIcon.font).foregroundStyle(white)
                    .frame(width: 24, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Close  esc")
            .accessibilityLabel("Close")
        }
        .padding(EdgeInsets(top: 16, leading: 18, bottom: 16, trailing: 10))
        .background(
            RoundedRectangle(cornerRadius: Cutaway.Radius.explanation, style: .circular)
                .fill(Cutaway.color(light: CutawayPalette.explanation(dark: false), dark: CutawayPalette.explanation(dark: true))))
        .padding(.horizontal, 12)
        .padding(.bottom, 72)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}

/// Every explanation, with a search, and the keyboard shortcuts. Covers the panel.
struct PanelHelp: View {
    let destination: PanelDestination
    let enabled: Set<MetricCategory>
    let hasBattery: Bool
    let close: () -> Void

    @State private var query = ""
    @FocusState private var isSearching: Bool

    static let shortcuts: [(keys: String, action: String)] = [
        ("⌘1 – ⌘9", "Go to a panel"), ("← →", "Previous or next tab"), ("⌘C", "Copy the reading"), ("⌘P", "Pin"),
        ("⌘W", "Close"), ("⌘,", "Settings"), ("?", "This help"), ("esc", "Close"),
    ]

    /// This panel's own terms. A search looks through all of them.
    static func entries(_ query: String, for destination: PanelDestination, enabled: Set<MetricCategory>) -> [GlossaryEntry] {
        let isSearch = !query.allSatisfy(\.isWhitespace)
        return MetricGlossary.search(query, in: MetricGlossary.entries(for: isSearch ? .overview : destination, enabledCategories: enabled))
    }

    var body: some View {
        let colors = Cutaway.colors(for: destination)
        let entries = Self.entries(query, for: destination, enabled: enabled)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Help and Shortcuts").cutaway(Cutaway.Typography.panelTitle).accessibilityAddTraits(.isHeader)
                Spacer()
                PillButton(title: "Done", fill: colors.button, text: colors.buttonText, action: close)
            }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(Cutaway.Typography.infoIcon.font).accessibilityHidden(true)
                TextField("Search all explanations", text: $query)
                    .textFieldStyle(.plain).font(Cutaway.Typography.body.font).focused($isSearching)
                    .accessibilityLabel("Search all explanations")
            }
            .foregroundStyle(colors.controlText)
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(RoundedRectangle(cornerRadius: 9, style: .circular).fill(colors.controlFill))
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(entries) { entry in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(entry.title).cutaway(Cutaway.Typography.helpTitle)
                                Text(entry.category.identity.displayName(hasBattery: hasBattery)).cutaway(Cutaway.Typography.small)
                                    .foregroundStyle(colors.secondTextOnLight)
                            }
                            Text(entry.summary).cutaway(Cutaway.Typography.body).lineSpacing(3)
                            Text("Typical: \(entry.typical)").cutaway(Cutaway.Typography.body).lineSpacing(3)
                                .foregroundStyle(colors.secondTextOnLight)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .combine)
                    }
                    if entries.isEmpty {
                        Text("Nothing matches “\(query)”.").cutaway(Cutaway.Typography.body).foregroundStyle(colors.secondTextOnLight)
                    }
                    if query.isEmpty { shortcutList(colors) }
                }
                .padding(.bottom, 16)
            }
        }
        .foregroundStyle(colors.text)
        .padding(EdgeInsets(top: 16, leading: 20, bottom: 0, trailing: 20))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(colors.sheet)
        .onAppear { isSearching = true }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    private func shortcutList(_ colors: Cutaway.Colors) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Keyboard").cutaway(Cutaway.Typography.helpTitle).accessibilityAddTraits(.isHeader)
            ForEach(Self.shortcuts, id: \.keys) { shortcut in
                HStack(spacing: 0) {
                    Text(shortcut.keys).cutaway(Cutaway.Typography.bodyStrong).frame(width: 86, alignment: .leading)
                    Text(shortcut.action).cutaway(Cutaway.Typography.body).foregroundStyle(colors.secondTextOnLight)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
