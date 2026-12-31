import SwiftUI
import iStatsCore

/// The Disk picture: the startup drive filled by used and purgeable space, external drives beside it, and what is read
/// and written. Measures are those of the board `A-Disk`; `DriveArrangement` adds the other numbers of drives.
struct DriveArt: PictureArt {
    static let destination = PanelDestination.category(.disk)
    let layout: DriveLayout

    var id: String { "disk-\(layout.drives.externals.count)\(layout.drives.hiddenCount > 0 ? "-more" : "")" }

    func drawBack(_ painter: Painter) {
        painter.light(of: Self.destination, height: Cutaway.Size.panelHeight)
        for drive in [layout.startup] + layout.externals {
            painter.frosted(drive, radius: DriveLayout.radius(drive), of: Self.destination)
        }
    }
}

/// The places of the board. On a low screen the small lines, the IOPS and "Used" and "Free" go first.
struct DriveLayout: Hashable {
    let height: CGFloat
    let isLow: Bool
    let drives: DriveArrangement

    init(_ stage: PictureStage, externalCount: Int) {
        height = stage.height
        // The drives of the board without what is around them.
        isLow = stage.height - 198 < 88
        drives = DriveArrangement(externalCount: externalCount, height: isLow ? stage.height - 169 : stage.height - 198)
    }

    var startup: CGRect { place(drives.startup) }
    var externals: [CGRect] { drives.externals.map(place) }
    var countLine: CGRect? { drives.countLine.map { place($0).offsetBy(dx: 4, dy: 0) } }
    /// Used and free with their names.
    var showsCaptions: Bool { drives.size.height >= 88 }
    var speeds: CGFloat { isLow ? height - 37 : height - 60 }
    var readLine: CGRect { CGRect(x: 146, y: speeds + 11, width: 55, height: SpeedLine.height) }
    var writeLine: CGRect { CGRect(x: 328, y: speeds + 11, width: 70, height: SpeedLine.height) }

    /// Around the words of the startup drive and of an upright one.
    func margins(isUpright: Bool = false) -> EdgeInsets {
        EdgeInsets(top: isLow && !showsCaptions ? 8 : isUpright ? 25 : 17, leading: 20, bottom: isLow && !showsCaptions ? 7 : 15, trailing: isUpright ? 14 : 20)
    }

    private func place(_ rect: CGRect) -> CGRect { rect.offsetBy(dx: 14, dy: 124) }
    static func isUpright(_ drive: CGRect) -> Bool { drive.width < 130 }
    /// 28 on a drive as high as on the board.
    static func radius(_ drive: CGRect) -> CGFloat { drive.height > 100 ? 28 : (drive.height * 0.36).rounded() }
    /// From the frame to the space inside.
    static func inset(_ drive: CGRect) -> CGFloat { drive.height > 100 ? 7 : 4 }
    static func inside(_ drive: CGRect) -> CGRect { drive.insetBy(dx: inset(drive), dy: inset(drive)) }
}

// MARK: - Reading

/// What the disk picture shows. Two equal readings draw nothing.
struct DriveReading: Equatable {
    struct Drive: Equatable {
        /// Only shown, never stored or logged.
        let name: String
        let total: UInt64
        /// Without the space that macOS can clear, if that is known.
        let used: UInt64
        let free: UInt64
        /// Nil if macOS does not say.
        let purgeable: UInt64?
        /// Orange, as in the alert about it.
        let isNearlyFull: Bool

        /// From 0 to 1, with purgeable space counted as `purgeableShare` when it is known.
        var usedShare: Double { total > 0 ? min(1, Double(used) / Double(total)) : 0 }
        var purgeableShare: Double { total > 0 ? min(1 - usedShare, Double(purgeable ?? 0) / Double(total)) : 0 }
        /// Nothing about its size could be read.
        var isUnknown: Bool { total == 0 }
    }

