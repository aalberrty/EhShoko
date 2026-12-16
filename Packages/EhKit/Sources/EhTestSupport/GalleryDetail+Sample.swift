import EhModels
import Foundation

extension GalleryDetail {
    public static let sample = GalleryDetail(
        gid: "", title: "Preview", jpnTitle: "プレビュー", isFavorited: true, visibility: .yes,
        rating: 3.5, userRating: 4.0, ratingCount: 1919, category: .doujinshi, language: .japanese,
        uploader: "Anonymous", postedDate: .distantPast,
        coverURL: URL(string: "https://example.com/cover.jpg"),
        favoritedCount: 514, pageCount: 114, sizeCount: 514, sizeType: "MB", torrentCount: 101
    )
}
