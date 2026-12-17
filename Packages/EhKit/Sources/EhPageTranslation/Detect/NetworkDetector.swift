import CoreML
import EhModels
import Foundation

/// What a detector network's outputs mean. Each network's decoder says how its release reads
/// them; `NetworkDetector` does what is the same for all.
protocol DetectionDecoder: Sendable {
    /// Whether the network finds whole blocks of text rather than their lines.
    static var linesAreBlocks: Bool { get }
    static func role(of label: Int) -> DetectionRole
    static func threshold(for label: Int) -> Float

    /// What the network found, best first, before the thresholds.
    func detections(in outputs: any MLFeatureProvider, letterbox: Letterbox) throws -> [Detection]
    /// Hands `body` the network's masks while its outputs are being read; `nil` when it has none.
    func withMasks<Result>(
        in outputs: any MLFeatureProvider, letterbox: Letterbox, _ body: (MaskSampler?) throws -> Result
    ) throws -> Result
}

extension DetectionDecoder {
    /// The blocks, and the detections they were made from, of one run's outputs.
    func run(_ outputs: any MLFeatureProvider, letterbox: Letterbox, timings: DetectionTimings) throws -> DetectorRun {
        var timings = timings
        let clock = ContinuousClock()
        let start = clock.now
        let detections = try detections(in: outputs, letterbox: letterbox)
        timings.decoding += clock.now - start
        let kept = detections.filter { $0.score >= Self.threshold(for: $0.label) }
        let blocks = try withMasks(in: outputs, letterbox: letterbox) { masks in
            TextBlocks.assemble(
                kept, role: Self.role, linesAreBlocks: Self.linesAreBlocks, region: letterbox.region, masks: masks,
                timings: &timings
            )
        }
        return DetectorRun(detections: detections, blocks: blocks, letterbox: letterbox, timings: timings)
    }
}

/// A detector: its network, how a page is put into the network's input, and what comes out.
struct NetworkDetector<Decoder: DetectionDecoder>: TextDetector {
    let network: DetectorNetwork
    let decoder: Decoder
    let placement: Letterbox.Placement
    var padding: UInt8 = 0
    var resampling = InputResampling.coreGraphics

    func detect(_ page: PageBitmap, in region: PixelRect) async throws -> DetectedText {
        let run = try await run(page, in: region)
        return DetectedText(blocks: run.blocks, timings: run.timings)
    }

    func run(_ page: PageBitmap, in region: PixelRect) async throws -> DetectorRun {
        var timings = DetectionTimings()
        let (outputs, letterbox) = try await network.run(
            page, region: region, placement: placement, padding: padding, resampling: resampling, timings: &timings
        )
        return try decoder.run(outputs, letterbox: letterbox, timings: timings)
    }
}

/// How a DETR's queries are read, as both detectors of that kind do it: the sigmoid of the
/// (1, Q, C) logits, the best (query, class) pairs, boxes as centre and size in 0…1 of the
/// stretched input; no suppression.
enum DETRQueries {
    static func best(_ kept: Int, boxes: TensorView, logits: TensorView, letterbox: Letterbox) -> [Detection] {
        let queries = logits.shape[1], classes = logits.shape[2]
        guard queries > 0, classes > 0, boxes.shape[1] >= queries, boxes.shape[2] >= 4 else { return [] }
        var scored: [(score: Float, index: Int)] = []
        scored.reserveCapacity(queries * classes)
        for query in 0..<queries {
            for label in 0..<classes {
                let logit = logits.value(query * logits.strides[1] + label * logits.strides[2])
                scored.append((1 / (1 + exp(-logit)), query * classes + label))
            }
        }
        scored.sort { $0.score > $1.score || ($0.score == $1.score && $0.index < $1.index) }
        let width = Double(letterbox.inputWidth), height = Double(letterbox.inputHeight)
        func box(_ query: Int, _ k: Int) -> Double {
            Double(boxes.value(query * boxes.strides[1] + k * boxes.strides[2]))
        }
        return scored.prefix(kept).map { score, index in
            let query = index / classes
            let cx = box(query, 0), cy = box(query, 1), w = box(query, 2), h = box(query, 3)
            let input = CGRect(x: (cx - w / 2) * width, y: (cy - h / 2) * height, width: w * width, height: h * height)
            return Detection(
                box: letterbox.pageRect(fromInput: input), inputBox: input, score: score, label: index % classes,
                anchor: query
            )
        }
    }
}
