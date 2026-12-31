#if DEBUG
import SwiftUI
import iStatsCore

/// The readings of the Overview boards. Names of networks and apps are the invented ones of the drawings.
extension OverviewReading {
    private static func minute(_ values: [Double]) -> [MinuteCurve.Point] {
        values.enumerated().map { .init(x: Double($0.offset) / Double(values.count - 1), value: $0.element) }
    }

    /// The boards draw the same minute for every load, only higher or lower. It does not end at the number.
    private static func cpu(_ percent: Double, _ app: String, ends: Double) -> Load {
        let shape = [54.3, 50.9, 46.6, 42, 38.2, 35.7, 34.9, 35.7, 37.9, 41.2, 44.2, 45.5, 44.4, 42.4, 40.9, 39.9, 39.1, 38.4, 38.1, 38]
        return Load(percent: percent, minute: minute(shape.map { min(100, $0 / 38 * ends) }), app: app)
    }

    private static func gpu(_ percent: Double, _ watts: Double, _ app: String? = nil, ends: Double) -> Load {
        let shape = [25.1, 26.6, 27.9, 28.3, 27.4, 25.5, 24, 23.9, 26.1, 30.7, 36.6, 42.1, 45.2, 44.6, 40.9, 35.6, 30.9, 27.8, 26.4, 26]
        return Load(percent: percent, minute: minute(shape.map { min(100, $0 / 26 * ends) }), app: app, watts: watts)
    }

    private static func traffic(_ kind: String, _ name: String?, share: Double = 1) -> Traffic {
        let shape = [
            7.9, 9, 10.1, 10.6, 10.1, 9, 8, 7.8, 8.8, 10.8, 13.1, 15.3, 16.8, 17.5, 17.8, 18.1, 18.4, 18.3, 17.6, 16.3, 14.8, 13.3, 12, 11, 10.2, 9.3, 8.1,
            6.8, 5.6, 4.6, 3.8, 3.4, 3.8, 5, 6.7, 8.6, 10.3, 11.6, 12.2, 12.4,
        ]
        return Traffic(kind: kind, name: name, down: 12.4e6 * share, up: 1.8e6 * share, minute: minute(shape.map { $0 * 1e6 * share }))
    }

    private static func memory(_ used: Double, _ total: Double) -> Memory {
        Memory(used: UInt64(used * 1_073_741_824), total: UInt64(total * 1_073_741_824))
    }

