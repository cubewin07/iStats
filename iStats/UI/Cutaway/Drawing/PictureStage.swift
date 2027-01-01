import Foundation
import iStatsCore

/// The place a picture gets in the panel, and what it should show there. The frame makes it from `StageLayout`.
///
/// The frame draws the light of the whole panel. A picture draws the same light in its own area first
/// (`painter.light(of:height:)` with the height of a full panel), so its opaque back has no visible edge.
/// Everything above `headline` stays where it is in every size and on every tab.
struct PictureStage: Equatable, Sendable {
    /// What the readings are worth right now.
    enum Moment: Equatable, Sendable {
        case live
        /// Before the first reading.
        case first
        /// The last readings, dimmed.
        case paused
        /// With the reason. Never shown as 0.
        case missing(String)
    }

    let destination: PanelDestination
    /// The picture with its header, on Now.
    let height: CGFloat
    /// Where the headline ends and the drawing begins.
    let headline: CGFloat
    /// The height of the drawing compared with its board: 1 on a normal screen, less on a low one.
    let scale: CGFloat
    /// False on the tabs that show only the headline. The size stays the same, so nothing is drawn again.
    var showsDrawing = true
    var moment = Moment.live

    /// Below the drawing, so that a shadow can fade out. Only the light may be seen there.
    static let bleed: CGFloat = 40

    /// The drawing stays until the page has covered it.
    func keepingDrawing(_ keeps: Bool) -> PictureStage {
        var stage = self
        stage.showsDrawing = showsDrawing || keeps
        return stage
    }

    /// The size of `LayeredPicture`.
    var size: CGSize { CGSize(width: Cutaway.Size.panelWidth, height: height + Self.bleed) }

    /// A place on the board in this stage: closer together from top to bottom, as wide as before.
    /// For parts and cells. Text keeps its size, so a small stage leaves out second lines instead.
    func rect(_ board: CGRect) -> CGRect {
        guard board.minY >= headline else { return board }
        return CGRect(
            x: board.minX, y: headline + (board.minY - headline) * scale, width: board.width, height: board.height * scale)
    }

    /// The board itself.
    static func full(_ destination: PanelDestination, hasBattery: Bool = true, hasFans: Bool = true) -> PictureStage {
        let size = StageLayout.Picture.of(destination, hasBattery: hasBattery, hasFans: hasFans)
        return PictureStage(destination: destination, height: size.full, headline: size.headline, scale: 1)
    }
}

extension PictureStage {
    /// The stage for a tab. Its size is always the one on Now, where the drawing is seen.
    init(
        for destination: PanelDestination, tab: PopoverTab, availableHeight: CGFloat, hasStrip: Bool = false,
        hasBattery: Bool = true, hasFans: Bool = true, moment: Moment = .live
    ) {
        let size = StageLayout.Picture.of(destination, hasBattery: hasBattery, hasFans: hasFans)
        func layout(_ tab: PopoverTab) -> StageLayout? {
            StageLayout(
                for: destination, tab: tab, availableHeight: availableHeight, hasStrip: hasStrip,
                hasBattery: hasBattery, hasFans: hasFans)
        }
        let now = layout(.overview)
        let scale = now?.pictureScale
        self.init(
            destination: destination, height: scale == nil ? size.full : now?.picture ?? size.full, headline: size.headline,
            scale: scale ?? 1, showsDrawing: layout(tab)?.pictureScale != nil, moment: moment)
    }
}

/// The light of a whole panel, behind everything. Always that of a full panel, so it stands still when a panel resizes.
struct PanelLightArt: PictureArt {
    let destination: PanelDestination

    static let size = CGSize(width: Cutaway.Size.panelWidth, height: Cutaway.Size.panelHeight)

    var id: String { "light-" + destination.storageKey }

    func drawBack(_ painter: Painter) {
        painter.light(of: destination, height: Cutaway.Size.panelHeight)
    }
}
