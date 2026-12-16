import EhCore
import EhFeatures
import EhModels
import Foundation

// What the reader's note and Settings say when this device cannot translate pages, and while
// the app checks that it can. The figures are the measured ones, formatted as the selection
// cards format theirs.

private typealias Check = L10n.Localizable.Translation.Check
private typealias Status = L10n.Localizable.Settings.Translation.Status

struct PageTranslationRefusalReason: Hashable {
    var reason: String
    var figure: String?
}

extension PageTranslationDeviceRefusal {
    var reasons: [PageTranslationRefusalReason] {
        switch self {
        case .chip(let chip):
            [PageTranslationRefusalReason(reason: Check.Reason.chip(chip), figure: Self.chipFigure)]
        case .check(let failures):
            failures.map(\.reason)
        }
    }

    var noteText: String {
        reasons.first?.reason ?? ""
    }

    /// What the A12X iPad measured, or `nil` while one of its figures is not measured.
    private static var chipFigure: String? {
        let figures = PageTranslationMeasurements.figures(for: .a12x)
        guard let time = figures.first(where: { $0.kind == .timePerPage })?.value,
              let memory = figures.first(where: { $0.kind == .memory })?.value,
              time != .notMeasured, memory != .notMeasured
        else { return nil }
        return Check.Figure.chip(time.text, memory.text)
    }
}

extension PageTranslationCheckFailure {
    var reason: PageTranslationRefusalReason {
        switch self {
        case .missedBalloons(let found, let total):
            PageTranslationRefusalReason(reason: Check.Reason.missed, figure: Check.Figure.missed(found, total))
        case .misread(let read, let total):
            PageTranslationRefusalReason(reason: Check.Reason.misread, figure: Check.Figure.misread(read, total))
        case .untranslated(let translated, let total):
            PageTranslationRefusalReason(
                reason: Check.Reason.untranslated, figure: Check.Figure.untranslated(translated, total)
            )
        case .misplaced(let inPlace, let total):
            PageTranslationRefusalReason(reason: Check.Reason.misplaced, figure: Check.Figure.misplaced(inPlace, total))
        case .tooSlow(let seconds, let reference, let factor):
            PageTranslationRefusalReason(
                reason: Check.Reason.slow,
                figure: Check.Figure.slow(
                    MeasuredFigure.Value.seconds(seconds).text, MeasuredFigure.Value.seconds(reference).text,
                    PageTranslationMeasurements.phoneName, factor
                )
            )
        case .tooMuchMemory(let bytes, let limit):
            PageTranslationRefusalReason(
                reason: Check.Reason.memory, figure: Check.Figure.memory(bytes.megabyteText, limit.megabyteText)
            )
        case .interrupted:
            PageTranslationRefusalReason(reason: Check.Reason.interrupted)
        case .modelsFailed:
            PageTranslationRefusalReason(reason: Check.Reason.models)
        }
    }
}

extension PageTranslationCheckActivity {
    /// While the app is in the background nobody sees it, and it says it checks.
    var text: String {
        switch self {
        case .running, .waiting(.background): Status.checking(PageTranslationDevice.name)
        case .waiting(.heat): Status.waitingHeat(PageTranslationDevice.name)
        case .waiting(.lowPower): Status.waitingLowPower
        }
    }
}

private extension Int64 {
    /// Megabytes of 1,048,576 bytes, as the figures measured in the harnesses are.
    var megabyteText: String {
        MeasuredFigure.Value.megabytes(Int((Double(self) / 1_048_576).rounded())).text
    }
}