    static func board(_ family: MachineFamily) -> OverviewReading {
        var reading = OverviewReading()
        reading.disk = .reading(Disk(freeBytes: 334_000_000_000, usedShare: 0.62))
        reading.alerts = [.disk]
        func watts(_ total: Double, _ cpu: Double, _ gpu: Double, _ today: ClosedRange<Double>) -> Part<Power> {
            PowerShares(total: total, cpu: cpu, gpu: gpu).map { .reading(.watts($0, day: PowerDay(range: today))) } ?? .missing
        }
        switch family {
        case .macBookAir:
            reading.cpu = .reading(cpu(24, "Xcode", ends: 28))
            reading.gpu = .reading(gpu(11, 2.1, ends: 14))
            reading.memory = .reading(memory(15.6, 24))
            reading.thermal = .reading(Heat(celsius: 52, part: "CPU"))
            reading.network = .reading(traffic("Wi-Fi", "Home-5G"))
            reading.fans = .reading([])
            reading.power = .reading(.battery(.board("")))
        case .macMini:
            reading.cpu = .reading(cpu(21, "Xcode", ends: 26))
            reading.gpu = .reading(gpu(9, 1.4, ends: 12))
            reading.memory = .reading(memory(31.2, 48))
            reading.thermal = .reading(Heat(celsius: 46, part: "CPU"))
            reading.network = .reading(traffic("Ethernet", nil))
            reading.fans = .reading([Fan(rpm: 1_000, share: 0.02)])
            reading.power = watts(12.6, 7.1, 1.4, 6...41)
        case .macStudio, .macPro:
            reading.cpu = .reading(cpu(28, "Xcode", ends: 32))
            reading.gpu = .reading(gpu(71, 41.6, "Figma", ends: 74))
            reading.memory = .reading(memory(62.4, 96))
            reading.thermal = .reading(Heat(celsius: 57, part: "GPU"))
            reading.network = .reading(traffic("Ethernet", nil))
            reading.fans = .reading([Fan(rpm: 1_330, share: 0.08), Fan(rpm: 1_330, share: 0.08)])
            reading.power = watts(78.5, 14.8, 41.6, 19...164)
        case .iMac:
            reading.cpu = .reading(cpu(19, "Xcode", ends: 24))
            reading.gpu = .reading(gpu(12, 1.9, ends: 15))
            reading.memory = .reading(memory(14.2, 24))
            reading.thermal = .reading(Heat(celsius: 49, part: "CPU"))
            reading.network = .reading(traffic("Wi-Fi", "Home-5G"))
            reading.fans = .reading([Fan(rpm: 1_260, share: 0.04), Fan(rpm: 1_260, share: 0.04)])
            reading.power = watts(41.5, 6.2, 1.9, 24...86)
        default:
            reading.cpu = .reading(cpu(34, "Xcode", ends: 38))
            reading.gpu = .reading(gpu(22, 4.6, ends: 26))
            reading.memory = .reading(memory(23.4, 36))
            reading.thermal = .reading(Heat(celsius: 58, part: "CPU"))
            reading.network = .reading(traffic("Wi-Fi", "Home-5G"))
            reading.fans = .reading([Fan(rpm: 2_310, share: 0.21), Fan(rpm: 2_490, share: 0.25)])
            reading.power = .reading(.battery(.board("")))
        }
        return reading
    }

    /// Everything at the same share, with the longest numbers at 100.
    static func all(_ percent: Double) -> OverviewReading {
        let share = percent / 100, level = Array(repeating: percent, count: 20)
        var reading = OverviewReading()
        reading.cpu = .reading(Load(percent: percent, minute: minute(level), app: percent == 100 ? "Visual Studio Code" : nil))
        reading.gpu = .reading(Load(percent: percent, minute: minute(level), app: nil, watts: percent * 1.18))
        reading.memory = .reading(memory(128 * share, 128))
        reading.disk = .reading(Disk(freeBytes: UInt64(8e12 * (1 - share)), usedShare: share))
        reading.thermal = .reading(Heat(celsius: 20 + 85 * share, part: percent == 100 ? "Battery" : "CPU"))
        reading.network = .reading(traffic("Wi-Fi", percent == 100 ? "A network with a long name" : "Home-5G", share: share * 90))
        reading.fans = .reading([Fan(rpm: Int(7_200 * share), share: share), Fan(rpm: Int(7_800 * share), share: share)])
        reading.power = .reading(.battery(.level(percent, .alone)))
        return reading
    }

    /// Changes one part for a test or a case.
    func with(_ change: (inout OverviewReading) -> Void) -> OverviewReading {
        var reading = self
        change(&reading)
        return reading
    }
}

