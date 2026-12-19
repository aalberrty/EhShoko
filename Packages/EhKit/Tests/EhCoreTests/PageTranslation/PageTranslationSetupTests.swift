import CoreML
import Dependencies
import EhModels
import EhPageTranslation
import Foundation
import Testing
@testable import EhCore

/// Where a setup finds the installed files of the catalog's artifacts.
@Suite struct PageTranslationSetupTests {
    static let root = URL(fileURLWithPath: "/models", isDirectory: true)
    static let all = Set(ModelCatalog.generated.artifacts.map(\.id))

    static func files(_ installed: Set<ModelArtifactID>, catalog: ModelCatalog = .generated) -> (ModelArtifactID) -> InstalledModelFiles? {
        { id in
            guard installed.contains(id), let artifact = catalog.artifact(id) else { return nil }
            return InstalledModelFiles(
                artifact: artifact, folder: root.appending(path: id.rawValue, directoryHint: .isDirectory), isPrepared: true
            )
        }
    }

    static func path(_ url: URL?) -> String? { url?.path(percentEncoded: false) }

    @Test func theDefaultSetsFiles() throws {
        let setup = PageTranslationSetup.resolve(modelSet: .default, repaint: .hayaiNano, files: Self.files(Self.all))
        let pipeline = try #require(setup.pipeline)

        #expect(Self.path(pipeline.detector) == "/models/det-highres-768/HighRes-r768-fp16.mlmodelc/")
        guard case let .cpt2(encoder, decoder, vocabulary) = pipeline.reader else {
            Issue.record("the default reader is CPT v2")
            return
        }
        #expect(Self.path(encoder) == "/models/ocr-cpt2/CPTEncoder-fp16.mlmodelc/")
        #expect(Self.path(decoder) == "/models/ocr-cpt2/CPTDecoder-fp16.mlmodelc/")
        #expect(Self.path(vocabulary) == "/models/ocr-cpt2/vocab.txt")
        // The Core ML translator keeps its author's folder.
        #expect(Self.path(pipeline.translator) == "/models/mt-jmt-fast-1/")
        #expect(JMTFiles(root: pipeline.translator).tokenizer.path == "/models/mt-jmt-fast-1/tokenizer/tokenizer.json")
        #expect(pipeline.detectorUnits == .cpuAndNeuralEngine && pipeline.readerUnits == .cpuAndNeuralEngine)
        #expect(pipeline.translatorUnits == .cpuAndNeuralEngine)

        #expect(setup.repaint == .hayaiNano && setup.repaintUnits == .cpuAndGPU)
        #expect(Self.path(setup.repaintModel) == "/models/inp-hayai-nano/HayaiNano-fp16.mlmodelc/")
        #expect(setup.artifacts == [.highRes, .cpt2, .jmtFast1, .hayaiNano])
        #expect(setup.variant.folderName == "highres768.cpt2.jmt1.t1.hayainano.r\(PageRenderer.renderVersion)")
    }

    /// The switch for sound effects travels with the model set: into the pipeline's
    /// configuration, where `PagePipeline.load` takes its rules from it, and into the names
    /// of the stored text and of the patch files.
    @Test func theSwitchForSoundEffectsReachesThePipelineAndTheNames() throws {
        let on = PageTranslationModelSet(translatesSoundEffects: true)
        let setup = PageTranslationSetup.resolve(modelSet: on, repaint: .hayaiNano, files: Self.files(Self.all))
        let pipeline = try #require(setup.pipeline)
        #expect(pipeline.modelSet == on)
        #expect(PipelineRules(pipeline.modelSet).kindsRead.contains(.soundEffect))
        #expect(setup.variant.folderName == "highres768.cpt2.jmt1.t1.sfx.hayainano.r\(PageRenderer.renderVersion)")
        #expect(setup.filledVariant.folderName == "highres768.cpt2.jmt1.t1.sfx.fill.r\(PageRenderer.renderVersion)")
        // The same files: the switch downloads nothing.
        let off = PageTranslationSetup.resolve(modelSet: .default, repaint: .hayaiNano, files: Self.files(Self.all))
        #expect(setup.artifacts == off.artifacts && setup.pipeline?.detector == off.pipeline?.detector)
        #expect(setup != off)
    }

