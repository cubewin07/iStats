import Foundation
import ServiceManagement
import os.log
import iStatsCore

/// Manages macOS system login item registration via ServiceManagement `SMAppService` (Requirements 11.4, 11.5).
///
/// In macOS 13+, `SMAppService.mainApp` provides a native, modern, sandboxed-compatible
/// and non-sandboxed API for registering the main application bundle to launch automatically at user login.
/// Any errors (such as when running in an unbundled test environment) are caught and logged gracefully.
@MainActor
public final class LaunchAtLoginManager: ObservableObject {
    public static let shared = LaunchAtLoginManager()

    private let logger = Logger(subsystem: "com.istats.app", category: "LaunchAtLogin")

    @Published public private(set) var status: SMAppService.Status = .notRegistered
    @Published public private(set) var isRegistered: Bool = false

    enum LaunchAction: Equatable { case none, register, turnOff }

    private static let registeredBuildKey = "iStats.loginItemRegisteredBuild"

    public init() {
        refreshStatus()
    }

    /// What to do at launch when the setting is on. macOS has the last word: a login item the user removed
    /// or switched off in System Settings is not put back. A new or moved copy of the app does register
    /// again, because macOS can lose track of it.
    static func launchAction(
        isWanted: Bool,
        status: SMAppService.Status,
        registeredBuild: String?,
        currentBuild: String
    ) -> LaunchAction {
        guard isWanted, status == .notRegistered || status == .notFound else { return .none }
        return registeredBuild == currentBuild ? .turnOff : .register
    }

    private static var currentBuild: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? ""
        let build = info?["CFBundleVersion"] as? String ?? ""
        return "\(version) (\(build)) \(Bundle.main.bundlePath)"
    }

    /// Brings the login item and the setting back in step at launch.
    public func reconcileAtLaunch(store: PreferencesStore, defaults: UserDefaults = .standard) {
        refreshStatus()
        switch Self.launchAction(
            isWanted: store.launchAtLogin,
            status: status,
            registeredBuild: defaults.string(forKey: Self.registeredBuildKey),
            currentBuild: Self.currentBuild
        ) {
        case .none: break
        case .register: setLaunchAtLogin(enabled: true)
        case .turnOff: store.launchAtLogin = false
        }
    }

    /// Queries the current `SMAppService` status for the main application bundle.
    public func refreshStatus() {
        let currentStatus = SMAppService.mainApp.status
        self.status = currentStatus
        self.isRegistered = (currentStatus == .enabled)
    }

    /// Configures the application to launch automatically at user login.
    /// - Parameter enabled: `true` to register with `SMAppService`, `false` to unregister.
    /// - Returns: `true` if the operation succeeded or matched desired state, `false` if an error occurred.
    @discardableResult
    public func setLaunchAtLogin(enabled: Bool) -> Bool {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                    logger.info("Successfully registered iStats as login item with SMAppService.")
                }
                UserDefaults.standard.set(Self.currentBuild, forKey: Self.registeredBuildKey)
            } else {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                    logger.info("Successfully unregistered iStats from SMAppService.")
                }
            }
            refreshStatus()
            return true
        } catch {
            logger.warning("SMAppService launch-at-login update failed gracefully (e.g. unbundled test environment): \(error.localizedDescription)")
            refreshStatus()
            return false
        }
    }
}
