import SwiftUI
import AppKit
import iStatsCore

/// Shared page section header helper encoding `Instrument.Typography.eyebrow` (Task 9.4).
public struct PanelPageSection<Content: View>: View {
    public let title: String
    public let content: Content

    public init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Instrument.Space.xs) {
            Text(title.uppercased())
                .font(Instrument.Typography.eyebrow)
                .tracking(0.6)
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            content
        }
    }
}

/// Overview destination view (ADR 0011 / Task 9.4):
/// 2-column grid of category summary tiles (320 pt content width inside 352×560 panel shell)
/// with live primary values, 24 pt sparklines, status dots, and system uptime summary.
public struct OverviewView: View {
    @ObservedObject public var coordinator: MetricsCoordinator
    @ObservedObject public var preferences: PreferencesStore
    public var onSelectCategory: ((MetricCategory) -> Void)?
    public var uptimeProvider: () -> TimeInterval

    @ObservedObject private var panelController = PanelController.shared
    @FocusState private var focusedCategory: MetricCategory?
    @State private var measuredBodyHeight: CGFloat? = nil
    @State private var scrollVisibleHeight: CGFloat = 0
    @State private var isShowingGlossary: Bool = false

    public init(
        coordinator: MetricsCoordinator = .shared,
        preferences: PreferencesStore = .shared,
        onSelectCategory: ((MetricCategory) -> Void)? = nil,
        uptimeProvider: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.coordinator = coordinator
        self.preferences = preferences
        self.onSelectCategory = onSelectCategory
        self.uptimeProvider = uptimeProvider
    }

    private var hasBattery: Bool {
        coordinator.latestPower?.value.hasBattery ?? true
    }

    private var isPinned: Bool {
        panelController.isPinned(for: .overview)
    }

    private var unitPreferences: OverviewUnitPreferences {
        OverviewUnitPreferences(
            temperatureUnit: preferences.temperatureUnit,
            networkUnit: preferences.networkUnit,
            byteUnitStandard: preferences.byteUnitStandard
        )
    }

    public var tiles: [OverviewTileModel] {
        OverviewTileModel.tiles(
            enabledCategories: preferences.enabledCategories,
            store: coordinator.store,
            availabilityByCategory: coordinator.categoryAvailability,
            hasBattery: hasBattery,
            units: unitPreferences,
            sparkMaxPoints: 30
        )
    }

    public var uptimeSummaryText: String {
        "Uptime \(OverviewTileModel.formattedUptime(uptimeProvider()))"
    }

