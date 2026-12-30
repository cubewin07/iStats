import SwiftUI
import iStatsCore

/// The Disk picture: the startup drive filled by used and purgeable space, external drives beside it, and what is read
/// and written. Measures are those of the board `A-Disk`; `DriveArrangement` adds the other numbers of drives.
struct DriveArt: PictureArt {
    static let destination = PanelDestination.category(.disk)
    /// Upper left corner of the drives.
    static let origin = CGPoint(x: 14, y: 124)

    let drives: DriveArrangement

    var id: String { "disk-\(drives.externals.count)\(drives.hiddenCount > 0 ? "-more" : "")" }

    func drawBack(_ painter: Painter) {
        painter.light(of: Self.destination, height: Cutaway.Size.panelHeight)
        for drive in [drives.startup] + drives.externals {
            painter.frosted(drive.offsetBy(dx: Self.origin.x, dy: Self.origin.y), radius: Self.radius(drive), of: Self.destination)
        }
    }

    /// 28 on a drive as high as on the board.
    static func radius(_ drive: CGRect) -> CGFloat { drive.height > 100 ? 28 : (drive.height * 0.36).rounded() }
    /// From the frame to the space inside.
    static func inset(_ drive: CGRect) -> CGFloat { drive.height > 100 ? 7 : 4 }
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
    let sentence: (first: String, second: String?)?
    var standard = Units.ByteUnitStandard.si

    static let sparkSeconds: TimeInterval = 60

    static func == (a: DriveReading, b: DriveReading) -> Bool {
        a.startup == b.startup && a.externals == b.externals && a.read == b.read && a.write == b.write && a.standard == b.standard
            && a.sentence?.first == b.sentence?.first && a.sentence?.second == b.sentence?.second
    }
}

