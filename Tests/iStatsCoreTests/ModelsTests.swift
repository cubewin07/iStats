import XCTest
@testable import iStatsCore

final class ModelsTests: XCTestCase {

    func testTheTrafficOfAVPNCountsOnce() {
        func interface(_ name: String, _ rate: Double) -> InterfaceThroughput {
            InterfaceThroughput(interfaceName: name, bytesInPerSec: rate, bytesOutPerSec: rate / 2, totalBytesIn: UInt64(rate * 10), totalBytesOut: UInt64(rate * 5))
        }
        let both = NetworkSample(interfaces: [interface("en0", 110), interface("utun3", 100), interface("en5", 20)])
        XCTAssertEqual(both.totalBytesInPerSec, 130)
        XCTAssertEqual(both.totalBytesOutPerSec, 65)
        XCTAssertEqual(both.totalBytesIn, 1300)
        XCTAssertEqual(both.totalBytesOut, 650)
        XCTAssertEqual(NetworkSample(interfaces: [interface("utun3", 100)]).totalBytesInPerSec, 100, "Nothing else to count")
    }

    func testCPUSamplePropertiesAndEquality() {
        let load = LoadAverage(oneMinute: 1.5, fiveMinute: 2.0, fifteenMinute: 2.5)
        let cpu1 = CPUSample(
            totalUsage: 45.0,
            perCore: [40.0, 50.0],
            user: 25.0,
            system: 20.0,
            idle: 55.0,
            loadAverage: load,
            frequencyHz: 2_400_000_000
        )
        let cpu2 = CPUSample(
            totalUsage: 45.0,
            perCore: [40.0, 50.0],
            user: 25.0,
            system: 20.0,
            idle: 55.0,
            loadAverage: load,
            frequencyHz: 2_400_000_000
        )
        let cpu3 = CPUSample(totalUsage: 50.0, perCore: [50.0, 50.0], user: 30.0, system: 20.0, idle: 50.0)

        XCTAssertEqual(cpu1, cpu2)
        XCTAssertNotEqual(cpu1, cpu3)
        XCTAssertEqual(cpu1.totalUsage, 45.0)
        XCTAssertEqual(cpu1.perCore, [40.0, 50.0])
        XCTAssertEqual(cpu1.user, 25.0)
        XCTAssertEqual(cpu1.system, 20.0)
        XCTAssertEqual(cpu1.idle, 55.0)
        XCTAssertEqual(cpu1.loadAverage, load)
        XCTAssertEqual(cpu1.loadAverage?.oneMinute, 1.5)
        XCTAssertEqual(cpu1.loadAverage?.fiveMinute, 2.0)
        XCTAssertEqual(cpu1.loadAverage?.fifteenMinute, 2.5)
        XCTAssertEqual(cpu1.frequencyHz, 2_400_000_000)

        XCTAssertNil(cpu3.loadAverage)
        XCTAssertNil(cpu3.frequencyHz)
        XCTAssertNil(cpu3.efficiencyCoreCount)
        XCTAssertNil(cpu3.performanceCoreCount)
    }

    func testCPUSampleClusterTopologyAndUsage() {
        // Topology: 4 Efficiency cores, 8 Performance cores (12 cores total)
        // Core 0-3 (E): [10.0, 20.0, 30.0, 40.0] -> avg = 25.0%
        // Core 4-11 (P): [50.0, 60.0, 70.0, 80.0, 90.0, 100.0, 50.0, 60.0] -> avg = 70.0%
        let perCore = [10.0, 20.0, 30.0, 40.0, 50.0, 60.0, 70.0, 80.0, 90.0, 100.0, 50.0, 60.0]
        let sample = CPUSample(
            totalUsage: 55.0,
            perCore: perCore,
            user: 35.0,
            system: 20.0,
            idle: 45.0,
            efficiencyCoreCount: 4,
            performanceCoreCount: 8
        )

        XCTAssertEqual(sample.efficiencyCoreCount, 4)
        XCTAssertEqual(sample.performanceCoreCount, 8)
        XCTAssertEqual(sample.efficiencyUsage!, 25.0, accuracy: 1e-5)
        XCTAssertEqual(sample.performanceUsage!, 70.0, accuracy: 1e-5)

        // Verify coreType(at:) mapping
        XCTAssertEqual(sample.coreType(at: 0), .efficiency)
        XCTAssertEqual(sample.coreType(at: 1), .efficiency)
        XCTAssertEqual(sample.coreType(at: 2), .efficiency)
        XCTAssertEqual(sample.coreType(at: 3), .efficiency)
        XCTAssertEqual(sample.coreType(at: 4), .performance)
        XCTAssertEqual(sample.coreType(at: 11), .performance)
        XCTAssertEqual(sample.coreType(at: 12), .standard) // Out of bounds fallback

        // Edge case: no topology
        let plainSample = CPUSample(totalUsage: 20.0, perCore: [20.0, 20.0], user: 10.0, system: 10.0, idle: 80.0)
        XCTAssertNil(plainSample.efficiencyUsage)
        XCTAssertNil(plainSample.performanceUsage)
        XCTAssertEqual(plainSample.coreType(at: 0), .standard)
    }

