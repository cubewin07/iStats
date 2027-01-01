import SwiftUI
import iStatsCore

/// The Temperature picture: the Mac you own with its heat, a name and a temperature on each part, and the scale.
/// Measures are those of the boards `A-Temperature`, `-Air`, `-Mini`, `-Studio` and `-iMac`.
struct TemperatureArt: PictureArt {
    static let destination = PanelDestination.category(.thermal)

    let layout: TemperatureLayout

    /// On other tabs the headline and the scale lie where the Mac was, so that is another picture.
    var id: String { "thermal-" + (layout.stage.showsDrawing ? layout.machine.id : "headline") }

    func drawBack(_ painter: Painter) {
        painter.light(of: Self.destination, height: Cutaway.Size.panelHeight)
        if layout.stage.showsDrawing { layout.machine.drawBehind(painter) }
        let scale = layout.scale, bar = Painter.rounded(scale, 4)
        painter.fill(
            bar, CutawayPalette.heatScale(dark: painter.isDark),
            from: CGPoint(x: scale.minX, y: 0), to: CGPoint(x: scale.maxX, y: 0))
        painter.ring(bar, inside: Painter.rounded(scale.insetBy(dx: 0.5, dy: 0.5), 3.5), color: CutawayPalette.heatScaleEdge)
    }

    /// The parts of the Mac lie over its heat.
    var hasFront: Bool { layout.stage.showsDrawing }
    func drawFront(_ painter: Painter) {
        if layout.stage.showsDrawing { layout.machine.drawParts(painter) }
    }
}

/// Where everything lies.
struct TemperatureLayout: Sendable {
    let stage: PictureStage
    let machine: MachineDrawing
    /// On a low screen the Mac is smaller as a whole, never squeezed, and its readings stand in a list beside it.
    let isList: Bool
    private let list: CGRect

    /// - Parameter fanCount: The fans this Mac has. Nil if that is not known: then all fans of the picture are drawn.
    init(_ stage: PictureStage, of mac: MachineLayout, fanCount: Int? = nil) {
        self.stage = stage
        // "Memory 111°" and the mini's "Storage" need at least 95% of their width.
        isList = stage.scale < 0.95
        // The case and the stand of the iMac are up to 277 high on the board.
        guard isList else {
            machine = MachineDrawing(
                mac, fanCount: fanCount,
                origin: CGPoint(x: stage.scale == 1 ? mac.origin.x : 210 - mac.size.width * stage.scale / 2, y: mac.origin.y), scale: stage.scale)
            list = .zero
            return
        }
        let room = 277 * stage.scale, gap: CGFloat = 18
        let scale = min(stage.scale, 236 / mac.size.width)
        let width = mac.size.width * scale, listWidth = min(180, 376 - gap - width)
        let left = (210 - (width + gap + listWidth) / 2).rounded()
        let height = (mac.stand == nil ? mac.size.height : 273) * scale
        machine = MachineDrawing(mac, fanCount: fanCount, origin: CGPoint(x: left, y: (46 + (room - height) / 2).rounded()), scale: scale)
        list = CGRect(x: (left + width + gap).rounded(), y: 46, width: listWidth, height: room)
    }

    private var mac: MachineLayout { machine.layout }

    /// From the place of the headline on other tabs to its place below the drawing.
    var drop: CGFloat { stage.showsDrawing ? stage.height - stage.headline : 0 }
    var scale: CGRect { CGRect(x: 22, y: 120 + drop, width: 376, height: 8) }
    var scaleLabels: CGFloat { 135 + drop }

    /// The pane that a part's name and temperature lie on, or on a low screen its place on the Mac.
    func tag(_ part: MachineLayout.Part, words: TagWords) -> TagPane {
        guard part.source == .battery else { return TagPane(frame: machine.rect(part.pane.frame), radius: part.pane.radius * machine.scale) }
        let place = machine.rect(part.pane.frame)
        if isList {
            let height = min(26 * machine.scale, place.height)
            return TagPane(frame: CGRect(x: place.midX - 50 * machine.scale, y: place.minY + 14 * machine.scale, width: 100 * machine.scale, height: height), radius: height / 2)
        }
        let width = words.batteryWidth
        return TagPane(
            frame: CGRect(x: (place.midX - width / 2).rounded(), y: place.minY + 14 * machine.scale, width: width, height: 26), radius: 13)
    }

    /// Where a click selects a part: all battery cells, not only their name.
    func button(_ part: MachineLayout.Part) -> CGRect { machine.rect(part.pane.frame) }

    /// The readings beside a small Mac.
    func row(_ index: Int) -> TagPane {
        let count = CGFloat(max(1, mac.parts.count)), step = min(34, list.height / count), height = min(28, step - 3)
        let top = list.midY - step * count / 2 + (step - height) / 2
        return TagPane(frame: CGRect(x: list.minX, y: (top + CGFloat(index) * step).rounded(), width: list.width, height: height.rounded(.down)), radius: height / 2)
    }

    /// The centre of the marker. The scale runs from 20 to 105 °C, and what lies beyond stays at its end.
    func marker(celsius: Double, end: Double = range.upperBound) -> CGPoint {
        CGPoint(x: (scale.minX + Self.share(celsius, end: end) * scale.width).rounded(), y: scale.midY)
    }

    static let range = 20.0...105.0
    /// - Parameter end: Of the scale, see `TemperatureReading.scaleEnd`.
    static func share(_ celsius: Double, end: Double = range.upperBound) -> Double {
        min(1, max(0, (celsius - range.lowerBound) / (end - range.lowerBound)))
    }

