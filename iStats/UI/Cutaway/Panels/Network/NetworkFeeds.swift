import Combine
import SwiftUI
import iStatsCore

/// The Network picture on real readings: five minutes of traffic, and the way to the internet.
@MainActor
final class NetworkFeed: ObservableObject {
    @Published private(set) var reading: NetworkReading?

    private let coordinator: MetricsCoordinator
    private let preferences: PreferencesStore
    private let watch: PanelWatch

    init(coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        self.coordinator = coordinator
        self.preferences = preferences
        watch = PanelWatch([coordinator.networkChanges, preferences.changes])
        watch.update = { [weak self] in self?.update() }
        update()
    }

    func setSeen(_ seen: Bool) { watch.setSeen(seen) }

    private func update() {
        guard let sample = coordinator.latestNetwork else { return }
        // The samples themselves are kept for a minute only. A little more than five, so that the lines enter at the edge.
        let duration = NetworkReading.seconds + 10, chosen = sample.value.chosen(preferences.networkInterfaceSelection)?.interfaceName
        let history = chosen.map { coordinator.timedInterfaceHistory(for: $0, duration: duration, referenceDate: sample.timestamp) }
            ?? coordinator.timedDualScalarHistory(
                primary: .networkInBytesPerSec, secondary: .networkOutBytesPerSec, duration: duration, referenceDate: sample.timestamp)
        let next = NetworkReading(
            sample: sample, history: history, interface: chosen, interval: preferences.refreshInterval, unit: preferences.networkUnit,
            standard: preferences.byteUnitStandard)
        if next != reading { reading = next }
    }
}

/// The three cards of Now.
struct NetworkNowReading: Equatable {
    /// One of the three uses in "Good enough for".
    struct Use: Equatable {
        enum Mark { case good, notGood, open }
        let name: String
        let words: String
        let mark: Mark
    }

    let response: ResponseReading
    /// "14 ms now", or why there is no number.
    let delay: String
    let sentence: String
    let uses: [Use]
    /// "Since 09:12" and "8.2 GB down, 1.1 GB up".
    let totals: (name: String, value: String)
    let address: String?

    static func == (a: Self, b: Self) -> Bool {
        a.response == b.response && a.delay == b.delay && a.sentence == b.sentence && a.uses == b.uses && a.totals == b.totals && a.address == b.address
    }

