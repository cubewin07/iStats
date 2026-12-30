import Foundation

/// Which kind of Mac this is, for the drawing of its case.
public enum MachineFamily: String, Sendable, Equatable, Codable, CaseIterable {
    case macBookPro
    case macBookAir
    case macMini
    case macStudio
    case iMac
    case macPro
    case unknown

    /// - Parameter name: "MacBook Pro (14-inch, Nov 2024)" from the device tree, or an Intel
    ///   identifier such as "Macmini8,1". A bare "Mac16,8" says nothing and gives `unknown`.
    public init(name: String) {
        let key = name.lowercased().filter { !$0.isWhitespace }
        let families: [(String, MachineFamily)] = [
            ("macbookpro", .macBookPro), ("macbookair", .macBookAir), ("macmini", .macMini),
            ("macstudio", .macStudio), ("imac", .iMac), ("macpro", .macPro)
        ]
        self = families.first { key.hasPrefix($0.0) }?.1 ?? .unknown
    }

    /// The family to draw: an unknown Mac with a battery is a laptop, one without is drawn as a mini.
    /// A Mac Pro has no drawing of its own and borrows the Mac Studio's, but keeps its own name.
    public func drawn(hasBattery: Bool) -> MachineFamily {
        switch self {
        case .unknown: return hasBattery ? .macBookPro : .macMini
        case .macPro: return .macStudio
        default: return self
        }
    }
}

/// The Mac iStats runs on. Kept in memory only.
public struct Machine: Sendable, Equatable {
    /// As About This Mac says it, or nil when only an identifier is known.
    public let name: String?
    public let family: MachineFamily

    /// - Parameters:
    ///   - productName: `product-name` from the device tree. Apple silicon only.
    ///   - modelIdentifier: `hw.model`.
    public init(productName: String?, modelIdentifier: String?) {
        let trimmed = productName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        name = trimmed.isEmpty ? nil : trimmed
        family = MachineFamily(name: name ?? modelIdentifier ?? "")
    }
}