    struct Speed: Equatable {
        let bytesPerSec: Double
        let operations: Double?
        /// The last minute, from 0 (start) to 1 (now).
        let minute: CalmCurve
    }

    let startup: Drive?
    let externals: [Drive]
    let read: Speed?
    let write: Speed?
    let sentence: String?
    var standard = Units.ByteUnitStandard.si

    static let sparkSeconds: TimeInterval = 60
}

extension DriveReading {
    /// - Parameters:
    ///   - fullPercent: From here on a drive is nearly full; the limit of the disk alert.
    init(
        sample: Sample<DiskSample>, history: [Sample<DiskSample>], interval: TimeInterval = 1,
        fullPercent: Double = 90, standard: Units.ByteUnitStandard = .si
    ) {
        func drive(_ volume: VolumeCapacity) -> Drive {
            let percent = volume.total > 0 ? Double(volume.used) / Double(volume.total) * 100 : 0
            return Drive(
                name: volume.name, total: volume.total, used: volume.usedWithoutPurgeable, free: volume.free, purgeable: volume.purgeable,
                isNearlyFull: percent >= fullPercent)
        }
        let end = sample.timestamp
        let all = history.filter { $0.timestamp < end && end.timeIntervalSince($0.timestamp) <= Self.sparkSeconds + 5 } + [sample]
        func speed(_ bytes: KeyPath<DiskIO, Double>, _ operations: KeyPath<DiskIO, Double>) -> Speed? {
            guard let io = sample.value.io, io[keyPath: bytes].isFinite else { return nil }
            let points = all.compactMap { entry in
                entry.value.io.map { ChartPoint(timestamp: entry.timestamp.timeIntervalSince1970, value: max(0, $0[keyPath: bytes])) }
            }
            return Speed(
                bytesPerSec: max(0, io[keyPath: bytes]), operations: io[keyPath: operations],
                minute: CalmCurve(points: points, from: end.addingTimeInterval(-Self.sparkSeconds), to: end, steps: 29,
                                  longestGap: max(6, SmoothCurve.longestGap(interval: interval)),
                                  // The board shows these lines as they were read: only readings within one step are joined.
                                  spread: 0.4, easing: 0))
        }
        let startup = sample.value.volumes.first { $0.mountPoint == "/" }
        self.init(
            startup: startup.map(drive), externals: sample.value.volumes.filter { $0.mountPoint != "/" && !$0.isHidden }.map(drive),
            read: speed(\.bytesReadPerSec, \.readOpsPerSec), write: speed(\.bytesWrittenPerSec, \.writeOpsPerSec),
            sentence: startup.flatMap { volume in
                let words = PanelSentences.disk(volume, health: sample.value.health)
                // The number and the picture leave purgeable space out, so the sentence does too.
                guard let words, volume.purgeable != nil, volume.total > 0, let end = words.range(of: ". ") else { return words }
                let share = Int((Double(volume.usedWithoutPurgeable) / Double(volume.total) * 100).rounded())
                return words[..<end.lowerBound] + ". \(share)% of \(Self.size(volume.total)) is used."
            },
            standard: standard)
    }

    /// Sizes as in Finder: "612 GB", "1.82 TB".
    static func size(_ bytes: UInt64) -> String {
        let parts = Units.byteComponents(bytes, standard: .si)
        let isTera = parts.unit == "TB" || parts.unit == "PB"
        var number = String(format: isTera ? "%.2f" : parts.format, parts.value)
        if isTera { while number.hasSuffix("0") || number.hasSuffix(".") { let last = number.removeLast(); if last == "." { break } } }
        return number + " " + parts.unit
    }

    func rate(_ bytesPerSec: Double) -> (number: String, unit: String) {
        let parts = Units.rateComponents(bytesPerSec, unit: .bytesPerSecond, standard: standard)
        return (String(format: parts.value < 9.95 ? parts.format : "%.0f", parts.value), parts.unit)
    }