    func testCPUSampleCodableWithTopology() throws {
        let sample = CPUSample(
            totalUsage: 42.0,
            perCore: [20.0, 40.0, 60.0, 80.0],
            user: 22.0,
            system: 20.0,
            idle: 58.0,
            efficiencyCoreCount: 2,
            performanceCoreCount: 2
        )

        let data = try JSONEncoder().encode(sample)
        let decoded = try JSONDecoder().decode(CPUSample.self, from: data)

        XCTAssertEqual(decoded, sample)
        XCTAssertEqual(decoded.efficiencyCoreCount, 2)
        XCTAssertEqual(decoded.performanceCoreCount, 2)
        XCTAssertEqual(decoded.efficiencyUsage!, 30.0, accuracy: 1e-5)
        XCTAssertEqual(decoded.performanceUsage!, 70.0, accuracy: 1e-5)
    }

    func testLoadAverageEqualityAndCodable() throws {
        let load1 = LoadAverage(oneMinute: 1.25, fiveMinute: 2.5, fifteenMinute: 3.75)
        let load2 = LoadAverage(oneMinute: 1.25, fiveMinute: 2.5, fifteenMinute: 3.75)
        let load3 = LoadAverage(oneMinute: 2.0, fiveMinute: 2.5, fifteenMinute: 3.75)

        XCTAssertEqual(load1, load2)
        XCTAssertNotEqual(load1, load3)

        let data = try JSONEncoder().encode(load1)
        let decoded = try JSONDecoder().decode(LoadAverage.self, from: data)
        XCTAssertEqual(decoded, load1)
    }

    func testMemorySampleAndPressure() {
        let mem = MemorySample(
            total: 16_000_000_000,
            used: 10_000_000_000,
            free: 6_000_000_000,
            wired: 2_000_000_000,
            compressed: 1_000_000_000,
            cached: 3_000_000_000,
            swapUsed: 500_000_000,
            pressure: .normal
        )

        XCTAssertEqual(mem.total, 16_000_000_000)
        XCTAssertEqual(mem.used, 10_000_000_000)
        XCTAssertEqual(mem.pressure, .normal)
        XCTAssertEqual(MemoryPressure.warning.rawValue, "warning")
        XCTAssertEqual(MemoryPressure.critical.rawValue, "critical")
    }

    func testThermalSampleAndPressure() {
        let sensor1 = SensorReading(name: "CPU Proximity", celsius: 42.5)
        let sensor2 = SensorReading(name: "GPU Proximity", celsius: 40.0)
        let sample = ThermalSample(sensors: [sensor1, sensor2], pressure: .fair)

        XCTAssertEqual(sample.sensors.count, 2)
        XCTAssertEqual(sample.sensors[0].name, "CPU Proximity")
        XCTAssertEqual(sample.sensors[0].celsius, 42.5)
        XCTAssertEqual(sample.pressure, .fair)

        XCTAssertEqual(ThermalPressure.nominal.rawValue, "nominal")
        XCTAssertEqual(ThermalPressure.fair.rawValue, "fair")
        XCTAssertEqual(ThermalPressure.serious.rawValue, "serious")
        XCTAssertEqual(ThermalPressure.critical.rawValue, "critical")

        XCTAssertEqual(ThermalPressure.nominal.displayName, "Nominal")
        XCTAssertEqual(ThermalPressure.fair.displayName, "Fair")
        XCTAssertEqual(ThermalPressure.serious.displayName, "Serious")
        XCTAssertEqual(ThermalPressure.critical.displayName, "Critical")

        XCTAssertFalse(ThermalPressure.nominal.isElevated)
        XCTAssertTrue(ThermalPressure.fair.isElevated)
        XCTAssertTrue(ThermalPressure.serious.isElevated)
        XCTAssertTrue(ThermalPressure.critical.isElevated)

        XCTAssertTrue(ThermalPressure.nominal < ThermalPressure.fair)
        XCTAssertTrue(ThermalPressure.fair < ThermalPressure.serious)
        XCTAssertTrue(ThermalPressure.serious < ThermalPressure.critical)
    }

