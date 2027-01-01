import AppKit
import CoreText
import SwiftUI
import iStatsCore

/// The fonts of the menu bar widgets, created once. Widgets redraw every few seconds for as long as the
/// app runs, and making a system font on every redraw is wasted work.
@MainActor
enum WidgetFont {
    static let digits = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
    static let suffix = NSFont.systemFont(ofSize: 9, weight: .medium)
    static let title = suffix
    static let prefix = NSFont.systemFont(ofSize: 9, weight: .bold)
    static let smallDigits = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .bold)
    static let fanDigits = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .bold)
    static let batteryDigits = NSFont.systemFont(ofSize: 9.5, weight: .heavy)
    static let led = NSFont.systemFont(ofSize: 9.5, weight: .black)
    static let label = NSFont.monospacedSystemFont(ofSize: MenuBarIconRenderer.minimumWidgetFontSize, weight: .heavy)
}

/// Outlines of the rotated category labels ("CPU", "RAM"), built once per label and then only filled.
///
/// Laying these labels out as attributed strings on every redraw crashed inside CoreText once
/// (a nil attribute value while it applied the monospaced system font).
@MainActor
enum LabelOutline {
    private static var cache: [String: CGPath] = [:]

    /// The label on one line, centered on the origin and tightened to fit `width`.
    static func path(_ text: String, fitting width: CGFloat, font nsFont: NSFont = WidgetFont.label) -> CGPath {
        let key = "\(text)|\(width)|\(nsFont.fontName)|\(nsFont.pointSize)"
        if let cached = cache[key] { return cached }
        let font = nsFont as CTFont
        let characters = Array(text.uppercased().utf16)
        var glyphs = [CGGlyph](repeating: 0, count: characters.count)
        CTFontGetGlyphsForCharacters(font, characters, &glyphs, characters.count)
        var advances = [CGSize](repeating: .zero, count: glyphs.count)
        CTFontGetAdvancesForGlyphs(font, .horizontal, glyphs, &advances, glyphs.count)

        let natural = advances.reduce(0) { $0 + $1.width }
        let kern = max(-2, min(0, (width - natural) / CGFloat(max(1, glyphs.count - 1))))
        let path = CGMutablePath()
        var x: CGFloat = 0
        for (glyph, advance) in zip(glyphs, advances) {
            if let outline = CTFontCreatePathForGlyph(font, glyph, nil) {
                path.addPath(outline, transform: CGAffineTransform(translationX: x, y: 0))
            }
            x += advance.width + kern
        }
        let bounds = path.boundingBoxOfPath
        var center = CGAffineTransform(translationX: -bounds.midX, y: -bounds.midY)
        let centered = path.copy(using: &center) ?? path
        cache[key] = centered
        return centered
    }
}

extension MenuBarIconRenderer {
    /// Helper that formats numeric values with a clean suffix symbol (%, °, k, etc.)
    /// matching the modern elegant typography preferred by the user.
    static func formatCompactValueAttributedString(
        value: String,
        color: NSColor
    ) -> NSAttributedString {
        let attrString = NSMutableAttributedString()
        let trimmed = value.trimmingCharacters(in: .whitespaces)

        let digits = String(trimmed.prefix(while: { $0.isNumber || $0 == "." || $0 == "-" }))
        let suffix = String(trimmed.dropFirst(digits.count))

        let digitFont = WidgetFont.digits
        let suffixFont = WidgetFont.suffix

        let digitAttrs: [NSAttributedString.Key: Any] = [
            .font: digitFont,
            .foregroundColor: color
        ]
        attrString.append(NSAttributedString(string: digits.isEmpty ? trimmed : digits, attributes: digitAttrs))

        if !digits.isEmpty && !suffix.isEmpty {
            let offset: CGFloat = suffix.contains("°") ? 1.5 : 0.5
            let suffixAttrs: [NSAttributedString.Key: Any] = [
                .font: suffixFont,
                .foregroundColor: color,
                .baselineOffset: offset
            ]
            attrString.append(NSAttributedString(string: suffix, attributes: suffixAttrs))
        }

        return attrString
    }

    /// Draws an SF Symbol centered on `center` in `color`.
    static func drawSymbol(_ name: String, center: NSPoint, pointSize: CGFloat, weight: NSFont.Weight = .semibold, color: NSColor) {
        let configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) else { return }
        let size = symbol.size
        symbol.draw(in: NSRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height))
    }

    /// Fills the area under a graph line, strong at the line and fading out at the baseline.
    static func fillArea(_ path: NSBezierPath, color: NSColor, angle: CGFloat = -90) {
        NSGradient(starting: color.withAlphaComponent(0.34), ending: color.withAlphaComponent(0.04))?.draw(in: path, angle: angle)
    }

    /// Smallest text size used by any menu bar widget (points).
    public static let minimumWidgetFontSize: CGFloat = 9.0

    /// Draws a category acronym (e.g. "SSD", "CPU", "RAM") as one rotated line that reads bottom to top.
    /// Always uses `minimumWidgetFontSize`; spacing tightens (instead of shrinking the font) to fit `rect`.
    public static func drawVerticalCategoryText(
        _ text: String,
        in rect: NSRect,
        color: NSColor = .labelColor
    ) {
        guard !text.isEmpty, let context = NSGraphicsContext.current?.cgContext else { return }

        let path = LabelOutline.path(text, fitting: rect.height)
        context.saveGState()
        context.translateBy(x: rect.midX, y: rect.midY)
        context.rotate(by: .pi / 2)
        context.setFillColor(color.cgColor)
        context.addPath(path)
        context.fillPath()
        context.restoreGState()
    }

    /// Draws an authentic iStat Menus high-DPI rounded capsule pill load bar.
    public static func drawCapsulePill(
        in rect: NSRect,
        percentage: Double,
        fillColor: NSColor? = nil,
        borderColor: NSColor? = nil,
        trackColor: NSColor? = nil
    ) {
        let radius = rect.width / 2.0
        let outerPath = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

        let bg = trackColor ?? NSColor.labelColor.withAlphaComponent(0.12)
        bg.setFill()
        outerPath.fill()

        let border = borderColor ?? NSColor.labelColor.withAlphaComponent(0.50)
        outerPath.lineWidth = 1.2
        border.setStroke()
        outerPath.stroke()

        let clamped = min(max(percentage, 0.0), 100.0)
        if clamped > 0 {
            let innerInset: CGFloat = 1.4
            let innerRect = rect.insetBy(dx: innerInset, dy: innerInset)
            let innerRadius = max(innerRect.width / 2.0, 1.0)
            let innerClipPath = NSBezierPath(roundedRect: innerRect, xRadius: innerRadius, yRadius: innerRadius)

            NSGraphicsContext.saveGraphicsState()
            innerClipPath.addClip()

            let fillHeight = max(innerRect.height * CGFloat(clamped / 100.0), 2.0)
            let fillRect = NSRect(
                x: innerRect.minX,
                y: innerRect.minY,
                width: innerRect.width,
                height: fillHeight
            )
            let fill = fillColor ?? NSColor.labelColor
            fill.setFill()
            fillRect.fill()

            NSGraphicsContext.restoreGraphicsState()
        }
    }

}
