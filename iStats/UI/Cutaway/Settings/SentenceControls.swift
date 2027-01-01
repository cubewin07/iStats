import SwiftUI
import iStatsCore

// The controls of the Settings window: sentences whose values are pills (`nset.js`). Each one is a real SwiftUI control
// inside, so the keyboard and VoiceOver work as everywhere on macOS (ADR 0011).

// MARK: - Colour

/// The colour of pills and switches: blue, or that of a category on its page. Set it once with `.settingsTint(_:)`.
struct SettingsTint: Equatable {
    var category: MetricCategory?

    private func color(_ role: KeyPath<CutawayPalette.SettingsTint, iStatsCore.RGBColor>) -> Color {
        Cutaway.color(
            light: CutawayPalette.SettingsTint(category, dark: false)[keyPath: role],
            dark: CutawayPalette.SettingsTint(category, dark: true)[keyPath: role])
    }
    var text: Color { color(\.text) }
    var pill: Color { color(\.pill) }
    var fill: Color { color(\.fill) }
}

private struct SettingsTintKey: EnvironmentKey { static let defaultValue = SettingsTint() }

extension EnvironmentValues {
    var settingsTint: SettingsTint {
        get { self[SettingsTintKey.self] }
        set { self[SettingsTintKey.self] = newValue }
    }
}

extension View {
    func settingsTint(_ category: MetricCategory?) -> some View { environment(\.settingsTint, SettingsTint(category: category)) }
}

/// The parts of the light every Settings page lies on.
let settingsColors = Cutaway.colors(for: .overview)

// MARK: - Card and row

/// A frosted card. It draws a line between its rows, but none above the first.
struct SettingsCard<Rows: View>: View {
    @ViewBuilder let rows: Rows

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { rows }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Every row draws the line above it. That of the first lies outside the card.
            .padding(.top, -1)
            .clipShape(WithoutTopLine())
            .padding(EdgeInsets(top: 4, leading: Cutaway.SettingsSize.cardInset, bottom: 4, trailing: Cutaway.SettingsSize.cardInset))
            .background(CardGround(destination: .overview, radius: Cutaway.Radius.settingsCard))
    }

    /// Leaves room at the sides for a focus ring and the light on a row that was searched for.
    private struct WithoutTopLine: Shape {
        func path(in rect: CGRect) -> Path { Path(CGRect(x: rect.minX - 22, y: rect.minY, width: rect.width + 44, height: rect.height + 4)) }
    }
}

/// One sentence with its values, and on the right the control that belongs to all of it.
///
///     SentenceRow(note: "Faster uses more energy.") {
///         SentenceText("Refresh every", isSpoken: false)
///         PillMenu("Refresh every", selection: $interval, options: …)
///     }
struct SentenceRow<Sentence: View, Control: View>: View {
    var note: String?
    var options: [SettingsSearchIndex.Option] = []
    @ViewBuilder let sentence: Sentence
    @ViewBuilder let control: Control

    init(
        note: String? = nil, options: [SettingsSearchIndex.Option] = [],
        @ViewBuilder sentence: () -> Sentence, @ViewBuilder control: () -> Control
    ) {
        self.note = note
        self.options = options
        self.sentence = sentence()
        self.control = control()
    }

    var body: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                SentenceFlow { sentence }
                if let note { SettingsNote(note) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            control
        }
        .padding(.vertical, 12)
        .padding(.bottom, note == nil ? 0 : 2)
        .background { OptionLight(options: options) }
        .padding(.top, 1)
        .overlay(alignment: .top) { Hairline(colors: settingsColors) }
        .accessibilityElement(children: .contain)
    }
}

extension SentenceRow where Control == EmptyView {
    init(note: String? = nil, options: [SettingsSearchIndex.Option] = [], @ViewBuilder sentence: () -> Sentence) {
        self.init(note: note, options: options, sentence: sentence) { EmptyView() }
    }
}

extension SentenceRow where Sentence == SentenceText, Control == PillToggle {
    /// A sentence that is on or off.
    init(_ text: String, note: String? = nil, option: SettingsSearchIndex.Option, isOn: Binding<Bool>) {
        self.init(note: note, options: [option]) { SentenceText(text, isSpoken: false) } control: { PillToggle(text, isOn: isOn) }
    }
}

