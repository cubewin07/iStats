#!/usr/bin/env swift
// Draws the iStats app icon and writes every size the asset catalog needs.
//
//   swift scripts/make-app-icon.swift                      regenerate AppIcon.appiconset
//   swift scripts/make-app-icon.swift --preview out.png    contact sheet, changes nothing else
//
// A little beige computer glancing sideways, keeping an eye on things.
// Coordinates are in a 1024-unit canvas with the origin at the bottom left.

import AppKit
import SwiftUI

let space = CGColorSpace(name: CGColorSpace.sRGB)!

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

enum Ink {
    static let wall = rgb(0xD9654B), desk = rgb(0xB84C35), deskShadow = rgb(0x8F3726)
    static let plastic = rgb(0xEFE5CB), plasticShade = rgb(0xD6C9A6), foot = rgb(0xB3A684)
    static let screen = rgb(0x24332F), screenEdge = rgb(0x16211E), eyes = rgb(0xBFE8A8), slot = rgb(0x3A372F)
}

func rounded(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
    Path(roundedRect: rect, cornerRadius: radius, style: .continuous).cgPath
}

func fill(_ ctx: CGContext, _ path: CGPath, _ color: CGColor) {
    ctx.addPath(path); ctx.setFillColor(color); ctx.fillPath()
}

func clipped(_ ctx: CGContext, to path: CGPath, _ body: () -> Void) {
    ctx.saveGState(); ctx.addPath(path); ctx.clip(); body(); ctx.restoreGState()
}

/// Full drawing, 64 px and up.
func drawComputer(_ ctx: CGContext) {
    ctx.setFillColor(Ink.desk); ctx.fill(CGRect(x: 0, y: 0, width: 1024, height: 230))
    fill(ctx, CGPath(ellipseIn: CGRect(x: 262, y: 148, width: 500, height: 52), transform: nil), Ink.deskShadow)
    fill(ctx, rounded(CGRect(x: 292, y: 172, width: 440, height: 94), 20), Ink.foot)

    let body = rounded(CGRect(x: 240, y: 222, width: 544, height: 620), 64)
    fill(ctx, body, Ink.plastic)
    clipped(ctx, to: body) {
        ctx.setFillColor(Ink.plasticShade); ctx.fill(CGRect(x: 240, y: 222, width: 544, height: 40))
    }

    // The recessed bezel is shaded along its top edge.
    let screen = rounded(CGRect(x: 304, y: 432, width: 416, height: 340), 48)
    fill(ctx, screen, Ink.screenEdge)
    clipped(ctx, to: screen) { fill(ctx, rounded(CGRect(x: 304, y: 416, width: 416, height: 340), 48), Ink.screen) }

    for x in [476, 610] as [CGFloat] { fill(ctx, rounded(CGRect(x: x, y: 542, width: 58, height: 130), 29), Ink.eyes) }
    fill(ctx, rounded(CGRect(x: 524, y: 336, width: 196, height: 22), 4), Ink.slot)
    fill(ctx, CGPath(ellipseIn: CGRect(x: 312, y: 328, width: 38, height: 38), transform: nil), Ink.wall)
}

/// 16 and 32 px: a bigger face and whole-pixel edges. Blocks are in pixels: x, y, width, height.
func drawTinyComputer(_ ctx: CGContext, pixels: Int) {
    let unit = 1024 / CGFloat(pixels)
    func block(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: CGColor, radius: CGFloat = 0) {
        fill(ctx, rounded(CGRect(x: x * unit, y: y * unit, width: w * unit, height: h * unit), radius * unit), color)
    }
    if pixels <= 16 {
        block(0, 0, 16, 3, Ink.desk)
        block(3, 2, 10, 12, Ink.plastic, radius: 1)
        block(4, 6, 8, 7, Ink.screen)
        block(7, 8, 1, 3, Ink.eyes); block(10, 8, 1, 3, Ink.eyes)
        block(8, 4, 4, 1, Ink.slot)
    } else {
        block(0, 0, 32, 6, Ink.desk)
        block(8, 4, 16, 3, Ink.foot)
        block(6, 5, 20, 23, Ink.plastic, radius: 2.5)
        block(8, 12, 16, 14, Ink.screen, radius: 1.5)
        block(14, 16, 2, 6, Ink.eyes, radius: 0.6); block(19, 16, 2, 6, Ink.eyes, radius: 0.6)
        block(16, 8, 8, 1, Ink.slot); block(8, 8, 2, 1, Ink.wall)
    }
}

func context(_ width: Int, _ height: Int) -> CGContext {
    CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

func render(pixels: Int) -> CGImage {
    let ctx = context(pixels, pixels), scale = CGFloat(pixels) / 1024, tiny = pixels <= 32
    ctx.scaleBy(x: scale, y: scale)

    // Apple's macOS grid: an 824-unit tile centered in 1024. Tiny sizes get a slightly larger tile.
    let inset: CGFloat = tiny ? 64 : 100
    let tile = CGRect(x: inset, y: inset, width: 1024 - inset * 2, height: 1024 - inset * 2)
    let tilePath = rounded(tile, tile.width * 0.225)

    ctx.saveGState()
    if !tiny { // shadows ignore the CTM
        ctx.setShadow(offset: CGSize(width: 0, height: -10 * scale), blur: 20 * scale, color: rgb(0, 0.3))
    }
    fill(ctx, tilePath, Ink.wall)
    ctx.restoreGState()

    clipped(ctx, to: tilePath) {
        if tiny { drawTinyComputer(ctx, pixels: pixels) } else { drawComputer(ctx) }
    }
    return ctx.makeImage()!
}

func write(_ image: CGImage, to url: URL) throws {
    try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: url)
}

let args = CommandLine.arguments
if let flag = args.firstIndex(of: "--preview"), args.count > flag + 1 {
    // Left to right: 512, 128, 64, 32, 16 at actual size, then 32 and 16 enlarged.
    let sheet = context(1240, 1080)
    for (row, gray) in [CGFloat(0.93), 0.12].enumerated() {
        let y = 540 - row * 540
        sheet.setFillColor(CGColor(gray: gray, alpha: 1))
        sheet.fill(CGRect(x: 0, y: y, width: 1240, height: 540))
        sheet.draw(render(pixels: 512), in: CGRect(x: 14, y: y + 14, width: 512, height: 512))
        var left = 560
        for size in [128, 64, 32, 16] {
            sheet.draw(render(pixels: size), in: CGRect(x: left, y: y + 360, width: size, height: size))
            left += size + 24
        }
        sheet.interpolationQuality = .none
        sheet.draw(render(pixels: 32), in: CGRect(x: 550, y: y + 14, width: 320, height: 320))
        sheet.draw(render(pixels: 16), in: CGRect(x: 890, y: y + 14, width: 320, height: 320))
        sheet.interpolationQuality = .high
    }
    try write(sheet.makeImage()!, to: URL(fileURLWithPath: args[flag + 1]))
} else {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let set = root.appendingPathComponent("iStats/Assets.xcassets/AppIcon.appiconset")
    try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
    var images: [[String: String]] = []
    for points in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
            try write(render(pixels: points * scale), to: set.appendingPathComponent(name))
            images.append(["filename": name, "idiom": "mac", "scale": "\(scale)x", "size": "\(points)x\(points)"])
        }
    }
    let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
    try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
        .write(to: set.appendingPathComponent("Contents.json"))
    print("Wrote \(images.count) sizes to \(set.path)")
}
