import AppKit
import Combine
import SwiftUI
import iStatsCore

/// Manages the single Settings window lifecycle and deep-link navigation.
///
/// Ensures the Settings window can be opened, focused, and switched to any
/// `SettingsSection` even when the application is running in `.accessory` /
/// `LSUIElement` mode without a Dock icon.
@MainActor
public final class PreferencesWindowController: NSObject, NSWindowDelegate {
    public static let shared = PreferencesWindowController()

    private let store: PreferencesStore
    private let coordinator: MetricsCoordinator
    private let frameAutosaveName: String?
    private let usesCutaway: Bool
    public let navigation: SettingsNavigationModel

    public private(set) var window: NSWindow?
    private var deepLinkCancellable: AnyCancellable?

    public var currentSection: SettingsSection {
        navigation.selection
    }

    public init(
        store: PreferencesStore = .shared,
        coordinator: MetricsCoordinator = .shared,
        notificationCenter: NotificationCenter = .default,
        frameAutosaveName: String? = "iStatsSettingsWindowV1",
        usesCutaway: Bool = Cutaway.isEnabled
    ) {
        self.store = store
        self.coordinator = coordinator
        // The two windows have different sizes, so each remembers its own.
        self.frameAutosaveName = usesCutaway ? frameAutosaveName.map { $0 + "Cutaway" } : frameAutosaveName
        self.usesCutaway = usesCutaway
        self.navigation = SettingsNavigationModel(store: store)
        super.init()
        observeDeepLinks(on: notificationCenter)
    }

    /// Displays the Settings window on the last selected section.
    /// Kept for existing callers; delegates to `show(section: nil)`.
    public func showPreferences() {
        show(section: nil)
    }

    /// Displays the single Settings window, optionally switching to `section`.
    /// When `section` is `nil`, restores `PreferencesStore.lastSettingsSection`
    /// (falling back to `.general` if missing or stale) when first shown, or keeps
    /// the currently selected section if the window already exists.
    public func show(section: SettingsSection?) {
        if let section {
            navigation.select(section)
        } else if window == nil {
            navigation.select(storageKey: store.lastSettingsSection)
        }

        if let existingWindow = window {
            existingWindow.makeKeyAndOrderFront(nil)
            NSApp?.activate(ignoringOtherApps: true)
            return
        }

        let hostingController = makeContentController()

        let newWindow = NSWindow(
            contentRect: NSRect(origin: .zero, size: usesCutaway ? Self.cutawaySize() : NSSize(width: 920, height: 620)),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        newWindow.minSize = usesCutaway ? Cutaway.SettingsSize.smallestWindow : NSSize(width: 900, height: 560)
        newWindow.toolbarStyle = .unified
        if usesCutaway { Self.letTheLightThrough(newWindow) }
        newWindow.title = "iStats Settings"
        // The window takes the size of its content, so that of the drawing and the remembered one come after it.
        if usesCutaway {
            newWindow.contentViewController = hostingController
            newWindow.setContentSize(Self.cutawaySize())
        }
        newWindow.center()
        if let frameAutosaveName {
            newWindow.setFrameAutosaveName(frameAutosaveName)
        }
        if !usesCutaway { newWindow.contentViewController = hostingController }
        newWindow.isReleasedWhenClosed = false
        newWindow.delegate = self

        self.window = newWindow

        newWindow.makeKeyAndOrderFront(nil)
        NSApp?.activate(ignoringOtherApps: true)
    }

    private func makeContentController() -> NSViewController {
        if usesCutaway {
            let controller = NSHostingController(rootView: CutawaySettings(store: store, coordinator: coordinator, navigation: navigation))
            // The window keeps its own limits: SwiftUI would add the height of the hidden title bar to them.
            controller.sizingOptions = []
            return controller
        }
        return NSHostingController(rootView: SettingsView(
            store: store,
            coordinator: coordinator,
            navigation: navigation
        ))
    }

    /// 1000 × 740 pt, or what a low screen has room for.
    private static func cutawaySize() -> NSSize {
        let wanted = Cutaway.SettingsSize.window, smallest = Cutaway.SettingsSize.smallestWindow
        guard let room = NSScreen.main?.visibleFrame.size else { return wanted }
        return NSSize(width: max(smallest.width, min(wanted.width, room.width)), height: max(smallest.height, min(wanted.height, room.height)))
    }

    /// The light of the page fills the whole window, and the three buttons lie on it. The empty toolbar moves them down to
    /// where the drawing has them.
    private static func letTheLightThrough(_ window: NSWindow) {
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.toolbarStyle = .unified
        window.toolbar = NSToolbar(identifier: "iStatsSettings")
        window.titlebarSeparatorStyle = .none
    }

    /// SwiftUI clears `minSize` of the window that holds it, so the limit of the Cutaway window is kept here.
    public func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        guard usesCutaway else { return frameSize }
        let smallest = Cutaway.SettingsSize.smallestWindow
        return NSSize(width: max(smallest.width, frameSize.width), height: max(smallest.height, frameSize.height))
    }

    /// Closes the Settings window if open.
    public func close() {
        window?.close()
    }

    // MARK: - Deep-link Observer

    private func observeDeepLinks(on center: NotificationCenter) {
        deepLinkCancellable = center
            .publisher(for: SettingsSection.openNotificationName)
            .sink { [weak self] notification in
                let sectionKey = notification.userInfo?[SettingsSection.deepLinkUserInfoKey] as? String
                if Thread.isMainThread {
                    MainActor.assumeIsolated {
                        self?.handleOpenNotification(sectionKey: sectionKey)
                    }
                } else {
                    Task { @MainActor [weak self] in
                        self?.handleOpenNotification(sectionKey: sectionKey)
                    }
                }
            }
    }

    private func handleOpenNotification(sectionKey: String?) {
        if let sectionKey {
            show(section: SettingsSection.resolved(storageKey: sectionKey))
        } else {
            show(section: nil)
        }
    }

    // MARK: - NSWindowDelegate

    /// Drops the window and its SwiftUI tree. A closed window that stays alive keeps observing the
    /// coordinator and gains memory on every reading (issue #30).
    public func windowWillClose(_ notification: Notification) {
        guard let closing = window, notification.object as? NSWindow === closing else { return }
        window = nil
        closing.delegate = nil
        // Free the autosave name so the next window can claim it. The frame is already saved.
        closing.setFrameAutosaveName("")
        closing.contentViewController = nil
    }
}
