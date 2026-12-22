import Foundation
import IOKit
import iStatsCore

/// Reads the NVMe SMART log of the first SMART-capable drive, without privileges.
///
/// Uses the NVMeSMART IOKit plug-in, whose interface is not in the public SDK.
enum SSDHealthReader {
    private struct SMARTInterface {
        var reserved: UnsafeMutableRawPointer?
        var queryInterface: UnsafeMutableRawPointer?
        var addRef: UnsafeMutableRawPointer?
        var release: @convention(c) (UnsafeMutableRawPointer?) -> UInt32
        var version: UInt16
        var revision: UInt16
        var readData: @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer) -> IOReturn
    }

    static func read() -> DiskHealth? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDevice"), &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            let capable = IORegistryEntryCreateCFProperty(service, "NVMe SMART Capable" as CFString, nil, 0)?
                .takeRetainedValue() as? Bool
            guard capable == true, let log = smartLog(service) else { continue }
            return DiskHealth(smartLog: log)
        }
        return nil
    }

    private static func smartLog(_ service: io_service_t) -> [UInt8]? {
        func uuid(_ string: String) -> CFUUID { CFUUIDCreateFromString(nil, string as CFString) }
        let userClientType = uuid("AA0FA6F9-C2D6-457F-B10B-59A13253292F")
        let interfaceID = uuid("CCD1DB19-FD9A-4DAF-BF95-12454B230AB6")
        let plugInInterfaceID = uuid("C244E858-109C-11D4-91D4-0050E4C6426F")

        var plugIn: UnsafeMutablePointer<UnsafeMutablePointer<IOCFPlugInInterface>?>?
        var score: Int32 = 0
        guard IOCreatePlugInInterfaceForService(service, userClientType, plugInInterfaceID, &plugIn, &score) == KERN_SUCCESS,
              let plugIn, let table = plugIn.pointee else { return nil }
        defer { IODestroyPlugInInterface(plugIn) }

        var raw: UnsafeMutableRawPointer?
        let result = withUnsafeMutablePointer(to: &raw) {
            table.pointee.QueryInterface(plugIn, CFUUIDGetUUIDBytes(interfaceID), $0)
        }
        guard result == 0, let raw else { return nil }
        let interface = raw.assumingMemoryBound(to: UnsafeMutablePointer<SMARTInterface>.self)
        defer { _ = interface.pointee.pointee.release(raw) }

        var log = [UInt8](repeating: 0, count: 512)
        let status = log.withUnsafeMutableBytes { interface.pointee.pointee.readData(raw, $0.baseAddress!) }
        return status == kIOReturnSuccess ? log : nil
    }
}
