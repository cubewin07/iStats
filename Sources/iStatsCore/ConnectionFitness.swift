import Foundation

/// What the connection is good enough for, judged from delay, loss and the speeds seen so far.
/// It is not a speed test.
public struct ConnectionFitness: Sendable, Equatable {
    /// The most a use can bear. Product choices, in line with what makers of calling apps and games advise.
    public struct Limits: Sendable, Equatable {
        public let latencyMs: Double
        public let lossPercent: Double
        /// Nil if it does not matter.
        public let jitterMs: Double?
    }

    /// People start to talk over each other beyond this, and voices break up.
    public static let calls = Limits(latencyMs: 150, lossPercent: 2, jitterMs: 30)
    /// Fast games feel late beyond this.
    public static let games = Limits(latencyMs: 50, lossPercent: 1, jitterMs: nil)
    /// 25 Mbit/s, which streaming services ask for in 4K.
    public static let video4KBytesPerSec = 25_000_000.0 / 8

    public enum Problem: Sendable, Equatable {
        case offline
        case delay(ms: Double)
        case loss(percent: Double)
        case unevenDelay(ms: Double)
    }

    public enum Verdict: Sendable, Equatable {
        case good
        case notGood(Problem)
        /// No download has been this fast yet. That says nothing against the connection.
        case notSeenYet
        /// Not measured.
        case unknown
    }

    public let videoCalls: Verdict
    public let onlineGames: Verdict
    public let video4K: Verdict

    /// - Parameter fastestDownload: Highest speed seen since iStats started, in bytes per second.
    public init(
        isOffline: Bool = false, latencyMs: Double?, lossPercent: Double?, jitterMs: Double?, fastestDownload: Double?
    ) {
        guard !isOffline else {
            videoCalls = .notGood(.offline)
            onlineGames = .notGood(.offline)
            video4K = .notGood(.offline)
            return
        }
        func valid(_ value: Double?) -> Double? { value.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil } }
        let latency = valid(latencyMs), loss = valid(lossPercent), jitter = valid(jitterMs)

        func judge(_ limits: Limits) -> Verdict {
            if let loss, loss >= limits.lossPercent { return .notGood(.loss(percent: loss)) }
            if let latency, latency >= limits.latencyMs { return .notGood(.delay(ms: latency)) }
            if let most = limits.jitterMs {
                guard let jitter else { return .unknown }
                if jitter >= most { return .notGood(.unevenDelay(ms: jitter)) }
            }
            return latency == nil || loss == nil ? .unknown : .good
        }
        videoCalls = judge(Self.calls)
        onlineGames = judge(Self.games)
        video4K = (valid(fastestDownload) ?? 0) >= Self.video4KBytesPerSec ? .good : .notSeenYet
    }

    public init(health: NetworkConnectionHealth?, fastestDownload: Double?) {
        // Before the first check, and where a firewall blocks it, the loss of 0% was not measured.
        let isMeasured = health.map { !$0.isProbing && ($0.latencyMs != nil || $0.packetLossPercent > 0) } ?? false
        self.init(
            isOffline: health?.status == .disconnected,
            latencyMs: isMeasured ? health?.latencyMs : nil,
            lossPercent: isMeasured ? health?.packetLossPercent : nil,
            jitterMs: isMeasured ? health?.jitterMs : nil,
            fastestDownload: fastestDownload
        )
    }
}
