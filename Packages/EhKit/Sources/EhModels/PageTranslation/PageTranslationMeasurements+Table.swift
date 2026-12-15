// Every figure measured for the choices, in the order a selection screen shows them. The
// research's table of measured figures is the authority; an opt-in test compares the two row
// for row. A new measurement replaces its `.notMeasured` row here. A new choice or a new kind
// of figure is added here and in the tests, which then ask for it for every choice of the
// same kind.
//
// The accuracy figures are counted on the 17 test pages that exist (page p2 is lost): the
// research's records of each page, tallied again without it, and the pairs scored by the
// opt-in tier (`PipelinePrivateTests`) through the app's own rules, with the switch for sound
// effects off and on.
extension PageTranslationMeasurements {
    static let table: [Row] = [
        row(.detector(.k2xl), .balloonTextFound, .tally(73, of: 77), .pagesPhone),
        row(.detector(.k2xl), .notesFound, .tally(45, of: 55), .pagesPhone),
        row(.detector(.k2xl), .timePerPage, .seconds(0.343), .phone),
        row(.detector(.k2xl), .memory, .megabytes(59), .phone),
        row(.detector(.k2xl), .firstLoad, .seconds(9.4), .phone),

        row(.detector(.yolo26s), .balloonTextFound, .tally(71, of: 77), .pagesPhone),
        row(.detector(.yolo26s), .notesFound, .tally(39, of: 55), .pagesPhone),
        row(.detector(.yolo26s), .timePerPage, .seconds(0.027), .phone),
        row(.detector(.yolo26s), .memory, .megabytes(183), .phone),
        row(.detector(.yolo26s), .firstLoad, .seconds(1.65), .phone),

        row(.detector(.v4s), .balloonTextFound, .tally(70, of: 77), .pagesPhone),
        row(.detector(.v4s), .notesFound, .tally(36, of: 55), .pagesPhone),
        row(.detector(.v4s), .timePerPage, .seconds(0.041), .phone),
        row(.detector(.v4s), .memory, .megabytes(42), .phone),
        row(.detector(.v4s), .firstLoad, .seconds(4.3), .phone),

        row(.detector(.rtmdet2), .balloonTextFound, .tally(66, of: 77), .pagesMac),
        row(.detector(.rtmdet2), .notesFound, .tally(33, of: 55), .pagesMac),
        row(.detector(.rtmdet2), .timePerPage, .seconds(0.024), .phone),
        row(.detector(.rtmdet2), .memory, .megabytes(70), .phone),
        row(.detector(.rtmdet2), .firstLoad, .seconds(0.9), .phone),

        row(.reader(.cpt2), .linesReadExactly, .tally(125, of: 130), .pagesMac),
        row(.reader(.cpt2), .timePerBlock, .seconds(0.0179), .phone),
        row(.reader(.cpt2), .memory, .megabytes(35), .phone),
        row(.reader(.cpt2), .firstLoad, .seconds(6.7), .phone),

        row(.reader(.narSmall), .linesReadExactly, .tally(110, of: 130), .pagesMac),
        row(.reader(.narSmall), .timePerBlock, .seconds(0.0105), .phone),
        row(.reader(.narSmall), .memory, .notMeasured, .phone),
        row(.reader(.narSmall), .firstLoad, .seconds(5.8), .phone),

        row(.translator(.jmtFast1), .linesFullyRight, .tally(69, of: 88), .pagesMac),
        row(.translator(.jmtFast1), .linesWithSeriousError, .tally(11, of: 88), .pagesMac),
        row(.translator(.jmtFast1), .timePerPage, .seconds(0.30), .phone),
        row(.translator(.jmtFast1), .memory, .megabytes(99), .phone),
        row(.translator(.jmtFast1), .graphicsMemory, .megabytes(0), .phone),
        row(.translator(.jmtFast1), .firstLoad, .seconds(27.8), .phone),
        row(.translator(.jmtFast1), .heat, .coolFor(pages: 40), .phone),

        row(.translator(.galTransl4B), .linesFullyRight, .tally(66, of: 88), .pagesMac),
        row(.translator(.galTransl4B), .linesWithSeriousError, .tally(10, of: 88), .pagesMac),
        row(.translator(.galTransl4B), .timePerPage, .seconds(15.0), .phone),
        row(.translator(.galTransl4B), .memory, .megabytes(253), .phone),
        row(.translator(.galTransl4B), .graphicsMemory, .megabytes(2839), .phone),
        row(.translator(.galTransl4B), .firstLoad, .seconds(4.7), .phone),
        row(.translator(.galTransl4B), .heat, .hotFrom(page: 5), .phone),

        // Sakura's and Hy-MT2's figures were measured in the app's own pipeline on the phone,
        // the repaint model on and the image cache full. GalTransl's and Qwen3.5's are each
        // model alone: in the pipeline they starved the other models and are not offered.
        row(.translator(.sakura1_5B), .linesFullyRight, .tally(61, of: 88), .pagesMac),
        row(.translator(.sakura1_5B), .linesWithSeriousError, .tally(14, of: 88), .pagesMac),
        row(.translator(.sakura1_5B), .timePerPage, .seconds(4.7), .phone),
        row(.translator(.sakura1_5B), .memory, .megabytes(116), .phone),
        row(.translator(.sakura1_5B), .graphicsMemory, .megabytes(1380), .phone),
        row(.translator(.sakura1_5B), .firstLoad, .seconds(12.2), .phone),
        row(.translator(.sakura1_5B), .heat, .coolFor(pages: 34), .phone),

        row(.translator(.hyMT2), .linesFullyRight, .tally(48, of: 88), .pagesMac, .largerFile),
        row(.translator(.hyMT2), .linesWithSeriousError, .tally(25, of: 88), .pagesMac, .largerFile),
        row(.translator(.hyMT2), .timePerPage, .seconds(3.3), .phone),
        row(.translator(.hyMT2), .memory, .megabytes(145), .phone),
        row(.translator(.hyMT2), .graphicsMemory, .megabytes(1393), .phone),
        row(.translator(.hyMT2), .firstLoad, .seconds(0.3), .phone),
        row(.translator(.hyMT2), .heat, .hotFrom(page: 20), .phone),

        row(.translator(.qwen35_4B), .linesFullyRight, .tally(42, of: 88), .pagesMac),
        row(.translator(.qwen35_4B), .linesWithSeriousError, .tally(32, of: 88), .pagesMac),
        row(.translator(.qwen35_4B), .timePerPage, .seconds(14.3), .phone),
        row(.translator(.qwen35_4B), .memory, .megabytes(216), .phone),
        row(.translator(.qwen35_4B), .graphicsMemory, .megabytes(2942), .phone),
        row(.translator(.qwen35_4B), .firstLoad, .seconds(2.5), .phone),
        row(.translator(.qwen35_4B), .heat, .hotFrom(page: 4), .phone),

        row(.repaint(.off), .timePerPage, .notMeasured, .phone),

        row(.repaint(.lamaManga), .pictureMatches, .tally(10, of: 10), .phone),
        row(.repaint(.lamaManga), .timePerTile, .seconds(0.494), .phone),
        row(.repaint(.lamaManga), .memory, .megabytes(406), .phone),
        row(.repaint(.lamaManga), .firstLoad, .seconds(1.6), .phone),

        row(.repaint(.bigLama), .pictureMatches, .tally(10, of: 10), .phone),
        row(.repaint(.bigLama), .timePerTile, .seconds(0.624), .phone),
        row(.repaint(.bigLama), .memory, .megabytes(731), .phone),
        row(.repaint(.bigLama), .firstLoad, .seconds(1.6), .phone),

        row(.pair(.k2xl, .cpt2), .linesReadExactly, .tally(83, of: 130), .pagesMac),
        row(.pair(.k2xl, .cpt2), .linesReadExactlyWithSoundEffects, .tally(97, of: 130), .pagesMac),
        row(.pair(.k2xl, .narSmall), .linesReadExactly, .tally(78, of: 130), .pagesMac),
        row(.pair(.k2xl, .narSmall), .linesReadExactlyWithSoundEffects, .tally(91, of: 130), .pagesMac),
        row(.pair(.yolo26s, .cpt2), .linesReadExactly, .tally(88, of: 130), .pagesMac),
        row(.pair(.yolo26s, .cpt2), .linesReadExactlyWithSoundEffects, .tally(96, of: 130), .pagesMac),
        row(.pair(.yolo26s, .narSmall), .linesReadExactly, .tally(83, of: 130), .pagesMac),
        row(.pair(.yolo26s, .narSmall), .linesReadExactlyWithSoundEffects, .tally(91, of: 130), .pagesMac),
        row(.pair(.rtmdet2, .cpt2), .linesReadExactly, .tally(59, of: 130), .pagesMac),
        row(.pair(.rtmdet2, .cpt2), .linesReadExactlyWithSoundEffects, .tally(77, of: 130), .pagesMac),
        row(.pair(.rtmdet2, .narSmall), .linesReadExactly, .tally(57, of: 130), .pagesMac),
        row(.pair(.rtmdet2, .narSmall), .linesReadExactlyWithSoundEffects, .tally(71, of: 130), .pagesMac),
        row(.pair(.v4s, .cpt2), .linesReadExactly, .tally(93, of: 130), .pagesMac),
        row(.pair(.v4s, .cpt2), .linesReadExactlyWithSoundEffects, .tally(93, of: 130), .pagesMac),
        row(.pair(.v4s, .narSmall), .linesReadExactly, .tally(86, of: 130), .pagesMac),
        row(.pair(.v4s, .narSmall), .linesReadExactlyWithSoundEffects, .tally(86, of: 130), .pagesMac),

        // The device check's page, each stage with each choice, warm, on the phone: the time
        // the check holds a device to (three times the set's sum). MT36's phone sitting 1
        // (2026-12-07), the median of the harness's timed runs: six for v4s, cpt2 and
        // jmt-fast-1, three each for drawing with lama-manga and with repaint off. k2xl is one
        // run, the app's own check. A set with a stage not measured is not judged for speed.
        row(.checkPage(.detector(.k2xl)), .timePerPage, .seconds(0.40), .phone),
        row(.checkPage(.detector(.yolo26s)), .timePerPage, .notMeasured, .phone),
        row(.checkPage(.detector(.v4s)), .timePerPage, .seconds(0.042), .phone),
        row(.checkPage(.detector(.rtmdet2)), .timePerPage, .notMeasured, .phone),
        row(.checkPage(.reader(.cpt2)), .timePerPage, .seconds(0.157), .phone),
        row(.checkPage(.reader(.narSmall)), .timePerPage, .notMeasured, .phone),
        row(.checkPage(.translator(.jmtFast1)), .timePerPage, .seconds(0.148), .phone),
        row(.checkPage(.translator(.galTransl4B)), .timePerPage, .notMeasured, .phone),
        row(.checkPage(.translator(.sakura1_5B)), .timePerPage, .notMeasured, .phone),
        row(.checkPage(.translator(.hyMT2)), .timePerPage, .notMeasured, .phone),
        row(.checkPage(.translator(.qwen35_4B)), .timePerPage, .notMeasured, .phone),
        row(.checkPage(.drawing(.off)), .timePerPage, .seconds(0.051), .phone),
        row(.checkPage(.drawing(.lamaManga)), .timePerPage, .seconds(0.558), .phone),
        row(.checkPage(.drawing(.bigLama)), .timePerPage, .notMeasured, .phone),

        // The iPad Pro 12.9-inch of 2018 (A12X), the default set over 14 test pages (MT20): a
        // page on average, and the memory above reading without translation. Why the A12
        // generation is turned down before any download.
        row(.device(.a12x), .timePerPage, .seconds(20.7), .ipadA12X),
        row(.device(.a12x), .memory, .megabytes(1325), .ipadA12X),
    ]

    private static func row(
        _ subject: Subject, _ kind: MeasuredFigure.Kind, _ value: MeasuredFigure.Value,
        _ basis: MeasuredFigure.Basis, _ note: MeasuredFigure.Note? = nil
    ) -> Row {
        Row(subject: subject, figure: MeasuredFigure(kind: kind, value: value, basis: basis, note: note))
    }
}
