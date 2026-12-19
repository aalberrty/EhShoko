import Foundation

// The models the user chooses for page translation. A choice's raw value is its name in the
// table of measured figures and in preferences, and never changes. `key` names a model's
// results in the cache and changes whenever the model would give different results.

/// The model that finds text and balloons on a page.
public enum TextDetectorChoice: String, Codable, Sendable, Hashable, CaseIterable {
    /// Koharu Layout HighRes, an RF-DETR Seg 2XL for manga layout, at 768 × 768.
    case highRes
    /// Koharu YOLO26s.
    case yolo26s
    /// ogkalu comic-text-and-bubble-detector v4-s.
    case v4s
    /// RTMDet, which finds lines rather than blocks.
    case rtmdet2

    public static let `default`: Self = .highRes

    public var artifact: ModelArtifactID {
        switch self {
        case .highRes: .highRes
        case .yolo26s: .yolo26s
        case .v4s: .v4s
        case .rtmdet2: .rtmdet2
        }
    }

    public var key: String {
        switch self {
        case .highRes: "highres768"
        case .yolo26s: "yolo26s"
        case .v4s: "v4s"
        case .rtmdet2: "rtmdet2"
        }
    }

    /// Whether the detector tells drawn sound effects from other text. ogkalu v4-s has no
    /// such class: what it boxes is read whatever the switch for sound effects says.
    public var labelsSoundEffects: Bool {
        self != .v4s
    }
}

/// The model that reads the Japanese in a block.
public enum TextReaderChoice: String, Codable, Sendable, Hashable, CaseIterable {
    /// manga-ocr-base CPT v2.
    case cpt2
    /// manga-ocr-nar-small.
    case narSmall
    /// Hayai OCR v2.7 Supernova, on the graphics chip.
    case hayai

    public static let `default`: Self = .cpt2

    public var artifact: ModelArtifactID {
        switch self {
        case .cpt2: .cpt2
        case .narSmall: .narSmall
        case .hayai: .hayai
        }
    }

    public var key: String {
        switch self {
        case .cpt2: "cpt2"
        case .narSmall: "narsmall"
        case .hayai: "hayai27"
        }
    }
}

/// The model that translates the Japanese of a page into Chinese.
///
/// Every choice the measurements describe is a case. Which of them the app offers is the
/// model catalog's business: a translator is offered once it has an entry there.
public enum TranslatorChoice: String, Codable, Sendable, Hashable, CaseIterable {
    /// JMangaTranslator-Fast v1, on Core ML.
    case jmtFast1

    public static let `default`: Self = .jmtFast1

    public var artifact: ModelArtifactID {
        switch self {
        case .jmtFast1: .jmtFast1
        }
    }

    public var key: String {
        switch self {
        case .jmtFast1: "jmt1"
        }
    }
}

/// What redraws artwork behind text that is not in a balloon.
public enum RepaintChoice: String, Codable, Sendable, Hashable, CaseIterable {
    /// No model: the same smooth fill as in balloons.
    case off
    /// Hayai Inpaint Nano, a small model trained for manga.
    case hayaiNano
    /// lama_large_512px, trained for manga.
    case lamaManga
    /// big-lama, a general model.
    case bigLama

    /// The repaint model is part of the default download.
    public static let `default`: Self = .hayaiNano

    /// The model to download, or `nil` when nothing is needed.
    public var artifact: ModelArtifactID? {
        switch self {
        case .off: nil
        case .hayaiNano: .hayaiNano
        case .lamaManga: .lamaManga
        case .bigLama: .bigLama
        }
    }

    /// Names the drawn patches, beside the model set's key: changing the repaint choice draws
    /// pages again and keeps their text.
    public var key: String {
        switch self {
        case .off: "fill"
        case .hayaiNano: "hayainano"
        case .lamaManga: "lamamanga"
        case .bigLama: "biglama"
        }
    }
}

/// The detector, reader and translator a page's text was made with, and whether the drawn
/// sound effects were read with it. The repaint choice is not part of it: it only changes how
/// the text is drawn.
public struct PageTranslationModelSet: Sendable, Hashable {
    public var detector: TextDetectorChoice
    public var reader: TextReaderChoice
    public var translator: TranslatorChoice
    /// The switch "Translate drawn sound effects": every box the detector finds is read,
    /// translated, erased and lettered, sound effects drawn on the artwork too. Off, a box
    /// the detector calls a sound effect is read only when it stands in a balloon.
    public var translatesSoundEffects: Bool

    public init(
        detector: TextDetectorChoice = .default,
        reader: TextReaderChoice = .default,
        translator: TranslatorChoice = .default,
        translatesSoundEffects: Bool = false
    ) {
        self.detector = detector
        self.reader = reader
        self.translator = translator
        self.translatesSoundEffects = translatesSoundEffects
    }

    public static let `default` = PageTranslationModelSet()

    /// The version of the rules that turn the detector's output into blocks. Raise it when
    /// they change, so results made under the old rules are not found again.
    public static let groupingVersion = 1

    /// Whether sound effects are read: the switch is on and the detector tells them apart.
    /// With a detector that does not, the switch changes nothing, so it names nothing.
    public var readsSoundEffects: Bool {
        translatesSoundEffects && detector.labelsSoundEffects
    }

    /// Names a page's stored text: detector, reader, translator and grouping rules, such as
    /// `highres768.cpt2.jmt1.t1`, and `.sfx` after them when sound effects are read. Only letters,
    /// digits and dots, so it is also a file name. A page stored under one rule is never found
    /// under the other, and the key without sound effects is the one kept from before the
    /// switch existed, so nothing stored then is lost.
    public var key: String {
        let models = "\(detector.key).\(reader.key).\(translator.key).t\(Self.groupingVersion)"
        return readsSoundEffects ? models + ".sfx" : models
    }

    /// The artifacts the set needs: detector, reader and translator.
    public var artifacts: [ModelArtifactID] {
        [detector.artifact, reader.artifact, translator.artifact]
    }
}
