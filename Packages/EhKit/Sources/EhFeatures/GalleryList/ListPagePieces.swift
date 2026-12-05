import CoreGraphics
import Foundation

extension ListPageSpans {
    /// A run of a page's rows that is drawn as a grid of its own.
    public struct Piece: Identifiable, Equatable, Sendable {
        /// Its place among the list's pieces: the index of its span in `Pieces.spans`.
        public let id: Int
        /// The page it is a part of, the first page being 0.
        public let page: Int
        /// Which of the page's entries it holds, counted from the page's first.
        public let entries: Range<Int>

        /// The page begins with it: a later page's divider stands above it.
        public var beginsPage: Bool { entries.lowerBound == 0 }
    }

    /// A list's pages in pieces, and where the pieces stand.
    public struct Pieces: Equatable, Sendable {
        public let all: [Piece]
        /// A span for each piece, by the piece's `id`: as high together as the pages are, with
        /// a divider above each piece that begins a later page.
        public let spans: ListPageSpans
    }

    /// How many rows a piece holds at most.
    ///
    /// A lazy grid that comes near the screen under a finger builds what a screen shows of
    /// it in one or two updates. With a page of 50 as one grid on an iPad on its long side,
    /// ten covers to a row, that was the whole page, and the wall stood still where each
    /// page began. In pieces of four rows that stop is half as long.
    ///
    /// Not fewer rows: every grid costs something when it is made and when it goes, so the
    /// late frames of a scroll add up to more the smaller the pieces are. By script on that
    /// iPad, against one grid for a page: a sixth more in pieces of four rows, two fifths
    /// more in three, three fifths more in two, and more than twice as much in one.
    public static let pieceRows = 4

    /// The pages in pieces of at most `rows` rows each, in order: whole rows, and the last
    /// piece of a page holds what is left. A page that holds nothing is one piece that holds
    /// nothing, so that its divider keeps its place.
    public func pieces(ofRows rows: Int = ListPageSpans.pieceRows) -> Pieces {
        let most = max(rows, 1) * columns
        var all: [Piece] = []
        var spans: [(entries: Int, isDivided: Bool)] = []
        for page in 0..<count {
            let entries = entries(inPage: page)
            var lower = 0
            repeat {
                let upper = min(lower + most, entries)
                all.append(Piece(id: all.count, page: page, entries: lower..<upper))
                spans.append((entries: upper - lower, isDivided: lower == 0 && divided[page]))
                lower = upper
            } while lower < entries
        }
        return Pieces(
            all: all,
            spans: ListPageSpans(spans: spans, columns: columns, rowHeight: rowHeight, dividerHeight: dividerHeight)
        )
    }
}

extension RankedPages {
    /// The galleries of a piece of one of these pages; none when the piece is of another list.
    public func rows(of piece: ListPageSpans.Piece) -> ArraySlice<RankedEntry> {
        let page: ArraySlice<RankedEntry>
        if piece.page == 0 {
            page = first
        } else if later.indices.contains(piece.page - 1) {
            page = later[piece.page - 1].rows
        } else {
            return []
        }
        let lower = min(page.startIndex + max(piece.entries.lowerBound, 0), page.endIndex)
        let upper = min(page.startIndex + max(piece.entries.upperBound, 0), page.endIndex)
        return page[lower..<max(upper, lower)]
    }

    /// The number on the divider above a piece: its page's, when the piece begins a later
    /// page. The first page has no divider, and neither has a piece inside a page.
    public func dividerNumber(above piece: ListPageSpans.Piece) -> Int? {
        guard piece.beginsPage, piece.page > 0, later.indices.contains(piece.page - 1) else { return nil }
        return later[piece.page - 1].number
    }
}