    /// Short from ten thousand on, so that the line beside it keeps its place.
    static func operations(_ count: Double) -> String {
        guard count.isFinite, count >= 0 else { return "—" }
        return count < 9_999.5 ? Units.groupedCount(Int(count.rounded())) : "\(Units.groupedCount(Int((count / 1000).rounded())))k"
    }
}

// MARK: - Live layer

/// Used and purgeable space in every drive.
enum DriveSpace {
    static func area(_ layout: DriveLayout) -> CGRect { CGRect(origin: CGPoint(x: 14, y: 124), size: layout.drives.size) }

    struct Shown: Hashable {
        struct Fill: Hashable {
            let used: Double
            let purgeable: Double
            let isNearlyFull: Bool
        }
        let layout: DriveLayout
        let isPaused: Bool
        let startup: Fill?
        let externals: [Fill?]
        /// Where the startup drive has its words. The stripes leave these places out, or a light word would lie on light lines.
        let words: [CGRect]

        init(_ reading: DriveReading?, stage: PictureStage) {
            /// A quarter of a point on the largest drive. Less would be drawn again without a visible change.
            func share(_ value: Double) -> Double { (value * 1600).rounded() / 1600 }
            func fill(_ drive: DriveReading.Drive) -> Fill? {
                drive.isUnknown ? nil : Fill(used: share(drive.usedShare), purgeable: share(drive.purgeableShare), isNearlyFull: drive.isNearlyFull)
            }
            layout = DriveLayout(stage, externalCount: reading?.externals.count ?? 0)
            isPaused = stage.moment == .paused
            startup = reading?.startup.flatMap(fill)
            externals = (reading?.externals ?? []).prefix(layout.drives.externals.count).map(fill)
            words = startup.map { $0.purgeable > 0 } == true
                ? DriveSpace.words(reading?.startup, layout) : []
        }
    }

    /// Name, used and free, as wide as they are.
    static func words(_ drive: DriveReading.Drive?, _ layout: DriveLayout) -> [CGRect] {
        guard let drive else { return [] }
        typealias Style = Cutaway.Typography
        let margins = layout.margins(), frame = layout.startup, height: CGFloat = layout.showsCaptions ? 37 : 21
        let left = frame.minX + margins.leading, right = frame.maxX - margins.trailing, bottom = frame.maxY - margins.bottom - height
        let free = Style.driveSize.width(of: DriveReading.size(drive.free))
        return [
            CGRect(x: left, y: frame.minY + margins.top, width: min(right - left, Style.driveName.width(of: drive.name)), height: 18),
            CGRect(x: left, y: bottom, width: Style.driveSize.width(of: DriveReading.size(drive.used)), height: height),
            CGRect(x: right - free, y: bottom, width: free, height: height),
        ].map { $0.insetBy(dx: -4, dy: -2) }
    }

    static func draw(_ shown: Shown, with painter: Painter) { painter.dimmed(if: shown.isPaused) { drawReading(shown, painter) } }

    private static func drawReading(_ shown: Shown, _ painter: Painter) {
        for (frame, fill) in [(shown.layout.startup, shown.startup)] + zip(shown.layout.externals, shown.externals) {
            guard let fill else { continue }
            let inside = DriveLayout.inside(frame)
            // Only one drive beside the startup drive stands upright.
            painter.within(Painter.rounded(inside, DriveLayout.radius(frame) - DriveLayout.inset(frame))) {
                draw(fill, in: inside, isUpright: DriveLayout.isUpright(frame), hasEdge: shown.layout.showsCaptions || !DriveLayout.isUpright(frame), painter)
                if frame == shown.layout.startup { stripes(fill, in: inside, besides: shown.words, painter) }
            }
        }
    }

