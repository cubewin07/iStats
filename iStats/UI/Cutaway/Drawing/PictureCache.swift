import AppKit
import iStatsCore

/// The fixed parts of a picture. Drawn off the main thread, so it holds plain values only.
protocol PictureArt: Sendable {
    /// Changes whenever the drawing would look different, apart from size, mode and display scale.
    var id: String { get }
    /// Everything fixed below the reading, on an opaque ground.
    func drawBack(_ painter: Painter)
    /// False for a picture that lies on the light of a window it does not draw.
    var isOpaque: Bool { get }
    /// Edges that lie over a reading, if the picture has any.
    var hasFront: Bool { get }
    func drawFront(_ painter: Painter)
}

extension PictureArt {
    var isOpaque: Bool { true }
    var hasFront: Bool { false }
    func drawFront(_ painter: Painter) {}
}

/// What the Accessibility settings of macOS ask of the cards in a picture and in a panel.
struct SurfaceNeeds: Hashable, Sendable {
    /// Reduce Transparency: nothing shines through.
    var isSolid = false
    /// Increase Contrast: an edge that is seen by itself.
    var hasStrongEdges = false
}

/// Keeps the fixed layers per size, mode and display scale. Pictures in use stay; others go after 30 seconds.
@MainActor
final class PictureCache {
    static let shared = PictureCache()

    struct Key: Hashable, Sendable {
        let art: String
        let size: CGSize
        let isDark: Bool
        let scale: CGFloat
        var needs = SurfaceNeeds()
    }

    /// `CGImage` cannot change once made, so it is safe to pass between threads.
    struct Pictures: @unchecked Sendable {
        let back: CGImage?
        let front: CGImage?
        let drawingSeconds: Double
    }

    private struct Entry {
        var users = 0
        var pictures: Pictures?
        var drawing: Task<Pictures, Never>?
        var release: Task<Void, Never>?
    }

    private var entries: [Key: Entry] = [:]
    private let keepSeconds: Double
    /// How often fixed layers were drawn. Tests watch it.
    private(set) var drawCount = 0
    private(set) var lastDrawingSeconds = 0.0
    /// Whether something is still being drawn. Tests wait for it.
    var isDrawing: Bool { entries.values.contains { $0.drawing != nil } }
    var keptCount: Int { entries.values.filter { $0.pictures != nil }.count }

    init(keepSeconds: Double = 30) {
        self.keepSeconds = keepSeconds
    }

    /// The pictures if they are there already, so that a panel opened again shows them at once.
    func kept(_ key: Key) -> Pictures? { entries[key]?.pictures }

    /// Every `use` needs one `release`.
    func use(_ key: Key) {
        entries[key, default: Entry()].users += 1
        entries[key]?.release?.cancel()
        entries[key]?.release = nil
    }

    func release(_ key: Key) {
        guard var entry = entries[key], entry.users > 0 else { return }
        entry.users -= 1
        if entry.users == 0 {
            entry.release = Task { [weak self, keepSeconds] in
                try? await Task.sleep(nanoseconds: UInt64(keepSeconds * 1_000_000_000))
                guard !Task.isCancelled else { return }
                self?.drop(key)
            }
        }
        entries[key] = entry
    }

    private func drop(_ key: Key) {
        guard entries[key]?.users == 0 else { return }
        entries[key]?.drawing?.cancel()
        entries[key] = nil
    }

    /// Two views that ask for the same picture get one drawing.
    func pictures(of art: any PictureArt, _ key: Key) async -> Pictures {
        if let pictures = entries[key]?.pictures { return pictures }
        if let drawing = entries[key]?.drawing { return await drawing.value }
        let drawing = Task.detached(priority: .userInitiated) { Self.draw(art, key) }
        entries[key]?.drawing = drawing
        drawCount += 1
        let pictures = await drawing.value
        lastDrawingSeconds = pictures.drawingSeconds
        // It may have been released while it was drawn.
        entries[key]?.pictures = pictures
        entries[key]?.drawing = nil
        return pictures
    }

    nonisolated private static func draw(_ art: any PictureArt, _ key: Key) -> Pictures {
        let start = DispatchTime.now().uptimeNanoseconds
        let back = Painter.image(size: key.size, scale: key.scale, isDark: key.isDark, isOpaque: art.isOpaque, needs: key.needs, draw: art.drawBack)
        let front = art.hasFront
            ? Painter.image(size: key.size, scale: key.scale, isDark: key.isDark, isOpaque: false, needs: key.needs, draw: art.drawFront) : nil
        return Pictures(back: back, front: front, drawingSeconds: Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9)
    }
}
