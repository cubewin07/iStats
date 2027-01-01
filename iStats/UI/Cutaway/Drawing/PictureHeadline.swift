import SwiftUI
import iStatsCore

/// The large number with its unit and the sentence beside it. The first sentence is the loud line.
/// It stays on every tab, and says so itself when there is no reading, or none any more.
struct PictureHeadline: View {
    let stage: PictureStage
    /// Nil without a reading.
    let number: String?
    let unit: String
    let sentence: String?
    /// For VoiceOver, such as "34 percent".
    let spokenValue: String?
    /// The quiet line below `sentence`, which is then shown as it is. The first one that fits; without one, it is left out.
    var details: [String]?
    var style = Style.normal

    enum Style {
        case normal
        /// Temperature: a smaller number that carries its own sign, 6 pt lower (`part2.js`).
        case compact
    }

    static let waitingSentence = "Taking the first reading. It takes about 2 seconds."
    static let pausedSentence = "These are the last readings. Nothing is being measured now."

    private var isWaiting: Bool { stage.moment == .first }
    private var hasNumber: Bool {
        if case .missing = stage.moment { return false }
        return number != nil && !isWaiting
    }

    private var text: String {
        switch stage.moment {
        case .live: return [sentence, details?.first].compactMap { $0 }.joined(separator: ". ")
        case .first: return Self.waitingSentence
        case .paused: return number == nil ? "No reading yet. Resume to start." : Self.pausedSentence
        case .missing(let reason): return reason
        }
    }

    var body: some View {
        let colors = Cutaway.colors(for: stage.destination)
        let isCompact = style == .compact
        let own = stage.moment == .live ? details : nil
        // The boards leave out the first period only while waiting and with `details`.
        let lines = own != nil ? (first: sentence ?? "", second: own?.first)
            : isWaiting ? (first: "Taking the first reading", second: "It takes about 2 seconds.") : Self.lines(text)
        HStack(alignment: .bottom, spacing: isCompact ? 14 : hasNumber || isWaiting ? 15 : 17) {
            if isWaiting {
                RoundedRectangle(cornerRadius: 16, style: .circular).fill(colors.track).frame(width: 104, height: 46)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: unit.count > 1 ? 6 : 2) {
                    Text(hasNumber ? number ?? "—" : "—").cutaway(isCompact ? Cutaway.Typography.mainNumberCompact : Cutaway.Typography.mainNumber)
                        .fontWeight(hasNumber ? nil : .regular)
                        .foregroundStyle(hasNumber && stage.moment != .paused ? colors.text : colors.secondTextOnLight)
                    if hasNumber, !unit.isEmpty {
                        Text(unit)
                            .cutaway(unit.count > 1 ? Cutaway.Typography.mainUnit : Cutaway.Typography.mainUnitSymbol)
                            .foregroundStyle(colors.secondTextOnLight)
                    }
                }
                .fixedSize()
                .frame(height: isCompact ? 56 : 62)
                .padding(.leading, isCompact ? 0 : -2)
                .offset(y: isCompact ? 3.5 : 5)
            }
            // A long name may take both lines. Better one whole sentence than two that are cut off.
            ViewThatFits(in: .horizontal) {
                twoLines(lines.first, lines.second)
                ForEach(Array((own ?? []).dropFirst().enumerated()), id: \.offset) { twoLines(lines.first, $0.element) }
                Text(lines.first).cutaway(Cutaway.Typography.bodyStrong).foregroundStyle(colors.text)
                    .lineLimit(2).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.bottom, isCompact ? 4.5 : 3.5)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(hasNumber ? (spokenValue.map { "\($0). \(text)" } ?? text) : text)
        .place(isCompact ? CGRect(x: 22, y: 54, width: 378, height: 54) : CGRect(x: 22, y: 48, width: 378, height: 60), alignment: .bottomLeading)
    }

    private func twoLines(_ first: String, _ second: String?) -> some View {
        let colors = Cutaway.colors(for: stage.destination)
        return VStack(alignment: .leading, spacing: 0) {
            Text(first).cutaway(Cutaway.Typography.bodyStrong).foregroundStyle(colors.text).frame(height: 19)
            if let second {
                Text(second).cutaway(Cutaway.Typography.body).foregroundStyle(colors.secondTextOnLight).frame(height: 19)
            }
        }
        .lineLimit(1)
    }

    static func lines(_ text: String) -> (first: String, second: String?) {
        guard let end = text.range(of: ". ") else { return (text, nil) }
        return (String(text[..<end.lowerBound]) + ".", String(text[end.upperBound...]))
    }
}

extension View {
    /// At a fixed place, counted from the top left like the boards.
    func place(_ rect: CGRect, alignment: Alignment = .topLeading) -> some View {
        frame(width: rect.width, height: rect.height, alignment: alignment).offset(x: rect.minX, y: rect.minY)
    }
}

extension View {
    /// The lines of the boards: text of `body` stands in lines of 19 pt and `small` in lines of 17 pt, 3 and 2 more than its own.
    func boardLines(_ extra: CGFloat = 3) -> some View { lineSpacing(extra).padding(.vertical, extra / 2) }
}

extension Text {
    func cutaway(_ style: Cutaway.Typography.Style) -> Text { font(style.font).tracking(style.tracking) }
}
