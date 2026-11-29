// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import CoreML
import Foundation
import Testing

@testable import SaladVision

@Suite("UIDetector parsing")
struct UIDetectorTests {
    @Test("a wide window letterboxes into a square with padding above and below")
    func letterbox() {
        let letterbox = Letterbox(image: CGSize(width: 2000, height: 1000), input: CGSize(width: 1000, height: 1000))
        #expect(letterbox.scale == 0.5)
        #expect(letterbox.padding == CGPoint(x: 0, y: 250))
        let back = letterbox.toImage(CGRect(x: 100, y: 300, width: 50, height: 20))
        #expect(back == CGRect(x: 200, y: 100, width: 100, height: 40))
    }

    @Test("boxes are read from a [1, 4 + classes, N] output, below-threshold ones dropped")
    func parseChannelsFirst() throws {
        // 2 classes, 8 boxes (real models have thousands, so boxes are the long axis).
        // Box 0: class 1 at 0.9; box 2: class 0 at 0.5; the rest stay below the threshold.
        let boxes = 8
        let array = try MLMultiArray(shape: [1, 6, NSNumber(value: boxes)], dataType: .float32)
        for c in 0..<6 {
            for n in 0..<boxes { array[[0, c, n] as [NSNumber]] = 0.01 }
        }
        func set(_ box: Int, _ values: [Float]) {
            for (c, value) in values.enumerated() { array[[0, c, box] as [NSNumber]] = NSNumber(value: value) }
        }
        set(0, [50, 40, 20, 10, 0.1, 0.9])
        set(2, [200, 100, 60, 30, 0.5, 0.2])

        let parsed = UIDetector.parse(array, minimumScore: 0.3)
        try #require(parsed.count == 2)
        #expect(parsed[0] == .init(box: CGRect(x: 40, y: 35, width: 20, height: 10), classIndex: 1, score: 0.9))
        #expect(parsed[1].classIndex == 0)
        #expect(parsed[1].box == CGRect(x: 170, y: 85, width: 60, height: 30))
    }

    @Test("a [1, N, 4 + classes] output reads the same")
    func parseBoxesFirst() throws {
        let array = try MLMultiArray(shape: [1, 8, 5], dataType: .float32)
        for n in 0..<8 {
            for c in 0..<5 { array[[0, n, c] as [NSNumber]] = 0.01 }
        }
        for (c, value) in [Float(10), 10, 4, 4, 0.8].enumerated() {
            array[[0, 3, c] as [NSNumber]] = NSNumber(value: value)
        }
        let parsed = UIDetector.parse(array, minimumScore: 0.3)
        try #require(parsed.count == 1)
        #expect(parsed[0].box == CGRect(x: 8, y: 8, width: 4, height: 4))
    }

    @Test("class names are read from exporter metadata")
    func classNames() {
        let names = UIDetector.classNames(from: [.creatorDefinedKey: ["names": "{0: 'icon', 1: 'text'}"]])
        #expect(names == ["icon", "text"])
        #expect(UIDetector.classNames(from: [:]).isEmpty)
    }

    @Test("checksums stream the file")
    func checksum() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("salad-sha-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("abc".utf8).write(to: url)
        let expected = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        #expect(try ModelStore.sha256(of: url) == expected)
    }
}