    private static func draw(_ fill: Shown.Fill, in inside: CGRect, isUpright: Bool, hasEdge: Bool, _ painter: Painter) {
        let dark = painter.isDark, edge = CutawayPalette.usedSpaceEdge(dark: dark)
        let stops = CutawayPalette.usedSpace(dark: dark, nearlyFull: fill.isNearlyFull)
        guard fill.used > 0 else { return }
        if isUpright {
            let height = inside.height * fill.used
            let used = CGRect(x: inside.minX, y: inside.maxY - height, width: inside.width, height: height)
            let shape = Painter.rounded(used, topLeft: 9, topRight: 9, bottomRight: 0, bottomLeft: 0)
            painter.fill(shape, stops, from: CGPoint(x: 0, y: used.maxY), to: CGPoint(x: 0, y: used.minY))
            // On a low screen the edge would run through the name.
            if hasEdge { painter.within(shape) { painter.ring(shape, inside: shape.moved(0, 1), color: edge) } }
        } else {
            let used = CGRect(x: inside.minX, y: inside.minY, width: inside.width * fill.used, height: inside.height)
            let shape = Painter.rounded(used, topLeft: 0, topRight: 9, bottomRight: 9, bottomLeft: 0)
            painter.fill(shape, stops, in: used, degrees: 100)
            painter.within(shape) { painter.ring(shape, inside: shape.moved(-1, 0), color: edge) }
        }
    }

    private static func stripes(_ fill: Shown.Fill, in inside: CGRect, besides words: [CGRect], _ painter: Painter) {
        guard fill.purgeable > 0 else { return }
        var clear = CGPath(rect: inside, transform: nil)
        for word in words { clear = clear.subtracting(Painter.rounded(word, 5)) }
        painter.within(clear) {
            painter.stripes(
                CGRect(x: inside.minX + inside.width * fill.used + 2, y: inside.minY, width: inside.width * fill.purgeable, height: inside.height),
                radius: 6, color: CutawayPalette.purgeableStripe(dark: painter.isDark))
        }
    }
}

private extension CGPath {
    func moved(_ x: CGFloat, _ y: CGFloat) -> CGPath {
        var shift = CGAffineTransform(translationX: x, y: y)
        return copy(using: &shift) ?? self
    }
}

/// The last minute of reading or writing, fading in from the left. Clear space around it leaves room for its light.
enum SpeedLine {
    static let height: CGFloat = 34
    static let margin: CGFloat = 8
    /// Less than this is no work for a drive, so its line stays low.
    static let quietest = 1_000_000.0

    struct Shown: Hashable {
        let minute: CalmCurve?
        let isWriting: Bool
        let isPaused: Bool
        let place: CGRect

        func hash(into hasher: inout Hasher) {
            hasher.combine(isWriting)
            hasher.combine(minute?.runs.last?.last?.y)
        }
    }

    /// Room for the light of the line.
    static func area(_ place: CGRect) -> CGRect { place.insetBy(dx: -margin, dy: -margin) }

    static func draw(_ shown: Shown, with painter: Painter) {
        painter.context.saveGState()
        painter.context.translateBy(x: shown.place.minX, y: shown.place.minY)
        painter.dimmed(if: shown.isPaused) { drawLine(shown, width: shown.place.width, painter) }
        painter.context.restoreGState()
    }

    private static func drawLine(_ shown: Shown, width: CGFloat, _ painter: Painter) {
        guard let runs = shown.minute?.runs, let most = runs.joined().map(\.y).max() else { return }
        let dark = painter.isDark
        let color = shown.isWriting ? CutawayPalette.writeLine(dark: dark) : CutawayPalette.Skin(for: DriveArt.destination, dark: dark).accent
        let scale = max(most, quietest) * 1.05
        for run in runs where run.count > 1 {
            let points = run.map { CGPoint(x: $0.x * width, y: 33 - min(1, $0.y / scale) * 32) }
            let path = CGMutablePath()
            path.addCurve(through: points)
            let area = path.mutableCopy() ?? CGMutablePath()
            area.addLine(to: CGPoint(x: points[points.count - 1].x, y: 33))
            area.addLine(to: CGPoint(x: points[0].x, y: 33))
            area.closeSubpath()
            // Nothing is left of the start, where the line enters from outside, or right of now.
            painter.within(CGPath(rect: CGRect(x: 0, y: -margin, width: width, height: height + 2 * margin), transform: nil)) {
                painter.fillDown(area, [(0, color.withAlpha(0.5)), (1, color.withAlpha(0.02))])
                painter.glowingLine(path, color: color, glow: color, width: 1.8, spread: 7, strength: 0.2)
            }
        }
        painter.fadeIn(from: 0, to: width * 0.24)
    }
}

