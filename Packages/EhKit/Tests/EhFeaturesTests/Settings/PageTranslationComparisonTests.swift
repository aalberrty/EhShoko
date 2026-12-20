import EhCore
@testable import EhFeatures
@testable import EhModels
import Testing

/// What a selection card compares: the job's three figures, each a row of the table, ranked
/// only among figures measured on the same thing.
@Suite struct PageTranslationComparisonTests {
    /// The cards of a kind over the app's own catalog, so every choice is listed.
    private func cards(_ role: ModelRole) -> [PageTranslationChoiceCard] {
        let harness = TranslationStoreHarness()
        harness.catalog = .generated
        return harness.makeModel().cards(for: role)
    }

    private func figure(
        _ kind: PageTranslationCardFigure.Kind, of choice: PageTranslationChoice, in cards: [PageTranslationChoiceCard]
    ) throws -> PageTranslationCardFigure {
        let card = try #require(cards.first { $0.choice == choice })
        return try #require(card.figures.first { $0.kind == kind })
    }

    // MARK: The figures are the table's

    @Test func everyCardShowsItsJobsThreeFiguresInOneOrder() {
        let expected: [ModelRole: [PageTranslationCardFigure.Kind]] = [
            .detector: [.balloonTextFound, .timePerPage, .memory],
            .reader: [.linesReadExactly, .timePerBlock, .memory],
            .translator: [.linesFullyRight, .timePerPage, .memory],
            .repaint: [.pictureMatches, .timePerTile, .memory]
        ]
        for role in ModelRole.allCases {
            let cards = cards(role)
            #expect(cards.map(\.choice) == PageTranslationChoice.all(for: role))
            for card in cards where card.choice != .repaint(.off) {
                #expect(card.figures.map(\.kind) == expected[role], "\(card.choice)")
            }
        }
        // Repaint off has no row for any of the three, and shows none.
        #expect(cards(.repaint).first { $0.choice == .repaint(.off) }?.figures == [])
    }

    @Test func everyFigureOnACardEqualsItsRowOfTheTable() throws {
        for role in ModelRole.allCases {
            for card in cards(role) {
                for shown in card.figures {
                    let kind = try #require(MeasuredFigure.Kind(rawValue: shown.kind.rawValue))
                    let row = try #require(card.choice.figures.first { $0.kind == kind }, "\(card.choice) \(kind)")
                    let value: MeasuredFigure.Value = switch shown.value {
                    case .tally(let count, let total): .tally(count, of: total)
                    case .seconds(let seconds): .seconds(seconds)
                    case .megabytes(let megabytes): .megabytes(megabytes)
                    case .notMeasured: .notMeasured
                    }
                    #expect(row.value == value, "\(card.choice) \(kind)")
                    #expect(shown.isFromMac == (row.basis == .pagesMac || row.basis == .mac), "\(card.choice) \(kind)")
                }
            }
        }
    }

    /// Every kind a card can show is a kind of the table, and every kind a job compares can
    /// be shown.
    @Test func theKindsACardShowsAreTheTables() {
        for kind in PageTranslationCardFigure.Kind.allCases {
            #expect(MeasuredFigure.Kind(rawValue: kind.rawValue) != nil, "\(kind)")
        }
        for role in ModelRole.allCases {
            let kinds = PageTranslationComparison.kinds(for: role)
            #expect(kinds.count == 3)
            for kind in kinds {
                #expect(PageTranslationCardFigure.Kind(rawValue: kind.rawValue) != nil, "\(kind)")
            }
        }
    }

    // MARK: Which is best

    /// On the real table: the best of each figure is the choice with the largest count or
    /// the smallest time or memory, among those measured on the same thing.
    @Test func theBestOfEachFigureIsTheTablesBest() throws {
        for role in ModelRole.allCases {
            let cards = cards(role)
            for kind in PageTranslationComparison.kinds(for: role) {
                let rows = cards.compactMap { card in
                    card.choice.figures.first { $0.kind == kind }.map { (card.choice, $0) }
                }
                for basis in MeasuredFigure.Basis.allCases {
                    let measured = rows.filter { $0.1.basis == basis }.compactMap { row in
                        row.1.value.magnitude.map { (row.0, $0) }
                    }
                    guard measured.count > 1, Set(measured.map(\.1)).count > 1 else { continue }
                    let best = kind.isBetterWhenLower ? measured.map(\.1).min() : measured.map(\.1).max()
                    let shownKind = try #require(PageTranslationCardFigure.Kind(rawValue: kind.rawValue))
                    for (choice, magnitude) in measured {
                        let standing = try #require(try figure(shownKind, of: choice, in: cards).standing)
                        #expect(standing.isBest == (magnitude == best), "\(choice) \(kind)")
                        #expect(standing.count == measured.count, "\(choice) \(kind)")
                        #expect((1...measured.count).contains(standing.rank))
                        #expect((0...1).contains(standing.fraction))
                    }
                }
            }
        }
    }

    /// RTMDet2's counts were run on a Mac, the other detectors' come from the phone's own
    /// output: they do not stand in one comparison.
    @Test func aCountRunOnAMacIsNotComparedWithThePhones() throws {
        let cards = cards(.detector)
        let rtmdet = try figure(.balloonTextFound, of: .detector(.rtmdet2), in: cards)
        #expect(rtmdet.isFromMac)
        #expect(rtmdet.value != .notMeasured)
        #expect(rtmdet.standing == nil)
        for choice in [TextDetectorChoice.highRes, .yolo26s, .v4s] {
            let found = try figure(.balloonTextFound, of: .detector(choice), in: cards)
            #expect(!found.isFromMac)
            #expect(found.standing?.count == 3)
        }
        // Its time and memory are the phone's, like the others'.
        #expect(try figure(.timePerPage, of: .detector(.rtmdet2), in: cards).standing?.count == 4)
    }

