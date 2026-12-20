import CoreML

/// ogkalu comic-text-and-bubble-detector v4-s: the page stretched to a 640 × 640 input with Core
/// Graphics; blocks of text and balloon boxes, no masks. The one detector under a licence that
/// lets everyone have it (Apache-2.0); it runs on the CPU.
extension NetworkDetector<OgkaluDecoder> {
    static func load(compiledModel url: URL, computeUnits: MLComputeUnits) async throws -> Self {
        let network = try await DetectorNetwork.load(url, computeUnits: computeUnits) { _ in ["logits": 3, "boxes": 3] }
        return Self(network: network, decoder: OgkaluDecoder(), placement: .stretched)
    }
}

/// The outputs of ogkalu's comic-text-and-bubble-detector v4-s (RT-DETR-v2) decoded as its
/// release's post-processor does: the best 300 (query, class) pairs. Classes: 0 bubble, 1 text
/// in a bubble, 2 free text. comic-translate's threshold, 0.3, applies to every class.
struct OgkaluDecoder: DetectionDecoder {
    static let linesAreBlocks = true

    static func threshold(for label: Int) -> Float { 0.3 }

    static func role(of label: Int) -> DetectionRole {
        switch label {
        case 0: .balloon
        case 1, 2: .text
        default: .ignored
        }
    }

    func detections(in outputs: any MLFeatureProvider, letterbox: Letterbox) throws -> [Detection] {
        try outputs.multiArray("boxes").withTensorView { boxes in
            try outputs.multiArray("logits").withTensorView { logits in
                DETRQueries.best(300, boxes: boxes, logits: logits, letterbox: letterbox)
            }
        }
    }

    func withMasks<Result>(
        in outputs: any MLFeatureProvider, letterbox: Letterbox, _ body: (MaskSampler?) throws -> Result
    ) throws -> Result {
        try body(nil)
    }
}
