import EhCore
import EhFeatures
import EhModels
import Foundation
import UIKit

// What Settings › Translation says about the package's values. Model names and the phone's name
// are not translated.

private typealias Strings = L10n.Localizable.Settings.Translation
private typealias Download = L10n.Localizable.Translation.Download

enum PageTranslationDevice {
    static let name = UIDevice.current.model
}

extension ModelRole {
    var title: String {
        switch self {
        case .detector: Strings.detector
        case .reader: Strings.reader
        case .translator: Strings.translator
        case .repaint: Strings.repaint
        }
    }
}

extension PageTranslationChoice {
    var displayName: String {
        switch self {
        case .detector(let detector):
            switch detector {
            case .highRes: "Koharu Layout HighRes"
            case .yolo26s: "Koharu YOLO26s"
            case .v4s: "ogkalu v4-s"
            case .rtmdet2: "RTMDet2"
            }
        case .reader(let reader):
            switch reader {
            case .cpt2: "manga-ocr-base CPT v2"
            case .narSmall: "manga-ocr-nar-small"
            case .hayai: "Hayai OCR v2.7"
            }
        case .translator(let translator):
            switch translator {
            case .jmtFast1: "JMangaTranslator-Fast v1"
            }
        case .repaint(let repaint):
            switch repaint {
            case .off: L10n.Localizable.Enum.AutoPlayPolicy.Value.off
            case .hayaiNano: "Hayai Inpaint Nano"
            case .lamaManga: "lama_large_512px"
            case .bigLama: "big-lama"
            }
        }
    }
}

extension PageTranslationCardFigure.Kind {
    var label: String {
        typealias Figure = Strings.Figure
        return switch self {
        case .balloonTextFound: Figure.foundBalloon
        case .linesReadExactly: Figure.readExact
        case .linesFullyRight: Figure.right
        case .pictureMatches: Figure.picture
        case .timePerPage: Figure.timePage
        case .timePerBlock: Figure.timeBlock
        case .timePerTile: Figure.timeTile
        case .memory: Figure.memory
        }
    }
}

extension PageTranslationCardFigure.Value {
    var text: String {
        switch self {
        case .tally(let count, let total): Strings.Value.tally(count, total)
        case .seconds(let seconds): MeasuredText.seconds(seconds)
        case .megabytes(let megabytes): MeasuredText.megabytes(megabytes)
        case .notMeasured: Strings.Value.notMeasured
        }
    }
}

/// Numbers as they were measured, for the cards and the device check's reasons.
enum MeasuredText {
    private static let secondsStyle: FloatingPointFormatStyle<Double> =
        .number.precision(.fractionLength(0...2))
    private static let integerStyle: IntegerFormatStyle<Int> = .number
    private static let megabytesStyle = Measurement<UnitInformationStorage>.FormatStyle(
        width: .abbreviated, usage: .asProvided
    )

    /// A time below one second is in whole milliseconds (0.0179 s is 18 ms), above it in
    /// seconds with up to two decimals as measured (1.65 s, 27.8 s).
    static func seconds(_ seconds: Double) -> String {
        guard seconds < 1 else {
            return Strings.Value.seconds(seconds.formatted(Self.secondsStyle))
        }
        // Through microseconds, so 0.0105 s rounds to 11 ms and not to 10.
        let microseconds = Int((seconds * 1_000_000).rounded())
        return Strings.Value.milliseconds(((microseconds + 500) / 1000).formatted(Self.integerStyle))
    }

    static func megabytes(_ megabytes: Int) -> String {
        Measurement(value: Double(megabytes), unit: UnitInformationStorage.megabytes)
            .formatted(Self.megabytesStyle)
    }
}

extension PageTranslationCardFigure {
    /// The mark of a figure that was run on a Mac. A product's name: not translated.
    static let macMark = "Mac"

    /// "Balloon text found, 74 of 77, Rank 1 of 3", and "On a Mac" after a figure that was
    /// run on one. A figure that is not compared, or that every choice has alike, says no rank.
    var spokenText: String {
        var parts = [kind.label, value.text]
        if isFromMac { parts.append(Strings.Basis.mac) }
        if let standing, !standing.isLevel { parts.append(Strings.Compare.rank(standing.rank, standing.count)) }
        return parts.joined(separator: ", ")
    }
}

