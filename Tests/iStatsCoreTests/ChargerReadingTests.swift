import XCTest
@testable import iStatsCore

final class ChargerReadingTests: XCTestCase {

    /// Recorded from `AppleSmartBattery` on a MacBook Pro (M4 Pro) on 2026-12-30 with a full battery.
    /// Only the keys that are read, plus a few neighbours. Serial numbers were left out.
    private var recorded: [String: Any] {
        [
            "ExternalConnected": true, "AppleRawBatteryVoltage": 13078, "Voltage": 13078,
            "InstantAmperage": 0, "Amperage": 0, "IsCharging": false,
            "AdapterDetails": [
                "AdapterID": 0, "AdapterVoltage": 20000, "Current": 3250, "Description": "pd charger",
                "IsWireless": false, "UsbHvcHvcIndex": 3, "Watts": 65,
                "UsbHvcMenu": [
                    ["Index": 0, "MaxCurrent": 3000, "MaxVoltage": 5000], ["Index": 1, "MaxCurrent": 3000, "MaxVoltage": 9000],
                    ["Index": 2, "MaxCurrent": 3000, "MaxVoltage": 15000], ["Index": 3, "MaxCurrent": 3250, "MaxVoltage": 20000]
                ]
            ] as [String: Any],
            "PowerTelemetryData": [
                "BatteryPower": 0, "SystemCurrentIn": 896, "SystemLoad": 17790, "SystemPowerIn": 17790, "SystemVoltageIn": 19881
            ]
        ]
    }

    private func reading(changing changes: [String: Any]) -> ChargerReading? {
        ChargerReading(smartBattery: recorded.merging(changes) { $1 })
    }

    private func telemetry(battery: Any, arriving: Int = 40_000, mac: Int = 20_000) -> [String: Any] {
        ["PowerTelemetryData": ["BatteryPower": battery, "SystemPowerIn": arriving, "SystemLoad": mac]]
    }

    func testRecordedCharger() throws {
        let charger = try XCTUnwrap(ChargerReading(smartBattery: recorded))
        XCTAssertEqual(charger.sizeWatts, 65)
        XCTAssertEqual(charger.isWireless, false)
        XCTAssertEqual(charger.agreedVolts, 20)
        XCTAssertEqual(charger.agreedAmps, 3.25)
        XCTAssertEqual(charger.offers?.map(\.volts), [5, 9, 15, 20])
        XCTAssertEqual(charger.offers?.map(\.amps), [3, 3, 3, 3.25])
        XCTAssertEqual(charger.arrivingWatts, 17.79)
        XCTAssertEqual(charger.arrivingVolts, 19.881)
        XCTAssertEqual(charger.arrivingAmps, 0.896)
        XCTAssertEqual(charger.macWatts, 17.79)
        XCTAssertEqual(charger.batteryWatts, 0)
        XCTAssertNil(charger.name, "\"pd charger\" is a kind, not a name")
        XCTAssertEqual(charger.label, "65 W charger")
        XCTAssertEqual(charger.missingValues, ["name"])
    }

    func testNameThenDescription() {
        func label(_ adapter: [String: Any]) -> String { ChargerReading(adapter: adapter).label }
        XCTAssertEqual(label(["Watts": 70, "Name": " 70W USB-C Power Adapter ", "Description": "Other"]), "70W USB-C Power Adapter")
        XCTAssertEqual(label(["Watts": 70, "Name": " ", "Description": "Studio Display"]), "Studio Display")
        XCTAssertEqual(label(["Watts": 70, "Description": "usb host"]), "70 W charger")
        XCTAssertEqual(label([:]), "Charger")
    }

    func testWithoutTelemetry() throws {
        var properties = recorded
        properties["PowerTelemetryData"] = nil
        properties["InstantAmperage"] = 2000
        let charger = try XCTUnwrap(ChargerReading(smartBattery: properties))
        XCTAssertEqual(charger.sizeWatts, 65)
        XCTAssertNil(charger.arrivingWatts)
        XCTAssertNil(charger.arrivingVolts)
        XCTAssertNil(charger.arrivingAmps)
        XCTAssertNil(charger.macWatts)
        XCTAssertEqual(try XCTUnwrap(charger.batteryWatts), 26.156, accuracy: 0.001, "battery volts times amps")
    }

