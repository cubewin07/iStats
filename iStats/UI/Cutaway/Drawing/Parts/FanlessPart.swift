import SwiftUI
import iStatsCore

/// The Fans picture of a Mac without fans: the Mac itself with its heat and the name of the hottest part.
/// Measures are those of the board `A-Fans-None` (`part5.js`).
struct FanlessArt: PictureArt {
    let layout: FanlessLayout

    var id: String { "fanless-" + (layout.stage.showsDrawing ? layout.machine.id : "headline") }

    func drawBack(_ painter: Painter) {
        painter.light(of: FanArt.destination, height: Cutaway.Size.panelHeight)
        if layout.stage.showsDrawing { layout.machine.drawBehind(painter) }
    }

    var hasFront: Bool { layout.stage.showsDrawing }
    func drawFront(_ painter: Painter) {
        if layout.stage.showsDrawing { layout.machine.drawParts(painter) }
    }
}

struct FanlessLayout: Sendable {
    let stage: PictureStage
    let machine: MachineDrawing

    /// - Parameter mac: From `MachineLayout.of(family, hasBattery:)`. Its fans, if the picture has any, are left out.
    init(_ stage: PictureStage, of mac: MachineLayout) {
        self.stage = stage
        // 4 pt below the headline. The largest Mac on a board is 277 high; the iMac's stand is part of that.
        let height = mac.stand == nil ? mac.size.height : 273
        let scale = min(1, stage.scale, (stage.height - 120 - 27 * stage.scale) / height)
        let left = 210 - mac.size.width * scale / 2
        machine = MachineDrawing(mac, fanCount: 0, origin: CGPoint(x: left, y: 120), scale: scale)
    }

    /// The label on the hottest part. The board has it a little left of the middle.
    func tag(_ source: MetricSource, text: String) -> CGRect? {
        guard let part = machine.layout.part(source) else { return nil }
        let place = machine.rect(part.pane.frame), width = Cutaway.Typography.bodyStrong.width(of: text) + 26
        let x = min(406 - width, max(14, place.midX - 8 * machine.scale - width / 2))
        return CGRect(x: x.rounded(), y: (place.midY - 14).rounded(), width: width, height: 28)
    }
}

struct FanlessPicture: View {
    /// Nil until the first temperature. That this Mac has no fans is known without it.
    let reading: TemperatureReading?
    let mac: MachineLayout
    var unit = Units.TemperatureUnit.celsius
    var stage = PictureStage.full(FanArt.destination, hasFans: false)
    var cache: PictureCache = .shared

    private let colors = Cutaway.colors(for: FanArt.destination)
    private static let tagColor = Cutaway.color(light: CutawayPalette.Machine(dark: false).selectedText, dark: CutawayPalette.Machine(dark: true).selectedText)

    static let sentences = (first: "This Mac is always silent.", second: "Its case carries the heat away.")

    var body: some View {
        let reading = stage.showsReading ? reading : nil, layout = FanlessLayout(stage, of: mac), isPaused = stage.moment == .paused
        let tag = FanlessTag(reading, layout, unit: unit, isPaused: isPaused)
        LayeredPicture(art: FanlessArt(layout: layout), size: stage.size, ground: colors.base, cache: cache) {
            if stage.showsDrawing {
                HeatLayer(art: HeatArt(layout.machine, celsius: reading?.celsius ?? [:]), isPaused: isPaused)
                    .frame(width: stage.size.width, height: stage.size.height, alignment: .topLeading)
            }
        }
        // The label lies over the parts of the Mac, which are the front of the picture.
        .overlay(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                headline.accessibilitySortPriority(9)
                if stage.showsDrawing {
                    Color.clear.place(layout.machine.frame)
                        .allowsHitTesting(false)
                        .accessibilityElement()
                        .accessibilityAddTraits(.isImage)
                        .accessibilityLabel("Heat map of this Mac, \(mac.view)")
                        .accessibilityValue(tag?.spoken ?? "No temperature reading")
                        .accessibilitySortPriority(8)
                    if let tag {
                        PictureLiveLayer(reading: tag, area: tag.rect.insetBy(dx: -24, dy: -30), draw: FanlessTag.draw)
                            .place(tag.rect.insetBy(dx: -24, dy: -30)).accessibilityHidden(true)
                        Text(tag.text).cutaway(Cutaway.Typography.bodyStrong).foregroundStyle(Self.tagColor).lineLimit(1).fixedSize()
                            .place(tag.rect, alignment: .center).accessibilityHidden(true)
                    }
                }
            }
            .frame(width: stage.size.width, height: stage.size.height, alignment: .topLeading)
            .accessibilityElement(children: .contain)
        }
    }

    /// The words are true while iStats is paused, and without a temperature too.
    private var headline: some View {
        HStack(alignment: .bottom, spacing: 15) {
            // The board spreads the two words by 0.08 em.
            (Text("No").tracking(Cutaway.Typography.mainWords.tracking) + Text(" ").tracking(Cutaway.Typography.mainWords.size * 0.045)
                + Text("fans").tracking(Cutaway.Typography.mainWords.tracking))
                .font(Cutaway.Typography.mainWords.font).foregroundStyle(colors.text).fixedSize()
                .frame(height: 46)
                .padding(.leading, -2)
                .offset(y: 3)
            VStack(alignment: .leading, spacing: 0) {
                Text(Self.sentences.first).cutaway(Cutaway.Typography.bodyStrong).foregroundStyle(colors.text).frame(height: 19)
                Text(Self.sentences.second).cutaway(Cutaway.Typography.body).foregroundStyle(colors.secondTextOnLight).frame(height: 19)
            }
            .lineLimit(1)
            .padding(.bottom, 3)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("No fans. \(Self.sentences.first) \(Self.sentences.second)")
        .place(CGRect(x: 22, y: 48, width: 384, height: 60), alignment: .bottomLeading)
    }
}

