// SPDX-License-Identifier: GPL-3.0-or-later
//
// Draws Salad's app icon, a white sprout on green, as a 1024 px PNG.
// Scripts/make-icon.sh turns it into Resources/AppIcon.icns.
//
// Usage: swift Scripts/make-icon.swift <output.png>

import AppKit
import CoreGraphics

let size: CGFloat = 1024
let args = CommandLine.arguments
let output = args.count > 1 ? args[1] : "AppIcon.png"

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

let ctx = CGContext(
    data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

// macOS icon grid: an 824 pt squircle centred in 1024, leaving room for the system shadow.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)
let centre = CGPoint(x: size / 2, y: size / 2)

func background(_ top: UInt32, _ bottom: UInt32) {
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 20, color: rgb(0x000000, 0.25))
    ctx.addPath(tilePath)
    ctx.setFillColor(rgb(bottom))
    ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()
    let gradient = CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [rgb(top), rgb(bottom)] as CFArray,
        locations: nil)!
    ctx.drawLinearGradient(
        gradient, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])
    ctx.restoreGState()
}

/// A leaf made of two quarter circles: its base at the origin, its tip at (side, side).
func petal(side s: CGFloat) -> CGMutablePath {
    let path = CGMutablePath()
    path.move(to: .zero)
    path.addArc(center: CGPoint(x: s, y: 0), radius: s, startAngle: .pi, endAngle: .pi / 2, clockwise: true)
    path.addArc(center: CGPoint(x: 0, y: s), radius: s, startAngle: 0, endAngle: -.pi / 2, clockwise: true)
    path.closeSubpath()
    return path
}

/// Draws a petal with its base at `base`, mirrored to point up-left when `flip` is set.
func drawPetal(side s: CGFloat, base: CGPoint, flip: Bool = false, color: CGColor) {
    ctx.saveGState()
    ctx.translateBy(x: base.x, y: base.y)
    if flip { ctx.scaleBy(x: -1, y: 1) }
    ctx.addPath(petal(side: s))
    ctx.setFillColor(color)
    ctx.fillPath()
    ctx.restoreGState()
}

// Two leaves opening from one point: a seedling.
background(0x3FC768, 0x1F9A4D)
let root = CGPoint(x: centre.x, y: centre.y - 135)
drawPetal(side: 270, base: root, color: rgb(0xFFFFFF))
drawPetal(side: 270, base: root, flip: true, color: rgb(0xFFFFFF))

let image = ctx.makeImage()!
try! NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: output))
print("Wrote \(output)")