    @Test func theOtherChoicesFiles() throws {
        let set = PageTranslationModelSet(detector: .v4s, reader: .narSmall)
        let setup = PageTranslationSetup.resolve(modelSet: set, repaint: .bigLama, files: Self.files(Self.all))
        let pipeline = try #require(setup.pipeline)

        #expect(Self.path(pipeline.detector) == "/models/det-v4s/V4S-fp16.mlmodelc/")
        // No operation of ogkalu v4-s runs on the Neural Engine.
        #expect(pipeline.detectorUnits == .cpuOnly)
        #expect(pipeline.reader == .narSmall(
            model: Self.root.appending(path: "ocr-nar-small/coreml/mangaocr_nar_small_fp16.mlmodelc", directoryHint: .isDirectory),
            vocabulary: Self.root.appending(path: "ocr-nar-small/nar_vocabulary_6817.json", directoryHint: .notDirectory)
        ))
        #expect(Self.path(setup.repaintModel) == "/models/inp-big-lama/BigLaMa-fp32.mlmodelc/")
        // Hayai OCR's one package holds all its functions; it runs on the graphics chip.
        let hayai = PageTranslationSetup.resolve(
            modelSet: PageTranslationModelSet(reader: .hayai), repaint: .lamaManga, files: Self.files(Self.all)
        )
        #expect(hayai.pipeline?.reader == .hayai(
            model: Self.root.appending(path: "ocr-hayai/HayaiOCR-fp16.mlmodelc", directoryHint: .isDirectory),
            positions: Self.root.appending(path: "ocr-hayai/hayai-pos.f32", directoryHint: .notDirectory),
            vocabulary: Self.root.appending(path: "ocr-hayai/hayai-vocab.txt", directoryHint: .notDirectory)
        ))
        #expect(hayai.pipeline?.readerUnits == .cpuAndGPU)
        #expect(Self.path(hayai.repaintModel) == "/models/inp-lama-manga/LaMa-fp16.mlmodelc/")
        for detector in TextDetectorChoice.allCases {
            let resolved = PageTranslationSetup.resolve(
                modelSet: PageTranslationModelSet(detector: detector), repaint: .off, files: Self.files(Self.all)
            )
            #expect(resolved.pipeline?.detector.pathExtension == "mlmodelc")
            #expect(resolved.repaint == .off && resolved.repaintModel == nil)
        }
    }

    @Test func aSetWithAModelMissingHasNoPipelineAndStillNamesItsCache() {
        for missing in [ModelArtifactID.highRes, .cpt2, .jmtFast1] {
            let setup = PageTranslationSetup.resolve(
                modelSet: .default, repaint: .hayaiNano, files: Self.files(Self.all.subtracting([missing]))
            )
            #expect(setup.pipeline == nil)
            #expect(setup.modelSet == .default && setup.artifacts == [.hayaiNano])
        }
    }

    @Test func aRepaintModelThatIsNotInstalledMeansPagesAreFilled() {
        let setup = PageTranslationSetup.resolve(
            modelSet: .default, repaint: .hayaiNano, files: Self.files(Self.all.subtracting([.hayaiNano]))
        )
        // The patch files say what they were drawn with, not what was chosen.
        #expect(setup.repaint == .off && setup.repaintModel == nil)
        #expect(setup.variant.folderName.hasSuffix(".fill.r\(PageRenderer.renderVersion)"))
        #expect(setup.pipeline != nil && setup.artifacts == [.highRes, .cpt2, .jmtFast1])
    }

    /// The names the code reads are the catalog's: a renamed package would show here, not
    /// on the phone.
    @Test func theFilesTheCodeNamesAreInTheCatalog() throws {
        let catalog = ModelCatalog.generated
        let cpt = try #require(catalog.artifact(.cpt2)), nar = try #require(catalog.artifact(.narSmall))
        #expect(Set(cpt.packages) == [PageTranslationSetup.cptEncoderPackage, PageTranslationSetup.cptDecoderPackage])
        #expect(cpt.files.contains { $0.path == PageTranslationSetup.cptVocabulary })
        #expect(nar.packages == [PageTranslationSetup.narPackage])
        #expect(nar.files.contains { $0.path == PageTranslationSetup.narVocabulary })
        for id in [ModelArtifactID.highRes, .yolo26s, .v4s, .rtmdet2, .hayaiNano, .bigLama] {
            #expect(catalog.artifact(id)?.packages.count == 1, "\(id) is one package")
        }
        // The translator's own layout, compiled in place.
        let jmt = try #require(catalog.artifact(.jmtFast1))
        let files = JMTFiles(root: Self.root)
        for (compiled, package) in [(files.encoder, "coreml/encoder_static_fp16.mlpackage"), (files.decoder, "coreml/decoder_fp16.mlpackage")] {
            #expect(jmt.packages.contains(package))
            #expect(compiled.path == Self.root.appending(path: ModelStoreLayout.compiledPath(ofPackage: package)).path)
        }
        for file in [files.config, files.host, files.tokenizer] {
            let relative = String(file.path.dropFirst(Self.root.path.count + 1))
            #expect(jmt.files.contains { $0.path == relative }, "\(relative)")
        }
    }
}

@Suite struct PageTranslationClientTests {
    @Test func aPlaceholderSessionEndsAtOnce() async {
        let session = PageTranslationSession.ended
        session.setWindow(.empty)
        session.retry(1)
        session.close()
        var events = 0
        for await _ in session.events { events += 1 }
        #expect(events == 0)
    }

    @Test func aTestThatDoesNotInstallAClientIsToldSo() {
        withKnownIssue {
            @Dependency(\.pageTranslation) var pageTranslation
            _ = pageTranslation.openSession("1")
        }
    }
}
