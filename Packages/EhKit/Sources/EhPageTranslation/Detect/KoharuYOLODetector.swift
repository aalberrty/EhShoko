import CoreML

/// Koharu YOLO26s-seg: the page letterboxed into a 1024 × 1024 input, centred on grey 114, with
/// OpenCV's bilinear filter as Ultralytics trains it; blocks of text with their masks.
extension NetworkDetector<KoharuYOLODecoder> {
    static func load(compiledModel url: URL, computeUnits: MLComputeUnits) async throws -> Self {
        let network = try await DetectorNetwork.load(url, computeUnits: computeUnits) { model in
            // The anchors are laid out either as one axis or in rows of 128.
            let rank = model.outputRank("boxes") == 4 ? 4 : 3
            return ["boxes": rank, "scores": rank, "coeffs": rank, "protos": 4]
        }
        return Self(
            network: network, decoder: KoharuYOLODecoder(), placement: .centred, padding: 114, resampling: .openCVBilinear
        )
    }
}

extension KoharuYOLODecoder {
    static let linesAreBlocks = true

    func detections(in outputs: any MLFeatureProvider, letterbox: Letterbox) throws -> [Detection] {
        try outputs.multiArray("boxes").withTensorView { boxes in
            try outputs.multiArray("scores").withTensorView { decode(boxes: boxes, scores: $0, letterbox: letterbox) }
        }
    }

    func withMasks<Result>(
        in outputs: any MLFeatureProvider, letterbox: Letterbox, _ body: (MaskSampler?) throws -> Result
    ) throws -> Result {
        try outputs.multiArray("coeffs").withTensorView { coefficients in
            try outputs.multiArray("protos").withTensorView { prototypes in
                try body(Self.masks(coefficients: coefficients, prototypes: prototypes, letterbox: letterbox))
            }
        }
    }
}
