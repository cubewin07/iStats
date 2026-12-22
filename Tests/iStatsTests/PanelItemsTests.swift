import XCTest
@testable import iStatsCore
@testable import iStats

final class PanelItemsTests: XCTestCase {
    private func item(cpu: Double = 0, disk: Double = 0, gpu: Double = 0, watts: Double = 0) -> ProcessInfoItem {
        ProcessInfoItem(pid: 1, name: "App", cpuPercent: cpu, diskBytesPerSec: disk, energyWatts: watts, gpuPercent: gpu)
    }

    @MainActor
    func testAppListsHideRowsThatWouldReadAsZero() {
        XCTAssertFalse(TopConsumersModule.isBusy(item(cpu: 0.01), by: .cpu))
        XCTAssertTrue(TopConsumersModule.isBusy(item(cpu: 0.1), by: .cpu))
        XCTAssertFalse(TopConsumersModule.isBusy(item(disk: 200), by: .disk))
        XCTAssertFalse(TopConsumersModule.isBusy(item(gpu: 0.2), by: .gpu))
        XCTAssertTrue(TopConsumersModule.isBusy(item(watts: 0.5), by: .energy))
    }

    @MainActor
    func testAppListValuesCarryTheirUnit() {
        XCTAssertEqual(TopConsumersModule.valueText(item(cpu: 12.34), by: .cpu, standard: .iec), "12.3%")
        XCTAssertEqual(TopConsumersModule.valueText(item(gpu: 9), by: .gpu, standard: .iec), "9%")
        XCTAssertEqual(TopConsumersModule.valueText(item(watts: 1.239), by: .energy, standard: .iec), "1.24 W")
    }

    func testDisplayAssertionFromMacOSIsNotListedAsAnApp() {
        let blockers = [
            SleepBlocker(pid: 1, name: "powerd", reason: "", kind: .system),
            SleepBlocker(pid: 2, name: "Music", reason: "", kind: .system),
        ]
        XCTAssertEqual(PowerPageContent.visibleBlockers(blockers).map(\.name), ["Music"])
    }

    func testGPUHeadlineAddsPower() {
        XCTAssertEqual(GPUPageContent.headline(sample: GPUSample(utilization: 10, powerWatts: 3.42)), "Idle · 3.4 W")
        XCTAssertEqual(GPUPageContent.headline(sample: GPUSample(utilization: 10)), "Idle")
    }

    @MainActor
    func testPowerOnTimeReadsInDays() {
        XCTAssertEqual(DiskPanel.powerOnText(hours: 30), "30 h")
        XCTAssertEqual(DiskPanel.powerOnText(hours: 4560), "190 days")
    }
}
