import Foundation

/// A stage of the device check's page with one choice: what its time on the iPhone is kept
/// for. The time the iPhone takes for the page with a model set is the sum of its four stages.
public enum CheckPageStage: Sendable, Hashable {
    /// Finding the text: the detector.
    case detector(TextDetectorChoice)
    /// Reading every block.
    case reader(TextReaderChoice)
    /// Translating every line.
    case translator(TranslatorChoice)
    /// Erasing, repainting and lettering, with the repaint choice.
    case drawing(RepaintChoice)

    /// Every stage of every choice, in the table's order.
    public static let allCases: [CheckPageStage] = TextDetectorChoice.allCases.map(Self.detector)
        + TextReaderChoice.allCases.map(Self.reader)
        + TranslatorChoice.allCases.map(Self.translator)
        + RepaintChoice.allCases.map(Self.drawing)

    /// The four stages a model set and a repaint choice run.
    public static func stages(of modelSet: PageTranslationModelSet, repaint: RepaintChoice) -> [CheckPageStage] {
        [.detector(modelSet.detector), .reader(modelSet.reader), .translator(modelSet.translator), .drawing(repaint)]
    }
}

/// A device that was measured other than the phone of every `.phone` figure.
public enum MeasuredDevice: String, Sendable, Hashable, CaseIterable {
    /// The iPad Pro 12.9-inch of 2018 (A12X, 4 GB): why A12-generation chips are turned down.
    case a12x
}

extension PageTranslationMeasurements {
    /// The device every `.ipadA12X` figure was measured on. A model name, not localized text.
    public static let a12xIPadName = "iPad Pro 12.9-inch (2018)"

    /// The iPhone's time for one stage of the check page, warm: the second of two runs.
    public static func checkPageTime(_ stage: CheckPageStage) -> MeasuredFigure {
        figures(of: .checkPage(stage)).first { $0.kind == .timePerPage }
            ?? MeasuredFigure(kind: .timePerPage, value: .notMeasured, basis: .phone)
    }

    /// The iPhone's time for the whole check page with `modelSet` and `repaint`, in seconds:
    /// the sum of its stages, or `nil` while one of them was not measured. Nothing is filled in
    /// for a stage that was not measured.
    public static func checkPageReference(for modelSet: PageTranslationModelSet, repaint: RepaintChoice) -> Double? {
        var total = 0.0
        for stage in CheckPageStage.stages(of: modelSet, repaint: repaint) {
            guard case let .seconds(seconds) = checkPageTime(stage).value else { return nil }
            total += seconds
        }
        return total
    }

    /// What was measured on a device other than the phone: its time for a page and its memory.
    public static func figures(for device: MeasuredDevice) -> [MeasuredFigure] {
        figures(of: .device(device))
    }
}
