import CoreGraphics
import CoreML
@testable import EhPageTranslation
import EhModels
import Foundation
import Testing

/// The opt-in tier for the device check's page: the real models on this Mac, on the page the
/// app draws. Narrow on purpose (`swift test --filter CheckPagePrivateTests`): the page is one,
/// and nothing of the test pages is read.
///
/// What it settles: the default models pass the check page as the app runs it, both halves and
/// twice; and how far each detector and reader's reading of each piece is from the text drawn,
/// the figure the check's edit distance is chosen from (`PageTranslationDeviceCheckLimits`).
/// Nothing but counts and distances is printed: the page's text is invented, and still not
/// written out.
@Suite(.privateFolder, .serialized) struct CheckPagePrivateTests {
    static func report(_ line: String) {
        print("MT36 | \(line)")
    }

    /// The limit the app checks with (`PageTranslationDeviceCheckLimits.maximumEditDistance`,
    /// which this target cannot see).
    static let maximumEditDistance = 1

    /// The default set, as the app loads it but on this Mac's CPU, and the default repaint
    /// model on its GPU: the check's two runs, graded.
    @Test func theDefaultModelsPassTheCheckPage() async throws {
        let folder = try PrivateFolder.required()
        let page = try await CheckPage.draw()
        let clock = ContinuousClock()
        let start = clock.now
        let configuration = try await PipelinePrivateTests.defaultConfiguration(.default, in: folder)
        let pipeline = try await PagePipeline.load(configuration, rules: PipelineRules(kindsRead: PipelineRules.textKinds))
        try await pipeline.translator.finishLoading()
        let inpainter = try await LamaInpainter(
            compiledModel: try await RenderPrivateTests.compiledRepaintModel(folder), computeUnits: .cpuAndGPU
        )
        let loaded = clock.now - start
        let warmUp = try await CheckPageRun.run(page, pipeline: pipeline, inpainter: inpainter, maximumEditDistance: Self.maximumEditDistance)
        let timed = try await CheckPageRun.run(page, pipeline: pipeline, inpainter: inpainter, maximumEditDistance: Self.maximumEditDistance)
        Self.report(String(
            format: "default set: loaded in %.1f s; warm-up %.2f s, timed %.2f s (detect %.2f, read %.2f, translate %.2f, draw %.2f); %@",
            ReferenceSupport.ms(loaded) / 1000, warmUp.times.total, timed.times.total, timed.times.detection,
            timed.times.reading, timed.times.translating, timed.times.drawing, Self.describe(timed.grade)
        ))
        let all = page.items.count
        #expect(timed.grade == CheckPageGrade(total: all, found: all, read: all, translated: all, inPlace: all, strayPatches: 0))
        #expect(warmUp.grade == timed.grade, "the two runs read the same page the same")
    }

    /// Every detector with every reader, the translator left out: how far each piece's reading
    /// is from its text. The default pair must find and read every piece within the limit.
    @Test func everyDetectorAndReaderReadsThePage() async throws {
        let page = try await CheckPage.draw()
        for detectorChoice in TextDetectorChoice.allCases {
            let detector = try await PipelinePrivateTests.detector(detectorChoice)
            for readerChoice in TextReaderChoice.allCases {
                let pipeline = PagePipeline(
                    detector: detector, reader: try await PipelinePrivateTests.reader(readerChoice),
                    translator: EchoTranslator(), rules: PipelineRules(kindsRead: PipelineRules.textKinds)
                )
                let text = try await pipeline.text(of: page.bitmap)
                let distances = Self.distances(of: text, on: page)
                Self.report(
                    "\(detectorChoice.key) + \(readerChoice.key): \(text.blocks.count) blocks; distance of each piece "
                        + distances.map { $0.map(String.init) ?? "missed" }.joined(separator: " ")
                )
                if detectorChoice == .k2xl {
                    #expect(distances.allSatisfy { ($0 ?? .max) <= Self.maximumEditDistance })
                }
            }
        }
    }

    /// Each piece's distance from its reading, as the grade puts the reading together; `nil`
    /// for a piece no block found.
    static func distances(of text: PageText, on page: CheckPage) -> [Int?] {
        page.items.map { item in
            let isFound = text.blocks.contains { CheckPageGrade.share(of: item.textBox, coveredBy: $0.box) >= CheckPageGrade.foundCover }
            guard isFound else { return nil }
            let reading = text.blocks.filter { item.area.contains(CGPoint(x: $0.box.midX, y: $0.box.midY)) }
                .sorted { $0.box.midX > $1.box.midX }.map(\.source).joined()
            return CheckPageGrade.editDistance(CheckPageGrade.normalized(reading), CheckPageGrade.normalized(item.text))
        }
    }

    static func describe(_ grade: CheckPageGrade) -> String {
        "found \(grade.found), read \(grade.read), translated \(grade.translated), in place \(grade.inPlace) "
            + "of \(grade.total); \(grade.strayPatches) stray patches"
    }
}
