import EhCore
import EhModels

/// One figure on a selection card: a row of the table of measured figures, and where it
/// stands among the same figure of the job's other choices.
nonisolated public struct PageTranslationCardFigure: Equatable, Sendable, Identifiable {
    /// The figures a card can show, named as the table names them.
    public enum Kind: String, Sendable, CaseIterable {
        case balloonTextFound, linesReadExactly, linesFullyRight, pictureMatches
        case timePerPage, timePerBlock, timePerTile
        case memory
    }

    public enum Value: Equatable, Sendable {
        /// `count` of `total`.
        case tally(Int, of: Int)
        case seconds(Double)
        case megabytes(Int)
        /// Never measured: shown as such, never left out and never guessed.
        case notMeasured
    }

    /// Where a figure stands among the choices of the job that were measured for it on the
    /// same thing.
    public struct Standing: Equatable, Sendable {
        /// The length of its bar, from 0 to 1: a tally's share of its total; a time or a
        /// memory as a share of the largest among the choices.
        public var fraction: Double
        /// 1 for the best. Choices with the same value share a rank.
        public var rank: Int
        /// How many choices were measured for it on the same thing, this one included.
        public var count: Int
        /// The best of choices that differ. Where every choice has the same value none is.
        public var isBest: Bool

        /// Every choice has the same value: there is nothing to rank.
        public var isLevel: Bool { rank == 1 && !isBest }
    }

    public var kind: Kind
    public var value: Value
    /// Run on a Mac rather than on the phone. Such a figure is compared with other Mac
    /// figures only.
    public var isFromMac: Bool
    /// `nil` for a figure that is not compared: not measured, or the only one measured on
    /// what it was measured on.
    public var standing: Standing?

    public var id: Kind { kind }

    /// `nil` for a figure a card does not show.
    init?(_ figure: MeasuredFigure, standing: Standing?) {
        guard let kind = Kind(rawValue: figure.kind.rawValue) else { return nil }
        switch figure.value {
        case .tally(let count, let total): value = .tally(count, of: total)
        case .seconds(let seconds): value = .seconds(seconds)
        case .megabytes(let megabytes): value = .megabytes(megabytes)
        case .notMeasured: value = .notMeasured
        case .coolFor: return nil
        }
        self.kind = kind
        self.standing = standing
        isFromMac = figure.basis == .pagesMac || figure.basis == .mac
    }
}

/// What the cards of a selection screen compare, and how. The figures are the table's
/// (`PageTranslationMeasurements`); nothing here measures or estimates.
nonisolated enum PageTranslationComparison {
    /// The three figures that matter for a job, in the order every card shows them: what
    /// the model gets right, how long it takes, and the memory it takes.
    static func kinds(for role: ModelRole) -> [MeasuredFigure.Kind] {
        switch role {
        case .detector: [.balloonTextFound, .timePerPage, .memory]
        case .reader: [.linesReadExactly, .timePerBlock, .memory]
        case .translator: [.linesFullyRight, .timePerPage, .memory]
        case .repaint: [.pictureMatches, .timePerTile, .memory]
        }
    }

    /// Precomputed comparison figures for every role's full choice list so download progress
    /// ticks never recompute static benchmark rankings at 8–30 Hz.
    private static let allRoleFigures: [ModelRole: [PageTranslationChoice: [PageTranslationCardFigure]]] =
        Dictionary(uniqueKeysWithValues: ModelRole.allCases.map { role in
            (role, computeFigures(of: PageTranslationChoice.all(for: role), role: role))
        })

    /// The figures of each card of one job. A figure is compared with the same figure of
    /// the other choices only where both were measured on the same thing: a count from the
    /// phone's output never stands beside one run on a Mac. A choice without a row for a
    /// figure (repaint off) shows none.
    static func figures(
        of choices: [PageTranslationChoice], role: ModelRole
    ) -> [PageTranslationChoice: [PageTranslationCardFigure]] {
        if choices == PageTranslationChoice.all(for: role), let cached = allRoleFigures[role] {
            return cached
        }
        return computeFigures(of: choices, role: role)
    }

    private static func computeFigures(
        of choices: [PageTranslationChoice], role: ModelRole
    ) -> [PageTranslationChoice: [PageTranslationCardFigure]] {
        let kinds = kinds(for: role)
        let rows = choices.map { choice in
            let all = choice.figures
            return (choice: choice, figures: kinds.compactMap { kind in all.first { $0.kind == kind } })
        }
        let everyFigure = rows.flatMap(\.figures)
        var result: [PageTranslationChoice: [PageTranslationCardFigure]] = [:]
        for row in rows {
            result[row.choice] = row.figures.compactMap { figure in
                let peers = everyFigure
                    .filter { $0.kind == figure.kind && $0.basis == figure.basis }
                    .compactMap(\.value.magnitude)
                return PageTranslationCardFigure(figure, standing: standing(of: figure, among: peers))
            }
        }
        return result
    }

    /// `peers` are the measured values of the same figure on the same thing, the figure's
    /// own included. One value alone is not a comparison.
    static func standing(of figure: MeasuredFigure, among peers: [Double]) -> PageTranslationCardFigure.Standing? {
        guard let own = figure.value.magnitude, peers.count > 1 else { return nil }
        let lowerIsBetter = figure.kind.isBetterWhenLower
        let better = peers.count { lowerIsBetter ? $0 < own : $0 > own }
        let isLevel = peers.allSatisfy { $0 == own }
        let fraction: Double
        if case .tally = figure.value {
            fraction = own
        } else {
            let largest = peers.max() ?? 0
            fraction = largest > 0 ? own / largest : 0
        }
        return .init(fraction: fraction, rank: better + 1, count: peers.count, isBest: better == 0 && !isLevel)
    }
}

nonisolated extension MeasuredFigure.Kind {
    /// Whether less of it is better: errors, time and memory. More is better of what a model
    /// finds, reads and gets right, and of the pages it stays cool for.
    var isBetterWhenLower: Bool {
        switch self {
        case .balloonTextFound, .notesFound, .linesReadExactly, .linesReadExactlyWithSoundEffects, .linesFullyRight,
             .pictureMatches, .heat:
            false
        case .linesWithSeriousError, .timePerPage, .timePerBlock, .timePerTile, .memory, .graphicsMemory, .firstLoad:
            true
        }
    }
}

nonisolated extension MeasuredFigure.Value {
    /// A number that orders the values of one figure: a tally as its share of its total, a
    /// time in seconds, a memory in megabytes. `nil` when it was not measured.
    var magnitude: Double? {
        switch self {
        case .tally(let count, let total): total > 0 ? Double(count) / Double(total) : nil
        case .seconds(let seconds): seconds
        case .megabytes(let megabytes): Double(megabytes)
        case .coolFor(let pages): Double(pages)
        case .notMeasured: nil
        }
    }
}
