import Foundation

/// Something that happened to the Mac, drawn as a tick on the time axis.
public struct TimelineEvent: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case slept
        case woke
        case chargerConnected
        case chargerDisconnected
        case networkLost
        case networkRestored
        case appOpened(String)
        case appQuit(String)

        /// App launches are too frequent to mark on the day view.
        public var isAppActivity: Bool {
            switch self {
            case .appOpened, .appQuit: return true
            default: return false
            }
        }

        public var text: String {
            switch self {
            case .slept: return "Mac went to sleep"
            case .woke: return "Mac woke up"
            case .chargerConnected: return "Charger connected"
            case .chargerDisconnected: return "Charger disconnected"
            case .networkLost: return "Network lost"
            case .networkRestored: return "Network back"
            case .appOpened(let name): return "\(name) opened"
            case .appQuit(let name): return "\(name) quit"
            }
        }
    }

    public let timestamp: Date
    public let kind: Kind

    public init(timestamp: Date, kind: Kind) {
        self.timestamp = timestamp
        self.kind = kind
    }
}

/// Recent events, in memory only. Power and network transitions are derived from readings.
public struct EventLog: Sendable, Equatable {
    public static let capacity = 500

    private var events = RingBuffer<TimelineEvent>(capacity: EventLog.capacity)
    private var isOnAC: Bool?
    private var isOnline: Bool?

    public init() {}

    public mutating func add(_ kind: TimelineEvent.Kind, at timestamp: Date = Date()) {
        events.append(TimelineEvent(timestamp: timestamp, kind: kind))
    }

    /// The first reading only sets the baseline; later changes become events.
    public mutating func notePower(onAC: Bool, at timestamp: Date) {
        if let isOnAC, isOnAC != onAC { add(onAC ? .chargerConnected : .chargerDisconnected, at: timestamp) }
        isOnAC = onAC
    }

    public mutating func noteNetwork(online: Bool, at timestamp: Date) {
        if let isOnline, isOnline != online { add(online ? .networkRestored : .networkLost, at: timestamp) }
        isOnline = online
    }

    public func events(in range: Range<Date>, includingApps: Bool = true) -> [TimelineEvent] {
        events.elements.filter { range.contains($0.timestamp) && (includingApps || !$0.kind.isAppActivity) }
    }

    public mutating func clear() {
        events = RingBuffer<TimelineEvent>(capacity: EventLog.capacity)
    }
}