    /// The centres of "warm" and "hot" below the scale, at their temperatures. Labels that would touch are moved apart.
    func limitCenters(warm: Double, hot: Double, widths: (start: CGFloat, warm: CGFloat, hot: CGFloat), end: Double = range.upperBound) -> (warm: CGFloat, hot: CGFloat) {
        let gap: CGFloat = 8
        var first = scale.minX + Self.share(warm, end: end) * scale.width, second = scale.minX + Self.share(hot, end: end) * scale.width
        let missing = (widths.warm + widths.hot) / 2 + gap - (second - first)
        if missing > 0 {
            first -= missing / 2
            second += missing / 2
        }
        let least = scale.minX + widths.start + gap + widths.warm / 2
        if first < least {
            second = max(second, least + (widths.warm + widths.hot) / 2 + gap)
            first = least
        }
        let most = scale.maxX - widths.hot / 2
        if second > most {
            first = min(first, most - (widths.warm + widths.hot) / 2 - gap)
            second = most
        }
        return (first, second)
    }
}

/// A pane in the coordinates of the picture.
struct TagPane: Sendable {
    let frame: CGRect
    let radius: CGFloat
}

/// The text on one part and the type that fits.
struct TagWords {
    let name: String
    /// Nil without a sensor or a reading.
    let number: String?

    static let smallNumber = Cutaway.Typography.partNumberSmall

    var batteryWidth: CGFloat {
        let name = Cutaway.Typography.partName.width(of: name)
        // 14 pt at each side on the board, less what rounding up both texts adds.
        return (26 + name + (number.map { 7 + Cutaway.Typography.batteryNumber.width(of: $0) } ?? 0)).rounded()
    }

    /// 24 pt, or 21 in a narrow part, on the boards. "136°" needs a smaller size there.
    static func number(_ text: String, width: CGFloat) -> Cutaway.Typography.Style {
        let styles = Cutaway.Typography.partNumbers.dropFirst(width < 56 ? 1 : 0)
        return styles.first { $0.width(of: text) <= width - 12 } ?? styles[styles.endIndex - 1]
    }
}

// MARK: - Reading

/// What the picture shows. Two equal readings draw nothing.
struct TemperatureReading: Equatable, Sendable {
    struct Part: Equatable, Sendable {
        /// Of its hottest sensor, whose name follows.
        let celsius: Double
        let sensor: String
        let sensorCount: Int
        /// The lowest and highest in the time that `period` names.
        var range: ClosedRange<Double>?
        /// Where this part counts as warm and as hot (`StatusThresholds.temperature`).
        var limits: Limits
    }

    struct Limits: Equatable, Sendable {
        let warm: Double
        let hot: Double

        /// The first whole degree at which the part gets each warning. Read from the rules, so they cannot differ.
        init(for source: MetricSource) {
            func first(_ level: StatusLevel) -> Double {
                let degrees = Int(TemperatureLayout.range.lowerBound)...Int(TemperatureLayout.range.upperBound)
                return Double(degrees.first { StatusThresholds.temperature(celsius: Double($0), source: source) >= level } ?? degrees.upperBound)
            }
            warm = first(.warning)
            hot = first(.critical)
        }
    }

    let parts: [MetricSource: Part]
    let sensorCount: Int
    /// The hottest sensor of all. It may belong to none of the parts.
    let peak: Part?
    /// The time of the ranges: "today", or "since 09:12" if iStats has not been reading since midnight.
    var period = "today"

    /// - Parameter ranges: The lowest and highest reading of each part today.
    init(_ sample: ThermalSample, ranges: [MetricSource: ClosedRange<Double>] = [:], period: String = "today") {
        self.period = period
        let sensors = sample.sensors.filter { $0.celsius.isFinite }
        func part(_ sensors: [SensorReading], _ source: MetricSource) -> Part? {
            sensors.max { $0.celsius < $1.celsius }.map {
                Part(celsius: $0.celsius, sensor: $0.name, sensorCount: sensors.count, range: ranges[source], limits: Limits(for: source))
            }
        }
        var parts: [MetricSource: Part] = [:]
        for source in MetricSource.allCases where source != .peak {
            parts[source] = part(sensors.filter { ThermalSensorClassifier.classify($0) == source }, source)
        }
        self.parts = parts
        sensorCount = sensors.count
        peak = part(sensors, .peak)
    }

    var celsius: [MetricSource: Double] { parts.mapValues(\.celsius) }

    /// The hottest part that this Mac shows.
    func hottest(on mac: MachineLayout) -> MetricSource? {
        mac.parts.map(\.source).filter { parts[$0] != nil }.max { (parts[$0]?.celsius ?? 0) < (parts[$1]?.celsius ?? 0) }
    }

    /// The part to show: the chosen one if it has a reading, else the hottest. Nil if a sensor outside all parts is
    /// hotter still: then that sensor is on show, as in the bottom bar.
    func shown(_ selected: MetricSource?, on mac: MachineLayout) -> MetricSource? {
        if let selected, parts[selected] != nil, mac.part(selected) != nil { return selected }
        guard let hottest = hottest(on: mac) else { return nil }
        if selected == nil, let peak, peak.celsius > (parts[hottest]?.celsius ?? 0) { return nil }
        return hottest
    }

    /// Without a part, the hottest sensor.
    func part(_ source: MetricSource?) -> Part? { source.map { parts[$0] } ?? peak }

