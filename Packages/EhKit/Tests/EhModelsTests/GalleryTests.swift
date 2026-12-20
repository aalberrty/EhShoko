import EhModels
import EhTestSupport
import Foundation
import Testing

@Suite struct GalleryTests {
    static func gallery(title: String = "", rating: Float = 0, tags: [GalleryTag] = []) -> Gallery {
        Gallery(
            gid: "1", token: "t", title: title, rating: rating, tags: tags, category: .doujinshi,
            pageCount: 1, postedDate: .distantPast, coverURL: nil, galleryURL: nil
        )
    }

    static func tag(_ namespace: String, _ texts: [String]) -> GalleryTag {
        GalleryTag(rawNamespace: namespace, contents: texts.map {
            .init(rawNamespace: namespace, text: $0, isVotedUp: false, isVotedDown: false, backgroundColor: nil)
        })
    }

    @Test func trimmedTitle() {
        let title = "(C99) [Circle (Artist)] Title 【Chinese】 {Group} 「x」 | English Title"
        #expect(Self.gallery(title: title).trimmedTitle == "Title")
        #expect(Self.gallery(title: "  Plain  ").trimmedTitle == "Plain")
    }

    @Test func detailTitlePrefersTheJapaneseTitleWhenItHasOne() {
        var detail = GalleryDetail.sample
        #expect(detail.title(prefersJapanese: true) == "プレビュー")
        #expect(detail.title(prefersJapanese: false) == "Preview")
        detail.jpnTitle = nil
        #expect(detail.title(prefersJapanese: true) == "Preview")
    }

    @Test func language() {
        let tags = [Self.tag("language", ["translated", "chinese"])]
        #expect(Self.gallery(tags: tags).language == .chinese)
        #expect(Self.gallery().language == nil)
    }

    /// A refreshed gallery with the same id but new content must not compare equal, or
    /// Observation and SwiftUI keep showing the old values.
    @Test func equalityCoversEveryField() {
        var other = Self.gallery(title: "a")
        #expect(other == Self.gallery(title: "a"))
        other.title = "b"
        #expect(other != Self.gallery(title: "a"))
        #expect(other.id == Self.gallery(title: "a").id)
        var rated = Self.gallery()
        rated.rating += 1
        #expect(rated != Self.gallery())
        #expect(Set([other, Self.gallery(title: "a")]).count == 2)
        #expect(Self.gallery().description == "Gallery(1)")
    }

    @Test func categoryLists() {
        #expect(Category.allFiltersCases.count == 10 && !Category.allFiltersCases.contains(.private))
        #expect(Category.allFavoritesCases.first == .misc && Category.allFavoritesCases.count == 10)
        #expect(!Category.allFavoritesCases.contains(.private))
        #expect(Category.allFiltersCases.map(\.filterValue).reduce(0, +) == 1023)
    }

    @Test func previewConfigBatchSize() {
        #expect(PreviewConfig.normal(rows: 4).batchSize == 40)
        #expect(PreviewConfig.normal(rows: 20).batchSize == 200)
        #expect(PreviewConfig.large(rows: 4).batchSize == 20)
    }

    @Test func archives() {
        #expect(ArchiveResolution.x1280.parameter == "1280")
        #expect(ArchiveResolution.original.parameter == "org")
        let valid = GalleryArchive.HathArchive(resolution: .x780, fileSize: "10 MB", gpPrice: "Free")
        #expect(valid.isValid && valid.id == "780x")
        #expect(!GalleryArchive.HathArchive(resolution: .x780, fileSize: "N/A", gpPrice: "Free").isValid)
        #expect(!GalleryArchive.HathArchive(resolution: .x780, fileSize: "1 MB", gpPrice: "N/A").isValid)
    }

    @Test func torrentMagnet() {
        let torrent = GalleryTorrent(
            postedDate: .distantPast, fileSize: "", seedCount: 0, peerCount: 0, downloadCount: 0,
            uploader: "", fileName: "", hash: "abc", torrentURL: URL(string: "https://x.org")!
        )
        #expect(torrent.magnetURL == "magnet:?xt=urn:btih:abc")
    }

    @Test func languageCodes() {
        #expect(Language.japanese.code == "JA")
        #expect(Language.cebuano.code == "CEB")
        #expect(Language.allExcludedCases.count == 17)
    }

    @Test func toplistsAndFavorites() {
        #expect(ToplistsType.allCases.map(\.categoryIndex) == [15, 13, 12, 11])
        #expect(FavoritesType.all.index == -1 && FavoritesType.favorite7.index == 7)
    }
}
