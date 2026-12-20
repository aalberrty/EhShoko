// Every figure measured for the choices, in the order a selection screen shows them. An opt-in
// test compares them row for row with the research's table of measured figures. A new
// measurement replaces its `.notMeasured` row here. A new choice or a new kind of figure is
// added here and in the tests, which then ask for it for every choice of the same kind.
//
// The accuracy figures are counted on the 17 test pages that exist (page p2 is lost): the
// research's records of each page, tallied again without it, and the pairs scored by the
// opt-in tier (`PipelinePrivateTests`) through the app's own rules, with the switch for sound
// effects off and on.
extension PageTranslationMeasurements {
    static let table: [Row] = [
        row(.detector(.highRes), .balloonTextFound, .tally(74, of: 77), .pagesPhone),
        row(.detector(.highRes), .notesFound, .tally(44, of: 55), .pagesPhone),
        row(.detector(.highRes), .timePerPage, .seconds(0.392), .phone),
        row(.detector(.highRes), .memory, .megabytes(80), .phone),
        row(.detector(.highRes), .firstLoad, .seconds(8.7), .phone),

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
        row(.reader(.cpt2), .graphicsMemory, .notMeasured, .phone),
        row(.reader(.cpt2), .firstLoad, .seconds(6.7), .phone),

        row(.reader(.narSmall), .linesReadExactly, .tally(110, of: 130), .pagesMac),
        row(.reader(.narSmall), .timePerBlock, .seconds(0.0105), .phone),
        row(.reader(.narSmall), .memory, .notMeasured, .phone),
        row(.reader(.narSmall), .graphicsMemory, .notMeasured, .phone),
        row(.reader(.narSmall), .firstLoad, .seconds(5.8), .phone),

        row(.reader(.hayai), .linesReadExactly, .tally(126, of: 130), .pagesMac),
        row(.reader(.hayai), .timePerBlock, .seconds(0.303), .phone),
        row(.reader(.hayai), .memory, .megabytes(177), .phone),
        row(.reader(.hayai), .graphicsMemory, .megabytes(1288), .phone),
        row(.reader(.hayai), .firstLoad, .seconds(11.0), .phone),

        row(.translator(.jmtFast1), .linesFullyRight, .tally(69, of: 88), .pagesMac),
        row(.translator(.jmtFast1), .linesWithSeriousError, .tally(11, of: 88), .pagesMac),
        row(.translator(.jmtFast1), .timePerPage, .seconds(0.30), .phone),
        row(.translator(.jmtFast1), .memory, .megabytes(99), .phone),
        row(.translator(.jmtFast1), .graphicsMemory, .megabytes(0), .phone),
        row(.translator(.jmtFast1), .firstLoad, .seconds(27.8), .phone),
        row(.translator(.jmtFast1), .heat, .coolFor(pages: 40), .phone),

        row(.repaint(.off), .timePerPage, .notMeasured, .phone),

        row(.repaint(.hayaiNano), .pictureMatches, .tally(10, of: 10), .phone),
        row(.repaint(.hayaiNano), .timePerTile, .seconds(0.055), .phone),
        row(.repaint(.hayaiNano), .memory, .megabytes(178), .phone),
        row(.repaint(.hayaiNano), .firstLoad, .seconds(0.25), .phone),

        row(.repaint(.lamaManga), .pictureMatches, .tally(10, of: 10), .phone),
        row(.repaint(.lamaManga), .timePerTile, .seconds(0.494), .phone),
        row(.repaint(.lamaManga), .memory, .megabytes(406), .phone),
        row(.repaint(.lamaManga), .firstLoad, .seconds(1.6), .phone),

        row(.repaint(.bigLama), .pictureMatches, .tally(10, of: 10), .phone),
        row(.repaint(.bigLama), .timePerTile, .seconds(0.624), .phone),
        row(.repaint(.bigLama), .memory, .megabytes(731), .phone),
        row(.repaint(.bigLama), .firstLoad, .seconds(1.6), .phone),

        row(.pair(.highRes, .cpt2), .linesReadExactly, .tally(88, of: 130), .pagesMac),
        row(.pair(.highRes, .cpt2), .linesReadExactlyWithSoundEffects, .tally(103, of: 130), .pagesMac),
        row(.pair(.highRes, .narSmall), .linesReadExactly, .tally(80, of: 130), .pagesMac),
        row(.pair(.highRes, .narSmall), .linesReadExactlyWithSoundEffects, .tally(93, of: 130), .pagesMac),
        row(.pair(.highRes, .hayai), .linesReadExactly, .tally(88, of: 130), .pagesMac),
        row(.pair(.highRes, .hayai), .linesReadExactlyWithSoundEffects, .tally(105, of: 130), .pagesMac),
        row(.pair(.yolo26s, .cpt2), .linesReadExactly, .tally(88, of: 130), .pagesMac),
        row(.pair(.yolo26s, .cpt2), .linesReadExactlyWithSoundEffects, .tally(96, of: 130), .pagesMac),
        row(.pair(.yolo26s, .narSmall), .linesReadExactly, .tally(83, of: 130), .pagesMac),
        row(.pair(.yolo26s, .narSmall), .linesReadExactlyWithSoundEffects, .tally(91, of: 130), .pagesMac),
        row(.pair(.yolo26s, .hayai), .linesReadExactly, .tally(89, of: 130), .pagesMac),
        row(.pair(.yolo26s, .hayai), .linesReadExactlyWithSoundEffects, .tally(97, of: 130), .pagesMac),
        row(.pair(.rtmdet2, .cpt2), .linesReadExactly, .tally(59, of: 130), .pagesMac),
        row(.pair(.rtmdet2, .cpt2), .linesReadExactlyWithSoundEffects, .tally(77, of: 130), .pagesMac),
        row(.pair(.rtmdet2, .narSmall), .linesReadExactly, .tally(57, of: 130), .pagesMac),
        row(.pair(.rtmdet2, .narSmall), .linesReadExactlyWithSoundEffects, .tally(71, of: 130), .pagesMac),
        row(.pair(.rtmdet2, .hayai), .linesReadExactly, .tally(61, of: 130), .pagesMac),
        row(.pair(.rtmdet2, .hayai), .linesReadExactlyWithSoundEffects, .tally(80, of: 130), .pagesMac),
        row(.pair(.v4s, .cpt2), .linesReadExactly, .tally(93, of: 130), .pagesMac),
        row(.pair(.v4s, .cpt2), .linesReadExactlyWithSoundEffects, .tally(93, of: 130), .pagesMac),
        row(.pair(.v4s, .narSmall), .linesReadExactly, .tally(86, of: 130), .pagesMac),
        row(.pair(.v4s, .narSmall), .linesReadExactlyWithSoundEffects, .tally(86, of: 130), .pagesMac),
        row(.pair(.v4s, .hayai), .linesReadExactly, .tally(94, of: 130), .pagesMac),
        row(.pair(.v4s, .hayai), .linesReadExactlyWithSoundEffects, .tally(94, of: 130), .pagesMac),

        // The device check's page, each stage with each choice, warm, on the phone: the time
        // the check holds a device to (three times the set's sum). The median of the harness's
        // timed runs: six for v4s, cpt2 and jmt-fast-1, three each for drawing with lama-manga
        // and with repaint off, and three each for HighRes, Hayai Nano and Hayai OCR (on the
        // graphics chip) in MT39's app sitting. A set with a stage not measured is not judged
        // for speed.
        row(.checkPage(.detector(.highRes)), .timePerPage, .seconds(0.390), .phone),
        row(.checkPage(.detector(.yolo26s)), .timePerPage, .notMeasured, .phone),
        row(.checkPage(.detector(.v4s)), .timePerPage, .seconds(0.042), .phone),
        row(.checkPage(.detector(.rtmdet2)), .timePerPage, .notMeasured, .phone),
        row(.checkPage(.reader(.cpt2)), .timePerPage, .seconds(0.157), .phone),
        row(.checkPage(.reader(.narSmall)), .timePerPage, .notMeasured, .phone),
        row(.checkPage(.reader(.hayai)), .timePerPage, .seconds(1.886), .phone),
        row(.checkPage(.translator(.jmtFast1)), .timePerPage, .seconds(0.148), .phone),
        row(.checkPage(.drawing(.off)), .timePerPage, .seconds(0.051), .phone),
        row(.checkPage(.drawing(.hayaiNano)), .timePerPage, .seconds(0.102), .phone),
        row(.checkPage(.drawing(.lamaManga)), .timePerPage, .seconds(0.558), .phone),
        row(.checkPage(.drawing(.bigLama)), .timePerPage, .notMeasured, .phone),

        // The iPad Pro 12.9-inch of 2018 (A12X), the default set of the time (the 2XL and
        // lama_large_512px) over 14 test pages: a page on average, and the memory above
        // reading without translation. Why the A12 generation is turned down before any
        // download.
        row(.device(.a12x), .timePerPage, .seconds(20.7), .ipadA12X),
        row(.device(.a12x), .memory, .megabytes(1325), .ipadA12X),
    ]

    private static func row(
        _ subject: Subject, _ kind: MeasuredFigure.Kind, _ value: MeasuredFigure.Value,
        _ basis: MeasuredFigure.Basis
    ) -> Row {
        Row(subject: subject, figure: MeasuredFigure(kind: kind, value: value, basis: basis))
    }
}
