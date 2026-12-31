import Combine
import SwiftUI
import iStatsCore

/// The Disk picture on real readings.
@MainActor
final class DriveFeed: ObservableObject {
    @Published private(set) var reading: DriveReading?

    private let coordinator: MetricsCoordinator
    private let preferences: PreferencesStore
    private let watch: PanelWatch

    init(coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        self.coordinator = coordinator
        self.preferences = preferences
        watch = PanelWatch([coordinator.diskChanges, preferences.changes])
        watch.update = { [weak self] in self?.update() }
        update()
    }

    func setSeen(_ seen: Bool) { watch.setSeen(seen) }

    private func update() {
        guard let sample = coordinator.latestDisk else { return }
        let next = DriveReading(
            sample: sample, history: coordinator.diskHistory, interval: preferences.refreshInterval,
            fullPercent: preferences.alertRule(for: .disk).threshold, standard: preferences.byteUnitStandard)
        if next != reading { reading = next }
    }
}

/// Who reads and writes most, for `PairedBars`.
struct DiskUsers: Equatable {
    struct Row: Equatable, Identifiable {
        let id: String
        let name: String
        let path: String?
        let read: Double
        let write: Double
        /// All of macOS together, which has no app card.
        var isMacOS: Bool { id.isEmpty }
    }

    let rows: [Row]
    static let count = 3

    /// The three busiest apps, and everything that belongs to macOS as one row. A process of macOS that is among the three
    /// has a row of its own and is not counted twice.
    init(_ sample: ProcessSample) {
        let busy = sample.apps.filter { $0.diskBytesPerSec > 0 }
            .sorted { ($0.diskBytesPerSec, $1.name) > ($1.diskBytesPerSec, $0.name) }
        let named = busy.prefix(Self.count), rest = busy.dropFirst(Self.count).filter { $0.owner == .system }
        var rows = named.map { Row(id: $0.id, name: $0.name, path: $0.appPath, read: $0.diskReadBytesPerSec, write: $0.diskWriteBytesPerSec) }
        if !rest.isEmpty {
            rows.append(Row(
                id: "", name: "macOS", path: nil, read: rest.reduce(0) { $0 + $1.diskReadBytesPerSec }, write: rest.reduce(0) { $0 + $1.diskWriteBytesPerSec }))
        }
        self.rows = rows
    }

    /// "52", "9", "1.1", "0": the heading names the unit.
    static func text(_ bytesPerSec: Double, _ standard: Units.ByteUnitStandard) -> String {
        let text = AppText.value(bytesPerSec, of: .disk, standard: standard, width: .column).replacingOccurrences(of: " M", with: "")
        return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
    }
}

@MainActor
final class DiskNowFeed: ObservableObject {
    /// Nil until the apps were read.
    @Published private(set) var users: DiskUsers?
    /// "48 GB", or that macOS does not say.
    @Published private(set) var purgeable = ""
    @Published private(set) var standard = Units.ByteUnitStandard.si

    private let coordinator: MetricsCoordinator
    private let preferences: PreferencesStore
    private let watch: PanelWatch

    init(coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        self.coordinator = coordinator
        self.preferences = preferences
        watch = PanelWatch([coordinator.diskChanges, coordinator.appChanges, preferences.changes])
        watch.update = { [weak self] in self?.update() }
        update()
    }

    func setSeen(_ seen: Bool) { watch.setSeen(seen) }

    private func update() {
        let users = coordinator.latestProcesses.map { DiskUsers($0.value) }
        if users != self.users { self.users = users }
        let volume = coordinator.latestDisk?.value.volumes.first { $0.mountPoint == "/" }
        let purgeable = volume?.purgeable.map(DriveReading.size) ?? "Not reported"
        if purgeable != self.purgeable { self.purgeable = purgeable }
        if standard != preferences.byteUnitStandard { standard = preferences.byteUnitStandard }
    }
}

/// One drive on Volumes.
struct DriveCard: Equatable, Identifiable {
    let id: String
    let name: String
    let isStartup: Bool
    /// Only what macOS mounts under /Volumes, never a part of the system.
    let canEject: Bool
    /// From 0 to 1, without the space that macOS can clear, as in the picture.
    let used: Double
    let isNearlyFull: Bool
    let sentence: String

