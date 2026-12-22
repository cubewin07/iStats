import AppKit
import CoreText
import SwiftUI
import iStatsCore

extension MenuBarIconRenderer {
    public static func drawThermometerGlyph(
        fraction: Int?,
        formattedTemp: String,
        status: StatusLevel,
        minWidth: CGFloat = 42.0,
        worstCase: String? = nil,
        colorRole: WidgetColorRole = .category
    ) -> NSImage {
        let isTemplate = (colorRole == .label)
        let statusColor: NSColor
        let valColor: NSColor
        switch colorRole {
        case .label:
            statusColor = .labelColor
            valColor = .labelColor
        case .status(let level):
            let s = CategoryPalette.statusNSColor(for: level)
            statusColor = s
            valColor = s
        case .category:
            statusColor = (status >= .warning) ? CategoryPalette.statusNSColor(for: status) : CategoryPalette.nsColor(for: .thermal)
            valColor = (status >= .warning) ? CategoryPalette.statusNSColor(for: status) : NSColor.labelColor
        }

        let valAttr = formatCompactValueAttributedString(value: formattedTemp, color: valColor)
        let valSize = valAttr.size()
        let valX: CGFloat = 12.0
        let worstWidth = worstCase.map { formatCompactValueAttributedString(value: $0, color: valColor).size().width } ?? 0.0
        let canvasWidth = max(minWidth, ceil(valX + max(valSize.width, worstWidth) + 2.0))
        let size = NSSize(width: canvasWidth, height: 22)

        let image = NSImage(size: size, flipped: false) { bounds in
            let centerX: CGFloat = 6.0
            let bulbCenterY: CGFloat = 6.0
            let bulbRadius: CGFloat = 3.0
            let stemWidth: CGFloat = 2.4
            let stemTop: CGFloat = 17.5
            let stemBottom: CGFloat = bulbCenterY + 1.5

            let stemRect = NSRect(x: centerX - stemWidth / 2.0, y: stemBottom, width: stemWidth, height: stemTop - stemBottom)
            let stemPath = NSBezierPath(roundedRect: stemRect, xRadius: stemWidth / 2.0, yRadius: stemWidth / 2.0)
            let bulbRect = NSRect(x: centerX - bulbRadius, y: bulbCenterY - bulbRadius, width: bulbRadius * 2.0, height: bulbRadius * 2.0)
            let bulbPath = NSBezierPath(ovalIn: bulbRect)

            (isTemplate ? NSColor.labelColor.withAlphaComponent(0.20) : NSColor.secondaryLabelColor.withAlphaComponent(0.20)).setFill()
            stemPath.fill()
            bulbPath.fill()

            statusColor.setFill()
            bulbPath.fill()

            if let f = fraction {
                let clamped = min(max(Double(f) / 100.0, 0.0), 1.0)
                let fillH = max(CGFloat(clamped) * (stemTop - stemBottom), 1.0)
                let fillRect = NSRect(x: centerX - (stemWidth - 0.4) / 2.0, y: stemBottom - 1.0, width: stemWidth - 0.4, height: fillH + 1.0)
                let fillPath = NSBezierPath(roundedRect: fillRect, xRadius: (stemWidth - 0.4) / 2.0, yRadius: (stemWidth - 0.4) / 2.0)
                fillPath.fill()
            }

            let valY = floor((bounds.height - valSize.height) / 2.0) - 1.0
            valAttr.draw(at: NSPoint(x: valX, y: valY))

            return true
        }
        image.isTemplate = isTemplate
        return image
    }