    /// Where the scale ends for what is on show: at 105 °C, or at the next ten above a hot spot, so that neither the
    /// reading nor its range lies outside.
    func scaleEnd(for source: MetricSource?) -> Double {
        let part = part(source), highest = max(part?.celsius ?? 0, part?.range?.upperBound ?? 0), usual = TemperatureLayout.range.upperBound
        return highest <= usual ? usual : (highest / 10).rounded(.up) * 10
    }

    // MARK: Words

    static func degrees(_ celsius: Double, _ unit: Units.TemperatureUnit) -> String {
        "\(Int((unit == .fahrenheit ? Units.celsiusToFahrenheit(celsius) : celsius).rounded()))°"
    }

    static func spoken(_ celsius: Double, _ unit: Units.TemperatureUnit) -> String {
        degrees(celsius, unit).dropLast() + (unit == .fahrenheit ? " degrees Fahrenheit" : " degrees Celsius")
    }

    static func count(_ sensors: Int) -> String { sensors == 1 ? "1 sensor" : "\(sensors) sensors" }

    /// "CPU, hottest of 20 sensors". Another part says how many sensors it has.
    func sentence(for source: MetricSource?) -> String {
        guard let part = part(source) else { return "No temperature sensors" }
        // None of the parts beside it is as hot, so it must say where this is.
        guard let source else {
            return ThermalSensorClassifier.isHotSpot(SensorReading(name: part.sensor, celsius: part.celsius))
                ? "Hot spot on the chip" : "Hottest of \(Self.count(sensorCount))"
        }
        return part.celsius >= (peak?.celsius ?? 0) && sensorCount > 1
            ? "\(source.displayName), hottest of \(Self.count(sensorCount))" : "\(source.displayName), \(Self.count(part.sensorCount))"
    }

    /// "Performance cluster 1" for "CPU Performance Cluster 1", and "GPU cluster 2" for "GPU Cluster 2", as on the boards.
    static func sensorName(_ name: String) -> String {
        let isCores = ["CPU Performance", "CPU Efficiency"].contains { name.hasPrefix($0) }
        return PanelSentences.sentenceCased(isCores ? String(name.dropFirst(4)) : name)
    }

    /// "Performance cluster 1. 47° to 71° today.", and shorter ones for a long sensor name.
    func details(for source: MetricSource?, _ unit: Units.TemperatureUnit) -> [String] {
        guard let part = part(source) else { return ["This Mac does not report any."] }
        // "GPU, 1 sensor" needs no second "GPU".
        let sensor = part.sensor == source?.displayName ? nil : "\(Self.sensorName(part.sensor))."
        guard let range = part.range else { return [sensor].compactMap { $0 } }
        let day = "\(Self.degrees(range.lowerBound, unit)) to \(Self.degrees(range.upperBound, unit)) \(period)."
        return [sensor.map { "\($0) \(day)" }, day].compactMap { $0 }
    }
}

// MARK: - Live layer

/// The panes under the names, with the selected one raised.
struct TemperatureTags: Hashable {
    struct Tag: Hashable {
        let rect: CGRect
        let radius: CGFloat
        let isSelected: Bool
    }

    let tags: [Tag]
    static let area = CGRect(x: 0, y: 24, width: 420, height: 322)

    func draw(with painter: Painter) {
        let finish = CutawayPalette.Machine(dark: painter.isDark)
        for tag in tags where !tag.isSelected {
            painter.pane(tag.rect, radius: tag.radius, fill: finish.tag, edge: finish.tagEdge)
        }
        for tag in tags where tag.isSelected {
            painter.raisedPane(tag.rect, radius: tag.radius, fill: finish.selectedTag, shadow: finish.selectedShadow)
        }
    }
}

/// The marker on the scale.
struct TemperatureMarker: Hashable {
    let center: CGPoint
    let isPaused: Bool

    /// The whole scale, with room for the shadow.
    static func area(_ layout: TemperatureLayout) -> CGRect { layout.scale.insetBy(dx: -20, dy: -18) }

    func draw(with painter: Painter) {
        painter.dimmed(if: isPaused) { painter.marker(at: center, radius: 8) }
    }
}

// MARK: - Picture

struct TemperaturePicture: View {
    /// Nil until the first reading.
    let reading: TemperatureReading?
    /// From `MachineLayout.of(family, hasBattery:)`.
    let mac: MachineLayout
    /// As About This Mac says it. A Mac Pro is drawn as a Mac Studio but keeps its name.
    var macName: String?
    /// The fans this Mac has, if known.
    var fanCount: Int?
    var unit = Units.TemperatureUnit.celsius
    var stage = PictureStage.full(TemperatureArt.destination)
    /// Nil follows the hottest part.
    @Binding var selected: MetricSource?
    var cache: PictureCache = .shared

    private static let finish = (light: CutawayPalette.Machine(dark: false), dark: CutawayPalette.Machine(dark: true))
    private static let textColor = Cutaway.color(light: finish.light.text, dark: finish.dark.text)
    private static let labelColor = Cutaway.color(light: finish.light.label, dark: finish.dark.label)
    private static let selectedTextColor = Cutaway.color(light: finish.light.selectedText, dark: finish.dark.selectedText)

    @State private var keys = PartKeys.Focus()

    private let colors = Cutaway.colors(for: TemperatureArt.destination)
    private var layout: TemperatureLayout { TemperatureLayout(stage, of: mac, fanCount: fanCount) }

