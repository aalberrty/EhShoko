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
/// twice; every detector a user may choose passes it too, since a failure would turn down a
/// device that is right; and how far each detector and reader's reading of each balloon is
/// from the text drawn, the figure the check's edit distance is chosen from
/// (`PageTranslationDeviceCheckLimits`).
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
            compiledModel: try await RenderPrivateTests.compiledDefaultRepaintModel(folder), computeUnits: .cpuAndGPU
        )
        let loaded = clock.now - start
        let warmUp = try await CheckPageRun.run(page, pipeline: pipeline, inpainter: inpainter, maximumEditDistance: Self.maximumEditDistance)
        let timed = try await CheckPageRun.run(page, pipeline: pipeline, inpainter: inpainter, maximumEditDistance: Self.maximumEditDistance)
        Self.report(String(
            format: "default set: loaded in %.1f s; warm-up %.2f s, timed %.2f s (detect %.2f, read %.2f, translate %.2f, draw %.2f); %@",
            ReferenceSupport.ms(loaded) / 1000, warmUp.times.total, timed.times.total, timed.times.detection,
            timed.times.reading, timed.times.translating, timed.times.drawing, Self.describe(timed.grade)
        ))
        #expect(timed.grade == Self.perfect(page))
        #expect(warmUp.grade == timed.grade, "the two runs read the same page the same")
    }

    /// Every detector through the whole check, with the default reader, translator and repaint:
    /// each may be the chosen one.
    @Test func everyDetectorPassesTheCheckPage() async throws {
        let folder = try PrivateFolder.required()
        let page = try await CheckPage.draw()
        let configuration = try await PipelinePrivateTests.defaultConfiguration(.default, in: folder)
        let loaded = try await PagePipeline.load(configuration, rules: PipelineRules(kindsRead: PipelineRules.textKinds))
        try await loaded.translator.finishLoading()
        let inpainter = try await LamaInpainter(
            compiledModel: try await RenderPrivateTests.compiledDefaultRepaintModel(folder), computeUnits: .cpuAndGPU
        )
        for choice in TextDetectorChoice.allCases {
            var pipeline = loaded
            pipeline.detector = try await PipelinePrivateTests.detector(choice)
            let run = try await CheckPageRun.run(page, pipeline: pipeline, inpainter: inpainter, maximumEditDistance: Self.maximumEditDistance)
            Self.report("\(choice.key) through the check: \(Self.describe(run.grade))")
            #expect(run.grade == Self.perfect(page), "\(choice.key)")
        }
    }

    /// Every detector with every reader, the translator left out: how far each balloon's
    /// reading is from its text, and whether the note (not graded) was found. Every pair must
    /// find and read every balloon within the limit.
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
                    "\(detectorChoice.key) + \(readerChoice.key): \(text.blocks.count) blocks; distance of each balloon "
                        + distances.map { $0.map(String.init) ?? "missed" }.joined(separator: " ")
                        + "; the note \(Self.findsTheNote(text, on: page) ? "found" : "missed")"
                )
                #expect(
                    distances.allSatisfy { ($0 ?? .max) <= Self.maximumEditDistance }, "\(detectorChoice.key) + \(readerChoice.key)"
                )
            }
        }
    }

    /// Each balloon's distance from its reading, as the grade puts the reading together; `nil`
    /// for a balloon no block found.
    static func distances(of text: PageText, on page: CheckPage) -> [Int?] {
        page.items.filter { $0.kind == .balloon }.map { item in
            let own = Self.blocks(of: text, in: item)
            guard CheckPageGrade.coveredShare(of: item.ink, by: own.map(\.box)) >= CheckPageGrade.foundCover else { return nil }
            let reading = own.map(\.source).joined()
            return CheckPageGrade.editDistance(CheckPageGrade.normalized(reading), CheckPageGrade.normalized(item.text))
        }
    }

    static func findsTheNote(_ text: PageText, on page: CheckPage) -> Bool {
        page.items.filter { $0.kind == .note }.allSatisfy { item in
            CheckPageGrade.coveredShare(of: item.ink, by: Self.blocks(of: text, in: item).map(\.box)) >= CheckPageGrade.foundCover
        }
    }

    static func blocks(of text: PageText, in item: CheckPageItem) -> [TextBlock] {
        text.blocks.filter { item.area.contains(CGPoint(x: $0.box.midX, y: $0.box.midY)) }.sorted { $0.box.midX > $1.box.midX }
    }

    /// Every balloon found, read, translated and in place, and no patch astray.
    static func perfect(_ page: CheckPage) -> CheckPageGrade {
        let all = page.items.count { $0.kind == .balloon }
        return CheckPageGrade(total: all, found: all, read: all, translated: all, inPlace: all, strayPatches: 0)
    }

    static func describe(_ grade: CheckPageGrade) -> String {
        "found \(grade.found), read \(grade.read), translated \(grade.translated), in place \(grade.inPlace) "
            + "of \(grade.total); \(grade.strayPatches) stray patches"
    }
}