    func testWireless() throws {
        let charger = try XCTUnwrap(reading(changing: ["AdapterDetails": ["IsWireless": true, "Watts": 15]]))
        XCTAssertEqual(charger.isWireless, true)
        XCTAssertNil(charger.offers)
        XCTAssertNil(charger.agreedVolts)
    }

    func testNoneConnected() {
        XCTAssertNil(reading(changing: ["ExternalConnected": false, "AdapterDetails": ["FamilyCode": 0]]))
        XCTAssertNil(ChargerReading(smartBattery: [:]))
        XCTAssertNotNil(ChargerReading(smartBattery: ["ExternalConnected": true]), "connected, with nothing known")
    }

    func testBatteryDirectionComesFromTheCurrent() {
        func watts(_ power: Any, current: Any) -> Double? {
            reading(changing: telemetry(battery: power).merging(["InstantAmperage": current]) { $1 })?.batteryWatts
        }
        XCTAssertEqual(watts(18_000, current: 1400), 18)
        XCTAssertEqual(watts(-18_000, current: 1400), 18)
        XCTAssertEqual(watts(18_000, current: -1400), -18)
        // The registry stores a negative current as an unsigned number.
        XCTAssertEqual(watts(18_000, current: NSNumber(value: UInt64(bitPattern: -1400))), -18)
    }

    func testBatteryDirectionWithoutACurrent() {
        XCTAssertEqual(reading(changing: telemetry(battery: 18_000))?.batteryWatts, 18)
        XCTAssertEqual(reading(changing: telemetry(battery: 5_000, arriving: 15_000))?.batteryWatts, -5)
        XCTAssertNil(reading(changing: telemetry(battery: 5_000, arriving: 20_000))?.batteryWatts, "direction unknown")
    }

    func testSerialNumbersAreNeverKept() throws {
        let secret = "SERIAL-FOR-TEST"
        var adapter = recorded["AdapterDetails"] as! [String: Any]
        adapter["SerialString"] = secret
        adapter["SerialNumber"] = secret
        let charger = try XCTUnwrap(reading(changing: ["Serial": secret, "AdapterDetails": adapter]))
        XCTAssertFalse(String(describing: charger).contains(secret))
        XCTAssertEqual(charger, ChargerReading(smartBattery: recorded))
    }

    // MARK: - Older saved samples

    func testOldSamplesStillDecode() throws {
        func withoutNewKeys<T: Codable>(_ value: T, _ keys: [String]) throws -> T {
            var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
            for key in keys { XCTAssertNotNil(object.removeValue(forKey: key), key) }
            return try JSONDecoder().decode(T.self, from: JSONSerialization.data(withJSONObject: object))
        }
        let power = PowerSample(hasBattery: true, charge: 80, charger: ChargerReading(sizeWatts: 65))
        XCTAssertEqual(try withoutNewKeys(power, ["charger"]), PowerSample(hasBattery: true, charge: 80))

        let volume = VolumeCapacity(name: "A", mountPoint: "/", total: 10, used: 6, free: 4, purgeable: 1)
        XCTAssertEqual(try withoutNewKeys(volume, ["purgeable"]), volume.with(purgeable: nil))

        let cpu = CPUSample(totalUsage: 1, perCore: [1], user: 1, system: 0, idle: 99, performanceClockHz: 4, efficiencyClockHz: 2)
        XCTAssertEqual(
            try withoutNewKeys(cpu, ["performanceClockHz", "efficiencyClockHz"]),
            CPUSample(totalUsage: 1, perCore: [1], user: 1, system: 0, idle: 99)
        )
        XCTAssertEqual(try withoutNewKeys(power, []), power)
    }
}
