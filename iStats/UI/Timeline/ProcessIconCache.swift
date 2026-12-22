import AppKit

/// Cached icon loader for process rows (Task 8.9 / Task 8.5.7 / fixes B12).
/// Caches both resolved icons and misses (non-app processes) so repeated renders never re-query AppKit on the main thread.
@MainActor
public final class ProcessIconCache {
    private enum CacheEntry {
        case icon(NSImage)
        case miss
    }

    public static let shared = ProcessIconCache()
    private var cache: [String: CacheEntry] = [:]
    private let maxEntries: Int
    private let resolver: (Int32) -> NSImage?

    internal init(
        maxEntries: Int = 512,
        resolver: @escaping (Int32) -> NSImage? = { pid in
            NSRunningApplication(processIdentifier: pid)?.icon
        }
    ) {
        self.maxEntries = maxEntries
        self.resolver = resolver
    }

    /// Prefers the app bundle's own icon: a recorded app may have quit, and a helper's pid has no icon.
    public func icon(for pid: Int32, bundleID: String?, appPath: String?) -> NSImage? {
        guard let appPath else { return icon(for: pid, bundleID: bundleID) }
        let key = "path:\(appPath)"
        if case .icon(let image)? = cache[key] { return image }
        if cache.count >= maxEntries { cache.removeAll(keepingCapacity: true) }
        let image = NSWorkspace.shared.icon(forFile: appPath)
        cache[key] = .icon(image)
        return image
    }

    public func icon(for pid: Int32, bundleID: String?) -> NSImage? {
        let key = Self.cacheKey(pid: pid, bundleID: bundleID)
        if let entry = cache[key] {
            switch entry {
            case .icon(let image):
                return image
            case .miss:
                return nil
            }
        }

        if cache.count >= maxEntries {
            cache.removeAll(keepingCapacity: true)
        }

        if let icon = resolver(pid) {
            cache[key] = .icon(icon)
            return icon
        } else {
            cache[key] = .miss
            return nil
        }
    }

    internal func hasCachedEntry(for pid: Int32, bundleID: String?) -> Bool {
        cache[Self.cacheKey(pid: pid, bundleID: bundleID)] != nil
    }

    internal var cachedEntryCount: Int {
        cache.count
    }

    private static func cacheKey(pid: Int32, bundleID: String?) -> String {
        if let bundleID, !bundleID.isEmpty {
            return "bundle:\(bundleID)"
        }
        return "pid:\(pid)"
    }
}
