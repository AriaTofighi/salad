// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Foundation
import SaladKit
import os

/// Runs vision on a window: capture, OCR and the detector in parallel, then the merge
/// (PLAN.md §4.11).
public final class VisionEngine: Sendable {
    public struct Result: Sendable {
        public let detections: [VisionDetection]
        public let duration: Duration
        public let usedDetector: Bool
    }

    public let capture = WindowCapture()
    private let detector = OSAllocatedUnfairLock<UIDetector?>(initialState: nil)

    public init() {}

    /// Loads (or with `nil`, unloads) the detector.
    public func setDetector(modelURL: URL?) {
        let loaded: UIDetector?
        if let modelURL {
            do {
                loaded = try UIDetector(compiledModelURL: modelURL)
            } catch {
                Log.ax.error("Couldn't load the UI detector: \(error.localizedDescription, privacy: .public)")
                loaded = nil
            }
        } else {
            loaded = nil
        }
        detector.withLock { $0 = loaded }
    }

    /// - Parameter axFrames: What accessibility already found, so vision only adds what's missing.
    public func run(windowID: CGWindowID, axFrames: [CGRect]) async throws -> Result {
        let start = ContinuousClock.now
        let shot = try await capture.capture(windowID: windowID)
        let detector = detector.withLock { $0 }

        // OCR and the detector are independent; run them side by side off the main thread.
        async let texts = Task.detached(priority: .userInitiated) {
            (try? TextRecognizer.recognize(in: shot.image, frame: shot.frame)) ?? []
        }.value
        async let controls = Task.detached(priority: .userInitiated) {
            (try? detector?.detect(in: shot.image, frame: shot.frame)) ?? []
        }.value

        let merged = await VisionMerger.merge(axFrames: axFrames, controls: controls, texts: texts)
        return Result(detections: merged, duration: ContinuousClock.now - start, usedDetector: detector != nil)
    }
}
