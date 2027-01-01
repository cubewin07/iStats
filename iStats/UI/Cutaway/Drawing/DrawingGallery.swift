#if DEBUG
import AppKit
import SwiftUI
import iStatsCore

/// Every part beside its approved board (debug builds only). The boards are read from the project folder, so they
/// never become part of the app.
///
/// Comparisons as files: `ISTATS_GALLERY_DIR=<folder> swift test --filter testWritesTheGallery`, for some parts only
/// with `ISTATS_GALLERY_PARTS=memory,gpu`. As a window: `ISTATS_GALLERY_WINDOW=1 swift test --filter testShowsTheGallery`.
@MainActor
struct GalleryPart: Identifiable {
    /// A new part needs one line here. It supplies its cases in its own file, inside `#if DEBUG`.
    static let all: [GalleryPart] = [
        .chip,
        .memory,
        .gpu,
        .battery,
        .network,
        .disk,
        .temperature,
        .fans,
        .fanCards,
        .fanless,
        .power,
        .overview,
        .settingsMap,
    ]

    /// Used in file names, such as "memory".
    let name: String
    let destination: PanelDestination
    /// Of the picture without its bleed. Board and picture are cut to it, counted from the upper left corner.
    let size: CGSize
    /// Where the picture lies on the board, if not in its upper left corner.
    var boardOrigin = CGPoint.zero
    /// The board's own reading, 0, 50 and 100%, and a missing one.
    let cases: [GalleryCase]

    nonisolated var id: String { name }
}

/// A part with one reading.
@MainActor
struct GalleryCase: Identifiable {
    /// "board", "0", "50", "100" and "missing"; others are welcome, such as "paused" or "low" for a low screen.
    let name: String
    /// The light board, such as "A-Memory". The dark one is found by its name.
    let board: String
    /// All cases of a part must give the same kind of view, so that the tests can change the reading of one picture.
    let picture: (PictureCache) -> AnyView
    /// Everything below the text: the back, the live layer and the front. The contrast is measured on it.
    var ground: ((Painter) -> Void)?
    /// The same without the live layer: the back and the front.
    var fixed: ((Painter) -> Void)?
    /// Where the reading may draw, such as the cells. The tests fail if the live layer reaches further.
    var places: [CGRect] = []
    /// All text of the picture. Text that is not listed here fails the test.
    var texts: [GalleryText] = []

    nonisolated var id: String { name }
}

/// Where a text may lie, and its colour.
struct GalleryText {
    let name: String
    let rect: CGRect
    let color: KeyPath<CutawayPalette.Skin, iStatsCore.RGBColor>
    /// Large numbers need 3 to 1, other text 4.5 to 1.
    var isLarge = false
    /// For text that does not take its colour from the skin. The argument is dark mode.
    var ownColor: ((Bool) -> iStatsCore.RGBColor)?
}

/// A live layer that counts how often it was drawn. Tests watch it.
@MainActor
protocol CountedLiveLayer: NSView {
    var changeCount: Int { get }
}

// MARK: - Drawing off screen

@MainActor
enum DrawingGallery {
    struct Problem: LocalizedError {
        let errorDescription: String?
    }

