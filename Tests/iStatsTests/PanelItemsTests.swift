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
        XCTAssertEqual(TopConsumersModule.valueText(item(cpu: 12.34), by: .cpu, standard: .iec), "12%")
        XCTAssertEqual(TopConsumersModule.valueText(item(gpu: 9), by: .gpu, standard: .iec), "9%")
        XCTAssertEqual(TopConsumersModule.valueText(item(watts: 1.239), by: .energy, standard: .iec), "1.24 W")
    }

    @MainActor
    func testScaleLabelsDropTrailingZeros() {
        XCTAssertEqual(ChartRenderer.scaleLabel("50.0%"), "50%")
        XCTAssertEqual(ChartRenderer.scaleLabel("60.0 W"), "60 W")
        XCTAssertEqual(ChartRenderer.scaleLabel("2.5 W"), "2.5 W")
        XCTAssertEqual(ChartRenderer.scaleLabel("3,000 RPM"), "3,000 RPM")
    }

    /// The bars of every chip fit inside the card, with room between two clusters.
    @MainActor
    func testCoreBarsFitTheirCard() {
        let card = Instrument.Size.contentWidth - Instrument.Space.modulePadding * 2
        func width(_ count: Int, _ bar: CGFloat) -> CGFloat {
            bar * CGFloat(count) + ClusterStrip.spacing(for: count) * CGFloat(count - 1)
        }
        for (efficiency, performance) in [(4, 4), (4, 6), (2, 8), (4, 10), (6, 6)] {
            let small = width(efficiency, CPUPageContent.barWidth(cores: efficiency, besideCores: performance))
            let large = width(performance, CPUPageContent.barWidth(cores: performance, besideCores: efficiency))
            XCTAssertLessThanOrEqual(small + large + Instrument.Space.xl, card + 0.5, "\(efficiency)+\(performance)")
        }
        for cores in [8, 16, 20, 28] {
            XCTAssertLessThanOrEqual(width(cores, CPUPageContent.barWidth(cores: cores)), card + 0.5, "\(cores)")
        }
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
