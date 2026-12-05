import CoreGraphics
import EhModels
import Foundation
import Testing
@testable import EhFeatures

@Suite struct ListPagePiecesTests {
    /// Three columns, rows 100 high, dividers 30: a page of 25 has nine rows and is 900 high.
    private func spans(_ pages: [Int] = [25, 25, 25, 10], divider: CGFloat = 30) -> ListPageSpans {
        ListPageSpans(pages: pages, columns: 3, rowHeight: 100, dividerHeight: divider)
    }

    private func entries(_ count: Int) -> [GalleryEntry] {
        (0..<count).map { GalleryEntry(gallery: .stub("\($0)"), now: Date(timeIntervalSince1970: 0)) }
    }

    // MARK: How the pages are cut

    @Test func aPageIsCutIntoPiecesOfWholeRows() {
        let pieces = spans().pieces(ofRows: 4)
        // Four rows of three are twelve: 12, 12 and the one left; the last page's ten are one.
        #expect(pieces.all.map(\.page) == [0, 0, 0, 1, 1, 1, 2, 2, 2, 3])
        #expect(pieces.all.map(\.entries) == [0..<12, 12..<24, 24..<25, 0..<12, 12..<24, 24..<25, 0..<12, 12..<24, 24..<25, 0..<10])
        #expect(pieces.all.map(\.id) == Array(0..<10))
        #expect(pieces.all.map(\.beginsPage) == [true, false, false, true, false, false, true, false, false, true])
    }

    @Test func aPieceIsFourRowsUnlessToldOtherwise() {
        #expect(ListPageSpans.pieceRows == 4)
        #expect(spans().pieces() == spans().pieces(ofRows: 4))
    }

    @Test func aPageOfFewRowsIsOnePiece() {
        let pieces = spans([25]).pieces(ofRows: 9)
        #expect(pieces.all.map(\.entries) == [0..<25])
        // Exactly as many rows as a piece holds.
        #expect(spans([12]).pieces(ofRows: 4).all.map(\.entries) == [0..<12])
    }

    @Test func aPieceHoldsOneRowAtLeast() {
        let pieces = spans([7]).pieces(ofRows: 0)
        #expect(pieces.all.map(\.entries) == [0..<3, 3..<6, 6..<7])
        #expect(spans([7]).pieces(ofRows: -2) == pieces)
    }

    @Test func anEmptyPageIsOnePieceThatHoldsNothing() {
        let pieces = spans([6, 0, 3]).pieces(ofRows: 4)
        #expect(pieces.all.map(\.page) == [0, 1, 2])
        #expect(pieces.all.map(\.entries) == [0..<6, 0..<0, 0..<3])
        // Its divider keeps its place: the next page stands where it stood.
        #expect(pieces.spans.top(ofPage: 1) == 230)
        #expect(pieces.spans.top(ofPage: 2) == 260)
        #expect(pieces.spans.height == 360)
    }

    @Test func noPagesAreNoPieces() {
        let pieces = spans([]).pieces()
        #expect(pieces.all.isEmpty)
        #expect(pieces.spans.count == 0)
        #expect(pieces.spans.height == 0)
    }

    /// Every entry of every page is in one piece, in order, whatever the pages hold.
    @Test(arguments: [1, 2, 4, 5, 30])
    func thePiecesOfAPageHoldItsEntriesInOrder(rows: Int) {
        let spans = spans([25, 25, 7, 0, 25, 1, 50])
        let pieces = spans.pieces(ofRows: rows)
        for page in 0..<spans.count {
            let mine = pieces.all.filter { $0.page == page }
            #expect(mine.first?.entries.lowerBound == 0)
            #expect(mine.last?.entries.upperBound == spans.entries(inPage: page))
            for (piece, next) in zip(mine, mine.dropFirst()) {
                #expect(piece.entries.upperBound == next.entries.lowerBound)
                // Whole rows, and no more of them than asked for.
                #expect(piece.entries.count == rows * 3)
            }
            #expect(mine.filter(\.beginsPage).count == 1)
        }
        #expect(pieces.all.map(\.id) == Array(pieces.all.indices))
    }

    // MARK: Where the pieces stand

    @Test func thePiecesStandWhereTheirRowsAreInThePage() {
        let spans = spans()
        let pieces = spans.pieces(ofRows: 4)
        // The first page: rows 0 to 3, 4 to 7 and the ninth.
        #expect(pieces.spans.top(ofPage: 0) == 0)
        #expect(pieces.spans.top(ofPage: 1) == 400)
        #expect(pieces.spans.top(ofPage: 2) == 800)
        #expect(pieces.spans.height(ofPage: 0) == 400)
        #expect(pieces.spans.height(ofPage: 2) == 100)
        // The second page begins under its divider, where it stood as one grid.
        #expect(pieces.spans.top(ofPage: 3) == 930)
        #expect(pieces.spans.top(ofPage: 4) == 1_330)
        #expect(pieces.spans.top(ofPage: 9) == spans.top(ofPage: 3))
    }

    @Test(arguments: [1, 3, 4, 5, 30])
    func thePiecesAreAsHighTogetherAsThePages(rows: Int) {
        let spans = spans([25, 25, 7, 0, 25, 1, 50])
        let pieces = spans.pieces(ofRows: rows)
        #expect(pieces.spans.height == spans.height)
        #expect(pieces.spans.columns == spans.columns)
        #expect(pieces.spans.rowHeight == spans.rowHeight)
        #expect(pieces.spans.dividerHeight == spans.dividerHeight)
        for piece in pieces.all where piece.beginsPage {
            #expect(pieces.spans.top(ofPage: piece.id) == spans.top(ofPage: piece.page))
        }
        // One span for each piece, each as many entries as the piece holds.
        #expect(pieces.spans.count == pieces.all.count)
        for piece in pieces.all {
            #expect(pieces.spans.entries(inPage: piece.id) == piece.entries.count)
        }
    }