    func testFanSampleAndReadings() {
        let fan1 = FanReading(name: "Left Fan", rpm: 1800, minRPM: 1200, maxRPM: 5000)
        let fan2 = FanReading(name: "Right Fan", rpm: 1850)
        let sample = FanSample(fans: [fan1, fan2])

        XCTAssertEqual(sample.fans.count, 2)
        XCTAssertEqual(sample.fans[0].rpm, 1800)
        XCTAssertEqual(sample.fans[0].minRPM, 1200)
        XCTAssertEqual(sample.fans[0].maxRPM, 5000)
        XCTAssertNil(sample.fans[1].minRPM)
    }

    func testNetworkSampleAndAggregateCalculations() {
        let en0 = InterfaceThroughput(
            interfaceName: "en0",
            bytesInPerSec: 1000.0,
            bytesOutPerSec: 500.0,
            totalBytesIn: 10000,
            totalBytesOut: 5000,
            ipv4Address: "192.168.1.50",
            type: .wifi
        )
        let en1 = InterfaceThroughput(
            interfaceName: "en1",
            bytesInPerSec: 2000.0,
            bytesOutPerSec: 1500.0,
            totalBytesIn: 20000,
            totalBytesOut: 15000,
            ipv4Address: "10.0.0.1",
            type: .ethernet
        )
        let wifi = WiFiLinkTelemetry(ssid: "HomeNetwork", rssi: -65, noise: -90, txRate: 866.0, channel: 36, band: "5 GHz")
        let sample = NetworkSample(
            interfaces: [en0, en1],
            primaryInterface: "en0",
            primaryType: .wifi,
            localIPv4: "192.168.1.50",
            gatewayIPv4: "192.168.1.1",
            primaryDNS: "1.1.1.1",
            wifiDetails: wifi
        )

        XCTAssertEqual(sample.interfaces.count, 2)
        XCTAssertEqual(sample.totalBytesInPerSec, 3000.0, accuracy: 0.001)
        XCTAssertEqual(sample.totalBytesOutPerSec, 2000.0, accuracy: 0.001)
        XCTAssertEqual(sample.totalBytesIn, 30000)
        XCTAssertEqual(sample.totalBytesOut, 20000)
        XCTAssertEqual(sample.primaryInterface, "en0")
        XCTAssertEqual(sample.primaryType, .wifi)
        XCTAssertEqual(sample.localIPv4, "192.168.1.50")
        XCTAssertEqual(sample.gatewayIPv4, "192.168.1.1")
        XCTAssertEqual(sample.primaryDNS, "1.1.1.1")
        XCTAssertEqual(sample.wifiDetails?.ssid, "HomeNetwork")
        XCTAssertEqual(sample.wifiDetails?.rssi, -65)
        XCTAssertEqual(sample.wifiDetails?.snr, 25)
        XCTAssertEqual(sample.wifiDetails?.signalPercent, 70)
        XCTAssertEqual(sample.wifiDetails?.qualityRating, "Good")
    }

    func testNetworkConnectionTypesAndInference() {
        XCTAssertEqual(NetworkConnectionType.infer(from: "en0"), .wifi)
        XCTAssertEqual(NetworkConnectionType.infer(from: "en1"), .ethernet)
        XCTAssertEqual(NetworkConnectionType.infer(from: "en0", wifiInterfaces: ["en1"]), .ethernet, "As on a Mac Studio")
        XCTAssertEqual(NetworkConnectionType.infer(from: "en1", wifiInterfaces: ["en1"]), .wifi)
        XCTAssertEqual(NetworkConnectionType.infer(from: "en0", wifiInterfaces: []), .ethernet, "A Mac without Wi-Fi")
        XCTAssertEqual(NetworkConnectionType.infer(from: "utun2"), .vpn)
        XCTAssertEqual(NetworkConnectionType.infer(from: "bridge0"), .thunderbolt)
        XCTAssertEqual(NetworkConnectionType.infer(from: "pdp_ip0"), .cellular)
        XCTAssertEqual(NetworkConnectionType.infer(from: "lo0"), .other)

        XCTAssertEqual(NetworkConnectionType.wifi.iconName, "wifi")
        XCTAssertEqual(NetworkConnectionType.ethernet.iconName, "cable.connector")
        XCTAssertEqual(NetworkConnectionType.vpn.iconName, "lock.shield.fill")
    }