// MARK: - Picture

struct DrivePicture: View {
    /// Nil until the first reading.
    let reading: DriveReading?
    var stage = PictureStage.full(DriveArt.destination)
    var cache: PictureCache = .shared

    private let colors = Cutaway.colors(for: DriveArt.destination)

    var body: some View {
        let reading = stage.showsReading ? reading : nil
        let layout = DriveLayout(stage, externalCount: reading?.externals.count ?? 0)
        LayeredPicture(art: DriveArt(layout: layout), size: stage.size, ground: colors.base, cache: cache) {
            ZStack(alignment: .topLeading) {
                headline(reading).accessibilitySortPriority(9)
                if stage.showsDrawing {
                    PictureLiveLayer(reading: DriveSpace.Shown(reading, stage: stage), area: DriveSpace.area(layout), draw: DriveSpace.draw)
                        .place(DriveSpace.area(layout)).accessibilityHidden(true)
                    startup(reading?.startup, layout).accessibilitySortPriority(8)
                    if let reading {
                        ForEach(layout.externals.indices, id: \.self) {
                            external(reading.externals[$0], layout.externals[$0], layout).accessibilitySortPriority(7 - Double($0) / 10)
                        }
                        if let line = layout.countLine {
                            quiet("and \(layout.drives.hiddenCount) more").place(line, alignment: .leading).accessibilitySortPriority(6)
                        }
                    }
                    speed("Reading", reading?.read, isWriting: false, layout).accessibilitySortPriority(5)
                    speed("Writing", reading?.write, isWriting: true, layout).accessibilitySortPriority(4)
                }
            }
            .frame(width: stage.size.width, height: stage.size.height, alignment: .topLeading)
            .accessibilityElement(children: .contain)
        }
    }

    private func headline(_ reading: DriveReading?) -> some View {
        let size = reading?.startup.flatMap { $0.isUnknown ? nil : DriveReading.size($0.free) }
        let parts = size?.split(separator: " ").map(String.init)
        return PictureHeadline(
            stage: stage, number: parts?.first, unit: (parts?.last ?? "GB") + " free",
            sentence: reading?.sentence ?? "The startup drive cannot be read.", spokenValue: size.map { "\($0) free on the startup drive" })
    }

    private func quiet(_ text: String) -> some View {
        Text(text).cutaway(Cutaway.Typography.small).foregroundStyle(colors.secondTextOnLight).lineLimit(1)
    }

    // MARK: Drives