    @Test func aFigureThatWasNotMeasuredIsShownAndNotRanked() throws {
        let cards = cards(.reader)
        let narSmall = try figure(.memory, of: .reader(.narSmall), in: cards)
        #expect(narSmall.value == .notMeasured)
        #expect(narSmall.standing == nil)
        // The two that were measured are compared with each other.
        #expect(try figure(.memory, of: .reader(.cpt2), in: cards).standing?.count == 2)
        #expect(try figure(.memory, of: .reader(.hayai), in: cards).standing?.count == 2)
    }

    @Test func aJobWithOneChoiceComparesNothing() {
        let cards = cards(.translator)
        #expect(cards.count == 1)
        #expect(cards[0].figures.count == 3)
        #expect(cards[0].figures.allSatisfy { $0.standing == nil })
    }

    @Test func aFigureEveryChoiceHasAlikeHasNoBest() throws {
        let cards = cards(.repaint)
        for choice in [RepaintChoice.hayaiNano, .lamaManga, .bigLama] {
            let standing = try #require(try figure(.pictureMatches, of: .repaint(choice), in: cards).standing)
            #expect(standing.isLevel && !standing.isBest && standing.rank == 1 && standing.count == 3)
            #expect(standing.fraction == 1)
        }
    }

    // MARK: The rule, on made-up figures

    @Test func aCountsBarIsItsShareAndMoreIsBetter() throws {
        let figure = MeasuredFigure(kind: .linesReadExactly, value: .tally(60, of: 80), basis: .pagesMac)
        let standing = try #require(PageTranslationComparison.standing(of: figure, among: [0.75, 0.5, 0.9]))
        #expect(standing == .init(fraction: 0.75, rank: 2, count: 3, isBest: false))
        let best = MeasuredFigure(kind: .linesReadExactly, value: .tally(72, of: 80), basis: .pagesMac)
        #expect(PageTranslationComparison.standing(of: best, among: [0.75, 0.5, 0.9])?.isBest == true)
    }

    @Test func aTimesBarIsItsShareOfTheLongestAndLessIsBetter() throws {
        let figure = MeasuredFigure(kind: .timePerPage, value: .seconds(0.1), basis: .phone)
        let standing = try #require(PageTranslationComparison.standing(of: figure, among: [0.1, 0.4, 0.2]))
        #expect(standing == .init(fraction: 0.25, rank: 1, count: 3, isBest: true))
        let slowest = MeasuredFigure(kind: .timePerPage, value: .seconds(0.4), basis: .phone)
        #expect(PageTranslationComparison.standing(of: slowest, among: [0.1, 0.4, 0.2])
            == .init(fraction: 1, rank: 3, count: 3, isBest: false))
        let memory = MeasuredFigure(kind: .memory, value: .megabytes(50), basis: .phone)
        #expect(PageTranslationComparison.standing(of: memory, among: [50, 200])
            == .init(fraction: 0.25, rank: 1, count: 2, isBest: true))
    }

    @Test func choicesWithTheSameValueShareARank() throws {
        let figure = MeasuredFigure(kind: .timePerTile, value: .seconds(2), basis: .phone)
        // Two share the best, a third is behind both.
        let tied = try #require(PageTranslationComparison.standing(of: figure, among: [2, 2, 3]))
        #expect(tied.rank == 1 && tied.isBest && !tied.isLevel)
        let behind = MeasuredFigure(kind: .timePerTile, value: .seconds(3), basis: .phone)
        #expect(PageTranslationComparison.standing(of: behind, among: [2, 2, 3])?.rank == 3)
        // All alike: nothing to rank, and no best.
        let level = try #require(PageTranslationComparison.standing(of: figure, among: [2, 2, 2]))
        #expect(level.isLevel && !level.isBest)
    }

    @Test func oneValueAloneOrNoValueIsNotCompared() {
        let alone = MeasuredFigure(kind: .memory, value: .megabytes(10), basis: .phone)
        #expect(PageTranslationComparison.standing(of: alone, among: [10]) == nil)
        let missing = MeasuredFigure(kind: .memory, value: .notMeasured, basis: .phone)
        #expect(PageTranslationComparison.standing(of: missing, among: [10, 20]) == nil)
    }

    /// Less is better of errors, time and memory, more of everything else: said for every
    /// kind of the table, so a new kind has to say which.
    @Test func everyKindSaysWhetherLessIsBetter() {
        let lower: Set<MeasuredFigure.Kind> = [
            .linesWithSeriousError, .timePerPage, .timePerBlock, .timePerTile, .memory, .graphicsMemory, .firstLoad
        ]
        for kind in MeasuredFigure.Kind.allCases {
            #expect(kind.isBetterWhenLower == lower.contains(kind), "\(kind)")
        }
    }

    // MARK: The graphics chip

    /// Hayai OCR is the one reader on the graphics chip. Every repaint model runs there, so
    /// none is marked: the mark is for a difference.
    @Test func theGraphicsChipIsMarkedOnlyWhereTheChoicesOfAJobDiffer() {
        #expect(cards(.reader).filter(\.runsOnGraphicsChip).map(\.choice) == [.reader(.hayai)])
        #expect(cards(.repaint).filter(\.runsOnGraphicsChip).isEmpty)
        #expect(cards(.detector).filter(\.runsOnGraphicsChip).isEmpty)
        #expect(cards(.translator).filter(\.runsOnGraphicsChip).isEmpty)
    }
}
