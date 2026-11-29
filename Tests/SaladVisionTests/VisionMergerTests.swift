// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Testing

@testable import SaladVision

@Suite("VisionMerger")
struct VisionMergerTests {
    func control(_ frame: CGRect, score: Double = 0.9) -> VisionDetection {
        VisionDetection(frame: frame, kind: .control("icon"), score: score)
    }

    func text(_ frame: CGRect, _ words: String) -> VisionDetection {
        VisionDetection(frame: frame, kind: .text, text: words)
    }

    @Test("text inside a detector box is attached by containment, where IoU would miss it")
    func containmentAttach() {
        let button = CGRect(x: 0, y: 0, width: 200, height: 36)
        let ok = CGRect(x: 88, y: 10, width: 24, height: 16)
        #expect(button.iou(ok) < 0.06)  // why IoU can't be used here
        let merged = VisionMerger.merge(axFrames: [], controls: [control(button)], texts: [text(ok, "OK")])
        #expect(merged.count == 1)
        #expect(merged[0].text == "OK")
    }

    @Test("text in several boxes goes to the smallest")
    func smallestOwner() {
        let panel = CGRect(x: 0, y: 0, width: 400, height: 300)
        let button = CGRect(x: 10, y: 10, width: 100, height: 30)
        let label = CGRect(x: 20, y: 15, width: 40, height: 16)
        let merged = VisionMerger.merge(
            axFrames: [], controls: [control(panel, score: 0.5), control(button)], texts: [text(label, "Save")])
        #expect(merged.first { $0.frame == button }?.text == "Save")
        #expect(merged.first { $0.frame == panel }?.text == nil)
    }

    @Test("detections accessibility already covers are dropped")
    func axDedup() {
        let ax = CGRect(x: 0, y: 0, width: 100, height: 30)
        let merged = VisionMerger.merge(
            axFrames: [ax], controls: [control(CGRect(x: 2, y: 1, width: 98, height: 29))],
            texts: [text(CGRect(x: 30, y: 8, width: 30, height: 14), "Open")])
        #expect(merged.isEmpty)
    }

    @Test("lone text becomes its own candidate")
    func loneText() {
        let merged = VisionMerger.merge(
            axFrames: [], controls: [], texts: [text(CGRect(x: 500, y: 500, width: 60, height: 14), "Help")])
        #expect(merged.count == 1)
        #expect(merged[0].kind == .text)
    }

    @Test("NMS keeps the best of overlapping same-class boxes, and different classes both")
    func nms() {
        let a = control(CGRect(x: 0, y: 0, width: 50, height: 50), score: 0.9)
        let b = control(CGRect(x: 3, y: 3, width: 50, height: 50), score: 0.6)
        let c = VisionDetection(
            frame: CGRect(x: 3, y: 3, width: 50, height: 50), kind: .control("checkbox"), score: 0.7)
        let kept = VisionMerger.nonMaximumSuppression([b, a, c])
        #expect(kept.count == 2)
        #expect(kept.contains(a))
        #expect(kept.contains(c))
    }

    @Test("OCR boxes convert from bottom-left normalised to top-left screen points")
    func ocrCoordinates() {
        let frame = CGRect(x: 100, y: 50, width: 400, height: 200)
        let box = CGRect(x: 0.25, y: 0.75, width: 0.5, height: 0.25)  // top quarter
        #expect(TextRecognizer.toScreen(box, in: frame) == CGRect(x: 200, y: 50, width: 200, height: 50))
    }
}
