import XCTest
@testable import iStatsCore

final class MachineFamilyTests: XCTestCase {
    func testAppleSiliconNames() {
        let names: [(String, MachineFamily)] = [
            ("MacBook Pro (14-inch, Nov 2024)", .macBookPro), ("MacBook Air (13-inch, M3, 2024)", .macBookAir),
            ("Mac mini (2024)", .macMini), ("Mac Studio (2023)", .macStudio),
            ("iMac (24-inch, 2024, Four ports)", .iMac), ("Mac Pro (2023)", .macPro)
        ]
        for (name, family) in names { XCTAssertEqual(MachineFamily(name: name), family, name) }
    }

    func testIntelIdentifiers() {
        let names: [(String, MachineFamily)] = [
            ("MacBookPro16,1", .macBookPro), ("MacBookAir9,1", .macBookAir), ("Macmini8,1", .macMini),
            ("iMac20,1", .iMac), ("iMacPro1,1", .iMac), ("MacPro7,1", .macPro)
        ]
        for (name, family) in names { XCTAssertEqual(MachineFamily(name: name), family, name) }
    }

    func testUnknownNames() {
        for name in ["", " ", "Mac16,8", "MacBook10,1", "Apple Virtual Machine 1", "Toaster"] {
            XCTAssertEqual(MachineFamily(name: name), .unknown, name)
        }
        XCTAssertEqual(MachineFamily.unknown.drawn(hasBattery: true), .macBookPro)
        XCTAssertEqual(MachineFamily.unknown.drawn(hasBattery: false), .macMini)
        XCTAssertEqual(MachineFamily.macStudio.drawn(hasBattery: true), .macStudio)
    }

    func testAMacProIsDrawnAsAMacStudioButKeepsItsName() {
        XCTAssertEqual(MachineFamily.macPro.drawn(hasBattery: false), .macStudio)
        let machine = Machine(productName: "Mac Pro (2023)", modelIdentifier: "Mac14,8")
        XCTAssertEqual(machine.family, .macPro)
        XCTAssertEqual(machine.name, "Mac Pro (2023)")
    }

    func testMachinePrefersTheProductName() {
        let silicon = Machine(productName: "Mac Studio (2023)", modelIdentifier: "Mac14,13")
        XCTAssertEqual(silicon.name, "Mac Studio (2023)")
        XCTAssertEqual(silicon.family, .macStudio)
        let intel = Machine(productName: nil, modelIdentifier: "Macmini8,1")
        XCTAssertNil(intel.name)
        XCTAssertEqual(intel.family, .macMini)
        XCTAssertEqual(Machine(productName: " ", modelIdentifier: nil), Machine(productName: nil, modelIdentifier: "Mac16,8"))
    }
}