extension SentenceRow where Sentence == SentenceText, Control == SettingsButton {
    /// A sentence with a button.
    init(_ text: String, note: String? = nil, option: SettingsSearchIndex.Option, button: String, spoken: String? = nil, action: @escaping () -> Void) {
        self.init(note: note, options: [option]) { SentenceText(text) } control: { SettingsButton(button, spoken: spoken, action: action) }
    }
}

/// The words between the pills.
struct SentenceText: View {
    let text: String
    /// False where the name of a control beside it says the same.
    let isSpoken: Bool

    init(_ text: String, isSpoken: Bool = true) {
        self.text = text
        self.isSpoken = isSpoken
    }

    var body: some View {
        Text(text).cutaway(Cutaway.Typography.sentence).foregroundStyle(settingsColors.text)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityHidden(!isSpoken)
    }
}

/// The quiet lines below a sentence.
struct SettingsNote: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).cutaway(Cutaway.Typography.body).lineSpacing(4).foregroundStyle(settingsColors.secondTextOnCard)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Words and pills one after another, on as many lines as they need.
struct SentenceFlow: Layout {
    static let gap = CGSize(width: 5, height: 4)
    var gap = Self.gap
    /// The least height of a line.
    var line = Cutaway.SettingsSize.pill

    struct Line: Equatable {
        var items: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = Cutaway.SettingsSize.pill
    }

    /// Never an empty line, also when one item is wider than the space.
    static func lines(_ sizes: [CGSize], width: CGFloat, gap: CGSize = Self.gap, line: CGFloat = Cutaway.SettingsSize.pill) -> [Line] {
        var lines = [Line]()
        for (index, size) in sizes.enumerated() {
            let start = lines.last.map { $0.width + gap.width } ?? 0
            if lines.isEmpty || start + size.width > width + 0.5 { lines.append(Line(height: line)) }
            let isFirst = lines[lines.count - 1].items.isEmpty
            lines[lines.count - 1].items.append(index)
            lines[lines.count - 1].width += (isFirst ? 0 : gap.width) + size.width
            lines[lines.count - 1].height = max(lines[lines.count - 1].height, size.height)
        }
        return lines
    }

