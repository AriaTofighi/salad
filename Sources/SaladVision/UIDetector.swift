// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import CoreML
import Foundation

/// Fitting an image into a model's square (or rectangular) input without stretching it
/// (PLAN.md §4.11, "Export settings"): scale to fit, centre, pad the rest.
public struct Letterbox: Sendable, Equatable {
    public let scale: CGFloat
    public let padding: CGPoint
    public let inputSize: CGSize

    public init(image: CGSize, input: CGSize) {
        scale = min(input.width / image.width, input.height / image.height)
        padding = CGPoint(
            x: (input.width - image.width * scale) / 2, y: (input.height - image.height * scale) / 2)
        inputSize = input
    }

    /// A box in model-input pixels back to image pixels.
    public func toImage(_ box: CGRect) -> CGRect {
        CGRect(
            x: (box.minX - padding.x) / scale, y: (box.minY - padding.y) / scale, width: box.width / scale,
            height: box.height / scale)
    }
}

/// Runs the downloaded UI element detector (PLAN.md §4.11, detector 2).
///
/// Expects a YOLO-style model exported without NMS: one output of shape `[1, 4 + classes, N]`
/// (or `[1, N, 4 + classes]`), each column a box as centre x, centre y, width, height in input
/// pixels followed by one score per class.
public final class UIDetector: @unchecked Sendable {
    // @unchecked: MLModel is safe to use from one thread at a time; callers serialise.

    private let model: MLModel
    private let inputName: String
    private let inputSize: CGSize
    private let classNames: [String]

    public init(compiledModelURL: URL) throws {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .all  // Neural Engine where possible
        model = try MLModel(contentsOf: compiledModelURL, configuration: configuration)
        guard
            let (name, input) = model.modelDescription.inputDescriptionsByName.first(where: { $0.value.type == .image }
            ),
            let constraint = input.imageConstraint
        else { throw CocoaError(.featureUnsupported) }
        inputName = name
        inputSize = CGSize(width: constraint.pixelsWide, height: constraint.pixelsHigh)
        classNames = Self.classNames(from: model.modelDescription.metadata)
    }

    /// Controls found in `image`, a capture of the window at `frame` (AX coordinates).
    public func detect(in image: CGImage, frame: CGRect, minimumScore: Float = 0.3) throws -> [VisionDetection] {
        let imageSize = CGSize(width: image.width, height: image.height)
        let letterbox = Letterbox(image: imageSize, input: inputSize)
        guard let padded = Self.render(image, into: letterbox) else { return [] }

        let input = try MLFeatureValue(
            cgImage: padded, pixelsWide: Int(inputSize.width), pixelsHigh: Int(inputSize.height),
            pixelFormatType: kCVPixelFormatType_32BGRA)
        let provider = try MLDictionaryFeatureProvider(dictionary: [inputName: input])
        let output = try model.prediction(from: provider)
        guard let array = output.featureNames.lazy.compactMap({ output.featureValue(for: $0)?.multiArrayValue }).first
        else { return [] }

        return Self.parse(array, minimumScore: minimumScore).map { raw in
            let box = letterbox.toImage(raw.box)
            let screen = CGRect(
                x: frame.minX + box.minX / imageSize.width * frame.width,
                y: frame.minY + box.minY / imageSize.height * frame.height,
                width: box.width / imageSize.width * frame.width, height: box.height / imageSize.height * frame.height)
            let name = classNames.indices.contains(raw.classIndex) ? classNames[raw.classIndex] : "control"
            return VisionDetection(frame: screen, kind: .control(name), score: Double(raw.score))
        }
    }

    // MARK: Parsing

    struct RawBox: Equatable {
        let box: CGRect  // model-input pixels, top-left origin
        let classIndex: Int
        let score: Float
    }

    /// Reads boxes above `minimumScore` from the model's output array.
    static func parse(_ array: MLMultiArray, minimumScore: Float) -> [RawBox] {
        let shape = array.shape.map(\.intValue)
        let strides = array.strides.map(\.intValue)
        guard shape.count == 3 else { return [] }
        // Channels are the short axis (4 + a few classes); boxes the long one.
        let channelAxis = shape[1] < shape[2] ? 1 : 2
        let boxAxis = channelAxis == 1 ? 2 : 1
        let channels = shape[channelAxis]
        let count = shape[boxAxis]
        guard channels > 4 else { return [] }

        let values = floats(array)
        func value(_ channel: Int, _ box: Int) -> Float {
            values[channel * strides[channelAxis] + box * strides[boxAxis]]
        }

        var boxes: [RawBox] = []
        for index in 0..<count {
            var best = (classIndex: 0, score: Float(0))
            for channel in 4..<channels {
                let score = value(channel, index)
                if score > best.score { best = (channel - 4, score) }
            }
            guard best.score >= minimumScore else { continue }
            let (cx, cy, w, h) = (value(0, index), value(1, index), value(2, index), value(3, index))
            boxes.append(
                RawBox(
                    box: CGRect(x: CGFloat(cx - w / 2), y: CGFloat(cy - h / 2), width: CGFloat(w), height: CGFloat(h)),
                    classIndex: best.classIndex, score: best.score))
        }
        return boxes
    }

    private static func floats(_ array: MLMultiArray) -> [Float] {
        switch array.dataType {
        case .float16:
            #if arch(arm64)
                if #available(macOS 15.0, *) {
                    return array.withUnsafeBufferPointer(ofType: Float16.self) { $0.map { Float($0) } }
                }
            #endif
            return (0..<array.count).map { array[$0].floatValue }
        case .float32:
            return array.withUnsafeBufferPointer(ofType: Float.self) { Array($0) }
        default:
            return (0..<array.count).map { array[$0].floatValue }
        }
    }

    /// Class names from the model's metadata, if the exporter stored them (e.g. `{0: 'icon'}`).
    static func classNames(from metadata: [MLModelMetadataKey: Any]) -> [String] {
        guard let user = metadata[.creatorDefinedKey] as? [String: String], let names = user["names"] else { return [] }
        let pairs = names.split(separator: ",").compactMap { entry -> (Int, String)? in
            let parts = entry.split(separator: ":", maxSplits: 1)
            guard parts.count == 2,
                let index = Int(parts[0].trimmingCharacters(in: CharacterSet(charactersIn: "{ ")))
            else { return nil }
            let name = parts[1].trimmingCharacters(in: CharacterSet(charactersIn: " '\"}"))
            return (index, name)
        }
        let maxIndex = pairs.map(\.0).max() ?? -1
        var result = Array(repeating: "control", count: maxIndex + 1)
        for (index, name) in pairs where index >= 0 { result[index] = name }
        return result
    }

    /// Draws `image` into the padded model input, padding with mid-grey as YOLO models expect.
    private static func render(_ image: CGImage, into letterbox: Letterbox) -> CGImage? {
        let width = Int(letterbox.inputSize.width)
        let height = Int(letterbox.inputSize.height)
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        context.setFillColor(CGColor(gray: 114.0 / 255, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        let drawn = CGSize(
            width: CGFloat(image.width) * letterbox.scale, height: CGFloat(image.height) * letterbox.scale)
        // CGContext's origin is bottom-left; the padding is symmetric, so this centres the image.
        context.draw(
            image, in: CGRect(x: letterbox.padding.x, y: letterbox.padding.y, width: drawn.width, height: drawn.height))
        return context.makeImage()
    }
}