    func testDiskSampleAndIO() {
        let vol = VolumeCapacity(name: "Macintosh HD", mountPoint: "/", total: 500_000_000_000, used: 200_000_000_000, free: 300_000_000_000)
        let io = DiskIO(bytesReadPerSec: 10_000_000, bytesWrittenPerSec: 5_000_000, readOpsPerSec: 100, writeOpsPerSec: 50)
        let sample = DiskSample(volumes: [vol], io: io)

        XCTAssertEqual(sample.volumes.count, 1)
        XCTAssertEqual(sample.volumes[0].name, "Macintosh HD")
        XCTAssertEqual(sample.io?.bytesReadPerSec, 10_000_000)
        XCTAssertEqual(sample.io?.writeOpsPerSec, 50)
    }

    func testPowerSampleBatteryStates() {
        let sample = PowerSample(
            hasBattery: true,
            charge: 88.5,
            state: .charging,
            timeRemaining: 3600,
            cycleCount: 42,
            condition: "Normal",
            designCapacity: 6000,
            currentMaxCapacity: 5800,
            powerDrawWatts: 18.5,
            adapterWatts: 67.0
        )

        XCTAssertTrue(sample.hasBattery)
        XCTAssertEqual(sample.charge, 88.5)
        XCTAssertEqual(sample.state, .charging)
        XCTAssertEqual(sample.timeRemaining, 3600)
        XCTAssertEqual(sample.cycleCount, 42)
        XCTAssertEqual(sample.powerDrawWatts, 18.5)
        XCTAssertEqual(sample.adapterWatts, 67.0)

        let noBatterySample = PowerSample(hasBattery: false)
        XCTAssertFalse(noBatterySample.hasBattery)
        XCTAssertNil(noBatterySample.charge)
    }

    func testGPUSample() {
        let gpu = GPUSample(
            utilization: 12.5,
            memoryUsed: 1_000_000_000,
            tempCelsius: 48.0,
            powerWatts: 5.2,
            coreCount: 16,
            deviceName: "Apple M4 Pro",
            allocatedMemory: 3_000_000_000,
            recommendedMaxMemory: 19_000_000_000,
            rendererUtilization: 10.5,
            tilerUtilization: 2.0,
            isUnifiedMemory: true,
            displayCount: 2,
            displayDescriptions: ["Built-in Retina (120Hz)", "DELL SE2725HM (100Hz)"],
            recoveryCount: 0,
            supportsRaytracing: true,
            metalFeatureSet: "Metal 3"
        )
        XCTAssertEqual(gpu.utilization, 12.5)
        XCTAssertEqual(gpu.memoryUsed, 1_000_000_000)
        XCTAssertEqual(gpu.tempCelsius, 48.0)
        XCTAssertEqual(gpu.powerWatts, 5.2)
        XCTAssertEqual(gpu.coreCount, 16)
        XCTAssertEqual(gpu.deviceName, "Apple M4 Pro")
        XCTAssertEqual(gpu.allocatedMemory, 3_000_000_000)
        XCTAssertEqual(gpu.recommendedMaxMemory, 19_000_000_000)
        XCTAssertEqual(gpu.rendererUtilization, 10.5)
        XCTAssertEqual(gpu.tilerUtilization, 2.0)
        XCTAssertEqual(gpu.isUnifiedMemory, true)
        XCTAssertEqual(gpu.displayCount, 2)
        XCTAssertEqual(gpu.displayDescriptions?.count, 2)
        XCTAssertEqual(gpu.recoveryCount, 0)
        XCTAssertEqual(gpu.supportsRaytracing, true)
        XCTAssertEqual(gpu.metalFeatureSet, "Metal 3")

        // Codable test
        let data = try? JSONEncoder().encode(gpu)
        XCTAssertNotNil(data)
        if let data = data {
            let decoded = try? JSONDecoder().decode(GPUSample.self, from: data)
            XCTAssertEqual(decoded, gpu)
        }

        let unavailableGPU = GPUSample()
        XCTAssertNil(unavailableGPU.utilization)
        XCTAssertNil(unavailableGPU.coreCount)
        XCTAssertNil(unavailableGPU.deviceName)
    }
}