    public var body: some View {
        let topPadding = Instrument.Space.l
        let bottomPadding = Instrument.Space.m
        let currentTiles = tiles

        OverviewStackLayout(maxHeight: Instrument.Size.maxHeight - topPadding - bottomPadding) {
            // Child 0: Static-height Top Chrome (Header Strip + Overview Title & Uptime + Optional Paused Ribbon)
            VStack(alignment: .leading, spacing: 0) {
                PanelHeaderStrip(
                    destination: .overview,
                    enabledCategories: preferences.enabledCategories,
                    hasBattery: hasBattery,
                    isPinned: isPinned,
                    isPaused: coordinator.isSamplingPaused,
                    alerts: coordinator.alertLog.visible,
                    onSelectDestination: { target in
                        panelController.swap(to: target, from: .overview)
                    },
                    onTogglePin: {
                        panelController.togglePin(for: .overview)
                    },
                    onClose: {
                        closePanel()
                    },
                    onTogglePause: {
                        coordinator.toggleSamplingPaused()
                    },
                    onOpenSettings: {
                        PanelChromeActions.openSettings(for: .overview, closeTransientIfUnpinned: !isPinned)
                    },
                    onShowGlossary: {
                        isShowingGlossary = true
                    },
                    onQuit: {
                        PanelChromeActions.quitApp()
                    }
                )
                .padding(.bottom, Instrument.Space.xs)

                overviewTitleRow
                    .frame(height: Instrument.Size.titleRowHeight)
                    .padding(.bottom, Instrument.Space.xs)

                if coordinator.isSamplingPaused {
                    StatusRibbon(
                        status: .elevated,
                        message: PanelPauseCopy.message(isAutoPausedByLowPowerMode: coordinator.isAutoPausedByLowPowerMode),
                        actionTitle: "Resume",
                        action: {
                            coordinator.toggleSamplingPaused()
                        }
                    )
                    .padding(.bottom, Instrument.Space.xs)
                } else {
                    alertRibbons(coordinator.alertLog.visible)
                }
            }

            // Child 1: Scrollable 2-Column Tile Grid (auto-sizes when <= maxBody)
            tileGridBody(tiles: currentTiles)

            // Child 2: 24 pt Slim Footer
            PanelFooterBar(
                destination: .overview,
                hasBattery: hasBattery,
                isPaused: coordinator.isSamplingPaused,
                isPinned: isPinned,
                footerFact: PanelFooterFact.overview(network: coordinator.latestNetwork?.value),
                onTogglePause: {
                    coordinator.toggleSamplingPaused()
                },
                onOpenSettings: {
                    PanelChromeActions.openSettings(for: .overview, closeTransientIfUnpinned: !isPinned)
                }
            )
            .padding(.top, Instrument.Space.s)
        }
        .padding(.horizontal, Instrument.Space.xl)
        .padding(.top, topPadding)
        .padding(.bottom, bottomPadding)
        .frame(width: Instrument.Size.panelWidth)
        .background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: PanelContentHeightKey.self,
                    value: proxy.size.height > 0
                        ? min(max(proxy.size.height, 160.0), Instrument.Size.maxHeight)
                        : 0
                )
            }
        )
        .onAppear { coordinator.startProcessDemand() }
        .onDisappear { coordinator.stopProcessDemand() }
        .onReceive(NotificationCenter.default.publisher(for: .panelCommandReceived)) { notification in
            if let target = notification.userInfo?["destination"] as? PanelDestination, target != .overview {
                return
            }
            guard let cmd = notification.object as? PanelCommand else { return }
            handleCommand(cmd)
        }
        .sheet(isPresented: $isShowingGlossary) {
            GlossarySheetView(
                destination: .overview,
                enabledCategories: preferences.enabledCategories,
                hasBattery: hasBattery,
                onDismiss: { isShowingGlossary = false }
            )
        }
    }

    /// One line per alert. Three or more share a line, so the tiles keep their place.
    @ViewBuilder
    private func alertRibbons(_ alerts: [AlertRecord]) -> some View {
        if alerts.count > 2 {
            StatusRibbon(
                status: alerts.map(\.kind.severity).max() ?? .warning,
                message: "\(alerts.count) alerts: \(alerts.map(\.kind.title).joined(separator: ", "))",
                onDismiss: { alerts.forEach { coordinator.dismissAlert($0.kind) } }
            )
            .padding(.bottom, Instrument.Space.xs)
        } else {
            ForEach(alerts) { alert in
                StatusRibbon(
                    status: alert.kind.severity,
                    message: alert.statusText(now: Date()),
                    actionTitle: "Show",
                    action: { selectCategory(alert.kind.category) },
                    onDismiss: { coordinator.dismissAlert(alert.kind) }
                )
                .padding(.bottom, Instrument.Space.xs)
            }
        }
    }

    private var overviewTitleRow: some View {
        HStack(alignment: .center, spacing: Instrument.Space.xs) {
            Text("Overview")
                .font(Instrument.Typography.title)
                .foregroundColor(.primary)
                .lineLimit(1)

            Spacer(minLength: 4)

            HStack(spacing: Instrument.Space.xs) {
                Image(systemName: "clock")
                    .font(Instrument.Typography.icon(Instrument.Icon.small))
                    .foregroundStyle(.secondary)
                Text(uptimeSummaryText)
                    .font(Instrument.Typography.micro)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, Instrument.Space.s)
            .padding(.vertical, 3)
            .background(
                Capsule(style: .continuous)
                    .fill(Instrument.Surface.module)
            )
            .accessibilityElement(children: .combine)
            .accessibilityLabel(uptimeSummaryText)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Overview Title")
    }

    @ViewBuilder
    private func tileGridBody(tiles: [OverviewTileModel]) -> some View {
        if tiles.isEmpty {
            InsetEmptyState(
                systemImage: "square.grid.2x2",
                title: "No Categories Enabled",
                reason: "Enable at least one category in Settings to monitor system health."
            ) {
                Button("Open Settings…") {
                    PanelChromeActions.openSettings(for: .overview, closeTransientIfUnpinned: !isPinned)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            .padding(.vertical, Instrument.Space.m)
        } else {
            let bodyFits = (measuredBodyHeight ?? 0) <= scrollVisibleHeight + 0.5
            ScrollView(.vertical, showsIndicators: false) {
                // Rows of two. A tile left alone in the last row takes the full width.
                VStack(spacing: Instrument.Space.m) {
                    ForEach(Array(stride(from: 0, to: tiles.count, by: 2)), id: \.self) { start in
                        HStack(spacing: Instrument.Space.m) {
                            ForEach(tiles[start..<min(start + 2, tiles.count)]) { model in
                                tileButton(for: model)
                            }
                        }
                    }
                    if preferences.enabledCategories.contains(.cpu), !coordinator.isSamplingPaused {
                        BusiestAppsRow(processes: coordinator.latestProcesses?.value.topCPU) {
                            selectCategory(.cpu)
                        }
                    }
                }
                .padding(.vertical, Instrument.Space.xxs)
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(key: OverviewBodyHeightKey.self, value: proxy.size.height)
                    }
                )
            }
            .frame(idealHeight: measuredBodyHeight, maxHeight: measuredBodyHeight)
            .fixedSize(horizontal: false, vertical: measuredBodyHeight == nil)
            .scrollDisabled(bodyFits)
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(key: OverviewScrollVisibleHeightKey.self, value: proxy.size.height)
                }
            )
            .onPreferenceChange(OverviewBodyHeightKey.self) { height in
                if height > 0 && abs((measuredBodyHeight ?? -1) - height) > 0.5 {
                    measuredBodyHeight = height
                }
            }
            .onPreferenceChange(OverviewScrollVisibleHeightKey.self) { height in
                if height > 0 && abs(scrollVisibleHeight - height) > 0.5 {
                    scrollVisibleHeight = height
                }
            }
        }
    }

    @ViewBuilder
    private func tileButton(for model: OverviewTileModel) -> some View {
        let base = OverviewTile(model: model, visual: visual(for: model), note: note(for: model.category)) {
            selectCategory(model.category)
        }
        .focused($focusedCategory, equals: model.category)

        if focusedCategory == model.category {
            base.keyboardShortcut(.defaultAction)
        } else {
            base
        }
    }

    /// The category's own picture. CPU and Network keep the line graph.
    private func visual(for model: OverviewTileModel) -> CategoryVisual? {
        guard model.hasData else { return nil }
        switch model.category {
        case .cpu, .network:
            return nil
        case .memory:
            return (coordinator.latestMemory?.value).map(CategoryVisual.memory)
        case .gpu:
            return .columns(model.spark)
        case .thermal:
            let now = coordinator.latestThermal?.timestamp ?? Date()
            return .heat(
                points: coordinator.timedScalarHistory(for: .thermalPeakCelsius, duration: 280, referenceDate: now),
                duration: 280, slots: 24, now: now
            )
        case .fan:
            guard let fans = coordinator.latestFan?.value.fans, !fans.isEmpty else { return nil }
            return .fans(fans.enumerated().map { CategoryVisual.Fan($0.element, index: $0.offset) })
        case .disk:
            guard let boot = coordinator.latestDisk?.value.volumes.first(where: { $0.mountPoint == "/" }), boot.total > 0 else { return nil }
            return .capacity(Double(boot.used) / Double(boot.total))
        case .power:
            // A desktop Mac has no charge to show, so it keeps the line graph of its power use.
            guard let power = coordinator.latestPower?.value, power.hasBattery, let charge = power.charge else { return nil }
            return .battery(charge: charge, isCharging: power.state == .charging, symbol: nil)
        }
    }

    /// Second line for the tiles whose model has none, so every tile has the same height.
    private func note(for category: MetricCategory) -> String? {
        switch category {
        case .cpu:
            return (coordinator.latestCPU?.value.loadAverage?.oneMinute).map { String(format: "Load %.1f", $0) }
        case .gpu:
            return (coordinator.latestGPU?.value.coreCount).map { "\($0) cores" }
        case .thermal:
            return (coordinator.latestThermal?.value.pressure).map { "\($0.displayName) pressure" }
        case .fan:
            let count = coordinator.latestFan?.value.fans.count ?? 0
            return count > 0 ? "\(count) \(count == 1 ? "fan" : "fans")" : "This Mac has no fans"
        case .memory, .network, .disk, .power:
            return nil
        }
    }

    internal func selectCategory(_ category: MetricCategory) {
        if let onSelectCategory {
            onSelectCategory(category)
        } else {
            panelController.swap(to: .category(category), from: .overview)
        }
    }

    private func closePanel() {
        if isPinned {
            panelController.unpin(destination: .overview)
        } else {
            panelController.close()
        }
    }

    private func handleCommand(_ cmd: PanelCommand) {
        switch cmd {
        case .selectDestination(let idx):
            let items = PanelDestination.strip(enabled: preferences.enabledCategories)
            if idx >= 0 && idx < items.count, items[idx] != .overview {
                panelController.swap(to: items[idx], from: .overview)
            }
        case .nextDestination:
            let ordered = PanelDestination.orderedCategories(enabled: preferences.enabledCategories)
            let next = PanelDestination.overview.neighbor(offset: 1, in: ordered)
            if next != .overview {
                panelController.swap(to: next, from: .overview)
            }
        case .previousDestination:
            let ordered = PanelDestination.orderedCategories(enabled: preferences.enabledCategories)
            let prev = PanelDestination.overview.neighbor(offset: -1, in: ordered)
            if prev != .overview {
                panelController.swap(to: prev, from: .overview)
            }
        case .togglePin:
            panelController.togglePin(for: .overview)
        case .openPreferences:
            PanelChromeActions.openSettings(for: .overview, closeTransientIfUnpinned: !isPinned)
        case .quit:
            PanelChromeActions.quitApp()
        case .close:
            closePanel()
        case .showGlossary:
            isShowingGlossary = true
        case .previousPage, .nextPage:
            break
        }
    }
}