extension GalleryPart {
    static let overview: GalleryPart = {
        let full = PictureStage.full(OverviewArt.destination), pro = OverviewReading.board(.macBookPro)
        func moment(_ moment: PictureStage.Moment) -> PictureStage {
            var stage = full
            stage.moment = moment
            return stage
        }
        let families: [(name: String, board: String, family: MachineFamily)] = [
            ("pro", "Main", .macBookPro), ("air", "Main-Air", .macBookAir), ("mini", "Main-Mini", .macMini), ("studio", "Main-Studio", .macStudio),
            ("imac", "Main-iMac", .iMac),
        ]
        var cases = [
            overviewCase("board", "Main", pro, .macBookPro, full),
            overviewCase("0", "Main", .all(0), .macBookPro, full),
            overviewCase("50", "Main", .all(50), .macBookPro, full),
            overviewCase("100", "Main", .all(100), .macBookPro, full),
            // As on the board: only the GPU has no reading.
            overviewCase("missing", "Main-Missing", pro.with { $0.gpu = .missing }, .macBookPro, full),
            overviewCase("missing-more", "Main-Missing", pro.with { $0.thermal = .missing; $0.fans = .missing; $0.network = .missing }, .macBookPro, full),
            overviewCase("missing-all", "Main-Missing", pro, .macBookPro, moment(.missing("No reading. macOS is not reporting it right now."))),
            overviewCase("first", "Main-First", nil, .macBookPro, moment(.first)),
            overviewCase("paused", "Main-Paused", pro, .macBookPro, moment(.paused)),
            overviewCase("off", "Main", pro.with { $0.gpu = .off; $0.disk = .off; $0.fans = .off; $0.thermal = .off }, .macBookPro, full),
            overviewCase("alerts", "Main", pro.with { $0.alerts = Set(MetricCategory.allCases) }, .macBookPro, full),
            overviewCase("charging", "Main", pro.with { $0.power = .reading(.battery(.board("Charging"))) }, .macBookPro, full),
            overviewCase("plugged", "Main", pro.with { $0.power = .reading(.battery(.board("Plugged"))) }, .macBookPro, full),
        ]
        for (name, board, family) in families {
            let reading = OverviewReading.board(family)
            if family != .macBookPro {
                cases.append(overviewCase(name, board, reading, family, full))
                cases.append(overviewCase("\(name)-paused", board, reading, family, moment(.paused)))
                cases.append(overviewCase("\(name)-missing", board, reading, family, moment(.missing("No reading. macOS is not reporting it right now."))))
            }
            cases.append(overviewCase("\(name)-low", board, reading, family, BoardMoment.low(OverviewArt.destination, scale: 0.5)))
            cases.append(overviewCase("\(name)-lower", board, reading, family, BoardMoment.low(OverviewArt.destination, scale: 0.75)))
        }
        cases.append(overviewCase("pro-low-missing", "Main-Missing", pro, .macBookPro, {
            var stage = BoardMoment.low(OverviewArt.destination, scale: 0.5)
            stage.moment = .missing("No reading. macOS is not reporting it right now.")
            return stage
        }()))
        cases.append(overviewCase("pro-low-100", "Main", .all(100), .macBookPro, BoardMoment.low(OverviewArt.destination, scale: 0.5)))
        return GalleryPart(name: "overview", destination: OverviewArt.destination, size: CGSize(width: full.size.width, height: full.height), cases: cases)
    }()

    private static func overviewCase(
        _ name: String, _ board: String, _ reading: OverviewReading?, _ family: MachineFamily, _ stage: PictureStage
    ) -> GalleryCase {
        let hasBattery = family == .macBookPro || family == .macBookAir
        let locale = Locale(identifier: "es_ES") // 24 hours, as on the board
        func clock(_ date: Date) -> String {
            var style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)
            style.timeZone = BoardMoment.zone
            return date.formatted(style)
        }
        let content = OverviewContent(
            reading: reading, places: OverviewPlaces(family, hasBattery: hasBattery, stage: stage), moment: stage.moment, clock: clock)
        return GalleryCase(
            name: name, board: board,
            picture: { cache in
                AnyView(OverviewPicture(reading: reading, family: family, hasBattery: hasBattery, stage: stage, cache: cache)
                    .environment(\.locale, locale).environment(\.timeZone, BoardMoment.zone).onPanelLight(stage, cache: cache))
            },
            ground: { painter in
                content.art.drawBack(painter)
                for item in content.items { item.live.draw(with: painter) }
            },
            fixed: content.art.drawBack,
            places: content.items.map(\.pane.rect),
            texts: content.items.flatMap { item in
                item.texts.map { text in
                    GalleryText(
                        name: "\(item.id) \(text.name)", rect: text.written, color: \.text, isLarge: text.style.size >= 19,
                        ownColor: { item.inks[$0 ? 1 : 0] })
                }
            })
    }
}
#endif