    private func sizeText(_ title: String, _ size: UInt64?, _ alignment: HorizontalAlignment, _ layout: DriveLayout) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            if layout.showsCaptions { Text(title).cutaway(Cutaway.Typography.small).frame(height: 16) }
            Text(size.map(DriveReading.size) ?? "—").cutaway(Cutaway.Typography.driveSize).frame(height: 21)
        }
        .lineLimit(1)
        .fixedSize()
    }

    private func startup(_ drive: DriveReading.Drive?, _ layout: DriveLayout) -> some View {
        let known = drive.flatMap { $0.isUnknown ? nil : $0 }
        return VStack(alignment: .leading, spacing: 0) {
            Text(drive?.name ?? "Startup drive").cutaway(Cutaway.Typography.driveName).lineLimit(1).truncationMode(.middle).frame(height: 18)
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 8) {
                sizeText("Used", known?.used, .leading, layout)
                Spacer(minLength: 0)
                sizeText("Free", known?.free, .trailing, layout)
            }
        }
        .foregroundStyle(colors.text)
        .padding(layout.margins())
        .place(layout.startup)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(drive, "Startup drive"))
    }

    private func external(_ drive: DriveReading.Drive, _ frame: CGRect, _ layout: DriveLayout) -> some View {
        let free = drive.isUnknown ? nil : drive.free
        return Group {
            if DriveLayout.isUpright(frame) {
                VStack(alignment: .leading, spacing: 0) {
                    // 2 pt more than on the board for the name: the letters are a little wider than in Chrome.
                    Text(drive.name).cutaway(Cutaway.Typography.driveName).tracking(-0.28).lineLimit(1).truncationMode(.middle)
                        .frame(width: frame.width - 34, height: 18, alignment: .leading)
                    Spacer(minLength: 0)
                    sizeText("Free", free, .leading, layout)
                }
                .padding(layout.margins(isUpright: true))
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 6) {
                    Text(drive.name).cutaway(Cutaway.Typography.smallStrong)
                    Spacer(minLength: 0)
                    Text(free.map(DriveReading.size) ?? "—").cutaway(Cutaway.Typography.smallNumber).fixedSize()
                }
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(maxHeight: .infinity)
            }
        }
        .foregroundStyle(colors.text)
        .place(frame)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(drive, "External drive"))
    }

    private func spoken(_ drive: DriveReading.Drive?, _ kind: String) -> String {
        guard let drive, !drive.isUnknown else { return "\(drive?.name ?? kind), size not known" }
        let purgeable = drive.purgeable.map { $0 > 0 ? ", \(DriveReading.size($0)) can be cleared by macOS" : "" } ?? ""
        return "\(drive.name), \(Int((drive.usedShare * 100).rounded()))% used, \(DriveReading.size(drive.free)) free\(purgeable)"
            + (drive.isNearlyFull ? ", nearly full" : "")
    }

    // MARK: Reading and writing

    private func speed(_ name: String, _ speed: DriveReading.Speed?, isWriting: Bool, _ layout: DriveLayout) -> some View {
        let rate = speed.flatMap { reading?.rate($0.bytesPerSec) }
        let operations = speed?.operations.map { ", \(DriveReading.operations($0)) IOPS" } ?? ""
        let line = isWriting ? layout.writeLine : layout.readLine, x: CGFloat = isWriting ? 219 : 22
        let number = HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(rate?.number ?? "—").cutaway(Cutaway.Typography.driveRate).monospacedDigit()
            Text(rate?.unit ?? "").cutaway(Cutaway.Typography.driveRateUnit)
        }
        .foregroundStyle(colors.text)
        .frame(height: 25)
        return ZStack(alignment: .topLeading) {
            if layout.isLow {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    quiet(name)
                    number
                }
                .fixedSize()
                .place(CGRect(x: x, y: layout.speeds, width: 180, height: 25))
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    quiet(name + operations).frame(height: 16)
                    number
                }
                .fixedSize()
                .place(CGRect(x: x, y: layout.speeds, width: line.minX - x, height: 41))
                PictureLiveLayer(
                    reading: SpeedLine.Shown(minute: speed?.minute, isWriting: isWriting, isPaused: stage.moment == .paused, place: line),
                    area: SpeedLine.area(line), draw: SpeedLine.draw)
                    .place(SpeedLine.area(line))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(rate.map { "\($0.number) \($0.unit)" } ?? "no reading")\(operations)")
    }
}

// MARK: - Gallery

#if DEBUG
extension VolumeCapacity {
    /// An invented drive, in GB.
    static func sample(_ name: String, total: Double, free: Double, purgeable: Double? = nil, isStartup: Bool = false) -> VolumeCapacity {
        func bytes(_ gigabytes: Double) -> UInt64 { UInt64(gigabytes * 1e9) }
        return VolumeCapacity(
            name: name, mountPoint: isStartup ? "/" : "/Volumes/\(name)", total: bytes(total), used: bytes(total - free), free: bytes(free),
            purgeable: purgeable.map(bytes))
    }
}

