import CoreML

/// Koharu Layout HighRes (an RF-DETR Seg 2XL) at a 768 × 768 input, the default detector: the
/// page stretched to the input with Core Graphics, blocks of text with their classes and masks.
extension NetworkDetector<KoharuLayoutDecoder> {
    static func load(compiledModel url: URL, computeUnits: MLComputeUnits) async throws -> Self {
        let network = try await DetectorNetwork.load(url, computeUnits: computeUnits) { _ in
            ["boxes": 3, "logits": 3, "masks": 4]
        }
        return Self(network: network, decoder: KoharuLayoutDecoder(), placement: .stretched)
    }
}

/// The outputs of Koharu Layout HighRes decoded as rfdetr's post-processor does: the best 160
/// (query, class) pairs, then the per-class thresholds the model's `config.json` recommends.
/// Classes: 0 text, 1 onomatopoeia, 2 bubble, 3 panel.
struct KoharuLayoutDecoder: DetectionDecoder {
    static let linesAreBlocks = true
    static let thresholds: [Float] = [0.25, 0.30, 0.50, 0.40]

    static func threshold(for label: Int) -> Float {
        label < thresholds.count ? thresholds[label] : 0.5
    }

    static func role(of label: Int) -> DetectionRole {
        switch label {
        case 0: .text
        case 1: .soundEffect
        case 2: .balloon
        default: .ignored
        }
    }

    func detections(in outputs: any MLFeatureProvider, letterbox: Letterbox) throws -> [Detection] {
        try outputs.multiArray("boxes").withTensorView { boxes in
            try outputs.multiArray("logits").withTensorView { logits in
                DETRQueries.best(160, boxes: boxes, logits: logits, letterbox: letterbox)
            }
        }
    }

    func withMasks<Result>(
        in outputs: any MLFeatureProvider, letterbox: Letterbox, _ body: (MaskSampler?) throws -> Result
    ) throws -> Result {
        try outputs.multiArray("masks").withTensorView { try body(Self.masks($0, letterbox: letterbox)) }
    }

    /// Masks from the (1, Q, M, M) mask logits, set above 0, within 4 input pixels of the box.
    static func masks(_ masks: TensorView, letterbox: Letterbox) -> MaskSampler {
        MaskSampler(letterbox: letterbox, gridSide: masks.shape[3], threshold: 0, inclusive: false, margin: 4) {
            detection, window in masks.window(channel: detection.anchor, window)
        }
    }
}
