import SwiftUI
import AppKit
import iStatsCore

/// State and actions of the first-run window.
@MainActor
public final class WelcomeFlowModel: ObservableObject {
    /// `nil` keeps the current menu bar, so looking at this window again changes nothing by itself.
    @Published public var selectedPreset: MenuBarPreset?
    @Published public private(set) var launchAtLogin: Bool

    public let store: PreferencesStore
    public let coordinator: MetricsCoordinator
    private let explicitHasBattery: Bool?
    private let explicitHasFans: Bool?
    private let applyLaunchAtLogin: (Bool) -> Bool
    public var onComplete: (() -> Void)?

    public init(
        store: PreferencesStore = .shared,
        coordinator: MetricsCoordinator = .shared,
        hasBattery: Bool? = nil,
        hasFans: Bool? = nil,
        applyLaunchAtLogin: @escaping (Bool) -> Bool = { LaunchAtLoginManager.shared.setLaunchAtLogin(enabled: $0) },
        onComplete: (() -> Void)? = nil
    ) {
        self.store = store
        self.coordinator = coordinator
        self.explicitHasBattery = hasBattery
        self.explicitHasFans = hasFans
        self.selectedPreset = store.hasCompletedOnboarding ? nil : .quiet
        // Shows the current setting; only the user's own click changes it.
        self.launchAtLogin = store.launchAtLogin
        self.applyLaunchAtLogin = applyLaunchAtLogin
        self.onComplete = onComplete
    }

    public var hasBattery: Bool {
        explicitHasBattery ?? (coordinator.latestPower?.value.hasBattery ?? true)
    }

    public var hasFans: Bool {
        if let explicitHasFans { return explicitHasFans }
        guard let fan = coordinator.latestFan?.value else { return true }
        return !fan.isFanless && !fan.fans.isEmpty
    }

    public func setLaunchAtLoginByUser(_ enabled: Bool) {
        launchAtLogin = enabled
        store.launchAtLogin = enabled
        _ = applyLaunchAtLogin(enabled)
    }

    /// Applies the chosen menu bar and closes the window.
    public func applyAndFinish() {
        if let selectedPreset {
            store.applyOnboarding(
                preset: selectedPreset,
                appearance: store.menuBarAppearance,
                hasBattery: hasBattery,
                hasFans: hasFans
            )
        }
        onComplete?()
    }
}

/// First run on one screen: what iStats shows, how it looks in the menu bar, and whether it opens at login.
public struct WelcomeView: View {
    public static let windowSize = CGSize(width: 540, height: 530)

    @ObservedObject public var model: WelcomeFlowModel
    @Environment(\.colorScheme) private var colorScheme

    public init(model: WelcomeFlowModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Instrument.Space.xxxl) {
            HStack(spacing: 28) {
                rings
                VStack(alignment: .leading, spacing: Instrument.Space.m) {
                    Text("How your Mac is doing, and what just happened")
                        .font(.title2.weight(.semibold))
                    Text("Three rings show CPU, memory and graphics, with the temperature in the middle. Click one, then point at its graph to see an earlier moment and which apps were busy.")
                        .foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: Instrument.Space.m) {
                Text("In the menu bar").font(.headline)
                ForEach(MenuBarPreset.allCases) { choice($0) }
            }

            Spacer(minLength: 0)

            HStack {
                VStack(alignment: .leading, spacing: Instrument.Space.xs) {
                    Toggle("Open at login", isOn: Binding(get: { model.launchAtLogin }, set: model.setLaunchAtLoginByUser))
                        .toggleStyle(.checkbox)
                    Text("Readings stay in memory and never leave your Mac.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Start iStats") { model.applyAndFinish() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(28)
        .frame(width: Self.windowSize.width, height: Self.windowSize.height)
    }

    /// The popover's own rings with example readings.
    private var rings: some View {
        ZStack {
            Ring(category: .cpu, fraction: 0.42, lineWidth: 11).frame(width: 132, height: 132)
            Ring(category: .memory, fraction: 0.68, lineWidth: 11).frame(width: 104, height: 104)
            Ring(category: .gpu, fraction: 0.23, lineWidth: 11).frame(width: 76, height: 76)
            Text(LaneReadout.degrees(48, model.store))
                .font(Instrument.Typography.captionStrong)
        }
        .accessibilityHidden(true)
    }

    private func choice(_ preset: MenuBarPreset) -> some View {
        let isSelected = model.selectedPreset == preset
        return Button { model.selectedPreset = preset } label: {
            // Eight widgets need the whole width, so they go under the text.
            let layout = preset == .everything
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Instrument.Space.m))
                : AnyLayout(HStackLayout(spacing: Instrument.Space.l))
            layout {
                VStack(alignment: .leading, spacing: Instrument.Space.xxs) {
                    Text(preset.title).fontWeight(.medium)
                    Text(preset.summary)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                preview(preset)
            }
            .padding(.vertical, Instrument.Space.m)
            .padding(.horizontal, Instrument.Space.l)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(Instrument.Surface.module, in: RoundedRectangle(cornerRadius: Instrument.Radius.control))
            .overlay {
                RoundedRectangle(cornerRadius: Instrument.Radius.control)
                    .strokeBorder(Color.accentColor, lineWidth: isSelected ? 2 : 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private func preview(_ preset: MenuBarPreset) -> some View {
        if preset == .quiet {
            Image(nsImage: QuietItem.example.image(appearance: model.store.menuBarAppearance))
                .renderingMode(.template)
        } else {
            HStack(spacing: Instrument.Space.s) {
                ForEach(preset.configs(hasBattery: model.hasBattery, hasFans: model.hasFans)) { config in
                    if let entry = WidgetCatalog.entry(for: config.category, style: config.style, hasBattery: model.hasBattery) {
                        WidgetPreview(
                            config: config,
                            snapshot: entry.sampleSnapshot(hasBattery: model.hasBattery),
                            options: MenuBarIconRenderer.options(model.store),
                            colorScheme: colorScheme,
                            showBackdrop: false
                        )
                    }
                }
            }
        }
    }
}