extension DriveReading {
    /// The board's drives, or others.
    static func board(
        externals: [VolumeCapacity] = [.sample("Samsung T7", total: 2000, free: 180)], purgeable: Double? = 48, free: Double = 334, speed: Double = 1
    ) -> DriveReading {
        let count = BoardSeries.read.count
        let samples = (0..<count).map { index in
            Sample(value: DiskSample(
                volumes: [.sample("Macintosh HD", total: 994, free: free, purgeable: purgeable, isStartup: true)] + externals,
                io: DiskIO(bytesReadPerSec: BoardSeries.read[index] * 1e6 * speed, bytesWrittenPerSec: BoardSeries.write[index] * 1e6 * speed,
                           readOpsPerSec: 1240, writeOpsPerSec: 310),
                health: DiskHealth(smartLog: [UInt8](repeating: 0, count: 512))),
                   timestamp: BoardMoment.now.addingTimeInterval(Double(index - count + 1) * 60 / 29))
        }
        return DriveReading(sample: samples[count - 1], history: samples)
    }

    static let six: [VolumeCapacity] = ["Samsung T7", "Photo Archive", "Backup", "Films", "Scratch", "Stick"].enumerated().map {
        .sample($0.element, total: 2000, free: 180 + 300 * Double($0.offset))
    }
}

extension GalleryPart {
    static let disk: GalleryPart = {
        let full = PictureStage.full(DriveArt.destination), low = BoardMoment.low(DriveArt.destination)
        var paused = full, missing = full, first = full
        paused.moment = .paused
        missing.moment = .missing("No disk reading. macOS is not reporting it right now.")
        first.moment = .first
        func stick(_ free: Double) -> [VolumeCapacity] { [.sample("Stick", total: 64, free: free)] }
        return GalleryPart(
            name: "disk", destination: DriveArt.destination, size: CGSize(width: full.size.width, height: full.height),
            cases: [
                driveCase("board", .board(), full), driveCase("0", .board(externals: stick(64), purgeable: 0, free: 994, speed: 0), full),
                driveCase("50", .board(externals: stick(32), purgeable: 200, free: 497), full),
                driveCase("100", .board(externals: stick(0), purgeable: nil, free: 0), full),
                driveCase("purgeable", .board(purgeable: 900, free: 40), full), driveCase("alone", .board(externals: [], purgeable: nil), full),
                driveCase("two", .board(externals: Array(DriveReading.six.prefix(2))), full), driveCase("six", .board(externals: DriveReading.six), full),
                driveCase("no-startup", DriveReading(startup: nil, externals: [], read: nil, write: nil, sentence: nil), full),
                driveCase("paused", .board(), paused), driveCase("missing", nil, missing), driveCase("first", nil, first),
                driveCase("low", .board(), low), driveCase("low-six", .board(externals: DriveReading.six), low),
            ])
    }()

    private static func driveCase(_ name: String, _ reading: DriveReading?, _ stage: PictureStage) -> GalleryCase {
        let layout = DriveLayout(stage, externalCount: reading?.externals.count ?? 0), art = DriveArt(layout: layout), isPaused = stage.moment == .paused
        let space = DriveSpace.Shown(reading, stage: stage)
        let lines = layout.isLow ? [] : [
            SpeedLine.Shown(minute: reading?.read?.minute, isWriting: false, isPaused: isPaused, place: layout.readLine),
            SpeedLine.Shown(minute: reading?.write?.minute, isWriting: true, isPaused: isPaused, place: layout.writeLine),
        ]
        return GalleryCase(
            name: name, board: "A-Disk",
            picture: { AnyView(DrivePicture(reading: reading, stage: stage, cache: $0).onPanelLight(stage, cache: $0)) },
            ground: { painter in
                art.drawBack(painter)
                DriveSpace.draw(space, with: painter)
                for line in lines {
                    // In its own image, as the fading edge would take the picture away with it.
                    painter.context.beginTransparencyLayer(auxiliaryInfo: nil)
                    SpeedLine.draw(line, with: painter)
                    painter.context.endTransparencyLayer()
                }
            },
            fixed: art.drawBack,
            places: ([layout.startup] + layout.externals).map(DriveLayout.inside) + lines.map { SpeedLine.area($0.place) },
            texts: driveTexts(reading, stage, layout))
    }