    public static func drawFanGlyph(
        text rpmStr: String,
        isFanless: Bool = false,
        status: StatusLevel,
        colorRole: WidgetColorRole = .category
    ) -> NSImage {
        let fixedWidth: CGFloat = 44.0
        let size = NSSize(width: fixedWidth, height: 22)
        let isTemplate = (colorRole == .label)
        let iconColor: NSColor
        let valColor: NSColor
        switch colorRole {
        case .label:
            iconColor = isFanless ? NSColor.labelColor.withAlphaComponent(0.45) : .labelColor
            valColor = .labelColor
        case .status(let level):
            let s = CategoryPalette.statusNSColor(for: level)
            iconColor = isFanless ? NSColor.secondaryLabelColor.withAlphaComponent(0.50) : s
            valColor = s
        case .category:
            iconColor = isFanless
                ? NSColor.secondaryLabelColor.withAlphaComponent(0.50)
                : ((status >= .warning) ? CategoryPalette.statusNSColor(for: status) : CategoryPalette.nsColor(for: .fan))
            valColor = (status >= .warning) ? CategoryPalette.statusNSColor(for: status) : NSColor.labelColor
        }

        let image = NSImage(size: size, flipped: false) { bounds in
            drawSymbol(isFanless ? "fan.slash" : "fan", center: NSPoint(x: 7.5, y: bounds.midY), pointSize: 9.5, weight: .medium, color: iconColor)

            let font = WidgetFont.fanDigits
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: valColor
            ]
            let str = NSAttributedString(string: rpmStr, attributes: attrs)
            let strSize = str.size()
            let textX = max(15.0, bounds.maxX - 2.0 - strSize.width)
            let textY = (bounds.height - strSize.height) / 2.0
            str.draw(at: NSPoint(x: textX, y: textY))

            return true
        }
        image.isTemplate = isTemplate
        return image
    }

    /// Draws a battery whose fill shows the charge and whose number is cut out of it, like the macOS one.
    /// A bolt (on power) or pause bars (charging on hold) sit beside the number.
    public static func drawBatteryInstrument(
        charge: Double?,
        state: BatteryState?,
        hasBattery: Bool,
        variant: PowerStateVariant? = nil,
        colorRole: WidgetColorRole = .category
    ) -> NSImage {
        let activeVariant = variant ?? PowerStateVariant.resolve(charge: charge, state: state, hasBattery: hasBattery)
        let isTemplate = (colorRole == .label)
        let image = NSImage(size: NSSize(width: 28, height: 16), flipped: false) { _ in
            guard hasBattery && activeVariant != .acDesktop else {
                drawSymbol("powerplug.fill", center: NSPoint(x: 14, y: 8), pointSize: 11, color: .labelColor)
                return true
            }
            guard let context = NSGraphicsContext.current?.cgContext else { return true }
            let percent = charge.map { Int(min(max($0, 0), 100).rounded()) }
            let color = isTemplate ? NSColor.labelColor : batteryColor(percent: percent, variant: activeVariant)
            let body = NSRect(x: 1, y: 1.75, width: 23.5, height: 12.5)
            let shape = NSBezierPath(roundedRect: body, xRadius: 3.6, yRadius: 3.6)

            // A transparency layer, so cutting out the number never cuts through what is behind the icon.
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            NSColor.labelColor.withAlphaComponent(0.38).setFill()
            shape.fill()
            NSBezierPath(roundedRect: NSRect(x: 25.3, y: 5.75, width: 1.7, height: 4.5), xRadius: 0.85, yRadius: 0.85).fill()

            if let percent {
                NSGraphicsContext.saveGraphicsState()
                shape.addClip()
                color.setFill()
                NSRect(x: body.minX, y: body.minY, width: max(1.5, body.width * CGFloat(percent) / 100), height: body.height).fill()
                NSGraphicsContext.restoreGraphicsState()
            }

            let badge = percent == 100 ? nil : batteryBadge(for: activeVariant)
            let badgeWidth: CGFloat = badge == nil ? 0 : 5.5
            let digits = LabelOutline.path(percent.map(String.init) ?? "--", fitting: 19, font: WidgetFont.batteryDigits)
            let left = body.midX - (digits.boundingBoxOfPath.width + badgeWidth) / 2
            context.setBlendMode(.clear)
            context.setFillColor(NSColor.black.cgColor)
            context.saveGState()
            context.translateBy(x: left + digits.boundingBoxOfPath.width / 2, y: body.midY)
            context.addPath(digits)
            context.fillPath()
            context.restoreGState()
            if let badge {
                var move = CGAffineTransform(translationX: left + digits.boundingBoxOfPath.width + 1.2, y: body.midY)
                if let moved = badge.copy(using: &move) {
                    context.addPath(moved)
                    context.fillPath()
                }
            }
            context.setBlendMode(.normal)
            context.endTransparencyLayer()
            return true
        }
        image.isTemplate = isTemplate
        return image
    }

    private static func batteryColor(percent: Int?, variant: PowerStateVariant) -> NSColor {
        switch variant {
        case .lowBattery: return CategoryPalette.statusNSColor(for: .critical)
        case .powerDeficit: return CategoryPalette.statusNSColor(for: .warning)
        case .charging, .charged, .onHold: return CategoryPalette.statusNSColor(for: .fine)
        case .discharging, .acDesktop, .unavailable:
            return (percent ?? 100) <= 20 ? CategoryPalette.statusNSColor(for: .critical) : CategoryPalette.nsColor(for: .power)
        }
    }

    /// Bolt or pause bars, 4.3 pt wide, vertically centered on the origin.
    private static func batteryBadge(for variant: PowerStateVariant) -> CGPath? {
        let path = CGMutablePath()
        switch variant {
        case .charging, .charged, .powerDeficit:
            path.addLines(between: [
                CGPoint(x: 2.8, y: 4), CGPoint(x: 0, y: -0.6), CGPoint(x: 1.9, y: -0.6),
                CGPoint(x: 1.5, y: -4), CGPoint(x: 4.3, y: 0.6), CGPoint(x: 2.4, y: 0.6),
            ])
            path.closeSubpath()
        case .onHold:
            path.addRect(CGRect(x: 0.4, y: -2.8, width: 1.3, height: 5.6))
            path.addRect(CGRect(x: 2.7, y: -2.8, width: 1.3, height: 5.6))
        case .discharging, .lowBattery, .acDesktop, .unavailable:
            return nil
        }
        return path
    }

    /// Draws dynamic Dual Activity Arrows (`↓` Download and `↑` Upload) honoring appearance mode.
    public static func drawNetworkActivityArrows(
        inActive: Bool,
        outActive: Bool,
        colorRole: WidgetColorRole = .category
    ) -> NSImage {
        let isTemplate = (colorRole == .label)
        let activeInColor: NSColor
        let activeOutColor: NSColor
        let idleColor: NSColor
        switch colorRole {
        case .label:
            activeInColor = .labelColor
            activeOutColor = .labelColor
            idleColor = NSColor.labelColor.withAlphaComponent(0.35)
        case .status(let level):
            let s = CategoryPalette.statusNSColor(for: level)
            activeInColor = s
            activeOutColor = s
            idleColor = NSColor.secondaryLabelColor.withAlphaComponent(0.35)
        case .category:
            activeInColor = CategoryPalette.nsColor(for: .network)
            activeOutColor = NSColor(CategoryPalette.Series.networkUpload)
            idleColor = NSColor.secondaryLabelColor.withAlphaComponent(0.35)
        }

        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            let down = NSBezierPath()
            down.move(to: NSPoint(x: 5.0, y: 15.0))
            down.line(to: NSPoint(x: 5.0, y: 4.0))
            down.move(to: NSPoint(x: 2.0, y: 7.0))
            down.line(to: NSPoint(x: 5.0, y: 3.0))
            down.line(to: NSPoint(x: 8.0, y: 7.0))
            down.lineWidth = inActive ? 2.0 : 1.3
            down.lineCapStyle = .round
            down.lineJoinStyle = .round
            (inActive ? activeInColor : idleColor).setStroke()
            down.stroke()

            let up = NSBezierPath()
            up.move(to: NSPoint(x: 13.0, y: 3.0))
            up.line(to: NSPoint(x: 13.0, y: 14.0))
            up.move(to: NSPoint(x: 10.0, y: 11.0))
            up.line(to: NSPoint(x: 13.0, y: 15.0))
            up.line(to: NSPoint(x: 16.0, y: 11.0))
            up.lineWidth = outActive ? 2.0 : 1.3
            up.lineCapStyle = .round
            up.lineJoinStyle = .round
            (outActive ? activeOutColor : idleColor).setStroke()
            up.stroke()

            return true
        }
        image.isTemplate = isTemplate
        return image
    }

    /// Draws dynamic Disk Read / Write Activity LEDs (`R` and `W`) honoring appearance mode.
    public static func drawDiskActivityLeds(
        readActive rActive: Bool,
        writeActive wActive: Bool,
        colorRole: WidgetColorRole = .category
    ) -> NSImage {
        let isTemplate = (colorRole == .label)
        let readColor: NSColor
        let writeColor: NSColor
        switch colorRole {
        case .label:
            readColor = .labelColor
            writeColor = .labelColor
        case .status(let level):
            let s = CategoryPalette.statusNSColor(for: level)
            readColor = s
            writeColor = s
        case .category:
            readColor = CategoryPalette.nsColor(for: .disk)
            writeColor = NSColor(CategoryPalette.Series.diskWrite)
        }

        let size = NSSize(width: 20, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            let font = WidgetFont.led

            let drawBadge: (NSRect, String, CGFloat, Bool, NSColor) -> Void = { rect, letter, textX, active, activeFill in
                let badge = NSBezierPath(roundedRect: rect, xRadius: 2.0, yRadius: 2.0)
                if active {
                    activeFill.setFill()
                    badge.fill()
                    if isTemplate, let ctx = NSGraphicsContext.current?.cgContext {
                        ctx.saveGState()
                        ctx.setBlendMode(.clear)
                        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
                        (letter as NSString).draw(at: NSPoint(x: textX, y: 3.0), withAttributes: attrs)
                        ctx.restoreGState()
                    } else {
                        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
                        (letter as NSString).draw(at: NSPoint(x: textX, y: 3.0), withAttributes: attrs)
                    }
                } else {
                    (isTemplate ? NSColor.labelColor.withAlphaComponent(0.22) : NSColor.secondaryLabelColor.withAlphaComponent(0.20)).setFill()
                    badge.fill()
                    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor.withAlphaComponent(0.45)]
                    (letter as NSString).draw(at: NSPoint(x: textX, y: 3.0), withAttributes: attrs)
                }
            }

            drawBadge(NSRect(x: 1.0, y: 2.0, width: 8.5, height: 14.0), "R", 2.2, rActive, readColor)
            drawBadge(NSRect(x: 10.5, y: 2.0, width: 8.5, height: 14.0), "W", 11.0, wActive, writeColor)

            return true
        }
        image.isTemplate = isTemplate
        return image
    }

    public static func drawGPUDieSymbol(utilization: Double? = nil, tempCelsius: Double? = nil) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { bounds in
            let center = NSPoint(x: bounds.midX, y: bounds.midY)
            let util = min(max(utilization ?? 0.0, 0.0), 100.0)

            let frameRect = NSRect(x: center.x - 7.0, y: center.y - 7.0, width: 14.0, height: 14.0)
            let framePath = NSBezierPath(roundedRect: frameRect, xRadius: 2.5, yRadius: 2.5)

            NSColor.labelColor.withAlphaComponent(0.08).setFill()
            framePath.fill()

            framePath.lineWidth = 1.0
            NSColor.labelColor.withAlphaComponent(0.40).setStroke()
            framePath.stroke()

            let pinLength: CGFloat = 1.0
            let pinColor = NSColor.secondaryLabelColor.withAlphaComponent(0.50)
            pinColor.setStroke()

            for py in [center.y - 3.5, center.y + 3.5] {
                let lPin = NSBezierPath()
                lPin.move(to: NSPoint(x: frameRect.minX - pinLength, y: py))
                lPin.line(to: NSPoint(x: frameRect.minX, y: py))
                lPin.lineWidth = 0.8
                lPin.stroke()

                let rPin = NSBezierPath()
                rPin.move(to: NSPoint(x: frameRect.maxX, y: py))
                rPin.line(to: NSPoint(x: frameRect.maxX + pinLength, y: py))
                rPin.lineWidth = 0.8
                rPin.stroke()
            }

            let dieRect = NSRect(x: center.x - 5.0, y: center.y - 5.0, width: 10.0, height: 10.0)
            let dieClip = NSBezierPath(roundedRect: dieRect, xRadius: 1.5, yRadius: 1.5)

            NSGraphicsContext.saveGraphicsState()
            dieClip.addClip()

            NSColor.labelColor.withAlphaComponent(0.12).setFill()
            dieClip.fill()

            let col = CategoryPalette.nsColor(for: .gpu)
            if util > 0 {
                let fillH = max(dieRect.height * CGFloat(util / 100.0), 1.5)
                let fillRect = NSRect(x: dieRect.minX, y: dieRect.minY, width: dieRect.width, height: fillH)
                col.setFill()
                fillRect.fill()
            }

            let gridPath = NSBezierPath()
            gridPath.move(to: NSPoint(x: center.x, y: dieRect.minY))
            gridPath.line(to: NSPoint(x: center.x, y: dieRect.maxY))
            gridPath.move(to: NSPoint(x: dieRect.minX, y: center.y))
            gridPath.line(to: NSPoint(x: dieRect.maxX, y: center.y))
            gridPath.lineWidth = 0.5
            NSColor.labelColor.withAlphaComponent(0.25).setStroke()
            gridPath.stroke()

            NSGraphicsContext.restoreGraphicsState()

            dieClip.lineWidth = 0.8
            col.withAlphaComponent(0.60).setStroke()
            dieClip.stroke()

            return true
        }
        image.isTemplate = false
        return image
    }

    public static func drawMemoryPressureBadge(pressure: MemoryPressure?) -> NSImage {
        let p = pressure ?? .normal
        let cacheKey = "memPressure:\(p.rawValue)" as NSString
        if let cached = imageCache.object(forKey: cacheKey) {
            return cached
        }

        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { bounds in
            let center = NSPoint(x: bounds.midX, y: bounds.midY)

            let pillRect = NSRect(x: center.x - 7.0, y: center.y - 8.0, width: 14.0, height: 16.0)
            let pill = NSBezierPath(roundedRect: pillRect, xRadius: 3.5, yRadius: 3.5)
            NSColor.labelColor.withAlphaComponent(0.15).setStroke()
            pill.lineWidth = 1.0
            pill.stroke()

            let barW: CGFloat = 8.5
            let barH: CGFloat = 2.8
            let barX: CGFloat = center.x - barW / 2.0

            let levels: [(y: CGFloat, active: Bool)] = [
                (center.y - 5.5, true),
                (center.y - 1.4, p == .warning || p == .critical),
                (center.y + 2.7, p == .critical)
            ]

            let fillCol: NSColor = (p == .critical) ? CategoryPalette.statusNSColor(for: .critical) : ((p == .warning) ? CategoryPalette.statusNSColor(for: .elevated) : CategoryPalette.statusNSColor(for: .fine))

            for lvl in levels {
                let rect = NSRect(x: barX, y: lvl.y, width: barW, height: barH)
                let bPath = NSBezierPath(roundedRect: rect, xRadius: 1.0, yRadius: 1.0)
                if lvl.active {
                    fillCol.setFill()
                    bPath.fill()
                } else {
                    NSColor.secondaryLabelColor.withAlphaComponent(0.20).setFill()
                    bPath.fill()
                }
            }

            return true
        }
        image.isTemplate = false
        imageCache.setObject(image, forKey: cacheKey)
        return image
    }

}

