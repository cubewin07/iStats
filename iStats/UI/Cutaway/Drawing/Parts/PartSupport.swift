import SwiftUI
import iStatsCore

// Shared by the parts: the live layer, the headline and fixed places.

/// A reading drawn into one small image that a Core Animation layer shows (measured in 10.2, see `CoreMinutes`).
/// Equal readings draw nothing.
struct PictureLiveLayer<Reading: Hashable>: NSViewRepresentable {
    let reading: Reading
    /// The part of the picture that the image covers.
    let area: CGRect
    /// Draws with the picture's own coordinates.
    let draw: @MainActor (Reading, Painter) -> Void

    func makeNSView(context: Context) -> PictureLiveView { PictureLiveView() }

    func updateNSView(_ view: PictureLiveView, context: Context) {
        let isDark = context.environment.colorScheme == .dark
        view.show(.init(reading: AnyHashable(reading), isDark: isDark, scale: context.environment.displayScale), size: area.size) { painter in
            painter.context.translateBy(x: -area.minX, y: -area.minY)
            draw(reading, painter)
        }
    }

}

final class PictureLiveView: NSView {
    struct Shown: Equatable {
        let reading: AnyHashable
        let isDark: Bool
        let scale: CGFloat
    }

    private var shown: Shown?
    /// How often this layer changed. Tests watch it.
    private(set) var changeCount = 0

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ next: Shown, size: CGSize, draw: (Painter) -> Void) {
        guard next != shown else { return }
        shown = next
        changeCount += 1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.contentsScale = next.scale
        layer?.contents = Painter.image(size: size, scale: next.scale, isDark: next.isDark, isOpaque: false, draw: draw)
        CATransaction.commit()
    }
}

/// The large number with one or two sentences beside it. The first sentence is the loud line.
struct PictureHeadline: View {
    nonisolated static let frame = CGRect(x: 22, y: 48, width: 378, height: 60)

    let title: String
    /// Nil without a reading.
    let number: String?
    let unit: String
    let text: String
    let destination: PanelDestination

    var body: some View {
        let colors = Cutaway.colors(for: destination), lines = ChipPicture.lines(text)
        HStack(alignment: .bottom, spacing: 15) {
            HStack(alignment: .firstTextBaseline, spacing: unit.count > 1 ? 6 : 2) {
                if let number {
                    Text(number).pictured(Cutaway.Typography.mainNumber).foregroundStyle(colors.text)
                    Text(unit).pictured(unit.count > 1 ? Cutaway.Typography.mainUnit : Cutaway.Typography.mainUnitSymbol)
                        .foregroundStyle(colors.secondTextOnLight)
                } else {
                    Text("—").pictured(Cutaway.Typography.mainNumber).fontWeight(.regular).foregroundStyle(colors.secondTextOnLight)
                }
            }
            .fixedSize()
            .frame(height: 62)
            .padding(.leading, -2)
            .offset(y: 6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(title), \(number.map { "\($0) \(unit == "%" ? "percent" : unit)" } ?? "no reading")")
            // Better one whole sentence on two lines than two that are cut off.
            ViewThatFits(in: .horizontal) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(lines.first).pictured(Cutaway.Typography.bodyStrong).foregroundStyle(colors.text).frame(height: 19)
                    if let second = lines.second {
                        Text(second).pictured(Cutaway.Typography.body).foregroundStyle(colors.secondTextOnLight).frame(height: 19)
                    }
                }
                .lineLimit(1)
                Text(lines.first).pictured(Cutaway.Typography.bodyStrong).foregroundStyle(colors.text)
                    .lineLimit(2).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.bottom, 3)
        }
        .accessibilityElement(children: .contain)
        .pictured(Self.frame, alignment: .bottomLeading)
    }
}

extension View {
    /// At a fixed place, counted from the top left like the boards.
    func pictured(_ rect: CGRect, alignment: Alignment = .topLeading) -> some View {
        frame(width: rect.width, height: rect.height, alignment: alignment).offset(x: rect.minX, y: rect.minY)
    }
}

extension Text {
    func pictured(_ style: Cutaway.Typography.Style) -> Text { font(style.font).tracking(style.tracking) }
}

// MARK: - Gallery

#if DEBUG
extension PictureLiveView: CountedLiveLayer {}

extension GalleryText {
    /// The number and the sentences of `PictureHeadline`. The sentences begin where the number ends, so both are
    /// measured over the whole line.
    static func headline(hasReading: Bool) -> [GalleryText] {
        let frame = PictureHeadline.frame
        let sentences = CGRect(x: frame.minX + 60, y: 66, width: frame.width - 60, height: 19)
        return [
            .init(name: "number", rect: CGRect(x: frame.minX - 2, y: 56, width: 190, height: 58), color: hasReading ? \.text : \.secondTextOnLight, isLarge: true),
            .init(name: "first sentence", rect: sentences, color: \.text),
            .init(name: "second sentence", rect: sentences.offsetBy(dx: 0, dy: 19), color: \.secondTextOnLight),
        ]
    }
}
#endif
