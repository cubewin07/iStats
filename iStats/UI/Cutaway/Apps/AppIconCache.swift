import AppKit
import UniformTypeIdentifiers

/// The icons in the app lists. Each is loaded once, away from the main thread, and kept while a panel shows apps.
@MainActor
final class AppIconCache {
    static let shared = AppIconCache()

    /// The largest icon in the lists; the smallest is 20 pt.
    nonisolated static let pointSize = 26
    /// Always for a Retina display. An ordinary one scales it down.
    nonisolated static let pixelSize = pointSize * 2
    /// Enough for every app on a busy Mac, at 11 KB each.
    nonisolated static let defaultLimit = 200
    /// The same time as for the panel's pictures (`design.md` §4).
    nonisolated static let defaultReleaseDelay = Duration.seconds(30)

    typealias Load = @Sendable (_ appPath: String) async -> CGImage?

    private struct Entry {
        /// Nil for an app without an icon of its own, so that it is not looked for again.
        let image: CGImage?
        var lastUse: Int
    }

    private let limit: Int
    private let releaseDelay: Duration
    private let load: Load
    private var entries: [String: Entry] = [:]
    private var loading: [String: Task<CGImage?, Never>] = [:]
    private var uses = 0
    private var demand = 0
    private var pendingRelease: Task<Void, Never>?

    init(
        limit: Int = AppIconCache.defaultLimit,
        releaseDelay: Duration = AppIconCache.defaultReleaseDelay,
        load: @escaping Load = { await IconLoader.shared.load($0) }
    ) {
        self.limit = max(1, limit)
        self.releaseDelay = releaseDelay
        self.load = load
    }

    var count: Int { entries.count }

    /// The icon if it is already there, for the first frame of a row.
    func loadedIcon(for appPath: String) -> CGImage? {
        guard var entry = entries[appPath] else { return nil }
        uses += 1
        entry.lastUse = uses
        entries[appPath] = entry
        return entry.image
    }

    /// Loads the icon unless it is there or on its way.
    func icon(for appPath: String) async -> CGImage? {
        if let image = loadedIcon(for: appPath) { return image }
        if entries[appPath] != nil { return nil }
        if let task = loading[appPath] { return await task.value }
        let load = self.load
        let task = Task(priority: .userInitiated) { await load(appPath) }
        loading[appPath] = task
        let image = await task.value
        // After a release this load is no longer wanted here, and a newer one may be running.
        guard loading[appPath] == task else { return image }
        loading[appPath] = nil
        // Without a panel nothing would release it again.
        if demand > 0 || pendingRelease != nil { store(image, for: appPath) }
        return image
    }

    /// A panel that shows apps opened. Pair with `stopDemand()`, like `MetricsCoordinator.startProcessDemand()`.
    func startDemand() {
        demand += 1
        pendingRelease?.cancel()
        pendingRelease = nil
    }

    /// The panel closed. The icons stay a little longer, because people often open the next panel at once.
    func stopDemand() {
        guard demand > 0 else { return }
        demand -= 1
        guard demand == 0 else { return }
        let delay = releaseDelay
        pendingRelease = Task { [weak self] in
            guard (try? await Task.sleep(for: delay)) != nil, !Task.isCancelled else { return }
            self?.release()
        }
    }

    /// Lets go of every icon now.
    func release() {
        pendingRelease?.cancel()
        pendingRelease = nil
        entries = [:]
        loading = [:]
    }

    /// One large icon for the app card. Not kept here: it goes when the card does.
    static func largeIcon(for appPath: String, pixels: Int) async -> CGImage? {
        await IconLoader.shared.load(appPath, side: pixels)
    }

    private func store(_ image: CGImage?, for appPath: String) {
        if entries.count >= limit, let oldest = entries.min(by: { $0.value.lastUse < $1.value.lastUse })?.key {
            entries[oldest] = nil
        }
        uses += 1
        entries[appPath] = Entry(image: image, lastUse: uses)
    }
}

/// Loads one icon at a time, so a long list does not start a hundred reads from disk at once.
private actor IconLoader {
    static let shared = IconLoader()

    /// What macOS gives for an app without an icon of its own, by size: an empty white grid.
    private var blank: [Int: CFData] = [:]

    /// Nil for an app without an icon of its own.
    func load(_ appPath: String, side: Int = AppIconCache.pixelSize) -> CGImage? {
        let blank = self.blank[side] ?? Self.draw(NSWorkspace.shared.icon(for: .applicationBundle), side)?.dataProvider?.data
        self.blank[side] = blank
        let icon = Self.draw(NSWorkspace.shared.icon(forFile: appPath), side)
        return blank != nil && icon?.dataProvider?.data == blank ? nil : icon
    }

    /// Drawn at once at the size needed: the `NSImage` from macOS keeps every size up to 1,024 pixels.
    private static func draw(_ icon: NSImage, _ side: Int) -> CGImage? {
        autoreleasepool {
            var area = NSRect(x: 0, y: 0, width: side, height: side)
            guard let image = icon.cgImage(forProposedRect: &area, context: nil, hints: nil),
                  let context = CGContext(
                    data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return nil }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return context.makeImage()
        }
    }
}