    private static func driveTexts(_ reading: DriveReading?, _ stage: PictureStage, _ layout: DriveLayout) -> [GalleryText] {
        typealias Style = Cutaway.Typography
        var texts: [GalleryText?] = GalleryText.headline(hasReading: reading?.startup != nil && stage.moment == .live)
        func size(_ bytes: UInt64?, _ caption: String, in words: CGRect, _ alignment: HorizontalAlignment) {
            let (top, bottom) = words.divided(atDistance: layout.showsCaptions ? 16 : 0, from: .minYEdge)
            if layout.showsCaptions { texts.append(.written(caption, caption, Style.small, in: top, alignment)) }
            texts.append(.written(caption + ", size", bytes.map(DriveReading.size) ?? "—", Style.driveSize, in: bottom, alignment))
        }
        func words(_ frame: CGRect, isUpright: Bool = false) -> (name: CGRect, sizes: CGRect) {
            let margins = layout.margins(isUpright: isUpright), height: CGFloat = layout.showsCaptions ? 37 : 21
            let x = frame.minX + margins.leading, width = frame.width - margins.leading - margins.trailing
            return (CGRect(x: x, y: frame.minY + margins.top, width: width, height: 18),
                    CGRect(x: x, y: frame.maxY - margins.bottom - height, width: width, height: height))
        }
        let start = words(layout.startup)
        texts.append(.written("startup drive", reading?.startup?.name ?? "Startup drive", Style.driveName, in: start.name))
        size(reading?.startup?.used, "Used", in: start.sizes, .leading)
        size(reading?.startup?.free, "Free", in: start.sizes, .trailing)
        for (drive, frame) in zip(reading?.externals ?? [], layout.externals) {
            if DriveLayout.isUpright(frame) {
                let place = words(frame, isUpright: true)
                texts.append(.written("external drive", drive.name, Style.driveName, in: place.name))
                size(drive.free, "Free", in: place.sizes, .leading)
            } else {
                let row = CGRect(x: frame.minX + 12, y: frame.midY - 8, width: frame.width - 24, height: 16)
                let free = Style.smallNumber.width(of: DriveReading.size(drive.free))
                texts += [
                    .written("external drive", drive.name, Style.smallStrong, in: CGRect(x: row.minX, y: row.minY, width: row.width - free - 4, height: 16)),
                    .written("external drive, free", DriveReading.size(drive.free), Style.smallNumber, in: row, .trailing),
                ]
            }
        }
        if let line = layout.countLine {
            texts.append(.written("more drives", "and \(layout.drives.hiddenCount) more", Style.small, in: line, color: \.secondTextOnLight))
        }
        for (name, speed, x) in [("Reading", reading?.read, 22.0), ("Writing", reading?.write, 219)] {
            let number: CGFloat = layout.isLow ? x + Style.small.width(of: name) + 8 : x
            let line = layout.isLow ? name : name + (speed?.operations.map { ", \(DriveReading.operations($0)) IOPS" } ?? "")
            texts += [
                .written(name, line, Style.small, in: CGRect(x: x, y: layout.speeds + (layout.isLow ? 6 : 0), width: 130, height: 17), color: \.secondTextOnLight),
                .init(name: name + ", speed", rect: CGRect(x: number - 1, y: layout.speeds + (layout.isLow ? 0 : 16), width: 90, height: 25), color: \.text),
            ]
        }
        return texts.compactMap { $0 }
    }
}
#endif