    private func sizes(_ subviews: Subviews, _ width: CGFloat) -> [CGSize] {
        subviews.map { view in
            let own = view.sizeThatFits(.unspecified)
            return own.width <= width ? own : view.sizeThatFits(ProposedViewSize(width: width, height: nil))
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let width = proposal.width ?? .infinity, lines = Self.lines(sizes(subviews, width), width: width, gap: gap, line: line)
        let height = lines.map(\.height).reduce(0, +) + gap.height * CGFloat(max(0, lines.count - 1))
        return CGSize(width: lines.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        let sizes = sizes(subviews, bounds.width)
        var y = bounds.minY
        for line in Self.lines(sizes, width: bounds.width, gap: gap, line: line) {
            var x = bounds.minX
            for index in line.items {
                subviews[index].place(
                    at: CGPoint(x: x, y: y + (line.height - sizes[index].height) / 2), proposal: ProposedViewSize(sizes[index]))
                x += sizes[index].width + gap.width
            }
            y += line.height + gap.height
        }
    }
}

// MARK: - Pills

/// A value in a sentence that opens a menu. As wide as its widest value, so the sentence stands still when it changes.
struct PillMenu<Value: Hashable>: View {
    struct Option: Identifiable {
        let value: Value
        let title: String
        var id: Value { value }

        init(_ value: Value, _ title: String) {
            self.value = value
            self.title = title
        }
    }

    /// In the sentence itself, or smaller, beside the quiet words below it.
    enum Look { case sentence, quiet }

    /// What VoiceOver calls it.
    let label: String
    @Binding var selection: Value
    let options: [Option]
    var look = Look.sentence

    @Environment(\.settingsTint) private var tint
    @Environment(\.isEnabled) private var isEnabled

    init(_ label: String, selection: Binding<Value>, options: [Option], look: Look = .sentence) {
        self.label = label
        _selection = selection
        self.options = options
        self.look = look
    }

    private var title: String { options.first { $0.value == selection }?.title ?? "—" }
    private var style: Cutaway.Typography.Style { look == .sentence ? Cutaway.Typography.sentence : Cutaway.Typography.quietPill }

    var body: some View {
        Menu {
            Picker(label, selection: $selection) {
                ForEach(options) { Text($0.title).tag($0.value) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            ZStack(alignment: .leading) {
                ForEach(options) { Text($0.title).cutaway(style).hidden() }
                Text(title).cutaway(style)
            }
            .lineLimit(1)
            .padding(.leading, look == .sentence ? 12 : 11)
            .padding(.trailing, look == .sentence ? 30 : 29)
            .frame(height: look == .sentence ? Cutaway.SettingsSize.pill : Cutaway.SettingsSize.quietPill)
            .overlay(alignment: .trailing) { PartIcon.unfold.view(look == .sentence ? .pill : .quietPill).padding(.trailing, 9) }
            .foregroundStyle(look == .sentence ? tint.text : settingsColors.text)
            .modifier(PillGround(isQuiet: look == .quiet))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(label), \(title)")
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .steppedBack(!isEnabled)
        .padding(.horizontal, 2)
        .accessibilityLabel("\(label), \(title)")
    }
}

/// A number in a sentence, with a button to each side. While it has the keyboard, the arrow keys change it too.
/// VoiceOver sees one adjustable value.
struct PillStepper: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    /// Such as "90%". It must not get wider than at the ends of the range.
    let format: (Double) -> String

    @Environment(\.settingsTint) private var tint
    @Environment(\.isEnabled) private var isEnabled
    @FocusState private var isFocused: Bool

    init(_ label: String, value: Binding<Double>, in range: ClosedRange<Double>, step: Double = 1, format: @escaping (Double) -> String) {
        self.label = label
        _value = value
        self.range = range
        self.step = step
        self.format = format
    }

    /// The next value on the grid that starts at the lower end, so that 83 goes to 85 and not to 88.
    static func next(after value: Double, up: Bool, in range: ClosedRange<Double>, step: Double) -> Double {
        let place = (value - range.lowerBound) / step
        let next = up ? (place + 1e-6).rounded(.down) + 1 : (place - 1e-6).rounded(.up) - 1
        return min(range.upperBound, max(range.lowerBound, range.lowerBound + next * step))
    }

    private func change(up: Bool) {
        guard isEnabled else { return }
        value = Self.next(after: value, up: up, in: range, step: step)
    }

    var body: some View {
        HStack(spacing: 0) {
            button("−", up: false).disabled(value <= range.lowerBound)
            ZStack {
                Text(format(range.lowerBound)).cutaway(Cutaway.Typography.sentence).hidden()
                Text(format(range.upperBound)).cutaway(Cutaway.Typography.sentence).hidden()
                Text(format(value)).cutaway(Cutaway.Typography.sentence)
            }
            .monospacedDigit()
            .lineLimit(1)
            button("+", up: true).disabled(value >= range.upperBound)
        }
        .frame(height: Cutaway.SettingsSize.pill)
        .foregroundStyle(tint.text)
        .modifier(PillGround())
        .overlay { if isFocused { Capsule().inset(by: -3).stroke(tint.text, lineWidth: 2) } }
        .fixedSize()
        .focusable(isEnabled)
        .focused($isFocused)
        .modifier(WithoutFocusEffect())
        .onMoveCommand { direction in
            switch direction {
            case .up, .right: change(up: true)
            case .down, .left: change(up: false)
            @unknown default: break
            }
        }
        .steppedBack(!isEnabled)
        .padding(.horizontal, 2)
        .accessibilityRepresentation {
            Slider(value: $value, in: range) { Text(label) }
                .accessibilityValue(format(value))
                .accessibilityAdjustableAction { change(up: $0 == .increment) }
        }
    }

    @ViewBuilder
    private func button(_ sign: String, up: Bool) -> some View {
        let button = Button { change(up: up) } label: {
            Text(sign).cutaway(Cutaway.Typography.sentence).frame(width: 30, height: Cutaway.SettingsSize.pill).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        if #available(macOS 14, *) { button.buttonRepeatBehavior(.enabled) } else { button }
    }
}

/// The pill draws its own ring, in its own shape.
struct WithoutFocusEffect: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 14, *) { content.focusEffectDisabled() } else { content }
    }
}

private struct PillGround: ViewModifier {
    var isQuiet = false
    @Environment(\.settingsTint) private var tint
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .background(Capsule(style: .circular).fill(
                isQuiet ? Cutaway.color(light: CutawayPalette.quietPill(dark: false), dark: CutawayPalette.quietPill(dark: true)) : tint.pill))
            .background(Capsule(style: .circular).fill(isHovered ? tint.text.opacity(0.35) : .clear).padding(-1))
            .workingOutline(tint.text, works: isEnabled)
            .contentShape(Capsule())
            .onHover { isHovered = $0 }
    }
}

// MARK: - Switch

/// The switch at the end of a sentence. Its label is hidden: the sentence is there already.
struct PillToggle: View {
    let label: String
    @Binding var isOn: Bool