    /// Nothing while waiting or without access, whatever was read before.
    private var shown: TemperatureReading? { stage.showsReading ? reading : nil }

    var body: some View {
        let layout = layout, content = TemperatureContent(reading: shown, selected: selected, unit: unit, layout: layout)
        LayeredPicture(art: TemperatureArt(layout: layout), size: stage.size, ground: colors.base, cache: cache) {
            if stage.showsDrawing {
                HeatLayer(art: HeatArt(layout.machine, celsius: shown?.celsius ?? [:]), isPaused: stage.moment == .paused)
                    .frame(width: stage.size.width, height: stage.size.height, alignment: .topLeading)
            }
        }
        // Names lie over the parts of the Mac, which are the front of the picture.
        .overlay(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                headline(content)
                if stage.showsDrawing { drawing(content) }
                scale(content)
            }
            .frame(width: stage.size.width, height: stage.size.height, alignment: .topLeading)
            // In reading order; by itself SwiftUI may start at the bottom.
            .accessibilityElement(children: .contain)
        }
    }

    private func headline(_ content: TemperatureContent) -> some View {
        let source = content.source, part = content.reading?.part(source)
        return PictureHeadline(
            stage: stage, number: part.map { TemperatureReading.degrees($0.celsius, unit) }, unit: "",
            sentence: content.reading?.sentence(for: source),
            spokenValue: part.map { "\(source?.displayName ?? "Temperature"), \(TemperatureReading.spoken($0.celsius, unit))" },
            details: content.reading?.details(for: source, unit), style: .compact)
            .offset(y: layout.drop)
            .accessibilitySortPriority(20)
    }

    // MARK: The Mac

    private var name: String {
        if let macName { return "your \(macName)" }
        switch mac.family {
        case .macBookPro: return "your MacBook Pro"
        case .macBookAir: return "your MacBook Air"
        case .macMini: return "your Mac mini"
        case .macStudio: return "your Mac Studio"
        case .iMac: return "your iMac"
        case .macPro, .unknown: return "your Mac"
        }
    }

    @ViewBuilder
    private func drawing(_ content: TemperatureContent) -> some View {
        let layout = content.layout
        Color.clear.place(layout.machine.frame)
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityAddTraits(.isImage)
            .accessibilityLabel("Heat map of \(name), \(mac.view)")
            .accessibilitySortPriority(19)
        PictureLiveLayer(reading: TemperatureTags(tags: content.tags), area: TemperatureTags.area) { $0.draw(with: $1) }
            .place(TemperatureTags.area).accessibilityHidden(true)
        if !layout.isList {
            if let caption = mac.caption {
                Text(caption).cutaway(Cutaway.Typography.machineCaption).foregroundStyle(colors.secondTextOnLight)
                    .place(CGRect(x: 100, y: 24, width: 220, height: 14), alignment: .center).accessibilityHidden(true)
            }
            ForEach(mac.labels, id: \.text) { label(content.place(of: $0), $0.text) }
        }
        PartKeys(places: content.keyPlaces, selected: content.source, focus: keys) { selected = $0 }
            .frame(width: stage.size.width, height: stage.size.height)
        ForEach(Array(content.items.enumerated()), id: \.element.source) { index, item in
            Button { select(item) } label: {
                words(item)
                    .place(item.pane.frame.offsetBy(dx: -item.button.minX, dy: -item.button.minY))
                    .frame(width: item.button.width, height: item.button.height, alignment: .topLeading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .place(item.button)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.spoken)
            .accessibilityAddTraits(item.isSelected ? [.isButton, .isSelected] : item.words.number == nil ? [] : .isButton)
            .accessibilityAction { if item.words.number != nil { selected = item.source } }
            .accessibilitySortPriority(Double(18 - index))
            if layout.isList {
                // The place on the small Mac is a second way for the mouse only.
                Button { select(item) } label: {
                    Color.clear.contentShape(Rectangle())
                }
                .buttonStyle(.plain).focusable(false).place(item.place).accessibilityHidden(true)
            }
        }
    }

    /// With the mouse. The arrow keys go on from there.
    private func select(_ item: TemperatureContent.Item) {
        guard item.words.number != nil else { return }
        selected = item.source
        keys.take()
    }

    private func label(_ rect: CGRect, _ text: String) -> some View {
        VStack(spacing: 0) {
            ForEach(text.split(separator: " "), id: \.self) { word in
                Text(word).cutaway(Cutaway.Typography.machineLabel).foregroundStyle(Self.labelColor).fixedSize().frame(height: 12)
            }
        }
        .place(rect, alignment: .top)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(text), no sensor")
        .accessibilitySortPriority(10)
    }

    @ViewBuilder
    private func words(_ item: TemperatureContent.Item) -> some View {
        let color = item.isSelected ? Self.selectedTextColor : Self.textColor
        let number = Text(item.words.number ?? "").cutaway(item.numberStyle).foregroundColor(color)
        let name = Text(item.words.name).cutaway(item.nameStyle).foregroundColor(color)
        Group {
            switch item.shape {
            case .tall:
                VStack(alignment: .leading, spacing: 0) {
                    name.frame(height: 15).padding(.leading, item.nameShift)
                    Spacer(minLength: 0)
                    number.fixedSize().frame(height: item.numberStyle.size * 1.1)
                }
                .padding(EdgeInsets(top: 8, leading: 9, bottom: 7, trailing: 0))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            case .two:
                VStack(alignment: .leading, spacing: 0) {
                    name.frame(height: 15)
                    if item.words.number != nil { number.frame(height: 15) }
                }
                .padding(.leading, 11)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            case .line:
                HStack(spacing: 0) {
                    name
                    Spacer(minLength: 0)
                    number
                }
                .padding(.horizontal, item.inset)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .battery:
                HStack(spacing: 7) {
                    name
                    if item.words.number != nil { number }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .lineLimit(1)
    }

    // MARK: Scale

    @ViewBuilder
    private func scale(_ content: TemperatureContent) -> some View {
        let layout = content.layout, area = TemperatureMarker.area(layout)
        if let marker = content.marker(isPaused: stage.moment == .paused) {
            PictureLiveLayer(reading: marker, area: area) { $0.draw(with: $1) }.place(area).accessibilityHidden(true)
        }
        let labels = content.scaleLabels
        ZStack(alignment: .topLeading) {
            ForEach(labels, id: \.text) { label in
                Text(label.text).cutaway(Cutaway.Typography.small).foregroundStyle(colors.secondTextOnLight).fixedSize().place(label.rect)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(content.spokenLimits)
        .accessibilitySortPriority(1)
    }
}

/// After a click on a part, or with the Tab key, the arrow keys go from part to part, as from core to core in the CPU
/// picture.
struct PartKeys: NSViewRepresentable {
    struct Place: Equatable {
        let source: MetricSource
        let frame: CGRect
        let radius: CGFloat
    }

    enum Direction { case left, right, up, down }

    @MainActor
    final class Focus {
        fileprivate weak var view: KeyView?
        /// The selected part shows where the keys go, so there is no second ring around it.
        func take() {
            guard let view, view.window?.firstResponder !== view else { return }
            view.focusRingType = .none
            view.window?.makeFirstResponder(view)
        }
    }

    /// The parts with a reading.
    let places: [Place]
    let selected: MetricSource?
    let focus: Focus
    let select: (MetricSource) -> Void

    /// The nearest part on that side, preferring one straight ahead. From no part to the first one.
    static func next(_ places: [Place], from selected: MetricSource?, toward direction: Direction) -> MetricSource? {
        guard let from = places.first(where: { $0.source == selected })?.frame else { return places.first?.source }
        func distance(_ frame: CGRect) -> CGFloat? {
            let isLevel = direction == .left || direction == .right
            let ahead: CGFloat = switch direction {
            case .left: from.minX - frame.maxX
            case .right: frame.minX - from.maxX
            case .up: from.minY - frame.maxY
            case .down: frame.minY - from.maxY
            }
            guard ahead >= -1 else { return nil }
            let aside = isLevel ? max(0, max(frame.minY - from.maxY, from.minY - frame.maxY)) : max(0, max(frame.minX - from.maxX, from.minX - frame.maxX))
            return ahead + 3 * aside + abs(isLevel ? frame.midY - from.midY : frame.midX - from.midX) / 100
        }
        return places.compactMap { place in distance(place.frame).map { (place.source, $0) } }.min { $0.1 < $1.1 }?.0
    }

    func makeNSView(context: Context) -> KeyView { KeyView() }
    func updateNSView(_ view: KeyView, context: Context) {
        focus.view = view
        view.keys = self
        view.noteFocusRingMaskChanged()
    }

    final class KeyView: NSView {
        var keys: PartKeys?

        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { keys?.places.isEmpty == false }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        // VoiceOver has the parts themselves.
        override func isAccessibilityElement() -> Bool { false }

        override func keyDown(with event: NSEvent) {
            let direction: Direction
            switch event.specialKey {
            case .leftArrow: direction = .left
            case .rightArrow: direction = .right
            case .upArrow: direction = .up
            case .downArrow: direction = .down
            default: return super.keyDown(with: event)
            }
            guard let keys, event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return super.keyDown(with: event) }
            // At the edge the key does nothing, so that it never changes the tab by surprise.
            if let next = PartKeys.next(keys.places, from: keys.selected, toward: direction) { keys.select(next) }
        }

        override func resignFirstResponder() -> Bool {
            focusRingType = .default
            return super.resignFirstResponder()
        }

        private var place: Place? { keys?.places.first { $0.source == keys?.selected } }
        override var focusRingMaskBounds: NSRect { place?.frame ?? .zero }
        override func drawFocusRingMask() {
            guard let place else { return }
            NSBezierPath(roundedRect: place.frame, xRadius: place.radius, yRadius: place.radius).fill()
        }
    }
}

/// Texts and places for one reading. The picture and the gallery both use it.
struct TemperatureContent {
    enum Shape { case tall, two, line, battery }

    struct Item {
        let source: MetricSource
        let words: TagWords
        let spoken: String
        let isSelected: Bool
        let shape: Shape
        /// Under the words.
        let pane: TagPane
        let button: CGRect
        /// On the Mac itself.
        let place: CGRect
        let nameStyle: Cutaway.Typography.Style
        let numberStyle: Cutaway.Typography.Style
        /// "Storage" in the mini's narrow part starts further left, and in the middle on a slightly smaller Mac.
        let nameShift: CGFloat
        /// At both ends of a line. Three digits need the room.
        let inset: CGFloat
    }

    let reading: TemperatureReading?
    let unit: Units.TemperatureUnit
    let layout: TemperatureLayout
    /// The part whose reading the headline shows.
    let source: MetricSource?
    let items: [Item]
    let tags: [TemperatureTags.Tag]

    init(reading: TemperatureReading?, selected: MetricSource?, unit: Units.TemperatureUnit, layout: TemperatureLayout) {
        let mac = layout.machine.layout, source = reading?.shown(selected, on: mac)
        self.reading = reading
        self.unit = unit
        self.layout = layout
        self.source = source
        var tags: [TemperatureTags.Tag] = []
        items = mac.parts.enumerated().map { index, part in
            typealias Style = Cutaway.Typography
            let celsius = reading?.parts[part.source]?.celsius, name = part.source.displayName
            let words = TagWords(name: name, number: celsius.map { TemperatureReading.degrees($0, unit) })
            let onMac = layout.tag(part, words: words), pane = layout.isList ? layout.row(index) : onMac
            let size = part.pane.frame.size, isSelected = part.source == source
            let shape: Shape = layout.isList ? .line : part.source == .battery ? .battery : size.height > 50 ? .tall : size.height >= 40 ? .two : .line
            let isNarrow = shape == .tall && size.width < 56 && name.count > 4
            let nameStyle = isNarrow ? Style.partNameNarrow : shape == .line && !layout.isList ? Style.partNameSmall : Style.partName
            let numberStyle: Style.Style = switch shape {
            case .tall: TagWords.number(words.number ?? "", width: pane.frame.width)
            case .battery: Style.batteryNumber
            case .two, .line: Style.partNumberSmall
            }
            let free = pane.frame.width - nameStyle.width(of: name) - numberStyle.width(of: words.number ?? "")
            tags.append(.init(rect: onMac.frame, radius: onMac.radius, isSelected: isSelected))
            if layout.isList { tags.append(.init(rect: pane.frame, radius: pane.radius, isSelected: isSelected)) }
            return Item(
                source: part.source, words: words,
                spoken: celsius.map { "\(name), \(TemperatureReading.spoken($0, unit))" } ?? "\(name), no reading",
                isSelected: isSelected, shape: shape, pane: pane, button: layout.isList ? pane.frame : layout.button(part), place: layout.button(part),
                nameStyle: nameStyle, numberStyle: numberStyle, nameShift: isNarrow ? min(6, (pane.frame.width - nameStyle.width(of: name)) / 2) - 9 : 0, inset: max(5, min(layout.isList ? 12 : 10, (free - 4) / 2)))
        }
        self.tags = tags
    }

    /// The panes that the arrow keys go to.
    var keyPlaces: [PartKeys.Place] {
        items.filter { $0.words.number != nil }.map { .init(source: $0.source, frame: $0.pane.frame, radius: $0.pane.radius) }
    }

    /// Two lines of 12 pt, the first with its baseline 6 pt above the centre.
    func place(of label: MachineLayout.Label) -> CGRect {
        let center = layout.machine.rect(CGRect(origin: label.center, size: .zero)).origin
        return CGRect(x: center.x - 35, y: center.y - 16, width: 70, height: 24)
    }

    func marker(isPaused: Bool) -> TemperatureMarker? {
        reading?.part(source).map { TemperatureMarker(center: layout.marker(celsius: $0.celsius, end: end), isPaused: isPaused) }
    }

    private var end: Double { reading?.scaleEnd(for: source) ?? TemperatureLayout.range.upperBound }
    private var limits: TemperatureReading.Limits { reading?.part(source)?.limits ?? .init(for: source ?? .peak) }

    var scaleLabels: [(text: String, rect: CGRect)] {
        let style = Cutaway.Typography.small
        let start = TemperatureReading.degrees(TemperatureLayout.range.lowerBound, unit)
        if isHotSpot {
            let end = TemperatureReading.degrees(end, unit), width = style.width(of: end)
            return [
                (start, CGRect(x: layout.scale.minX, y: layout.scaleLabels, width: style.width(of: start), height: 16)),
                (end, CGRect(x: layout.scale.maxX - width, y: layout.scaleLabels, width: width, height: 16)),
            ]
        }
        let warm = TemperatureReading.degrees(limits.warm, unit) + " warm", hot = TemperatureReading.degrees(limits.hot, unit) + " hot"
        let widths = (start: style.width(of: start), warm: style.width(of: warm), hot: style.width(of: hot))
        let centers = layout.limitCenters(warm: limits.warm, hot: limits.hot, widths: widths, end: end)
        func rect(_ x: CGFloat, _ width: CGFloat) -> CGRect { CGRect(x: x, y: layout.scaleLabels, width: width, height: 16) }
        return [
            (start, rect(layout.scale.minX, widths.start)), (warm, rect(centers.warm - widths.warm / 2, widths.warm)),
            (hot, rect(centers.hot - widths.hot / 2, widths.hot)),
        ]
    }

    /// The limits are those of a part. A hot spot on the chip passes them on an ordinary day (`ThermalSensorClassifier`).
    private var isHotSpot: Bool {
        source == nil && reading?.peak.map { ThermalSensorClassifier.isHotSpot(SensorReading(name: $0.sensor, celsius: $0.celsius)) } == true
    }

    var spokenLimits: String {
        isHotSpot ? "A hot spot on the chip. It may go higher than the limits of a part." :
        "\(source.map { "\($0.displayName) is" } ?? "It is") warm from \(TemperatureReading.spoken(limits.warm, unit)) and hot from \(TemperatureReading.spoken(limits.hot, unit))"
    }
}

// MARK: - Gallery

#if DEBUG
extension TemperatureReading {
    /// The readings of the boards. All of them are invented.
    static func board(_ family: MachineFamily) -> TemperatureReading {
        typealias Row = (source: MetricSource, name: String, celsius: Double, count: Int, sensor: String, low: Double, high: Double)
        let rows: [Row] = switch family {
        case .macBookAir: [
            (.cpu, "CPU", 52, 6, "Performance cluster", 38, 74), (.gpu, "GPU", 47, 3, "GPU cluster 1", 36, 63), (.memory, "Memory", 42, 1, "Memory package", 34, 52),
            (.ssd, "SSD", 38, 2, "SSD controller", 31, 45), (.battery, "Battery", 31, 2, "Battery cell 1", 27, 34)]
        case .macMini: [
            (.cpu, "CPU", 46, 7, "Performance cluster 1", 36, 62), (.gpu, "GPU", 41, 3, "GPU cluster 1", 34, 52), (.memory, "Memory", 39, 1, "Memory package", 33, 44),
            (.ssd, "SSD", 37, 2, "SSD controller", 32, 42)]
        case .macStudio: [
            (.cpu, "CPU", 52, 12, "Performance cluster 2", 40, 66), (.gpu, "GPU", 57, 8, "GPU cluster 3", 38, 68), (.memory, "Memory", 47, 4, "Memory package 1", 36, 52),
            (.ssd, "SSD", 40, 2, "SSD controller", 34, 45)]
        case .iMac: [
            (.cpu, "CPU", 49, 6, "Performance cluster", 37, 68), (.gpu, "GPU", 45, 3, "GPU cluster 1", 35, 59), (.memory, "Memory", 41, 1, "Memory package", 33, 49),
            (.ssd, "SSD", 38, 2, "SSD controller", 31, 44)]
        default: [
            (.cpu, "CPU", 58, 9, "Performance cluster 1", 47, 71), (.gpu, "GPU", 51, 4, "GPU cluster 2", 42, 63), (.memory, "Memory", 44, 2, "Memory package", 39, 50),
            (.ssd, "SSD", 41, 2, "SSD controller", 36, 46), (.battery, "Battery", 30, 3, "Battery cell 2", 28, 33)]
        }
        return TemperatureReading(parts: rows.map { row in
            (row.source, Part(celsius: row.celsius, sensor: row.sensor, sensorCount: row.count, range: row.low...row.high, limits: Limits(for: row.source)))
        })
    }

    private init(parts: [(MetricSource, Part)]) {
        self.parts = Dictionary(uniqueKeysWithValues: parts)
        sensorCount = parts.reduce(0) { $0 + $1.1.sensorCount }
        peak = parts.map(\.1).max { $0.celsius < $1.celsius }
    }

    static func sensors(_ celsius: [(String, Double)]) -> TemperatureReading {
        TemperatureReading(ThermalSample(sensors: celsius.map { SensorReading(name: $0.0, celsius: $0.1) }))
    }

    static func all(_ celsius: Double) -> TemperatureReading {
        sensors([("CPU Package", celsius), ("GPU", celsius), ("Memory", celsius), ("SSD", celsius), ("Battery", celsius)])
    }
}

extension GalleryPart {
    static let temperature: GalleryPart = {
        let full = PictureStage.full(TemperatureArt.destination)
        let hot = TemperatureReading.sensors([("CPU Hot Spot", 104), ("GPU", 96), ("Memory", 78), ("SSD", 71), ("Battery", 44)])
        let cold = TemperatureReading.sensors([("CPU Package", 12), ("GPU", 11), ("Memory", 9), ("SSD", 8), ("Battery", 6)])
        let mild = TemperatureReading.sensors([("CPU Package", 49), ("GPU", 44), ("Memory", 41), ("SSD", 36), ("Battery", 29)])
        let few = TemperatureReading.sensors([("CPU Package", 63), ("Battery", 34)])
        let laptop = MachineFamily.macBookPro
        var headline = full
        headline.showsDrawing = false
        return GalleryPart(
            name: "temperature", destination: TemperatureArt.destination, size: CGSize(width: full.size.width, height: full.height),
            cases: [
                temperatureCase("board", .board(laptop), laptop, full),
                temperatureCase("air", .board(.macBookAir), .macBookAir, full, board: "-Air"),
                temperatureCase("mini", .board(.macMini), .macMini, full, board: "-Mini"),
                temperatureCase("studio", .board(.macStudio), .macStudio, full, board: "-Studio"),
                temperatureCase("imac", .board(.iMac), .iMac, full, board: "-iMac"),
                temperatureCase("0", .all(20), laptop, full), temperatureCase("50", .all(62.5), laptop, full), temperatureCase("100", .all(105), laptop, full),
                temperatureCase("cold", cold, laptop, full), temperatureCase("hot", hot, laptop, full),
                temperatureCase("hot-air", hot, .macBookAir, full, board: "-Air"), temperatureCase("hot-mini", hot, .macMini, full, board: "-Mini"),
                temperatureCase("hot-studio", hot, .macStudio, full, board: "-Studio"), temperatureCase("hot-imac", hot, .iMac, full, board: "-iMac"),
                temperatureCase("few", few, laptop, full), temperatureCase("one", .sensors([("GPU", 48)]), .macMini, full, board: "-Mini"),
                temperatureCase("unnamed", .sensors([("Peak System", 55), ("Ambient", 31)]), laptop, full),
                temperatureCase("none", .sensors([]), laptop, full),
                temperatureCase("one-fan", .board(laptop), laptop, full, fans: 1), temperatureCase("one-fan-imac", .board(.iMac), .iMac, full, fans: 1, board: "-iMac"),
                temperatureCase("unknown-battery", mild, .unknown, full), temperatureCase("unknown-desktop", mild, .unknown, full, hasBattery: false, board: "-Mini"),
                temperatureCase("mac-pro", mild, .macPro, full, board: "-Studio"),
                temperatureCase("selected", .board(laptop), laptop, full, selected: .battery),
                temperatureCase("selected-narrow", .board(.macMini), .macMini, full, selected: .ssd, board: "-Mini"),
                temperatureCase("fahrenheit", .board(laptop), laptop, full, unit: .fahrenheit),
                temperatureCase("fahrenheit-mini", hot, .macMini, full, unit: .fahrenheit, board: "-Mini"),
                temperatureCase("missing", nil, laptop, full.with(.missing("No temperature reading. macOS is not reporting it right now."))),
                temperatureCase("first", nil, laptop, full.with(.first)), temperatureCase("paused", .board(laptop), laptop, full.with(.paused)),
                temperatureCase("headline", .board(laptop), laptop, headline),
                temperatureCase("low", .board(laptop), laptop, full.low(0.5)), temperatureCase("low-mini", hot, .macMini, full.low(0.5), board: "-Mini"),
                temperatureCase("low-imac", .board(.iMac), .iMac, full.low(0.5), board: "-iMac"),
                temperatureCase("low-80", .board(laptop), laptop, full.low(0.8)),
                temperatureCase("low-96", .board(laptop), laptop, full.low(0.96), unit: .fahrenheit),
                temperatureCase("low-96-mini", .board(.macMini), .macMini, full.low(0.96), unit: .fahrenheit, board: "-Mini"),
            ])
    }()

    private static func temperatureCase(
        _ name: String, _ reading: TemperatureReading?, _ family: MachineFamily, _ stage: PictureStage, hasBattery: Bool = true, fans: Int? = nil,
        selected: MetricSource? = nil, unit: Units.TemperatureUnit = .celsius, board: String = ""
    ) -> GalleryCase {
        let mac = MachineLayout.of(family, hasBattery: hasBattery), layout = TemperatureLayout(stage, of: mac, fanCount: fans)
        let art = TemperatureArt(layout: layout), shown = stage.showsReading ? reading : nil, isPaused = stage.moment == .paused
        let content = TemperatureContent(reading: shown, selected: selected, unit: unit, layout: layout)
        let heat = HeatArt(layout.machine, celsius: shown?.celsius ?? [:]), marker = content.marker(isPaused: isPaused)
        var places = [TemperatureMarker.area(layout)]
        if stage.showsDrawing { places += [heat.area] + content.tags.map { $0.rect.insetBy(dx: -22, dy: -22) } }
        return GalleryCase(
            name: name, board: "A-Temperature" + board,
            picture: { cache in
                AnyView(TemperaturePicture(
                    reading: reading, mac: mac, macName: family == .macPro ? "Mac Pro" : nil, fanCount: fans, unit: unit, stage: stage,
                    selected: .constant(selected), cache: cache).onPanelLight(stage, cache))
            },
            ground: { painter in
                art.drawBack(painter)
                if stage.showsDrawing {
                    painter.dimmed(if: isPaused) { heat.draw(painter) }
                    art.drawFront(painter)
                    TemperatureTags(tags: content.tags).draw(with: painter)
                }
                marker?.draw(with: painter)
            },
            fixed: {
                art.drawBack($0)
                art.drawFront($0)
            },
            places: places, texts: temperatureTexts(content, hasReading: shown?.peak != nil && !isPaused))
    }

    private static func temperatureTexts(_ content: TemperatureContent, hasReading: Bool) -> [GalleryText] {
        let layout = content.layout
        var texts = GalleryText.headline(hasReading: hasReading).map {
            GalleryText(name: $0.name, rect: $0.rect.offsetBy(dx: 0, dy: layout.drop - ($0.isLarge ? 0 : 1)), color: $0.color, isLarge: $0.isLarge)
        }
        texts += content.scaleLabels.map { GalleryText(name: $0.text, rect: $0.rect.insetBy(dx: -1, dy: 0), color: \.secondTextOnLight) }
        guard layout.stage.showsDrawing else { return texts }
        for item in content.items {
            let inner = item.shape == .line || item.shape == .battery ? item.pane.frame.insetBy(dx: 4, dy: 3) : item.pane.frame.insetBy(dx: 5, dy: 3)
            texts.append(GalleryText(name: "\(item.words.name) and its number", rect: inner, color: \.text) { isDark in
                let finish = CutawayPalette.Machine(dark: isDark)
                return item.isSelected ? finish.selectedText : finish.text
            })
        }
        guard !layout.isList else { return texts }
        if layout.machine.layout.caption != nil {
            texts.append(GalleryText(name: "caption", rect: CGRect(x: 140, y: 24, width: 140, height: 14), color: \.secondTextOnLight))
        }
        texts += layout.machine.layout.labels.map { label in
            // As wide as its longer word.
            let width = label.text.split(separator: " ").map { Cutaway.Typography.machineLabel.width(of: String($0)) }.max() ?? 0
            let place = content.place(of: label)
            return GalleryText(name: label.text, rect: place.insetBy(dx: (place.width - width) / 2, dy: 0), color: \.text) { CutawayPalette.Machine(dark: $0).label }
        }
        return texts
    }
}
#endif