    init(_ volume: VolumeCapacity, fullPercent: Double) {
        id = volume.mountPoint
        name = volume.name
        isStartup = volume.mountPoint == "/"
        canEject = volume.mountPoint.hasPrefix("/Volumes/")
        used = volume.total > 0 ? min(1, Double(volume.usedWithoutPurgeable) / Double(volume.total)) : 0
        isNearlyFull = volume.total > 0 && Double(volume.used) / Double(volume.total) * 100 >= fullPercent
        sentence = volume.total > 0
            ? "\(Int((used * 100).rounded()))% used. \(DriveReading.size(volume.free)) free of \(DriveReading.size(volume.total))." : "Its size cannot be read."
    }

    static func cards(_ sample: DiskSample, fullPercent: Double) -> [DriveCard] {
        sample.volumes.filter { !$0.isHidden }.map { DriveCard($0, fullPercent: fullPercent) }
    }
}

/// Health and activity of the built-in SSD.
struct DriveHealthReading: Equatable {
    struct Row: Equatable { let name: String, value: String }
    /// Empty if the drive does not report it.
    let health: [Row]
    let activity: [Row]

    init(_ sample: DiskSample, unit: Units.TemperatureUnit) {
        health = sample.health.map { health in
            [
                Row(name: "Condition", value: health.needsAttention ? "Needs attention" : "Good"),
                Row(name: "Wear", value: "\(health.percentageUsed)% used"),
                Row(name: "Data written", value: DriveReading.size(health.bytesWritten)),
                Row(name: "Powered on", value: DiskPanel.powerOnText(hours: health.powerOnHours)),
            ] + (health.temperatureCelsius.map { [Row(name: "Temperature", value: TemperatureReading.degrees(Double($0), unit))] } ?? [])
        } ?? []
        func often(_ count: Double?) -> String {
            count.flatMap { $0.isFinite && $0 >= 0 ? "\(Units.groupedCount(Int($0.rounded()))) a second" : nil } ?? "Not reported"
        }
        activity = [Row(name: "Reads", value: often(sample.io?.readOpsPerSec)), Row(name: "Writes", value: often(sample.io?.writeOpsPerSec))]
    }
}

/// Follows the disk readings for one tab.
@MainActor
final class DiskCardFeed<Reading: Equatable>: ObservableObject {
    @Published private(set) var reading: Reading?
    private let make: @MainActor (DiskSample) -> Reading
    private let coordinator: MetricsCoordinator
    private let watch: PanelWatch

    init(coordinator: MetricsCoordinator, preferences: PreferencesStore, make: @escaping @MainActor (DiskSample) -> Reading) {
        self.make = make
        self.coordinator = coordinator
        watch = PanelWatch([coordinator.diskChanges, preferences.changes])
        watch.update = { [weak self] in self?.update() }
        update()
    }

    func setSeen(_ seen: Bool) { watch.setSeen(seen) }

    private func update() {
        guard let sample = coordinator.latestDisk?.value else { return }
        let next = make(sample)
        if next != reading { reading = next }
    }
}

/// Ejects drives, one after the other or several at once, and remembers how that went while the tab is open.
@MainActor
final class DriveEjector: ObservableObject {
    enum Result: Equatable { case busy(String), done(String), failed(String) }

    /// By mount point.
    @Published private(set) var results: [String: Result] = [:]
    /// Tests put their own here, so that no real drive is ever touched.
    private let unmount: @Sendable (URL) throws -> Void

    init(unmount: @escaping @Sendable (URL) throws -> Void = { try NSWorkspace.shared.unmountAndEjectDevice(at: $0) }) { self.unmount = unmount }

    func eject(_ drive: DriveCard) {
        guard drive.canEject else { return }
        if case .busy = results[drive.id] { return }
        results[drive.id] = .busy(drive.name)
        let url = URL(fileURLWithPath: drive.id), name = drive.name, id = drive.id, unmount = unmount
        // It waits until everything is written, so it runs off the main actor.
        Task.detached(priority: .userInitiated) {
            let result: Result
            do {
                try unmount(url)
                result = .done("\(name) is safe to unplug.")
            } catch {
                result = .failed("Could not eject \(name). It may be in use.")
            }
            await MainActor.run { self.results[id] = result }
        }
    }

    /// A drive that came back is no longer safe to unplug.
    func forget(_ gone: [String]) {
        for id in gone { if case .done = results[id] { results[id] = nil } }
    }

    /// What to say about drives that are no longer there.
    func farewells(without shown: [DriveCard]) -> [String] {
        results.filter { id, _ in !shown.contains { $0.id == id } }.sorted { $0.key < $1.key }
            .compactMap { if case .done(let text) = $0.value { return text } else { return nil } }
    }
}
