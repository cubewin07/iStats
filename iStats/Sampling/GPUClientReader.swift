import Foundation
import IOKit

/// GPU time each process has used, from the accelerator's user clients in the IO registry.
///
/// The `AppUsage` key is undocumented. It is readable without privileges; if it disappears the result is empty.
enum GPUClientReader {
    /// Cumulative GPU nanoseconds per process ID.
    static func gpuTimeByProcess() -> [pid_t: UInt64] {
        var accelerators: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &accelerators) == KERN_SUCCESS else {
            return [:]
        }
        defer { IOObjectRelease(accelerators) }

        var totals: [pid_t: UInt64] = [:]
        while case let accelerator = IOIteratorNext(accelerators), accelerator != 0 {
            defer { IOObjectRelease(accelerator) }
            var clients: io_iterator_t = 0
            guard IORegistryEntryGetChildIterator(accelerator, kIOServicePlane, &clients) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(clients) }

            while case let client = IOIteratorNext(clients), client != 0 {
                defer { IOObjectRelease(client) }
                guard let creator = property(client, "IOUserClientCreator") as? String,
                      let pid = processID(fromCreator: creator),
                      let usage = property(client, "AppUsage") as? [[String: Any]] else { continue }
                for entry in usage {
                    totals[pid, default: 0] &+= (entry["accumulatedGPUTime"] as? NSNumber)?.uint64Value ?? 0
                }
            }
        }
        return totals
    }

    /// Reads the ID out of the registry's "pid 610, WindowServer" form.
    static func processID(fromCreator creator: String) -> pid_t? {
        guard creator.hasPrefix("pid ") else { return nil }
        return pid_t(creator.dropFirst(4).prefix { $0.isNumber })
    }

    private static func property(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, nil, 0)?.takeRetainedValue()
    }
}
