import AppKit
import SwiftUI
import Combine
import OSLog
import iStatsCore

@MainActor
public final class MenuBarController: NSObject {
    /// Active status items in the macOS menu bar, mapped by item configuration ID (ADR 0007).
    public private(set) var statusItems: [String: NSStatusItem] = [:]

    public let preferences: PreferencesStore
    public let coordinator: MetricsCoordinator

    private var cancellables = Set<AnyCancellable>()
    private var pendingCategories = Set<MetricCategory>()
    private var isCategoryUpdateScheduled = false
    public private(set) var currentlyShownButton: NSStatusBarButton?
    /// IDs created by the most recent sync, in creation order. Exposed so tests can verify screen ordering.
    private(set) var lastStatusItemCreationOrder: [String] = []
    private let orderLogger = Logger(subsystem: "com.istats.app", category: "MenuBarOrder")
    private var statusWindowMoveObserver: NSObjectProtocol?
    private var isOrderCheckPending = false
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?

    // MARK: - Render State & Performance Instrumentation (Stage 3 Energy Optimization)

    public struct ItemRenderState: Equatable {
        public let title: String
        public let toolTip: String
        public let accessibilityLabel: String
        public let imagePosition: NSControl.ImagePosition
        public let imageRef: ObjectIdentifier?
        public let visualKey: String?

        public init(
            title: String,
            toolTip: String,
            accessibilityLabel: String,
            imagePosition: NSControl.ImagePosition,
            imageRef: ObjectIdentifier?,
            visualKey: String? = nil
        ) {
            self.title = title
            self.toolTip = toolTip
            self.accessibilityLabel = accessibilityLabel
            self.imagePosition = imagePosition
            self.imageRef = imageRef
            self.visualKey = visualKey
        }
    }

    public private(set) var previousRenderStates: [String: ItemRenderState] = [:]

    /// Count of times a status item button was actually modified in AppKit.
    public private(set) var buttonMutationCount: Int = 0

    /// Count of times dirty-checking bypassed AppKit button modifications.
    private var combinedVisualKey: String?
    private(set) var quietItem: QuietItem?
    public private(set) var dirtyCheckBypassCount: Int = 0

    /// Resets mutation/bypass telemetry counters (primarily for tests).
    public func resetPerformanceCounters() {
        buttonMutationCount = 0
        dirtyCheckBypassCount = 0
    }

    public init(
        preferences: PreferencesStore = .shared,
        coordinator: MetricsCoordinator = .shared
    ) {
        self.preferences = preferences
        self.coordinator = coordinator
        super.init()

        PanelController.shared.configure(preferences: preferences)
        PanelController.shared.statusItemHitTest = { [weak self] screenPoint in
            guard let self else { return false }
            return self.containsStatusItem(at: screenPoint)
        }
        PanelController.shared.onTransientPanelClosed = { [weak self] in
            MainActor.assumeIsolated {
                self?.stopScrubbingMonitor()
                self?.currentlyShownButton = nil
            }
        }
        PanelController.shared.statusButtonProvider = { [weak self] category in
            guard let self else { return nil }
            for config in self.preferences.activeMenuBarItems where config.category == category {
                if let button = self.statusItems[config.id]?.button {
                    return (button, config.id)
                }
            }
            return nil
        }
        PanelController.shared.onTransientCategorySwapped = { [weak self] _, button in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.currentlyShownButton = button
                self.startScrubbingMonitor()
            }
        }
        PanelController.shared.destinationViewProvider = { [weak self] destination in
            guard let self else {
                return AnyView(PanelFactory.makePanelView(destination: destination))
            }
            return AnyView(
                PanelFactory.makePanelView(
                    destination: destination,
                    coordinator: self.coordinator,
                    preferences: self.preferences
                )
                .environmentObject(self.preferences)
                .environmentObject(self.coordinator)
            )
        }

