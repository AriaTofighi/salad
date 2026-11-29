// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Vision

/// On-device OCR of a window (PLAN.md §4.11, detector 1). Needs no download.
public enum TextRecognizer {
    /// Most lines kept; a document full of text shouldn't flood the screen with labels.
    public static let maxLines = 150

    /// Lines of text in `image`, a capture of the window at `frame` (AX coordinates).
    public static func recognize(in image: CGImage, frame: CGRect) throws -> [VisionDetection] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .fast
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image).perform([request])

        return (request.results ?? []).prefix(maxLines).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return VisionDetection(
                frame: toScreen(observation.boundingBox, in: frame), kind: .text, text: text,
                score: Double(candidate.confidence))
        }
    }

    /// Vision's boxes are normalised with the origin at the bottom-left; screens are top-left.
    public static func toScreen(_ box: CGRect, in frame: CGRect) -> CGRect {
        CGRect(
            x: frame.minX + box.minX * frame.width, y: frame.minY + (1 - box.maxY) * frame.height,
            width: box.width * frame.width, height: box.height * frame.height)
    }
}