    static let boardFolder: URL = {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() } // iStats/UI/Cutaway/Drawing/DrawingGallery.swift
        return root.appendingPathComponent("docs/phases/phase-10-cutaway/reference/boards")
    }()

    /// Reports the scale of the display it stands for, so that layers and text are as sharp as they would be there.
    private final class Stage: NSWindow {
        var scale: CGFloat = 1
        override var backingScaleFactor: CGFloat { scale }
    }

    /// A window far outside every screen.
    static func window(_ view: some View, size: CGSize, isDark: Bool, scale: CGFloat) -> NSWindow {
        let window = Stage(
            contentRect: NSRect(origin: CGPoint(x: -20_000, y: -20_000), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.scale = scale
        window.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        window.contentView = NSHostingView(rootView: view
            .frame(width: size.width, height: size.height, alignment: .topLeading).clipped()
            .environment(\.colorScheme, isDark ? .dark : .light).environment(\.displayScale, scale)
            // As on the boards, whatever this Mac is set to: GitHub's computers reduce transparency. A view can still ask for it.
            .environment(\._accessibilityReduceTransparency, false))
        window.orderFrontRegardless()
        return window
    }

    static func views<V>(_ type: V.Type, in view: NSView?) -> [V] {
        guard let view else { return [] }
        return ((view as? V).map { [$0] } ?? []) + view.subviews.flatMap { views(type, in: $0) }
    }

    /// The picture as it looks in the panel.
    static func image(of item: GalleryCase, size: CGSize, isDark: Bool, scale: CGFloat) async throws -> CGImage {
        let window = window(item.picture(PictureCache()), size: size, isDark: isDark, scale: scale)
        defer {
            window.contentView = nil
            window.close()
        }
        try await waitForPicture(in: window)
        return try image(of: window, scale: scale)
    }

    /// Until the fixed layers are there and the text has been laid out.
    static func waitForPicture(in window: NSWindow) async throws {
        let end = Date().addingTimeInterval(10)
        while views(KeptImageView.self, in: window.contentView).isEmpty {
            guard Date() < end else { throw Problem(errorDescription: "The picture was not drawn within 10 seconds") }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        try await Task.sleep(nanoseconds: 150_000_000)
        // The heat is calculated in the background.
        while views(HeatImageView.self, in: window.contentView).contains(where: \.isWaiting) {
            guard Date() < end else { throw Problem(errorDescription: "The heat was not drawn within 10 seconds") }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    static func image(of window: NSWindow, scale: CGFloat) throws -> CGImage {
        guard let view = window.contentView, let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * scale), pixelsHigh: Int(view.bounds.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )?.retagging(with: .sRGB) else { throw Problem(errorDescription: "No room for the picture") }
        bitmap.size = view.bounds.size
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let image = bitmap.cgImage else { throw Problem(errorDescription: "The picture could not be read") }
        return image
    }

    /// A part of a board, usually the upper left. They were saved at 2x.
    static func board(_ name: String, at origin: CGPoint = .zero, size: CGSize, isDark: Bool) throws -> CGImage {
        let file = boardFolder.appendingPathComponent(name + (isDark ? "-Dark" : "") + ".jpg")
        guard let board = NSImage(contentsOf: file)?.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let part = board.cropping(to: CGRect(x: origin.x * 2, y: origin.y * 2, width: size.width * 2, height: size.height * 2)) else {
            throw Problem(errorDescription: "No board at \(file.path)")
        }
        return part
    }

    /// The board on the left, the picture on the right.
    static func comparison(_ item: GalleryCase, of part: GalleryPart, isDark: Bool, scale: CGFloat) async throws -> CGImage {
        let board = try board(item.board, at: part.boardOrigin, size: part.size, isDark: isDark)
        let picture = try await image(of: item, size: part.size, isDark: isDark, scale: scale)
        let gap: CGFloat = 10
        let size = CGSize(width: part.size.width * 2 + gap, height: part.size.height)
        guard let both = Painter.image(size: size, scale: scale, isDark: isDark, isOpaque: true, draw: { painter in
            painter.context.setFillColor(CGColor(gray: 0.5, alpha: 1))
            painter.context.fill(CGRect(origin: .zero, size: size))
            painter.context.interpolationQuality = .high
            // Images are drawn from the bottom up.
            painter.context.translateBy(x: 0, y: size.height)
            painter.context.scaleBy(x: 1, y: -1)
            painter.context.draw(board, in: CGRect(origin: .zero, size: part.size))
            painter.context.draw(picture, in: CGRect(origin: CGPoint(x: part.size.width + gap, y: 0), size: part.size))
        }) else { throw Problem(errorDescription: "The comparison could not be drawn") }
        return both
    }

    /// Writes files such as `memory-50-dark@2x.png` and returns their names.
    @discardableResult
    static func write(_ parts: [GalleryPart] = GalleryPart.all, to folder: URL) async throws -> [String] {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var names: [String] = []
        for part in parts {
            for item in part.cases {
                for isDark in [false, true] {
                    for scale in [1, 2] as [CGFloat] {
                        let image = try await comparison(item, of: part, isDark: isDark, scale: scale)
                        let name = "\(part.name)-\(item.name)-\(isDark ? "dark" : "light")@\(Int(scale))x.png"
                        guard let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
                            throw Problem(errorDescription: "\(name) could not be written")
                        }
                        try data.write(to: folder.appendingPathComponent(name))
                        names.append(name)
                    }
                }
            }
        }
        return names
    }
}

// MARK: - Window

/// One comparison at a time, pixel by pixel: a picture at 2x is twice as large on a 1x display.
struct DrawingGalleryView: View {
    @State private var partName = GalleryPart.all.first?.name ?? ""
    @State private var caseName = "board"
    @State private var isDark = false
    @State private var scale: CGFloat = 2
    @State private var image: CGImage?
    @State private var problem: String?
    @Environment(\.displayScale) private var displayScale

    private var part: GalleryPart? { GalleryPart.all.first { $0.name == partName } }
    private var item: GalleryCase? { part?.cases.first { $0.name == caseName } ?? part?.cases.first }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Part", selection: $partName) { ForEach(GalleryPart.all) { Text($0.name).tag($0.name) } }
                Picker("Reading", selection: $caseName) { ForEach(part?.cases ?? []) { Text($0.name).tag($0.name) } }
                Picker("Mode", selection: $isDark) { Text("Light").tag(false); Text("Dark").tag(true) }
                Picker("Scale", selection: $scale) { Text("1x").tag(CGFloat(1)); Text("2x").tag(CGFloat(2)) }
            }
            .padding(10)
            ScrollView([.horizontal, .vertical]) {
                if let problem { Text(problem).padding() } else if let image { Image(decorative: image, scale: displayScale) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task(id: [partName, caseName, "\(isDark)", "\(scale)"]) {
            guard let part, let item else { return }
            do {
                image = try await DrawingGallery.comparison(item, of: part, isDark: isDark, scale: scale)
                problem = nil
            } catch is CancellationError {
            } catch { problem = error.localizedDescription }
        }
    }

    @MainActor
    static func show() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1_000, height: 700), styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = "Drawing gallery"
        window.contentView = NSHostingView(rootView: DrawingGalleryView())
        window.center()
        window.makeKeyAndOrderFront(nil)
        return window
    }
}