extension Int64 {
    private static let fileByteStyle = ByteCountFormatStyle(style: .file)

    var byteText: String {
        formatted(Self.fileByteStyle)
    }
}

extension ModelTransferProgress {
    /// "412 MB of 1.18 GB".
    var text: String {
        Download.progress(completedBytes.byteText, totalBytes.byteText)
    }

    var downloadingText: String {
        Strings.Status.downloading(completedBytes.byteText, totalBytes.byteText)
    }

    /// "Paused · 412 MB of 1.18 GB".
    var pausedText: String {
        Strings.Status.paused(completedBytes.byteText, totalBytes.byteText)
    }
}

@MainActor
extension ModelStoreFailure {
    var detail: String? {
        switch self {
        // When the disk fills in the middle of a download both numbers are 0.
        case .noSpace(let needed, let available) where needed > 0 || available > 0:
            Download.noSpace(needed.byteText, available.byteText)
        case .noSource: Download.noSource
        case .checksumMismatch: Download.checksum
        case .noSpace, .refused, .unreachable, .installFailed: nil
        }
    }
}

extension ModelSetState {
    /// As the reader's download sheet can show it.
    var statusText: String {
        typealias Status = Strings.Status
        return switch self {
        case .unavailable: Download.noSource
        case .missing: Status.none
        case .downloading(let progress), .waitingForConnection(let progress): progress.downloadingText
        case .paused(let progress): progress.pausedText
        case .preparing: Status.preparing
        case .checking(let activity): activity.text
        case .notCapable: Status.unavailable(PageTranslationDevice.name)
        case .ready: Status.ready
        case .failed: Download.failed
        }
    }

    func detail(isConnected: Bool) -> String? {
        switch self {
        case .waitingForConnection: Download.offline
        case .missing where !isConnected: Download.offline
        case .preparing: Download.preparing
        case .failed(let failure): failure.detail
        default: nil
        }
    }

    var progress: ModelTransferProgress? {
        switch self {
        case .downloading(let progress), .waitingForConnection(let progress), .paused(let progress): progress
        default: nil
        }
    }

    /// With no source it points at the private source section under it rather than at
    /// Settings, where it already is.
    var settingsStatusText: String {
        self == .unavailable ? Strings.Status.noSource : statusText
    }

    func settingsDetail(isConnected: Bool) -> String? {
        if case .failed(.noSource) = self { return Strings.Status.noSource }
        return detail(isConnected: isConnected)
    }
}

extension PageTranslationSettingsModel.TopAction {
    var title: String {
        switch self {
        case .download(let bytes): Download.start(bytes.byteText)
        case .pause: Download.pause
        case .resume: Download.resume
        case .retry: L10n.Localizable.ErrorView.Button.retry
        }
    }
}

extension PageTranslationChoiceCard {
    /// "Default · Installed", "Needs 2.5 GB", "Downloading · 412 MB of 1.1 GB".
    var statusText: String {
        var parts: [String] = []
        if isDefault { parts.append(Strings.default) }
        switch availability {
        case .noDownload: break
        case .installed: parts.append(Strings.installed)
        case .needs(let bytes): parts.append(Strings.needs(bytes.byteText))
        case .downloading(let progress): parts.append(progress.downloadingText)
        case .paused(let progress): parts.append(progress.pausedText)
        case .preparing: parts.append(Strings.Status.preparing)
        case .failed(let failure): parts.append(failure.detail ?? Download.failed)
        case .notOffered: parts.append(Strings.notPublic)
        }
        return parts.joined(separator: " · ")
    }

    var progress: ModelTransferProgress? {
        switch availability {
        case .downloading(let progress), .paused(let progress): progress
        default: nil
        }
    }

    /// The mark of a model that runs on the graphics chip: an abbreviation every language of
    /// the app writes the same way.
    static let graphicsChipMark = "GPU"

    /// What VoiceOver says after the name: where the model stands, then each figure with
    /// its rank among the choices, and why it cannot be chosen where its licence is why.
    var spokenValue: String {
        var parts = [statusText].filter { !$0.isEmpty }
        parts += figures.map(\.spokenText)
        if showsWhyNotPublic { parts.append(Strings.NotPublic.why) }
        return parts.joined(separator: ". ")
    }

    /// Only where the licence is the reason.
    var showsWhyNotPublic: Bool {
        availability == .notOffered && isPrivateOnly
    }
}