/// Renders glyph widgets: thermometer, fan, battery, network arrows and disk LEDs.
@MainActor
struct GlyphWidget: WidgetRenderer {
    static func draw(_ model: WidgetModel) -> NSImage {
        switch model.layout {
        case .thermometer:
            return MenuBarIconRenderer.drawThermometerGlyph(
                fraction: model.flags.first == true ? model.fractions.first : nil,
                formattedTemp: model.texts.first ?? "--°",
                status: model.status,
                minWidth: WidgetMetrics.width(model.widthClass),
                colorRole: model.colorRole
            )
        case .fanGlyph:
            return MenuBarIconRenderer.drawFanGlyph(
                text: model.texts.first ?? "--",
                isFanless: model.flags.first == true,
                status: model.status,
                colorRole: model.colorRole
            )
        case .arrows:
            return MenuBarIconRenderer.drawNetworkActivityArrows(
                inActive: model.flags[0],
                outActive: model.flags[1],
                colorRole: model.colorRole
            )
        case .leds:
            return MenuBarIconRenderer.drawDiskActivityLeds(
                readActive: model.flags[0],
                writeActive: model.flags[1],
                colorRole: model.colorRole
            )
        default:
            return MenuBarIconRenderer.drawBatteryInstrument(
                charge: model.flags.first == true ? Double(model.fractions.first ?? 0) : nil,
                state: nil,
                hasBattery: model.flags.count > 1 ? model.flags[1] : true,
                variant: model.variant,
                colorRole: model.colorRole
            )
        }
    }
}
