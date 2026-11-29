// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics

/// Something vision found on screen (PLAN.md §4.11).
public struct VisionDetection: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// A line of text from OCR.
        case text
        /// A control from the detector, with its class name (e.g. "icon").
        case control(String)
    }

    /// Global AX / Quartz coordinates (points).
    public var frame: CGRect
    public var kind: Kind
    /// Recognised text: the line itself, or text found inside a control.
    public var text: String?
    /// Detector confidence (1 for OCR).
    public var score: Double

    public init(frame: CGRect, kind: Kind, text: String? = nil, score: Double = 1) {
        self.frame = frame
        self.kind = kind
        self.text = text
        self.score = score
    }
}

extension CGRect {
    /// Intersection over this rect's own area ("how much of me is inside `other`").
    public func fractionInside(_ other: CGRect) -> CGFloat {
        let overlap = intersection(other)
        guard !overlap.isNull, width > 0, height > 0 else { return 0 }
        return (overlap.width * overlap.height) / (width * height)
    }
}

/// Combines accessibility, detector and OCR results (PLAN.md §4.11, "Merge").
///
/// Two overlap measures for two jobs:
/// 1. Removing what accessibility already covers uses IoU (> 0.4), plus containment: text that
///    sits inside a labelled control is that control's own text.
/// 2. Attaching text to a detector box uses containment (≥ 0.6 of the text inside the box).
///    IoU can't work there: "OK" inside a 200×36 button has an IoU of about 0.05.
/// Overlapping detector boxes are reduced with class-aware non-maximum suppression.
public enum VisionMerger {
    public static let axIoUThreshold: CGFloat = 0.4
    public static let containmentThreshold: CGFloat = 0.6
    public static let nmsThreshold: CGFloat = 0.45

    public static func merge(axFrames: [CGRect], controls: [VisionDetection], texts: [VisionDetection])
        -> [VisionDetection]
    {
        func coveredByAX(_ frame: CGRect) -> Bool {
            axFrames.contains { $0.iou(frame) > axIoUThreshold }
        }

        var boxes = nonMaximumSuppression(controls.filter { !coveredByAX($0.frame) })
        var remainingTexts: [VisionDetection] = []

        for text in texts {
            if coveredByAX(text.frame) { continue }
            if axFrames.contains(where: { text.frame.fractionInside($0) >= containmentThreshold }) { continue }
            // Text inside several boxes belongs to the smallest one.
            let owner = boxes.indices
                .filter { text.frame.fractionInside(boxes[$0].frame) >= containmentThreshold }
                .min { boxes[$0].frame.width * boxes[$0].frame.height < boxes[$1].frame.width * boxes[$1].frame.height }
            if let owner {
                let words = text.text ?? ""
                boxes[owner].text = boxes[owner].text.map { $0 + " " + words } ?? words
            } else {
                remainingTexts.append(text)
            }
        }
        return boxes + remainingTexts
    }

    /// Keeps the highest-scoring box among those of the same class that overlap by more than
    /// `threshold` IoU.
    public static func nonMaximumSuppression(
        _ detections: [VisionDetection], threshold: CGFloat = nmsThreshold
    ) -> [VisionDetection] {
        var kept: [VisionDetection] = []
        for candidate in detections.sorted(by: { $0.score > $1.score }) {
            let overlaps = kept.contains { $0.kind == candidate.kind && $0.frame.iou(candidate.frame) > threshold }
            if !overlaps { kept.append(candidate) }
        }
        return kept
    }
}