    init(
        _ sample: Sample<NetworkSample>, responses: ResponseLog, fastestDownload: Double?, since: Date?, interface: String?,
        unit: Units.NetworkUnit, standard: Units.ByteUnitStandard, isPaused: Bool = false, clock: (Date) -> String = { HeatDay.clock($0) }
    ) {
        let net = sample.value, chosen = net.chosen(interface), health = NetworkConnectionEvaluator.fallbackHealth(for: net)
        response = responses.reading(at: sample.timestamp)
        let route = NetworkReading(sample: sample, history: [], interface: interface).route
        switch route {
        case .online(let ms?): delay = Self.milliseconds(ms) + (isPaused ? "" : " now")
        case .online: delay = "Not measured"
        case .checking: delay = "Checking"
        case .noInternet: delay = "No answer"
        case .notConnected, .wifiOff: delay = "Offline"
        }
        let past = response.sentence(clock: clock)
        switch route {
        case .wifiOff: sentence = "Wi-Fi is turned off, so there is nothing to measure."
        case .notConnected: sentence = "This Mac has no network, so there is nothing to measure."
        case .noInternet: sentence = past ?? "The network is there, but the internet does not answer."
        case .checking: sentence = past ?? "The next check is on its way."
        case .online: sentence = past ?? "This network does not answer the checks. That says nothing about its speed."
        }

        // An answer from some time ago says nothing about now.
        let isStale = route == .checking && !health.isProbing
        let fitness = isStale
            ? ConnectionFitness(latencyMs: nil, lossPercent: nil, jitterMs: nil, fastestDownload: fastestDownload)
            : ConnectionFitness(health: health, fastestDownload: fastestDownload)
        func use(_ name: String, _ verdict: ConnectionFitness.Verdict, _ good: String) -> Use {
            let mark: Use.Mark = switch verdict {
            case .good: .good
            case .notGood: .notGood
            case .notSeenYet, .unknown: .open
            }
            // The network is there: "offline" would say something else than the lines above.
            let isSilent = verdict == .notGood(.offline) && route == .noInternet
            // Until there are enough checks to tell, and not for good.
            let isComing = verdict == .unknown && (route == .checking || health.latencyMs != nil)
            return Use(
                name: name, words: verdict == .good ? good : isSilent ? "no answer" : isComing ? "Checking" : PanelSentences.fitness(verdict), mark: mark)
        }
        let loss = health.packetLossPercent
        let speed = Units.rateComponents(fastestDownload ?? 0, unit: unit, standard: standard)
        uses = [
            use("Video calls", fitness.videoCalls, "\(Self.milliseconds(health.latencyMs ?? 0)) delay"),
            use("Online games", fitness.onlineGames, loss <= 0 ? "nothing lost" : String(format: "%.1f%% lost", loss)),
            use("4K video", fitness.video4K, "\(Int(speed.value.rounded())) \(speed.unit) seen"),
        ]

        let start = since ?? sample.timestamp
        let day = Calendar.current.isDate(start, inSameDayAs: sample.timestamp) ? "" : start.formatted(.dateTime.day().month(.abbreviated)) + ", "
        func size(_ bytes: UInt64) -> String { Units.formatBytesCompact(bytes, standard: standard) }
        totals = ("Since \(day)\(clock(start))", "\(size(chosen?.totalBytesIn ?? net.totalBytesIn)) down, \(size(chosen?.totalBytesOut ?? net.totalBytesOut)) up")
        // The address belongs to the connection on show, never to another one.
        address = chosen.map(\.ipv4Address) ?? net.localIPv4
    }

    static func milliseconds(_ value: Double) -> String { value > 0 && value < 0.5 ? "<1 ms" : "\(Int(value.rounded())) ms" }
}

/// Everything on Connection.
struct NetworkConnectionReading: Equatable {
    struct Row: Equatable, Identifiable {
        let name: String
        let value: String
        var term: MetricTerm?
        var copies: String?
        var id: String { name }
    }

    /// Empty without Wi-Fi, with the reason in `signalNote`.
    let signal: [Row]
    let signalNote: String?
    let route: [Row]
    let interfaces: [Row]

    init(_ net: NetworkSample, interface: String?, unit: Units.NetworkUnit, standard: Units.ByteUnitStandard) {
        let chosen = net.chosen(interface)
        let kind = chosen?.type ?? net.primaryType ?? (net.wifiDetails != nil ? .wifi : .other)
        let isOffline = !NetworkConnectionEvaluator.fallbackHealth(for: net).isPathSatisfied
        let missing = "Not reported"
        if kind == .wifi, let wifi = net.wifiDetails {
            func number(_ value: Int?, _ unit: String) -> String { value.map { "\($0)".replacingOccurrences(of: "-", with: "−") + " " + unit } ?? missing }
            signal = [
                Row(name: "Quality", value: wifi.signalPercent.map { "\($0)%, \(wifi.qualityRating?.lowercased() ?? "")" } ?? missing),
                Row(name: "Strength", value: number(wifi.rssi, "dBm"), term: .rssi),
                Row(name: "Noise", value: number(wifi.noise, "dBm")),
                Row(name: "Signal to noise", value: number(wifi.snr, "dB"), term: .snr),
                Row(name: "Link speed", value: wifi.txRate.map { "\(Units.groupedCount(Int($0.rounded()))) Mbps" } ?? missing),
                Row(name: "Channel", value: wifi.channel.map { "\($0)" + (wifi.band.map { ", \($0)" } ?? "") } ?? missing),
            ]
            signalNote = nil
        } else {
            signal = []
            signalNote = net.isWiFiOff == true ? "Wi-Fi is turned off."
                : isOffline ? "This Mac has no network."
                : kind == .wifi || kind == .other ? "macOS does not report the Wi-Fi signal right now."
                : "This Mac is connected by \(kind.displayName), not by Wi-Fi."
        }
        let used = chosen?.interfaceName ?? net.primaryInterface
        // Router and name server are those of the whole Mac, whichever interface was chosen.
        route = [
            Row(name: "Gateway", value: net.gatewayIPv4 ?? missing, copies: net.gatewayIPv4),
            Row(name: "DNS", value: net.primaryDNS ?? missing, copies: net.primaryDNS),
            Row(name: "Interface", value: used ?? "None"),
        ]
        func rate(_ one: InterfaceThroughput) -> Double { one.bytesInPerSec + one.bytesOutPerSec }
        // By what they are and not by how fast they are, or they would change places every second.
        func rank(_ one: InterfaceThroughput) -> Int {
            one.interfaceName == used ? 0 : one.isConnected == false ? 3 : one.ipv4Address != nil ? 1 : 2
        }
        interfaces = Self.telling(net.interfaces, used: used).sorted {
            (rank($0), $0.interfaceName) < (rank($1), $1.interfaceName)
        }.map { one in
            let value: String
            if one.isConnected == false {
                value = "Not connected"
            } else if rate(one) <= 0 {
                value = "Idle"
            } else {
                value = Self.rates(one.bytesInPerSec, one.bytesOutPerSec, unit: unit, standard: standard)
            }
            return Row(name: "\(Self.kind(of: one)), \(one.interfaceName)", value: value)
        }
    }

