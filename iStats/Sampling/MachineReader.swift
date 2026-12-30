import Foundation
import IOKit
import os.log
import iStatsCore

/// Reads which Mac this is. Call it once, off the main thread.
enum MachineReader {
    static func read() -> Machine {
        let machine = Machine(productName: productName(), modelIdentifier: modelIdentifier())
        MissingReadingLog.shared.report("machine name", missing: machine.name == nil ? "the device tree has no product name" : nil)
        MissingReadingLog.shared.report("machine family", missing: machine.family == .unknown ? "its name is not a known family" : nil)
        return machine
    }

    private static func productName() -> String? {
        let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/product")
        guard entry != 0 else { return nil }
        defer { IOObjectRelease(entry) }
        guard let data = IORegistryEntryCreateCFProperty(entry, "product-name" as CFString, nil, 0)?
            .takeRetainedValue() as? Data else { return nil }
        return String(data: data.prefix { $0 != 0 }, encoding: .utf8)
    }

    private static func modelIdentifier() -> String? {
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &buffer, &size, nil, 0) == 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
    }
}

/// Says in the log why a reading is missing: once, and again only when the reason changes.
/// Reasons are fixed texts and never contain a value, a name or a serial number.
final class MissingReadingLog: @unchecked Sendable {
    static let shared = MissingReadingLog()

    private let lock = NSLock()
    private var reasons: [String: String] = [:]
    private let write: @Sendable (String) -> Void

    init(write: (@Sendable (String) -> Void)? = nil) {
        let logger = Logger(subsystem: "com.istats.app", category: "Readings")
        self.write = write ?? { logger.info("\($0, privacy: .public)") }
    }

    /// - Parameter reason: why there is no reading, or nil when there is one.
    func report(_ reading: String, missing reason: String?) {
        lock.lock()
        let isNew = reasons[reading] != reason
        reasons[reading] = reason
        lock.unlock()
        if isNew, let reason { write("No \(reading): \(reason)") }
    }
}
