import XCTest
@testable import iStatsCore

final class PanelHeadlineTests: XCTestCase {

    func testCPUHeadlineFormattingAndNilHandling() {
        XCTAssertEqual(PanelHeadline.cpu(sample: nil), "Processor telemetry unavailable")

        let sample = CPUSample(
            totalUsage: 72.5,
            perCore: Array(repeating: 72.5, count: 10),
            user: 50.0,
            system: 22.5,
            idle: 27.5,
            loadAverage: LoadAverage(oneMinute: 2.1, fiveMinute: 1.8, fifteenMinute: 1.2),
            frequencyHz: 3_200_000_000
        )

        let headline = PanelHeadline.cpu(sample: sample)
        XCTAssertTrue(headline.contains("Moderate load"))
        XCTAssertTrue(headline.contains("10 cores"))
        XCTAssertTrue(headline.contains("3.20 GHz"))

        // Without clock speed
        let sampleNoClock = CPUSample(
            totalUsage: 72.5,
            perCore: [72.5],
            user: 50.0,
            system: 22.5,
            idle: 27.5,
            frequencyHz: nil
        )
        let headlineNoClock = PanelHeadline.cpu(sample: sampleNoClock, clockSpeedHz: nil)
        XCTAssertFalse(headlineNoClock.contains("GHz"))
    }

    func testMemoryHeadlineFormatting() {
        XCTAssertEqual(PanelHeadline.memory(sample: nil), "Memory telemetry unavailable")

        let sample = MemorySample(
            total: 16_000_000_000,
            used: 12_000_000_000,
            free: 4_000_000_000,
            wired: 2_000_000_000,
            compressed: 2_000_000_000,
            cached: 1_000_000_000,
            swapUsed: 1_000_000_000,
            pressure: .warning
        )

        let headline = PanelHeadline.memory(sample: sample)
        XCTAssertTrue(headline.contains("Pressure elevated"))
        XCTAssertTrue(headline.contains("compressed"))
        XCTAssertTrue(headline.contains("swap"))
    }

    func testGPUHeadlineFormatting() {
        XCTAssertEqual(PanelHeadline.gpu(sample: nil), "GPU telemetry unavailable")

        let sample = GPUSample(
            utilization: 65.0,
            memoryUsed: 2_000_000_000,
            tempCelsius: 62.0
        )

        let headline = PanelHeadline.gpu(sample: sample)
        XCTAssertTrue(headline.contains("Active"))
        XCTAssertTrue(headline.contains("65% utilization"))
        XCTAssertTrue(headline.contains("62°C"))
    }

    func testThermalHeadlineFormatting() {
        XCTAssertEqual(PanelHeadline.thermal(sample: nil), "Thermal telemetry unavailable")

        let sample = ThermalSample(
            sensors: [],
            pressure: .fair
        )

        let headline = PanelHeadline.thermal(sample: sample, cpuTemp: 68.0, gpuTemp: 55.0)
        XCTAssertTrue(headline.contains("Warm"))
        XCTAssertTrue(headline.contains("CPU 68°"))
        XCTAssertTrue(headline.contains("GPU 55°"))
    }

    func testFanHeadlineFormatting() {
        XCTAssertEqual(PanelHeadline.fan(sample: nil), "Fan telemetry unavailable")

        let fanless = FanSample(fans: [])
        XCTAssertEqual(PanelHeadline.fan(sample: fanless), "Fanless passive cooling")

        let dualFan = FanSample(fans: [
            FanReading(name: "Left Fan", rpm: 1800, minRPM: 1200, maxRPM: 5400),
            FanReading(name: "Right Fan", rpm: 1950, minRPM: 1200, maxRPM: 5400)
        ])

        let headline = PanelHeadline.fan(sample: dualFan)
        XCTAssertTrue(headline.contains("Quiet"))
        XCTAssertTrue(headline.contains("2 fans"))
    }

    func testNetworkHeadlineFormatting() {
        XCTAssertEqual(PanelHeadline.network(sample: nil), "Network telemetry unavailable")

        let sample = NetworkSample(
            interfaces: [
                InterfaceThroughput(interfaceName: "en0", bytesInPerSec: 2_500_000, bytesOutPerSec: 300_000, totalBytesIn: 0, totalBytesOut: 0)
            ],
            primaryType: .wifi,
            localIPv4: "192.168.1.50"
        )
        XCTAssertEqual(PanelHeadline.network(sample: sample), "Active · Wi-Fi")
    }

    func testDiskHeadlineFormatting() {
        XCTAssertEqual(PanelHeadline.disk(sample: nil), "Disk telemetry unavailable")

        let sample = DiskSample(
            volumes: [
                VolumeCapacity(name: "Macintosh HD", mountPoint: "/", total: 1_000_000_000_000, used: 500_000_000_000, free: 500_000_000_000)
            ],
            io: DiskIO(bytesReadPerSec: 15_000_000, bytesWrittenPerSec: 5_000_000, readOpsPerSec: 100, writeOpsPerSec: 50)
        )

        let headline = PanelHeadline.disk(sample: sample)
        XCTAssertTrue(headline.contains("Active"))
        XCTAssertTrue(headline.contains("/s"))
        XCTAssertTrue(headline.contains("free"))
    }

    func testFanWordsFollowTheFansOwnRange() {
        func headline(_ rpm: Int, _ low: Int?, _ high: Int?) -> String {
            PanelHeadline.fan(sample: FanSample(fans: [FanReading(name: "Fan", rpm: rpm, minRPM: low, maxRPM: high)]))
        }
        XCTAssertEqual(headline(4200, 1200, 7200), "Spinning · 1 fan")
        XCTAssertEqual(headline(4200, 1200, 4500), "High speed · 1 fan")
        XCTAssertEqual(headline(2300, 2000, 7000), "Quiet · 1 fan")
        XCTAssertEqual(headline(0, 1200, 6000), "Stopped · 1 fan")
        // Without limits, fixed speeds still decide.
        XCTAssertEqual(headline(4200, nil, nil), "High speed · 1 fan")
        XCTAssertEqual(headline(2300, nil, nil), "Spinning · 1 fan")
    }

    func testThermalHeadlineNeverSaysNominalBesideAWarning() {
        let sample = ThermalSample(sensors: [SensorReading(name: "Battery", celsius: 41)], pressure: .nominal)
        XCTAssertEqual(PanelHeadline.thermal(sample: sample), "Nominal temperature")
        XCTAssertEqual(PanelHeadline.thermal(sample: sample, status: .warning), "High heat")
        XCTAssertEqual(PanelHeadline.thermal(sample: ThermalSample(sensors: [], pressure: nil)), "No temperature readings")
    }
}