    /// A Mac has many connections inside itself that never carry anything for the user. Shown are the one in use, those
    /// with an address, and one of each kind that has a name of its own.
    static func telling(_ all: [InterfaceThroughput], used: String?) -> [InterfaceThroughput] {
        func total(_ one: InterfaceThroughput) -> UInt64 { one.totalBytesIn &+ one.totalBytesOut }
        let shown = all.filter { $0.interfaceName == used || $0.ipv4Address != nil }
        let known = Set(shown.map { kind(of: $0) })
        let others = Dictionary(grouping: all.filter { $0.type != .other || kind(of: $0) == "AirDrop" }, by: { kind(of: $0) })
            .filter { !known.contains($0.key) }
            .compactMap { $0.value.min { (total($1), $0.interfaceName) < (total($0), $1.interfaceName) } }
        return shown + others
    }

    /// "↓ 12.4  ↑ 1.8 MB/s": both in the unit of the faster one, or they could not be compared at a glance.
    static func rates(_ down: Double, _ up: Double, unit: Units.NetworkUnit, standard: Units.ByteUnitStandard) -> String {
        let top = max(down, up), scale = Units.rateComponents(top, unit: unit, standard: standard)
        func text(_ rate: Double) -> String {
            let value = scale.value * (top > 0 ? rate / top : 0)
            return value > 0 && value < 0.05 ? "<0.1" : String(format: value >= 100 || value == 0 ? "%.0f" : "%.1f", value)
        }
        return "↓ \(text(down))  ↑ \(text(up)) \(scale.unit)"
    }

    static func kind(of one: InterfaceThroughput) -> String {
        ["awdl", "llw"].contains { one.interfaceName.hasPrefix($0) } ? "AirDrop" : one.type.displayName
    }
}

/// Follows the network readings for one tab.
@MainActor
final class NetworkCardFeed<Reading: Equatable>: ObservableObject {
    @Published private(set) var reading: Reading?
    private let make: @MainActor (Sample<NetworkSample>) -> Reading
    private let coordinator: MetricsCoordinator
    private let watch: PanelWatch

    init(coordinator: MetricsCoordinator, preferences: PreferencesStore, make: @escaping @MainActor (Sample<NetworkSample>) -> Reading) {
        self.make = make
        self.coordinator = coordinator
        watch = PanelWatch([coordinator.networkChanges, preferences.changes])
        watch.update = { [weak self] in self?.update() }
        update()
    }

    func setSeen(_ seen: Bool) { watch.setSeen(seen) }

    private func update() {
        guard let sample = coordinator.latestNetwork else { return }
        let next = make(sample)
        if next != reading { reading = next }
    }
}