// MARK: - The processor

// `ChipPart.swift` is older than the gallery, so its cases are here. The curves are not those of the board.
extension CoreMinutes.LayerView: CountedLiveLayer {}

extension GalleryPart {
    static let chip: GalleryPart = {
        let stage = PictureStage.full(ChipArt.destination)
        return GalleryPart(
            name: "cpu", destination: ChipArt.destination, size: CGSize(width: stage.size.width, height: stage.height),
            cases: [
                chipCase("board", [61, 58, 52, 49, 47, 45, 38, 24, 14, 10, 7, 3], stage),
                chipCase("0", Array(repeating: 0, count: 12), stage),
                chipCase("50", Array(repeating: 50, count: 12), stage),
                chipCase("100", Array(repeating: 100, count: 12), stage),
                chipCase("missing", nil, stage),
            ])
    }()

    private static func chipCase(_ name: String, _ cores: [Double]?, _ stage: PictureStage) -> GalleryCase {
        func mean(_ values: ArraySlice<Double>) -> Double { values.reduce(0, +) / Double(values.count) }
        let pane = ChipArt.pane(in: stage)
        let layout = CoreArrangement(coreCount: 12, efficiencyCores: 6, performanceCores: 6).fitting(paneHeight: pane.height)
        let reading = cores.map { cores in
            ChipReading(
                cores: cores.map { percent in
                    .init(percent: percent, minute: (0..<MinuteCurve.pointCount).map { .init(x: Double($0) / Double(MinuteCurve.pointCount - 1), value: percent) })
                },
                layout: layout, totalPercent: name == "board" ? 34 : mean(cores[...]),
                efficiencyPercent: mean(cores[..<6]), performancePercent: mean(cores[6...]),
                efficiencyClockHz: 2_100_000_000, performanceClockHz: 3_400_000_000,
                sentence: "Xcode is building. Efficiency cores carry most of it.")
        }
        var stage = stage
        if reading == nil { stage.moment = .missing("No CPU reading. macOS is not reporting it right now.") }
        let art = ChipArt(cores: layout, stage: stage), shown = stage
        return GalleryCase(
            name: name, board: "A-CPU",
            picture: { AnyView(ChipPicture(reading: reading, waitingLayout: layout, stage: shown, selected: .constant(0), cache: $0)) },
            ground: { painter in
                art.drawBack(painter)
                painter.context.translateBy(x: pane.minX, y: pane.minY)
                if let reading { CoreMinutes.draw(reading, selected: 0, with: painter) }
            },
            fixed: art.drawBack,
            places: (0..<layout.coreCount).compactMap { layout.cell(ofCore: $0)?.rect.offsetBy(dx: pane.minX, dy: pane.minY) })
    }
}
#endif