        syncStatusItems()
        setupSubscriptions()
    }

    isolated deinit {
        stopScrubbingMonitor()
    }

    /// Identifier for the fallback status item displayed when all menu items are disabled.
    public static let fallbackStatusItemId = "app.istats.fallback"

    /// Identifier for the quiet item, shown instead of the widgets when `menuBarIsQuiet` is on.
    public static let quietStatusItemId = "app.istats.quiet"

    /// Items that belong to the app as a whole rather than to one widget.
    private static let appItemIds: Set<String> = [fallbackStatusItemId, combinedStatusItemId, quietStatusItemId]

    /// Identifier for the single item that holds every widget when `menuBarCombined` is on.
    public static let combinedStatusItemId = "app.istats.combined"

    // MARK: - Status Item Lifecycle & Synchronization (ADR 0007)

    /// Synchronizes active NSStatusItems with the current preferences (activeMenuBarItems).
    public func syncStatusItems() {
        let activeConfigs = preferences.activeMenuBarItems
        let activeIds = Set(activeConfigs.map(\.id))

        if preferences.menuBarIsQuiet && !preferences.isSamplingPaused {
            keepOnlyStatusItem(Self.quietStatusItemId)
            updateQuietItem()
            return
        }

        if activeConfigs.isEmpty {
            // If a panel was shown on a category item, close it cleanly first
            if let current = currentlyShownButton, current.identifier?.rawValue != Self.fallbackStatusItemId {
                hidePanel()
            }
            // Remove any leftover category status items
            for id in statusItems.keys where id != Self.fallbackStatusItemId {
                removeStatusItem(id)
            }

            // Install or keep fallback status item with iStats app icon so user is never orphaned
            let fallbackItem: NSStatusItem
            if let existing = statusItems[Self.fallbackStatusItemId] {
                fallbackItem = existing
            } else {
                let created = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                statusItems[Self.fallbackStatusItemId] = created
                fallbackItem = created
            }

            if let button = fallbackItem.button {
                let isPaused = preferences.isSamplingPaused
                let image = NSImage(
                    systemSymbolName: "gauge.with.dots.needle.bottom.50percent",
                    accessibilityDescription: isPaused ? "iStats (Sampling Paused)" : "iStats"
                )
                image?.isTemplate = true
                button.image = image
                button.title = ""
                button.toolTip = isPaused
                    ? "iStats (Sampling Paused — Click to resume or open settings)"
                    : "iStats (All menu items disabled - Click for settings)"
                button.setAccessibilityLabel(isPaused ? "iStats (Sampling Paused)" : "iStats")
                button.target = self
                button.action = #selector(statusItemClicked(_:))
                button.sendAction(on: [.leftMouseUp, .rightMouseUp])
                button.identifier = NSUserInterfaceItemIdentifier(Self.fallbackStatusItemId)
            }
            return
        }

        if preferences.menuBarCombined {
            syncCombinedStatusItem()
            return
        }
        for id in [Self.combinedStatusItemId, Self.quietStatusItemId] {
            removeStatusItem(id)
        }

        // Active items exist: clean up fallback item if present
        if let fallbackItem = statusItems.removeValue(forKey: Self.fallbackStatusItemId) {
            if let current = currentlyShownButton, current.identifier?.rawValue == Self.fallbackStatusItemId {
                hidePanel()
            }
            NSStatusBar.system.removeStatusItem(fallbackItem)
            previousRenderStates.removeValue(forKey: Self.fallbackStatusItemId)
        }

        // 1. Remove status items for items/categories that have been disabled or deleted
        for (id, item) in statusItems where !activeIds.contains(id) {
            if let current = currentlyShownButton, current.identifier?.rawValue == id {
                hidePanel()
            }
            NSStatusBar.system.removeStatusItem(item)
            statusItems.removeValue(forKey: id)
            previousRenderStates.removeValue(forKey: id)
        }

        // 2. Create and configure status items for newly active items
        // Created last-to-first because the first item created ends up rightmost in the menu bar.
        // Existing items are never recreated: macOS owns their position, and only Cmd-drag can change it.
        lastStatusItemCreationOrder = []
        for config in activeConfigs.reversed() where statusItems[config.id] == nil {
            lastStatusItemCreationOrder.append(config.id)
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            if let button = item.button {
                button.target = self
                button.action = #selector(statusItemClicked(_:))
                button.sendAction(on: [.leftMouseUp, .rightMouseUp])
                button.identifier = NSUserInterfaceItemIdentifier(config.id)
            }
            statusItems[config.id] = item
        }

        // 3. Re-render all active status items
        updateAllStatusItems()

        // A new item lands wherever macOS puts it, so let the stored order catch up.
        if statusWindowMoveObserver != nil {
            scheduleOrderCheck(after: Self.orderCheckDelay)
        }
    }

    private func removeStatusItem(_ id: String) {
        guard let item = statusItems.removeValue(forKey: id) else { return }
        if currentlyShownButton?.identifier?.rawValue == id { hidePanel() }
        NSStatusBar.system.removeStatusItem(item)
        previousRenderStates.removeValue(forKey: id)
    }

    /// Removes every other status item, and creates this one if it is missing.
    private func keepOnlyStatusItem(_ id: String) {
        for other in statusItems.keys where other != id { removeStatusItem(other) }
        guard statusItems[id] == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.identifier = NSUserInterfaceItemIdentifier(id)
        }
        statusItems[id] = item
        combinedVisualKey = nil
        quietItem = nil
    }

    // MARK: - Combined Item

    private func syncCombinedStatusItem() {
        keepOnlyStatusItem(Self.combinedStatusItemId)
        updateCombinedItem()
    }

    private func updateCombinedItem() {
        guard let button = statusItems[Self.combinedStatusItemId]?.button else { return }
        let configs = preferences.activeMenuBarItems
        let models = configs.map {
            MenuBarIconRenderer.model(config: $0, coordinator: coordinator, preferences: preferences)
        }
        let key = models.map(\.visualKey).joined(separator: "|")
        let results = configs.map {
            MenuBarIconRenderer.render(config: $0, coordinator: coordinator, preferences: preferences)
        }
        let toolTip = results.map(\.toolTip).compactMap { $0 }.joined(separator: "\n")
        if button.toolTip != toolTip {
            button.toolTip = toolTip
            button.setAccessibilityLabel(results.map(\.accessibilityLabel).joined(separator: ", "))
        }
        guard key != combinedVisualKey else { return }
        combinedVisualKey = key
        button.title = ""
        button.image = Self.compose(results.compactMap(\.image))
    }

    /// Draws `images` side by side. Stays a template only if every part is one.
    static func compose(_ images: [NSImage], spacing: CGFloat = 8) -> NSImage {
        let width = images.reduce(0) { $0 + $1.size.width } + spacing * CGFloat(max(0, images.count - 1))
        let height = images.map(\.size.height).max() ?? 18
        let allTemplates = images.allSatisfy(\.isTemplate)
        let composed = NSImage(size: NSSize(width: max(1, width), height: height), flipped: false) { _ in
            var x: CGFloat = 0
            for image in images {
                let rect = NSRect(x: x, y: (height - image.size.height) / 2, width: image.size.width, height: image.size.height)
                if image.isTemplate && !allTemplates, let context = NSGraphicsContext.current?.cgContext {
                    context.beginTransparencyLayer(auxiliaryInfo: nil)
                    image.draw(in: rect)
                    NSColor.labelColor.set()
                    rect.fill(using: .sourceAtop)
                    context.endTransparencyLayer()
                } else {
                    image.draw(in: rect)
                }
                x += image.size.width + spacing
            }
            return true
        }
        composed.isTemplate = allTemplates
        return composed
    }

    // MARK: - Quiet Item

    private func updateQuietItem() {
        guard let button = statusItems[Self.quietStatusItemId]?.button else { return }
        let next = QuietItem.make(coordinator: coordinator, preferences: preferences)
        guard next != quietItem else { return }
        quietItem = next
        button.image = next.image(appearance: preferences.menuBarAppearance)
        button.title = next.title
        button.imagePosition = next.title.isEmpty ? .imageOnly : .imageLeading
        button.toolTip = next.toolTip
        button.setAccessibilityLabel(next.title.isEmpty ? next.toolTip : "iStats: \(next.title)")
    }

    // MARK: - Cmd-Drag Detection

    private static let orderCheckDelay: TimeInterval = 0.6

    /// Keeps the stored order in step with Cmd-drags in the real menu bar, which AppKit doesn't report directly.
    public func startTrackingManualReorder() {
        guard statusWindowMoveObserver == nil else { return }
        statusWindowMoveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let movedWindowId = (notification.object as? NSWindow).map(ObjectIdentifier.init)
            MainActor.assumeIsolated {
                guard let self, let movedWindowId,
                      self.statusItems.values.contains(where: {
                          $0.button?.window.map(ObjectIdentifier.init) == movedWindowId
                      }) else { return }
                self.scheduleOrderCheck(after: Self.orderCheckDelay)
            }
        }
        scheduleOrderCheck(after: Self.orderCheckDelay)
    }

    private func scheduleOrderCheck(after delay: TimeInterval) {
        guard !isOrderCheckPending else { return }
        isOrderCheckPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            MainActor.assumeIsolated {
                self?.isOrderCheckPending = false
                self?.checkOnScreenOrder()
            }
        }
    }

    private func checkOnScreenOrder() {
        guard !preferences.menuBarCombined, !preferences.menuBarIsQuiet else { return }
        let frames: [(id: String, frame: CGRect)] = preferences.activeMenuBarItems.compactMap { config in
            guard let window = statusItems[config.id]?.button?.window else { return nil }
            return (id: config.id, frame: window.frame)
        }
        guard frames.count == preferences.activeMenuBarItems.count,
              let observed = MenuBarOrdering.observedOrder(frames: frames) else {
            orderLogger.notice("Layout unusable: \(frames.map { "\($0.id)@\(Int($0.frame.minX))" }.joined(separator: " "), privacy: .public)")
            return
        }
        let stored = preferences.activeMenuBarItems.map(\.id)
        guard observed != stored else { return }
        orderLogger.notice("Adopting bar order \(observed.joined(separator: " "), privacy: .public) over \(stored.joined(separator: " "), privacy: .public)")
        preferences.setActiveMenuBarOrder(observed)
    }

    // MARK: - Subscriptions

    private func setupSubscriptions() {
        // Observe configuration, pause state, and display formatting changes
        Publishers.Merge3(
            preferences.$menuBarItems.map { _ in () }.eraseToAnyPublisher(),
            preferences.$enabledCategories.map { _ in () }.eraseToAnyPublisher(),
            preferences.$isSamplingPaused.map { _ in () }.eraseToAnyPublisher()
        )
        .merge(with: preferences.$menuBarCombined.map { _ in () }, preferences.$menuBarIsQuiet.map { _ in () })
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.syncStatusItems()
        }
        .store(in: &cancellables)

        Publishers.Merge4(
            preferences.$temperatureUnit.map { _ in () }.eraseToAnyPublisher(),
            preferences.$networkUnit.map { _ in () }.eraseToAnyPublisher(),
            preferences.$byteUnitStandard.map { _ in () }.eraseToAnyPublisher(),
            preferences.$menuBarAppearance.map { _ in () }.eraseToAnyPublisher()
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.previousRenderStates.removeAll()
            self?.combinedVisualKey = nil
            self?.quietItem = nil
            self?.updateAllStatusItems()
        }
        .store(in: &cancellables)

        // Clear cached non-template menu bar icons and render states when macOS switches Light/Dark appearance
        DistributedNotificationCenter.default()
            .publisher(for: Notification.Name("AppleInterfaceThemeChangedNotification"))
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                MenuBarIconRenderer.clearImageCache()
                self?.previousRenderStates.removeAll()
                self?.updateAllStatusItems()
            }
            .store(in: &cancellables)

        // Observe telemetry streams and coalesce updates into a single main runloop pass per batch
        coordinator.$latestCPU
            .dropFirst()
            .sink { [weak self] _ in self?.scheduleCategoryUpdate(.cpu) }
            .store(in: &cancellables)

        coordinator.$latestMemory
            .dropFirst()
            .sink { [weak self] _ in self?.scheduleCategoryUpdate(.memory) }
            .store(in: &cancellables)

        coordinator.$latestGPU
            .dropFirst()
            .sink { [weak self] _ in self?.scheduleCategoryUpdate(.gpu) }
            .store(in: &cancellables)

        coordinator.$latestThermal
            .dropFirst()
            .sink { [weak self] _ in self?.scheduleCategoryUpdate(.thermal) }
            .store(in: &cancellables)

        coordinator.$latestFan
            .dropFirst()
            .sink { [weak self] _ in self?.scheduleCategoryUpdate(.fan) }
            .store(in: &cancellables)

        coordinator.$latestNetwork
            .dropFirst()
            .sink { [weak self] _ in self?.scheduleCategoryUpdate(.network) }
            .store(in: &cancellables)

        coordinator.$latestDisk
            .dropFirst()
            .sink { [weak self] _ in self?.scheduleCategoryUpdate(.disk) }
            .store(in: &cancellables)

        coordinator.$latestPower
            .dropFirst()
            .sink { [weak self] _ in self?.scheduleCategoryUpdate(.power) }
            .store(in: &cancellables)
    }

    private func scheduleCategoryUpdate(_ category: MetricCategory) {
        pendingCategories.insert(category)
        guard !isCategoryUpdateScheduled else { return }
        isCategoryUpdateScheduled = true
        RunLoop.main.perform { [weak self] in
            MainActor.assumeIsolated {
                self?.flushPendingCategoryUpdates()
            }
        }
    }

    private func flushPendingCategoryUpdates() {
        isCategoryUpdateScheduled = false
        guard !pendingCategories.isEmpty else { return }
        let categories = pendingCategories
        pendingCategories.removeAll()
        if updateSingleItem() { return }
        for config in preferences.activeMenuBarItems where categories.contains(config.category) {
            updateStatusItem(config: config)
        }
    }

    // MARK: - Rendering & Updates

    /// Refreshes the quiet or combined item. Returns false when the menu bar holds separate widgets.
    private func updateSingleItem() -> Bool {
        if statusItems[Self.quietStatusItemId] != nil {
            updateQuietItem()
            return true
        }
        if statusItems[Self.combinedStatusItemId] != nil {
            updateCombinedItem()
            return true
        }
        return false
    }

    /// Updates all active status item representations.
    public func updateAllStatusItems() {
        if updateSingleItem() { return }
        pendingCategories.removeAll()
        for config in preferences.activeMenuBarItems {
            updateStatusItem(config: config)
        }
    }

    /// Updates all active status items belonging to a specific metric category.
    public func updateItems(for category: MetricCategory) {
        if updateSingleItem() { return }
        pendingCategories.remove(category)
        let matching = preferences.activeMenuBarItems.filter { $0.category == category }
        for config in matching {
            updateStatusItem(config: config)
        }
    }

    private func updateStatusItem(config: MenuBarItemConfig) {
        guard let item = statusItems[config.id], let button = item.button else { return }

        let result = MenuBarIconRenderer.render(
            config: config,
            coordinator: coordinator,
            preferences: preferences
        )

        let targetPosition: NSControl.ImagePosition
        if result.image != nil && !result.title.isEmpty {
            targetPosition = .imageLeading
        } else if result.image != nil {
            targetPosition = .imageOnly
        } else {
            targetPosition = .noImage
        }

        let imageRef = result.image.map { ObjectIdentifier($0) }
        let newState = ItemRenderState(
            title: result.title,
            toolTip: result.toolTip,
            accessibilityLabel: result.accessibilityLabel,
            imagePosition: targetPosition,
            imageRef: imageRef,
            visualKey: result.visualKey
        )

        // Dirty checking: if image, title, tooltip, and accessibility label match the previous render state,
        // bypass AppKit mutations completely.
        if let previous = previousRenderStates[config.id] {
            let imageUnchanged = (previous.imageRef == newState.imageRef) ||
                (previous.visualKey != nil && previous.visualKey == newState.visualKey)

            if imageUnchanged &&
               previous.title == newState.title &&
               previous.toolTip == newState.toolTip &&
               previous.accessibilityLabel == newState.accessibilityLabel &&
               previous.imagePosition == newState.imagePosition {
                dirtyCheckBypassCount += 1
                return
            }
        }

        previousRenderStates[config.id] = newState
        buttonMutationCount += 1

        if button.image !== result.image {
            button.image = result.image
        }
        if button.title != result.title {
            button.title = result.title
        }
        if button.toolTip != result.toolTip {
            button.toolTip = result.toolTip
        }
        if button.accessibilityLabel() != result.accessibilityLabel {
            button.setAccessibilityLabel(result.accessibilityLabel)
        }
        if button.imagePosition != targetPosition {
            button.imagePosition = targetPosition
        }
    }

    // MARK: - Panel Actions & Category Routing (ADR 0009)

    public func categoryForConfigId(_ rawId: String) -> MetricCategory? {
        if Self.appItemIds.contains(rawId) { return nil }
        if let item = preferences.menuBarItems.first(where: { $0.id == rawId }) {
            return item.category
        }
        let parts = rawId.components(separatedBy: ".")
        return MetricCategory(rawValue: parts.first ?? rawId)
    }

    public func destinationForConfigId(_ rawId: String) -> PanelDestination {
        if rawId == Self.quietStatusItemId, let problem = quietItem?.problem {
            return .category(problem.page)
        }
        if Self.appItemIds.contains(rawId) {
            return .overview
        }
        return .category((categoryForConfigId(rawId) ?? .cpu).page)
    }

    public func makePanelContentView(forConfigId rawId: String) -> AnyView {
        if Self.appItemIds.contains(rawId) {
            return AnyView(
                PanelFactory.makePanelView(
                    destination: destinationForConfigId(rawId),
                    coordinator: coordinator,
                    preferences: preferences
                )
                .environmentObject(preferences)
                .environmentObject(coordinator)
            )
        }
        if let config = preferences.menuBarItems.first(where: { $0.id == rawId }) {
            return AnyView(
                PanelFactory.makePanelView(config: config, coordinator: coordinator, preferences: preferences)
                    .environmentObject(preferences)
                    .environmentObject(coordinator)
            )
        }
        let parts = rawId.components(separatedBy: ".")
        let categoryRaw = parts.first ?? rawId
        let category = MetricCategory(rawValue: categoryRaw) ?? .cpu
        let config = MenuBarItemConfig(category: category, style: .text)
        return AnyView(
            PanelFactory.makePanelView(config: config, coordinator: coordinator, preferences: preferences)
                .environmentObject(preferences)
                .environmentObject(coordinator)
        )
    }

    @objc public func statusItemClicked(_ sender: AnyObject?) {
        guard let button = sender as? NSStatusBarButton,
              let rawId = button.identifier?.rawValue
        else {
            return
        }

        let isRightClick = (NSApp.currentEvent?.type == .rightMouseUp) ||
                           ((NSApp.currentEvent?.modifierFlags.contains(.control)) ?? false)

        if isRightClick {
            showContextMenu(for: button)
            return
        }

        let destination = destinationForConfigId(rawId)
        currentlyShownButton = button
        PanelController.shared.toggle(destination: destination, itemID: rawId, relativeTo: button) {
            self.makePanelContentView(forConfigId: rawId)
        }
        if PanelController.shared.isTransientPanelOpen(for: destination) {
            startScrubbingMonitor()
        } else {
            stopScrubbingMonitor()
            currentlyShownButton = nil
        }
    }

    /// Notification posted after opening Preferences so Settings can deep-link to a section (cross-task contract).
    public static let openSettingsSectionNotification = Notification.Name("iStats.openSettingsSection")

    /// Notification posted when "Show Overview" is triggered from a status item context menu.
    public static let showOverviewNotification = Notification.Name("iStats.showOverview")

    /// Optional hook for presenting Overview from the context menu (e.g. destination-aware PanelController).
    public var onShowOverview: ((NSStatusBarButton) -> Void)?

    /// Builds the status item right-click context menu for `button` (Task 9.8).
    public func makeContextMenu(for button: NSStatusBarButton) -> NSMenu {
        let menu = NSMenu()
        let rawId = button.identifier?.rawValue
        let isFallback = rawId.map(Self.appItemIds.contains) ?? true
        let category = rawId.flatMap { categoryForConfigId($0) }
        let hasBattery = coordinator.latestPower?.value.hasBattery ?? true

        let overviewItem = NSMenuItem(
            title: "Show Overview",
            action: #selector(showOverviewFromContextMenu(_:)),
            keyEquivalent: ""
        )
        overviewItem.target = self
        overviewItem.representedObject = button
        menu.addItem(overviewItem)

        let settingsTitle: String
        if let category {
            let name = category.identity.displayName(hasBattery: hasBattery)
            settingsTitle = "Settings for \(name)…"
        } else {
            settingsTitle = "Settings…"
        }
        let settingsItem = NSMenuItem(
            title: settingsTitle,
            action: #selector(openCategorySettingsFromContextMenu(_:)),
            keyEquivalent: ","
        )
        settingsItem.target = self
        settingsItem.representedObject = category?.rawValue
        menu.addItem(settingsItem)

        if !isFallback, let itemId = rawId {
            let hideItem = NSMenuItem(
                title: "Hide This Widget",
                action: #selector(hideWidgetFromContextMenu(_:)),
                keyEquivalent: ""
            )
            hideItem.target = self
            hideItem.representedObject = itemId
            menu.addItem(hideItem)
        }

        menu.addItem(NSMenuItem.separator())

        let pauseTitle = preferences.isSamplingPaused ? "Resume Sampling" : "Pause Sampling"
        let pauseItem = NSMenuItem(title: pauseTitle, action: #selector(toggleSamplingPaused), keyEquivalent: "")
        pauseItem.target = self
        menu.addItem(pauseItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(title: "Quit iStats", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    /// Shows a standard macOS context menu on right-click.
    private func showContextMenu(for button: NSStatusBarButton) {
        let menu = makeContextMenu(for: button)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    @objc private func showOverviewFromContextMenu(_ sender: NSMenuItem) {
        preferences.lastPanelDestination = .overview
        guard let button = sender.representedObject as? NSStatusBarButton else {
            NotificationCenter.default.post(name: Self.showOverviewNotification, object: nil)
            return
        }
        if let onShowOverview {
            onShowOverview(button)
            return
        }
        NotificationCenter.default.post(name: Self.showOverviewNotification, object: button)
        let rawId = button.identifier?.rawValue ?? Self.fallbackStatusItemId
        currentlyShownButton = button
        PanelController.shared.show(destination: .overview, itemID: rawId, relativeTo: button) {
            AnyView(
                PanelFactory.makePanelView(
                    destination: .overview,
                    coordinator: self.coordinator,
                    preferences: self.preferences
                )
                .environmentObject(self.preferences)
                .environmentObject(self.coordinator)
            )
        }
        if PanelController.shared.isTransientPanelOpen(for: .overview) {
            startScrubbingMonitor()
        } else {
            stopScrubbingMonitor()
            currentlyShownButton = nil
        }
    }

    @objc private func openCategorySettingsFromContextMenu(_ sender: NSMenuItem) {
        PreferencesWindowController.shared.showPreferences()
        if let sectionRaw = sender.representedObject as? String {
            NotificationCenter.default.post(
                name: Self.openSettingsSectionNotification,
                object: nil,
                userInfo: ["section": sectionRaw]
            )
        }
    }

    @objc private func hideWidgetFromContextMenu(_ sender: NSMenuItem) {
        guard let itemId = sender.representedObject as? String else { return }
        preferences.menuBarItems.removeAll { $0.id == itemId }
        syncStatusItems()
    }

    @objc public func toggleSamplingPaused() {
        coordinator.toggleSamplingPaused()
        syncStatusItems()
    }

    @objc private func quitApp() {
        NSApplication.shared.terminate(nil)
    }

    /// Returns `true` if the given screen coordinate falls within any of this controller's status item buttons.
    public func containsStatusItem(at screenPoint: NSPoint) -> Bool {
        statusItems.values.contains { item in
            guard let button = item.button, let window = button.window else { return false }
            let rect = window.convertToScreen(button.convert(button.bounds, to: nil))
            return rect.contains(screenPoint)
        }
    }

    /// Shows the dedicated panel for a specific category anchored to a menu bar button.
    public func showPanel(for category: MetricCategory, relativeTo button: NSStatusBarButton) {
        let rawId = button.identifier?.rawValue ?? category.rawValue
        currentlyShownButton = button
        PanelController.shared.show(category: category, itemID: rawId, relativeTo: button) {
            self.makePanelContentView(forConfigId: rawId)
        }
        if PanelController.shared.isTransientPanelOpen(for: category) {
            startScrubbingMonitor()
        } else {
            stopScrubbingMonitor()
            currentlyShownButton = nil
        }
    }

    /// Backward-compatibility forwarder
    public func showPopover(for category: MetricCategory, relativeTo button: NSStatusBarButton) {
        showPanel(for: category, relativeTo: button)
    }

    public func hidePopover() {
        hidePanel()
    }

    public func hidePanel() {
        stopScrubbingMonitor()
        PanelController.shared.close()
        currentlyShownButton = nil
    }

    // MARK: - Menu Bar Scrubbing (ADR 0007 / ADR 0009)

    /// Handles cursor motion across status item buttons when a panel is actively presented.
    public func handleMouseMovedDuringScrubbing(to mouseLocation: NSPoint) {
        guard let currentButton = currentlyShownButton, currentButton.window != nil else {
            stopScrubbingMonitor()
            currentlyShownButton = nil
            return
        }

        for (id, item) in statusItems {
            guard let button = item.button, button !== currentButton, let window = button.window else {
                continue
            }
            let buttonScreenRect = window.convertToScreen(button.convert(button.bounds, to: nil))
            let hitRect = buttonScreenRect.insetBy(dx: 0, dy: -6)
            if hitRect.contains(mouseLocation) {
                let destination = destinationForConfigId(id)
                PanelController.shared.handleStatusItemHover(destination: destination, itemID: id, button: button) {
                    self.makePanelContentView(forConfigId: id)
                }
                if PanelController.shared.isTransientPanelOpen(for: destination) {
                    currentlyShownButton = button
                }
                break
            }
        }
    }

    private func startScrubbingMonitor() {
        guard globalMouseMonitor == nil && localMouseMonitor == nil else { return }

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleMouseMovedDuringScrubbing(to: NSEvent.mouseLocation)
            }
        }

        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
            MainActor.assumeIsolated {
                self?.handleMouseMovedDuringScrubbing(to: NSEvent.mouseLocation)
            }
            return event
        }
    }

    private func stopScrubbingMonitor() {
        if let monitor = globalMouseMonitor {
            NSEvent.removeMonitor(monitor)
            globalMouseMonitor = nil
        }
        if let monitor = localMouseMonitor {
            NSEvent.removeMonitor(monitor)
            localMouseMonitor = nil
        }
    }
}