/// The white label on the hottest part.
struct FanlessTag: Hashable {
    let rect: CGRect
    let text: String
    let spoken: String

    init?(_ reading: TemperatureReading?, _ layout: FanlessLayout, unit: Units.TemperatureUnit, isPaused: Bool) {
        guard let reading, let source = reading.hottest(on: layout.machine.layout), let part = reading.parts[source] else { return nil }
        text = "\(source.displayName) \(TemperatureReading.degrees(part.celsius, unit))"
        spoken = "\(isPaused ? "Last hottest" : "Hottest") part: \(source.displayName), \(TemperatureReading.spoken(part.celsius, unit))"
        guard let rect = layout.tag(source, text: text) else { return nil }
        self.rect = rect
    }

    @MainActor static func draw(_ tag: FanlessTag, with painter: Painter) {
        let finish = CutawayPalette.Machine(dark: painter.isDark)
        painter.raisedPane(tag.rect, radius: 14, fill: CutawayPalette.hottestTag(dark: painter.isDark), shadow: finish.selectedShadow)
    }
}

// MARK: - Gallery

#if DEBUG
extension GalleryPart {
    static let fanless: GalleryPart = {
        let full = PictureStage.full(FanArt.destination, hasFans: false), air = MachineLayout.of(.macBookAir, hasBattery: true)
        @MainActor func item(_ name: String, _ reading: TemperatureReading?, _ stage: PictureStage? = nil, mac: MachineLayout? = nil, unit: Units.TemperatureUnit = .celsius) -> GalleryCase {
            fanlessCase(name, reading, stage ?? full, mac ?? air, unit)
        }
        var headline = full
        headline.showsDrawing = false
        return GalleryPart(
            name: "fanless", destination: FanArt.destination, size: CGSize(width: full.size.width, height: full.height),
            cases: [
                item("board", .board(.macBookAir)), item("0", .all(20)), item("50", .all(62.5)), item("100", .all(105)),
                item("ssd", .sensors([("CPU Package", 41), ("GPU", 40), ("Memory", 39), ("SSD", 55), ("Battery", 30)])),
                item("battery", .sensors([("CPU Package", 31), ("GPU", 31), ("SSD", 30), ("Battery", 38)])),
                item("one", .sensors([("CPU Package", 58)])), item("fahrenheit", .board(.macBookAir), unit: .fahrenheit),
                item("unknown-mac", .all(48), mac: .of(.unknown, hasBattery: true)),
                item("missing", nil), item("paused", .board(.macBookAir), full.with(.paused)),
                item("headline", .board(.macBookAir), headline), item("low", .board(.macBookAir), full.low(0.5)),
            ])
    }()

    private static func fanlessCase(_ name: String, _ reading: TemperatureReading?, _ stage: PictureStage, _ mac: MachineLayout, _ unit: Units.TemperatureUnit) -> GalleryCase {
        let layout = FanlessLayout(stage, of: mac), art = FanlessArt(layout: layout), isPaused = stage.moment == .paused
        let heat = HeatArt(layout.machine, celsius: reading?.celsius ?? [:])
        let tag = stage.showsDrawing ? FanlessTag(reading, layout, unit: unit, isPaused: isPaused) : nil
        var texts: [GalleryText] = [
            .init(name: "no fans", rect: CGRect(x: 18, y: 62, width: 160, height: 52), color: \.text, isLarge: true),
            .init(name: "first sentence", rect: CGRect(x: 170, y: 66, width: 236, height: 19), color: \.text),
            .init(name: "second sentence", rect: CGRect(x: 170, y: 85, width: 236, height: 19), color: \.secondTextOnLight),
        ]
        if let tag { texts.append(.init(name: "hottest part", rect: tag.rect.insetBy(dx: 10, dy: 5), color: \.text) { CutawayPalette.Machine(dark: $0).selectedText }) }
        return GalleryCase(
            name: name, board: "A-Fans-None",
            picture: { AnyView(FanlessPicture(reading: reading, mac: mac, unit: unit, stage: stage, cache: $0).onPanelLight(stage, $0)) },
            ground: { painter in
                art.drawBack(painter)
                guard stage.showsDrawing else { return }
                painter.dimmed(if: isPaused) { heat.draw(painter) }
                art.drawFront(painter)
                if let tag { FanlessTag.draw(tag, with: painter) }
            },
            fixed: {
                art.drawBack($0)
                art.drawFront($0)
            },
            places: [heat.area] + (tag.map { [$0.rect.insetBy(dx: -24, dy: -30)] } ?? []), texts: texts)
    }
}
#endif