    // MARK: The pieces near the part on screen

    @Test func aPieceInsideAPageCountsFromItsFirstRow() {
        let near = spans().pieces(ofRows: 4).spans
        // The second piece starts at 400, with no divider above it.
        #expect(near.pages(near: 0...399) == 0..<1)
        #expect(near.pages(near: 0...400) == 0..<2)
        #expect(near.pages(near: 401...700) == 1..<2)
    }

    @Test func aPieceThatBeginsALaterPageCountsFromItsDivider() {
        let near = spans().pieces(ofRows: 4).spans
        // The first page's last piece ends at 900, where the second page's divider starts.
        #expect(near.pages(near: 850...899) == 2..<3)
        #expect(near.pages(near: 850...900) == 2..<4)
        #expect(near.pages(near: 901...1_000) == 3..<4)
    }

    /// The pieces drawn while the list scrolls from its top to its end leave no gap.
    @Test func noPartOnScreenIsEverOutsideTheNearPieces() {
        let pieces = spans([25, 25, 7, 0, 25, 1, 50]).pieces(ofRows: 4)
        let near = pieces.spans
        let screen: CGFloat = 640
        for top in stride(from: -300 as CGFloat, through: near.height + 300, by: 7) {
            let drawn = near.pages(near: top...(top + screen), reach: 50)
            for piece in pieces.all {
                let divided = piece.beginsPage && piece.page > 0
                let from = near.top(ofPage: piece.id) - (divided ? near.dividerHeight : 0)
                let through = near.top(ofPage: piece.id) + near.height(ofPage: piece.id)
                if through >= top && from <= top + screen {
                    #expect(drawn.contains(piece.id))
                }
            }
            #expect(!drawn.isEmpty)
        }
    }

    /// Fewer cells exist at a time than with a page as one grid: a screen inside a page draws
    /// the pieces it touches, not the page.
    @Test func aScreenInsideAPageDrawsOnlyThePiecesNearIt() {
        let pieces = ListPageSpans(pages: [60, 60], columns: 3, rowHeight: 100, dividerHeight: 30).pieces(ofRows: 4)
        // 800 to 1,200 with 200 beyond each edge: rows 6 to 13, the second to the fourth piece.
        #expect(pieces.spans.pages(onScreensAt: [800], height: 400) == IndexSet(integersIn: 1..<4))
    }

    // MARK: A piece's galleries

    @Test func aPieceHasItsRowsOfItsPage() {
        let starts = [PageStart(page: 1, index: 0), PageStart(page: 2, index: 25), PageStart(page: 3, index: 50)]
        let pages = RankedPages(entries: entries(60), pageStarts: starts, findText: "")
        let pieces = ListPageSpans(pages: pages.sections, columns: 3, rowHeight: 100, dividerHeight: 30).pieces(ofRows: 4)

        #expect(pieces.all.count == 7)
        #expect(pages.rows(of: pieces.all[0]).map(\.id) == (0..<12).map(String.init))
        #expect(pages.rows(of: pieces.all[2]).map(\.id) == ["24"])
        #expect(pages.rows(of: pieces.all[4]).compactMap(\.rank) == Array(38...49))
        #expect(pages.rows(of: pieces.all[6]).map(\.id) == (50..<60).map(String.init))
        // Together, every gallery once and in order.
        #expect(pieces.all.flatMap { pages.rows(of: $0).map(\.id) } == (0..<60).map(String.init))
    }

    @Test func aListOfOnePageIsCutToo() {
        let pages = RankedPages(entries: entries(14), pageStarts: [], findText: "")
        let pieces = ListPageSpans(pages: pages.sections, columns: 3, rowHeight: 100).pieces(ofRows: 4)

        #expect(pieces.all.map { pages.rows(of: $0).compactMap(\.rank) } == [Array(1...12), [13, 14]])
        #expect(pieces.all.map { pages.dividerNumber(above: $0) } == [nil, nil])
    }

    @Test func onlyThePieceThatBeginsALaterPageHasItsNumber() {
        let starts = [PageStart(page: 4, index: 0), PageStart(page: 5, index: 25), PageStart(page: 6, index: 50)]
        let pages = RankedPages(entries: entries(60), pageStarts: starts, findText: "")
        let pieces = ListPageSpans(pages: pages.sections, columns: 3, rowHeight: 100, dividerHeight: 30).pieces(ofRows: 4)

        #expect(pieces.all.map { pages.dividerNumber(above: $0) } == [nil, nil, nil, 5, nil, nil, 6])
    }

    @Test func aPieceOfAnotherListHasNoRows() {
        let pages = RankedPages(entries: entries(5), pageStarts: [], findText: "")
        let far = ListPageSpans.Piece(id: 9, page: 3, entries: 0..<12)
        let long = ListPageSpans.Piece(id: 0, page: 0, entries: 3..<40)

        #expect(pages.rows(of: far).isEmpty)
        #expect(pages.dividerNumber(above: far) == nil)
        // What the page does not hold is left out.
        #expect(pages.rows(of: long).map(\.id) == ["3", "4"])
    }
}
