// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import CoreGraphics
import Testing

@testable import SaladVision

@Suite("TextRecognizer")
struct TextRecognizerTests {
    /// A white 800×400 image with "Save Changes" drawn near the top-left.
    func image() throws -> CGImage {
        let context = try #require(
            CGContext(
                data: nil, width: 800, height: 400, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 800, height: 400))
        let text = NSAttributedString(
            string: "Save Changes", attributes: [.font: NSFont.systemFont(ofSize: 40), .foregroundColor: NSColor.black])
        let line = CTLineCreateWithAttributedString(text)
        context.textPosition = CGPoint(x: 40, y: 300)  // bottom-left origin: near the top
        CTLineDraw(line, context)
        return try #require(context.makeImage())
    }

    @Test("reads drawn text and places it in screen coordinates")
    func recognize() throws {
        let frame = CGRect(x: 1000, y: 200, width: 400, height: 200)  // a 2x capture of this window
        let lines = try TextRecognizer.recognize(in: image(), frame: frame)
        let save = try #require(lines.first { $0.text?.contains("Save") == true })
        #expect(save.kind == .text)
        // Drawn at the image's top-left area: the box must sit in the window's top-left quarter.
        #expect(save.frame.minX >= frame.minX && save.frame.minX < frame.midX)
        #expect(save.frame.minY >= frame.minY && save.frame.maxY < frame.midY)
    }
}