extension DriveReading {
    /// - Parameters:
    ///   - fullPercent: From here on a drive is nearly full; the limit of the disk alert.
    @MainActor init(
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
            startup: startup.map(drive), externals: sample.value.volumes.filter { $0.mountPoint != "/" }.map(drive),
            read: speed(\.bytesReadPerSec, \.readOpsPerSec), write: speed(\.bytesWrittenPerSec, \.writeOpsPerSec),
            sentence: startup.flatMap { volume in
                let words = PanelSentences.disk(volume, health: sample.value.health).map(ChipPicture.lines)
                // The number and the picture leave purgeable space out, so the sentence does too.
                guard let words, volume.purgeable != nil else { return words }
                let share = Int((Double(volume.usedWithoutPurgeable) / Double(volume.total) * 100).rounded())
                let used = "\(share)% of \(Self.size(volume.total)) is used."
                return words.second == nil ? (used, nil) : (words.first, used)
            },
            standard: standard)
    }

    var arrangement: DriveArrangement { DriveArrangement(externalCount: externals.count) }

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
    static let area = CGRect(origin: DriveArt.origin, size: DriveArrangement.size)

    struct Shown: Equatable {
        struct Fill: Equatable {
            let used: Double
            let purgeable: Double
            let isNearlyFull: Bool
        }
        let arrangement: DriveArrangement
        let startup: Fill?
        let externals: [Fill?]
        /// Where the startup drive has its words. The stripes leave these places out, or a light word would lie on light lines.
        let words: [CGRect]

        init(_ reading: DriveReading?) {
            /// A quarter of a point on the largest drive. Less would be drawn again without a visible change.
            func share(_ value: Double) -> Double { (value * 1600).rounded() / 1600 }
            func fill(_ drive: DriveReading.Drive) -> Fill? {
                drive.isUnknown ? nil : Fill(used: share(drive.usedShare), purgeable: share(drive.purgeableShare), isNearlyFull: drive.isNearlyFull)
            }
            arrangement = reading?.arrangement ?? DriveArrangement(externalCount: 0)
            startup = reading?.startup.flatMap(fill)
            externals = (reading?.externals ?? []).prefix(DriveArrangement.mostExternals).map(fill)
            words = startup.map { $0.purgeable > 0 } == true
                ? DriveSpace.words(reading?.startup, in: arrangement.startup.offsetBy(dx: DriveArt.origin.x, dy: DriveArt.origin.y)) : []
        }
    }

    private static func words(_ drive: DriveReading.Drive?, in frame: CGRect) -> [CGRect] {
        guard let drive else { return [] }
        func width(_ text: String, _ style: Cutaway.Typography.Style) -> CGFloat {
            (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: style.size, weight: .semibold)]).width.rounded(.up)
        }
        let used = width(DriveReading.size(drive.used), Cutaway.Typography.driveSize), free = width(DriveReading.size(drive.free), Cutaway.Typography.driveSize)
        let left = frame.minX + 20, right = frame.maxX - 20, bottom = frame.maxY - 52
        return [
            CGRect(x: left, y: frame.minY + 17, width: min(right - left, width(drive.name, Cutaway.Typography.driveName)), height: 18),
            CGRect(x: left, y: bottom, width: used, height: 37), CGRect(x: right - free, y: bottom, width: free, height: 37),
        ].map { $0.insetBy(dx: -4, dy: -2) }
    }

    static func draw(_ shown: Shown, with painter: Painter) {
        let drives = [(shown.arrangement.startup, shown.startup)] + zip(shown.arrangement.externals, shown.externals)
        for (frame, fill) in drives {
            guard let fill else { continue }
            let place = frame.offsetBy(dx: DriveArt.origin.x, dy: DriveArt.origin.y), inset = DriveArt.inset(frame)
            let inside = place.insetBy(dx: inset, dy: inset)
            // Only one drive beside the startup drive stands upright.
            let isUpright = frame.width < frame.height
            painter.within(Painter.rounded(inside, DriveArt.radius(frame) - inset)) { draw(fill, in: inside, isUpright: isUpright, painter) }
            if frame == shown.arrangement.startup {
                painter.within(Painter.rounded(inside, DriveArt.radius(frame) - inset)) { stripes(fill, in: inside, besides: shown.words, painter) }
            }
        }
    }

    private static func draw(_ fill: Shown.Fill, in inside: CGRect, isUpright: Bool, _ painter: Painter) {
        let dark = painter.isDark, edge = CutawayPalette.usedSpaceEdge(dark: dark)
        let stops = CutawayPalette.usedSpace(dark: dark, nearlyFull: fill.isNearlyFull)
        guard fill.used > 0 else { return }
        if isUpright {
            let height = inside.height * fill.used
            let used = CGRect(x: inside.minX, y: inside.maxY - height, width: inside.width, height: height)
            let shape = Painter.rounded(used, topLeft: 9, topRight: 9, bottomRight: 0, bottomLeft: 0)
            painter.fill(shape, stops, from: CGPoint(x: 0, y: used.maxY), to: CGPoint(x: 0, y: used.minY))
            painter.within(shape) { painter.ring(shape, inside: shape.moved(0, 1), color: edge) }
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

    struct Shown: Equatable {
        let minute: CalmCurve?
        let isWriting: Bool
    }

    static func draw(_ shown: Shown, width: CGFloat, with painter: Painter) {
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
    var problem: String?
    var height: CGFloat = Cutaway.Size.panelHeight
    var cache: PictureCache = .shared

    private let colors = Cutaway.colors(for: DriveArt.destination)

    var body: some View {
        let arrangement = reading?.arrangement ?? DriveArrangement(externalCount: 0)
        LayeredPicture(
            art: DriveArt(drives: arrangement), size: CGSize(width: Cutaway.Size.panelWidth, height: height), ground: colors.base, cache: cache
        ) {
            ZStack(alignment: .topLeading) {
                headline
                ReadingLayer(area: DriveSpace.area, shown: DriveSpace.Shown(reading), draw: DriveSpace.draw).at(DriveSpace.area).accessibilityHidden(true)
                startup(reading?.startup, arrangement.startup)
                if let reading {
                    ForEach(arrangement.externals.indices, id: \.self) { external(reading.externals[$0], arrangement.externals[$0]) }
                    if let line = arrangement.countLine {
                        quiet("and \(arrangement.hiddenCount) more")
                            .at(line.offsetBy(dx: DriveArt.origin.x + 4, dy: DriveArt.origin.y), .leading)
                    }
                }
                speed("Reading", reading?.read, isWriting: false, x: 22, line: CGRect(x: 146, y: 281, width: 55, height: SpeedLine.height))
                speed("Writing", reading?.write, isWriting: true, x: 219, line: CGRect(x: 328, y: 281, width: 70, height: SpeedLine.height))
            }
            .frame(width: Cutaway.Size.panelWidth, height: height, alignment: .topLeading)
            .accessibilityElement(children: .contain)
        }
    }

    private var headline: some View {
        let size = problem == nil ? reading?.startup.flatMap { $0.isUnknown ? nil : DriveReading.size($0.free) } : nil
        let parts = size?.split(separator: " ").map(String.init)
        let words = reading?.sentence
        return PictureHeadline(
            number: parts?.first ?? "—", unit: (parts?.last ?? "GB") + " free",
            first: problem ?? words?.first ?? (reading == nil ? "Taking the first reading." : "The startup drive cannot be read."),
            second: problem == nil ? words?.second : nil,
            spoken: size.map { "\($0) free on the startup drive" } ?? "Free space not known", colors: colors)
    }

    private func quiet(_ text: String) -> some View {
        Text(text).style(Cutaway.Typography.small).foregroundStyle(colors.secondTextOnLight).lineLimit(1)
    }

    // MARK: Drives

    private func sizeText(_ title: String, _ size: UInt64?, _ alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(title).style(Cutaway.Typography.small).frame(height: 16)
            Text(size.map(DriveReading.size) ?? "—").style(Cutaway.Typography.driveSize).frame(height: 21)
        }
        .lineLimit(1)
        .fixedSize()
    }

    private func startup(_ drive: DriveReading.Drive?, _ frame: CGRect) -> some View {
        let known = drive.flatMap { $0.isUnknown ? nil : $0 }
        return VStack(alignment: .leading, spacing: 0) {
            Text(drive?.name ?? "Startup drive").style(Cutaway.Typography.driveName).lineLimit(1).truncationMode(.middle).frame(height: 18)
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 8) {
                sizeText("Used", known?.used, .leading)
                Spacer(minLength: 0)
                sizeText("Free", known?.free, .trailing)
            }
        }
        .foregroundStyle(colors.text)
        .padding(EdgeInsets(top: 17, leading: 20, bottom: 15, trailing: 20))
        .at(frame.offsetBy(dx: DriveArt.origin.x, dy: DriveArt.origin.y))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(drive, "Startup drive"))
    }

    private func external(_ drive: DriveReading.Drive, _ frame: CGRect) -> some View {
        let isUpright = frame.width < frame.height
        let free = drive.isUnknown ? nil : drive.free
        return Group {
            if isUpright {
                VStack(alignment: .leading, spacing: 0) {
                    // 2 pt more than on the board for the name: the letters are a little wider than in Chrome.
                    Text(drive.name).style(Cutaway.Typography.driveName).tracking(-0.28).lineLimit(1).truncationMode(.middle)
                        .frame(width: frame.width - 34, height: 18, alignment: .leading)
                    Spacer(minLength: 0)
                    sizeText("Free", free, .leading)
                }
                .padding(EdgeInsets(top: 25, leading: 20, bottom: 15, trailing: 14))
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 6) {
                    Text(drive.name).style(Cutaway.Typography.smallStrong)
                    Spacer(minLength: 0)
                    Text(free.map(DriveReading.size) ?? "—").style(Cutaway.Typography.smallNumber).fixedSize()
                }
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(maxHeight: .infinity)
            }
        }
        .foregroundStyle(colors.text)
        .at(frame.offsetBy(dx: DriveArt.origin.x, dy: DriveArt.origin.y))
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

    private func speed(_ name: String, _ speed: DriveReading.Speed?, isWriting: Bool, x: CGFloat, line: CGRect) -> some View {
        let rate = speed.flatMap { reading?.rate($0.bytesPerSec) }
        let operations = speed?.operations.map { ", \(DriveReading.operations($0)) IOPS" } ?? ""
        let area = line.insetBy(dx: -SpeedLine.margin, dy: -SpeedLine.margin)
        return ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                quiet(name + operations).frame(height: 16)
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(rate?.number ?? "—").style(Cutaway.Typography.driveRate).monospacedDigit()
                    Text(rate?.unit ?? "").style(Cutaway.Typography.driveRateUnit)
                }
                .foregroundStyle(colors.text)
                .frame(height: 25)
            }
            .fixedSize()
            .at(CGRect(x: x, y: 270, width: line.minX - x, height: 41))
            ReadingLayer(area: area, shown: SpeedLine.Shown(minute: speed?.minute, isWriting: isWriting)) { shown, painter in
                painter.context.translateBy(x: line.minX, y: line.minY)
                SpeedLine.draw(shown, width: line.width, with: painter)
            }
            .at(area)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(rate.map { "\($0.number) \($0.unit)" } ?? "no reading")\(operations)")
    }
}