    init(_ label: String, isOn: Binding<Bool>) {
        self.label = label
        _isOn = isOn
    }

    var body: some View {
        Toggle(label, isOn: $isOn).toggleStyle(PillToggleStyle()).accessibilityLabel(label)
    }
}

struct PillToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View { Track(isOn: configuration.$isOn) }

    /// A button inside, because only a control takes the keyboard. VoiceOver is given a switch.
    private struct Track: View {
        @Binding var isOn: Bool
        @Environment(\.settingsTint) private var tint
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.accessibilityDifferentiateWithoutColor) private var showsSigns

        /// One that cannot be used is an empty outline: faded, knob and track would have nearly the same grey.
        @ViewBuilder
        private var track: some View {
            if isEnabled {
                Capsule(style: .circular)
                    .fill(isOn ? tint.fill : Cutaway.color(light: CutawayPalette.switchOff(dark: false), dark: CutawayPalette.switchOff(dark: true)))
            } else {
                Capsule(style: .circular).strokeBorder(settingsColors.secondTextOnCard.opacity(0.55), lineWidth: 1.5)
            }
        }

        var body: some View {
            Button { isOn.toggle() } label: {
                track
                    .frame(width: Cutaway.SettingsSize.toggle.width, height: Cutaway.SettingsSize.toggle.height)
                    .overlay {
                        if showsSigns {
                            Text(isOn ? "I" : "O").cutaway(Cutaway.Typography.smallStrong).foregroundStyle(Color(CutawayPalette.switchKnob))
                                .offset(x: isOn ? -9 : 9)
                        }
                    }
                    .overlay(alignment: isOn ? .trailing : .leading) {
                        if isEnabled {
                            Circle().fill(Color(CutawayPalette.switchKnob)).knobShadow().padding(2)
                        } else {
                            Circle().fill(settingsColors.secondTextOnCard.opacity(0.55)).padding(4)
                        }
                    }
                    .workingOutline(settingsColors.text, works: isEnabled)
                    .contentShape(Capsule())
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isOn)
            }
            .buttonStyle(.plain)
            .accessibilityRepresentation { Toggle("", isOn: $isOn).toggleStyle(.switch) }
        }
    }
}

// MARK: - Button

/// The round button of Settings: quiet at the end of a sentence, red where it takes something away.
struct SettingsButton: View {
    enum Look { case quiet, destructive, onUpdateCard, secondOnUpdateCard, onBanner }

    let title: String
    var spoken: String?
    var look = Look.quiet
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    init(_ title: String, spoken: String? = nil, look: Look = .quiet, action: @escaping () -> Void) {
        self.title = title
        self.spoken = spoken
        self.look = look
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title).cutaway(Cutaway.Typography.bodyStrong).lineLimit(1).fixedSize()
                .foregroundStyle(text)
                .padding(.horizontal, 17)
                .frame(height: Cutaway.SettingsSize.button)
                .background(Capsule(style: .circular).fill(ground))
                .workingOutline(text, works: isEnabled)
                .overlay { if isHovered, isEnabled { Capsule(style: .circular).fill(text.opacity(0.07)) } }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .steppedBack(!isEnabled)
        .accessibilityLabel(spoken ?? title)
    }

    private var ground: Color {
        switch look {
        case .quiet: return settingsColors.track
        case .destructive:
            return Cutaway.color(light: CutawayPalette.destructiveButton(dark: false), dark: CutawayPalette.destructiveButton(dark: true))
        case .onUpdateCard: return Color(PaletteContrast.white)
        case .secondOnUpdateCard: return Color(CutawayPalette.updateSecondButton)
        case .onBanner: return Cutaway.color(light: CutawayPalette.bannerButton(dark: false), dark: CutawayPalette.bannerButton(dark: true))
        }
    }

    private var text: Color {
        switch look {
        case .quiet: return settingsColors.text
        case .destructive:
            return Cutaway.color(light: CutawayPalette.destructiveText(dark: false), dark: CutawayPalette.destructiveText(dark: true))
        case .onUpdateCard: return Color(CutawayPalette.updateButtonText)
        case .secondOnUpdateCard: return Color(PaletteContrast.white)
        case .onBanner: return Cutaway.color(light: CutawayPalette.bannerButtonText(dark: false), dark: CutawayPalette.bannerButtonText(dark: true))
        }
    }
}

