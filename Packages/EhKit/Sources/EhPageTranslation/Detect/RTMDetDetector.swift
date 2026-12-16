import CoreML

/// The RTMDet manga layout detector (the RTMDet2 conversion, which runs whole on the Neural
/// Engine): the page letterboxed into a 1024 × 1024 input at the top left, on grey 114, with
/// Core Graphics; lines of text grouped into blocks with the balloon masks.
extension NetworkDetector<RTMDetDecoder> {
    static func load(compiledModel url: URL, computeUnits: MLComputeUnits) async throws -> Self {
        let network = try await DetectorNetwork.load(url, computeUnits: computeUnits) { model in
            // The anchors are laid out either as one axis or in rows of 128.
            let rank = model.outputRank("scores") == 4 ? 4 : 3
            return ["scores": rank, "dists": rank, "kernels": rank, "maskfeat": 4]
        }
        guard network.inputWidth == network.inputHeight else {
            throw ModelSignatureError.unexpectedShape(network.inputName, [network.inputWidth, network.inputHeight])
        }
        return Self(
            network: network, decoder: RTMDetDecoder(inputSize: network.inputWidth), placement: .topLeft, padding: 114
        )
    }
}

extension RTMDetDecoder {
    static let linesAreBlocks = false

    func detections(in outputs: any MLFeatureProvider, letterbox: Letterbox) throws -> [Detection] {
        try outputs.multiArray("scores").withTensorView { scores in
            try outputs.multiArray("dists").withTensorView { decode(scores: scores, distances: $0, letterbox: letterbox) }
        }
    }

    func withMasks<Result>(
        in outputs: any MLFeatureProvider, letterbox: Letterbox, _ body: (MaskSampler?) throws -> Result
    ) throws -> Result {
        try outputs.multiArray("kernels").withTensorView { kernels in
            try outputs.multiArray("maskfeat").withTensorView { features in
                try body(masks(kernels: kernels, features: features, letterbox: letterbox))
            }
        }
    }
}