/// The apps using the most CPU, busiest first. No numbers: the CPU panel lists them.
struct BusiestAppsRow: View {
    /// Nil until the first process sample arrives.
    let processes: [ProcessInfoItem]?
    let action: () -> Void

    @State private var isHovered = false

    static func busiest(_ processes: [ProcessInfoItem]) -> [ProcessInfoItem] {
        Array(processes.filter { $0.cpuPercent >= 1 }.prefix(3))
    }

    var body: some View {
        let apps = processes.map(Self.busiest) ?? []
        Button(action: action) {
            VStack(alignment: .leading, spacing: Instrument.Space.s) {
                Text("Busiest Now")
                    .font(Instrument.Typography.captionStrong)
                    .foregroundStyle(.secondary)
                HStack(spacing: Instrument.Space.m) {
                    if apps.isEmpty {
                        Text(processes == nil ? "Measuring apps…" : "No app is working hard.")
                            .font(Instrument.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(apps, id: \.pid) { app in
                        HStack(spacing: Instrument.Space.xs) {
                            ProcessIconView(pid: app.pid, bundleID: app.bundleID, appPath: app.appPath)
                            Text(app.name)
                                .font(Instrument.Typography.body)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 16)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, Instrument.Space.m)
            .cardBackground(isHovered: isHovered)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Busiest apps")
        .accessibilityValue(apps.isEmpty ? "None" : apps.map(\.name).joined(separator: ", "))
        .accessibilityHint("Opens CPU")
        .accessibilityAddTraits(.isButton)
    }
}

/// Individual category summary tile rendered in `OverviewView`'s 2-column grid.
public struct OverviewTile: View {
    public let model: OverviewTileModel
    public let visual: CategoryVisual?
    public let note: String?
    public let action: () -> Void

    @State private var isHovered: Bool = false

    public init(
        model: OverviewTileModel,
        visual: CategoryVisual? = nil,
        note: String? = nil,
        action: @escaping () -> Void
    ) {
        self.model = model
        self.visual = visual
        self.note = note
        self.action = action
    }

    private var accentColor: Color {
        CategoryPalette.tint(for: model.category)
    }

    private var isUnavailable: Bool {
        if case .unavailable = model.availability { return true }
        return false
    }

    private var unavailableReason: String? {
        model.availability?.unavailableReason
    }

    public var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: Instrument.Space.xs) {
                headerRow
                valueRow
                bottomZone
            }
            .padding(.horizontal, 10)
            .padding(.vertical, Instrument.Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardBackground(isHovered: isHovered)
            .contentShape(RoundedRectangle(cornerRadius: Instrument.Radius.module, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabelText)
        .accessibilityHint("Opens \(model.displayName) details")
    }

    private var headerRow: some View {
        HStack(spacing: Instrument.Space.xs) {
            Image(systemName: model.symbolName)
                // The battery symbol is drawn twice as wide as the others.
                .font(Instrument.Typography.icon(model.symbolName.hasPrefix("battery") ? 8 : Instrument.Icon.regular, weight: .medium))
                .foregroundColor(isUnavailable ? .secondary : accentColor)
                .frame(width: 15, alignment: .center)

            Text(model.displayName)
                .font(Instrument.Typography.captionStrong)
                .foregroundColor(.secondary)
                .lineLimit(1)

            Spacer(minLength: 4)

            if isUnavailable {
                Image(systemName: "info.circle")
                    .font(Instrument.Typography.icon(Instrument.Icon.small))
                    .foregroundStyle(.secondary)
            } else if !model.status.isQuiet {
                // Shown only when something needs attention, so it stands out.
                Circle()
                    .fill(CategoryPalette.statusColor(for: model.status))
                    .frame(width: 6, height: 6)
            }
        }
        // Symbols differ in height; the tiles must not.
        .frame(height: 14)
    }

    private var valueRow: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: Instrument.Space.xxs) {
                Text(model.headline)
                    .font(Instrument.Typography.tileValue)
                    .padding(.leading, Instrument.opticalInset(for: model.headline, size: 22))
                    .foregroundColor(model.hasData ? .primary : .secondary.opacity(0.6))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                if !model.unit.isEmpty {
                    Text(model.unit)
                        .font(Instrument.Typography.captionMedium)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }

            // Always takes its line, so tiles in a row line up.
            Text(secondaryText ?? " ")
                .font(Instrument.Typography.micro)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private var bottomZone: some View {
        if let reason = unavailableReason {
            HStack(spacing: Instrument.Space.xxs) {
                Text(reason)
                    .font(Instrument.Typography.micro)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .frame(height: 24, alignment: .leading)
        } else if let visual {
            CategoryVisualView(visual: visual, isCompact: true)
                .frame(height: 24)
        } else if model.category == .fan, model.hasData {
            Color.clear.frame(height: 24) // Fanless: nothing to plot.
        } else {
            OverviewSparkline(
                values: model.spark,
                color: accentColor,
                // A calm CPU should look calm, so its graph never zooms in past 40%.
                minimumTop: model.category == .cpu ? 40 : nil
            )
                .frame(height: 24)
        }
    }

    private var secondaryText: String? {
        if let secondary = model.secondaryText, !secondary.isEmpty { return secondary }
        return model.hasData ? note : nil
    }

    private var accessibilityLabelText: String {
        if let reason = unavailableReason {
            return "\(model.displayName), unavailable: \(reason)"
        }
        if !model.hasData {
            return "\(model.displayName), awaiting sample"
        }
        let main = model.unit.isEmpty ? model.headline : "\(model.headline) \(model.unit)"
        if let secondary = secondaryText {
            return "\(model.displayName), \(main), \(secondary)"
        }
        return "\(model.displayName), \(main)"
    }
}

/// 24 pt smoothed sparkline drawn with `LiveChartMath` for Overview tiles.
private struct OverviewSparkline: View {
    let values: [Double]
    let color: Color
    /// When set, the graph starts at zero and its top is at least this high.
    var minimumTop: Double?

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            guard w > 1, h > 1 else { return }

            let finite = values.filter(\.isFinite)
            guard finite.count >= 2 else {
                var baseline = Path()
                baseline.move(to: CGPoint(x: 0, y: h - 2))
                baseline.addLine(to: CGPoint(x: w, y: h - 2))
                context.stroke(baseline, with: .color(color.opacity(0.2)), lineWidth: 1.0)
                return
            }

            let minVal = minimumTop == nil ? finite.min() ?? 0 : 0
            let maxVal = max(finite.max() ?? 1, minimumTop ?? -.infinity)
            let span = max(1e-6, maxVal - minVal)
            let isFlat = (maxVal - minVal) < 1e-6

            let dx = w / CGFloat(finite.count - 1)
            let topInset: CGFloat = 2
            let bottomInset: CGFloat = 2
            let usableHeight = max(1, h - topInset - bottomInset)

            let points = finite.enumerated().map { idx, val in
                let normalized = isFlat ? 0.5 : (val - minVal) / span
                let y = h - bottomInset - (usableHeight * CGFloat(normalized))
                return LiveChartMath.Point2D(x: Double(CGFloat(idx) * dx), y: Double(y))
            }

            let segments = LiveChartMath.smoothSegments(points: points)
            var strokePath = Path()
            if let first = segments.first {
                strokePath.move(to: CGPoint(x: first.start.x, y: first.start.y))
                for seg in segments {
                    strokePath.addCurve(
                        to: CGPoint(x: seg.end.x, y: seg.end.y),
                        control1: CGPoint(x: seg.control1.x, y: seg.control1.y),
                        control2: CGPoint(x: seg.control2.x, y: seg.control2.y)
                    )
                }
            }

            var fillPath = strokePath
            if let last = points.last, let first = points.first {
                fillPath.addLine(to: CGPoint(x: last.x, y: h))
                fillPath.addLine(to: CGPoint(x: first.x, y: h))
                fillPath.closeSubpath()
                context.fill(
                    fillPath,
                    with: .linearGradient(
                        Gradient(colors: [color.opacity(0.22), color.opacity(0.02)]),
                        startPoint: CGPoint(x: 0, y: 0),
                        endPoint: CGPoint(x: 0, y: h)
                    )
                )
            }

            context.stroke(
                strokePath,
                with: .color(color.opacity(0.9)),
                style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
            )
        }
    }
}

// MARK: - Bounded 3-Child Stack Layout (Header, Scrollable Grid, Pinned Footer)

private struct OverviewStackLayout: Layout {
    let maxHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? Instrument.Size.panelWidth
        guard subviews.count == 3 else { return .zero }
        let topSize = subviews[0].sizeThatFits(ProposedViewSize(width: width, height: nil))
        let footerSize = subviews[2].sizeThatFits(ProposedViewSize(width: width, height: nil))
        let maxBody = max(60.0, maxHeight - topSize.height - footerSize.height)
        let bodyIdeal = subviews[1].sizeThatFits(ProposedViewSize(width: width, height: nil))
        let clampedBody = min(bodyIdeal.height, maxBody)
        return CGSize(width: width, height: topSize.height + clampedBody + footerSize.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let width = bounds.width
        let topSize = subviews[0].sizeThatFits(ProposedViewSize(width: width, height: nil))
        let footerSize = subviews[2].sizeThatFits(ProposedViewSize(width: width, height: nil))
        let maxBody = max(60.0, maxHeight - topSize.height - footerSize.height)
        let bodyIdeal = subviews[1].sizeThatFits(ProposedViewSize(width: width, height: nil))
        let clampedBody = min(bodyIdeal.height, maxBody)

        subviews[0].place(
            at: bounds.origin,
            proposal: ProposedViewSize(width: width, height: topSize.height)
        )
        subviews[1].place(
            at: CGPoint(x: bounds.minX, y: bounds.minY + topSize.height),
            proposal: ProposedViewSize(width: width, height: clampedBody)
        )
        subviews[2].place(
            at: CGPoint(x: bounds.minX, y: bounds.minY + topSize.height + clampedBody),
            proposal: ProposedViewSize(width: width, height: footerSize.height)
        )
    }
}

private struct OverviewBodyHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 {
            value = next
        }
    }
}

private struct OverviewScrollVisibleHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 {
            value = next
        }
    }
}