// MARK: - Page

/// The heading of a page.
struct PageTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).cutaway(Cutaway.Typography.pageTitle)
            .fixedSize(horizontal: false, vertical: true)
            // The line of the board is 48 pt high, that of the font 50.
            .padding(.vertical, -1)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A heading above a card.
struct GroupTitle: View {
    let text: String
    var top: CGFloat = 24
    /// On the right, such as "Kept until iStats quits".
    var remark: String?

    init(_ text: String, top: CGFloat = 24, remark: String? = nil) {
        self.text = text
        self.top = top
        self.remark = remark
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text).cutaway(Cutaway.Typography.groupTitle).foregroundStyle(settingsColors.text).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let remark { Text(remark).cutaway(Cutaway.Typography.body).foregroundStyle(settingsColors.secondTextOnLight) }
        }
        .frame(minHeight: 20)
        .padding(EdgeInsets(top: top, leading: 4, bottom: 10, trailing: 4))
    }
}

/// A page that scrolls, and that goes to the option somebody searched for.
struct SettingsPage<Content: View>: View {
    @ObservedObject var navigation: SettingsNavigationModel
    @ViewBuilder let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { page in ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) { content }
                    .foregroundStyle(settingsColors.text)
                    .padding(Cutaway.SettingsSize.page)
                    // As wide as the page and not as the scroll view leaves: a scroll bar that is always there takes its room
                    // from the margin, not from the cards.
                    .frame(width: min(Cutaway.SettingsSize.widestPage, page.size.width), alignment: .topLeading)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .environment(\.pointedOption, navigation.pointed)
            .onAppear { go(to: navigation.pointed, proxy, animated: false) }
            .onChange(of: navigation.pointed) { go(to: $0, proxy, animated: true) }
        } }
    }

    private func go(to pointed: SettingsNavigationModel.Pointed?, _ proxy: ScrollViewProxy, animated: Bool) {
        guard let pointed else { return }
        // On a page that has just appeared the rows have no place yet.
        DispatchQueue.main.async {
            withAnimation(animated && !reduceMotion ? .easeOut(duration: 0.22) : nil) { proxy.scrollTo(pointed.option, anchor: .center) }
        }
    }
}

private struct PointedOptionKey: EnvironmentKey { static let defaultValue: SettingsNavigationModel.Pointed? = nil }

extension EnvironmentValues {
    var pointedOption: SettingsNavigationModel.Pointed? {
        get { self[PointedOptionKey.self] }
        set { self[PointedOptionKey.self] = newValue }
    }
}

/// Lies behind a row and lights up for two seconds when its option was searched for. It is also where the page scrolls to.
struct OptionLight: View {
    let options: [SettingsSearchIndex.Option]
    var radius: CGFloat = 14
    @Environment(\.pointedOption) private var pointed
    @Environment(\.settingsTint) private var tint
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isLit = false

    var body: some View {
        ZStack {
            ForEach(options, id: \.self) { Color.clear.id($0) }
            RoundedRectangle(cornerRadius: radius, style: .circular).fill(tint.pill)
                .padding(EdgeInsets(top: 4, leading: -12, bottom: 4, trailing: -12))
                .opacity(isLit ? 1 : 0)
        }
        .accessibilityHidden(true)
        .task(id: pointed) {
            guard let pointed, options.contains(pointed.option) else {
                isLit = false
                return
            }
            isLit = true
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.4)) { isLit = false }
        }
    }
}
