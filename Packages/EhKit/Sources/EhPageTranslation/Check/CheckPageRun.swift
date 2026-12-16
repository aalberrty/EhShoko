import CoreGraphics
import EhModels
import Foundation
import Synchronization

/// One translation of the check page through both halves of the work, as the app translates
/// a page: the pipeline's text, then its drawing from the stored text.
public struct CheckPageRun: Sendable, Equatable {
    public var grade: CheckPageGrade
    public var times: CheckPageTimes

    /// Translates `page` with models that are loaded already.
    ///
    /// The translator is wrapped so that a line it gives nothing for keeps its block (the
    /// pipeline would drop it): the block was found and read, and the grade counts it as
    /// untranslated rather than as missed. Such a block is lettered with its reading, so its
    /// place on the page can still be judged.
    public static func run(
        _ page: CheckPage, pipeline: PagePipeline, inpainter: (any Inpainter)?, maximumEditDistance: Int
    ) async throws -> CheckPageRun {
        let clock = ContinuousClock()
        let start = clock.now
        let recorder = CheckPageTranslator(wrapping: pipeline.translator)
        var recording = pipeline
        recording.translator = recorder
        let text = try await recording.text(of: page.bitmap)
        let untranslated = recorder.untranslated
        let translation = text.translation(gid: "check", pageIndex: 0, modelSetKey: "check", createdAt: .distantPast)
        let drawing = try await PageDrawer.draw(translation, on: page.bitmap, inpainter: inpainter)
        let total = clock.now - start

        let blocks = text.blocks.filter { !$0.source.isEmpty }.map { block in
            CheckPageGrade.Block(box: block.box, source: block.source, translated: !untranslated.contains(block.source))
        }
        let grade = CheckPageGrade.grade(
            items: page.items, blocks: blocks, patches: drawing.patches.map(\.rect.cgRect),
            maximumEditDistance: maximumEditDistance
        )
        let timings = text.timings
        let times = CheckPageTimes(
            total: total.seconds,
            detection: (timings.detection.preparation + timings.detection.network + timings.detection.afterNetwork).seconds,
            reading: timings.reading.seconds, translating: timings.translating.seconds,
            drawing: drawing.timings.total.seconds
        )
        return CheckPageRun(grade: grade, times: times)
    }
}

/// Where the time of one run of the check page went, in seconds.
public struct CheckPageTimes: Sendable, Hashable, Codable {
    /// From the page handed to the detector to its patches drawn.
    public var total: Double
    public var detection: Double
    public var reading: Double
    public var translating: Double
    /// Erasing, repainting and lettering.
    public var drawing: Double

    public init(total: Double, detection: Double, reading: Double, translating: Double, drawing: Double) {
        self.total = total
        self.detection = detection
        self.reading = reading
        self.translating = translating
        self.drawing = drawing
    }
}

/// Passes lines to a translator and keeps those it gave nothing for, giving their source back
/// in their place.
final class CheckPageTranslator: PageTranslator {
    private let wrapped: any PageTranslator
    private let missing = Mutex<Set<String>>([])

    init(wrapping translator: any PageTranslator) {
        wrapped = translator
    }

    /// The sources of the lines that came back without a translation.
    var untranslated: Set<String> { missing.withLock { $0 } }

    func translate(_ lines: [String]) async throws -> [String?] {
        let results = try await wrapped.translate(lines)
        var result: [String?] = []
        for (line, translation) in zip(lines, results) {
            if let translation, !translation.allSatisfy(\.isWhitespace) {
                result.append(translation)
            } else {
                missing.withLock { _ = $0.insert(line) }
                result.append(line)
            }
        }
        return result
    }

    func finishLoading() async throws {
        try await wrapped.finishLoading()
    }
}

extension Duration {
    /// The duration in seconds, as a number.
    var seconds: Double {
        let parts = components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}
