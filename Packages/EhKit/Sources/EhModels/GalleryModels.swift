import Foundation

/// A gallery category. Raw values match the site's labels and are persisted.
public enum Category: String, Codable, Sendable, Hashable, CaseIterable, Identifiable {
    case doujinshi = "Doujinshi", manga = "Manga", artistCG = "Artist CG", gameCG = "Game CG"
    case western = "Western", nonH = "Non-H", imageSet = "Image Set", cosplay = "Cosplay"
    case asianPorn = "Asian Porn", misc = "Misc", `private` = "Private"

    public static let allFavoritesCases: [Self] = [.misc] + allCases.dropLast(2)
    public static let allFiltersCases: [Self] = Array(allCases.dropLast())
    private static let filterValues: [Category: Int] = [
        .misc: 1, .doujinshi: 2, .manga: 4, .artistCG: 8, .gameCG: 16,
        .imageSet: 32, .cosplay: 64, .asianPorn: 128, .nonH: 256, .western: 512
    ]

    /// Bit in the site's `f_cats` mask; `.private` cannot appear in a filter.
    public var filterValue: Int {
        guard let value = Self.filterValues[self] else {
            preconditionFailure("`Private` doesn't have a `filterValue`!")
        }
        return value
    }
}

/// Persisted by raw value in `Setting.lastPlace`.
public enum GalleryListKind: String, Codable, Sendable, Hashable, CaseIterable {
    case frontpage, popular, watched, toplists, history, favorites
}

public enum ToplistsType: Int, Codable, Sendable, Hashable, CaseIterable, Identifiable {
    case yesterday, pastMonth, pastYear, allTime
    private static let categoryIndices = [15, 13, 12, 11]
    public var categoryIndex: Int { Self.categoryIndices[rawValue] }
}

/// Persisted in Swift's synthesized enum form (`{"yes":{}}` / `{"no":{"reason":...}}`).
public enum GalleryVisibility: Codable, Sendable, Hashable {
    case yes
    case no(reason: String)
}

/// A gallery in a list. Equality covers every field so Observation reacts to refreshes.
public struct Gallery: Identifiable, Codable, Sendable, Hashable, CustomStringConvertible {
    public var id: String { gid }
    public let gid, token: String
    public var title: String
    public var rating: Float
    public var tags: [GalleryTag]
    public let category: Category
    public var uploader: String?
    public var pageCount: Int
    public let postedDate: Date
    public let coverURL, galleryURL: URL?
    public var lastOpenDate: Date?

    public init(
        gid: String, token: String, title: String, rating: Float, tags: [GalleryTag],
        category: Category, uploader: String? = nil, pageCount: Int, postedDate: Date,
        coverURL: URL?, galleryURL: URL?, lastOpenDate: Date? = nil
    ) {
        self.gid = gid
        self.token = token
        self.title = title
        self.rating = rating
        self.tags = tags
        self.category = category
        self.uploader = uploader
        self.pageCount = pageCount
        self.postedDate = postedDate
        self.coverURL = coverURL
        self.galleryURL = galleryURL
        self.lastOpenDate = lastOpenDate
    }

    public var description: String { "Gallery(\(gid))" }
    public var trimmedTitle: String { TitleTrimming.trimmed(title) }

    public func moved(to galleryURL: URL) -> Gallery {
        Gallery(
            gid: gid, token: token, title: title, rating: rating, tags: tags, category: category,
            uploader: uploader, pageCount: pageCount, postedDate: postedDate, coverURL: coverURL,
            galleryURL: galleryURL, lastOpenDate: lastOpenDate
        )
    }

    /// First recognised language among `language:` tags (zero allocations via static lookup).
    public var language: Language? {
        guard let contents = tags.first(where: { $0.namespace == .language })?.contents else { return nil }
        for content in contents {
            if let language = Language.byLowercased[content.text] ?? Language(rawValue: content.text) {
                return language
            }
        }
        return nil
    }
}

public struct GalleryDetail: Codable, Sendable, Equatable {
    public let gid, uploader, sizeType: String
    public var title: String
    public var jpnTitle: String?
    public var isFavorited: Bool
    public var visibility: GalleryVisibility
    public var rating, userRating, sizeCount: Float
    public var ratingCount, favoritedCount, pageCount, torrentCount: Int
    public let category: Category
    public let language: Language
    public let postedDate: Date
    public let coverURL: URL?
    public var archiveURL, parentURL: URL?

    public init(
        gid: String, title: String, jpnTitle: String? = nil, isFavorited: Bool,
        visibility: GalleryVisibility, rating: Float, userRating: Float, ratingCount: Int,
        category: Category, language: Language, uploader: String, postedDate: Date,
        coverURL: URL?, archiveURL: URL? = nil, parentURL: URL? = nil,
        favoritedCount: Int, pageCount: Int, sizeCount: Float, sizeType: String, torrentCount: Int
    ) {
        self.gid = gid
        self.title = title
        self.jpnTitle = jpnTitle
        self.isFavorited = isFavorited
        self.visibility = visibility
        self.rating = rating
        self.userRating = userRating
        self.ratingCount = ratingCount
        self.category = category
        self.language = language
        self.uploader = uploader
        self.postedDate = postedDate
        self.coverURL = coverURL
        self.archiveURL = archiveURL
        self.parentURL = parentURL
        self.favoritedCount = favoritedCount
        self.pageCount = pageCount
        self.sizeCount = sizeCount
        self.sizeType = sizeType
        self.torrentCount = torrentCount
    }

    public var trimmedTitle: String { TitleTrimming.trimmed(title) }
    public func title(prefersJapanese: Bool) -> String { prefersJapanese ? jpnTitle ?? title : title }
}

/// Per-gallery persisted state, with URL maps keyed by 1-based page index.
public struct GalleryState: Codable, Sendable, Equatable, CustomStringConvertible {
    public let gid: String
    public var tags: [GalleryTag]
    public var readingProgress: Int
    public var previewConfig: PreviewConfig?
    public var comments: [GalleryComment]
    public var previewURLs, imageURLs, originalImageURLs, thumbnailURLs: [Int: URL]

    public init(
        gid: String, tags: [GalleryTag] = [], readingProgress: Int = 0,
        previewURLs: [Int: URL] = [:], previewConfig: PreviewConfig? = nil,
        comments: [GalleryComment] = [], imageURLs: [Int: URL] = [:],
        originalImageURLs: [Int: URL] = [:], thumbnailURLs: [Int: URL] = [:]
    ) {
        self.gid = gid
        self.tags = tags
        self.readingProgress = readingProgress
        self.previewURLs = previewURLs
        self.previewConfig = previewConfig
        self.comments = comments
        self.imageURLs = imageURLs
        self.originalImageURLs = originalImageURLs
        self.thumbnailURLs = thumbnailURLs
    }

    public var description: String {
        let params: [String: Any] = [
            "gid": gid, "tagsCount": tags.count, "readingProgress": readingProgress,
            "previewURLsCount": previewURLs.count, "previewConfig": String(describing: previewConfig),
            "commentsCount": comments.count, "imageURLsCount": imageURLs.count,
            "originalImageURLsCount": originalImageURLs.count, "thumbnailURLsCount": thumbnailURLs.count
        ]
        return "GalleryState(\(params))"
    }
}

public struct GalleryTag: Codable, Sendable, Hashable, Identifiable {
    public var id: String { rawNamespace }
    public var namespace: TagNamespace? { .init(rawValue: rawNamespace) }
    public let rawNamespace: String
    public let contents: [Content]

    public init(rawNamespace: String, contents: [Content]) {
        self.rawNamespace = rawNamespace
        self.contents = contents
    }

    fileprivate var keywordNamespace: String {
        namespace?.abbreviation ?? namespace?.rawValue ?? rawNamespace.lowercased()
    }

    public struct Content: Codable, Sendable, Hashable, Identifiable {
        public var id: String { rawNamespace + text }
        public let rawNamespace, text: String
        public let isVotedUp, isVotedDown, isWeak: Bool
        public let backgroundColor: RGBColor?

        public init(
            rawNamespace: String, text: String, isVotedUp: Bool, isVotedDown: Bool,
            backgroundColor: RGBColor?, isWeak: Bool = false
        ) {
            self.rawNamespace = rawNamespace
            self.text = text
            self.isVotedUp = isVotedUp
            self.isVotedDown = isVotedDown
            self.backgroundColor = backgroundColor
            self.isWeak = isWeak
        }

        public var firstLetterCapitalizedText: String { text.firstLetterCapitalized }
        public func voteKeyword(tag: GalleryTag) -> String {
            tag.namespace == .temp ? text : "\(tag.keywordNamespace):\(text)"
        }
        public func searchKeyword(tag: GalleryTag) -> String {
            let keyword = text.contains(" ") ? "\"\(text)$\"" : "\(text)$"
            return tag.namespace == .temp ? keyword : "\(tag.keywordNamespace):\(keyword)"
        }
        // Legacy JSON may include `textColor` (ignored), empty `{}` for `backgroundColor`, or omit `isWeak`.
        private enum CodingKeys: String, CodingKey {
            case rawNamespace, text, isVotedUp, isVotedDown, backgroundColor, isWeak
        }
        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            rawNamespace = try container.decode(String.self, forKey: .rawNamespace)
            text = try container.decode(String.self, forKey: .text)
            isVotedUp = try container.decodeIfPresent(Bool.self, forKey: .isVotedUp) ?? false
            isVotedDown = try container.decodeIfPresent(Bool.self, forKey: .isVotedDown) ?? false
            backgroundColor = try? container.decodeIfPresent(RGBColor.self, forKey: .backgroundColor)
            isWeak = (try? container.decodeIfPresent(Bool.self, forKey: .isWeak)) ?? false
        }
    }
}

public struct GalleryComment: Identifiable, Codable, Sendable, Hashable {
    public var id: String { commentID }
    public var votedUp, votedDown: Bool
    public let votable, editable: Bool
    public let score: String?
    public let author, commentID: String
    public let contents: [CommentContent]
    public let commentDate: Date

    public init(
        votedUp: Bool, votedDown: Bool, votable: Bool, editable: Bool, score: String?,
        author: String, contents: [CommentContent], commentID: String, commentDate: Date
    ) {
        self.votedUp = votedUp
        self.votedDown = votedDown
        self.votable = votable
        self.editable = editable
        self.score = score
        self.author = author
        self.contents = contents
        self.commentID = commentID
        self.commentDate = commentDate
    }

    public var plainTextContent: String {
        contents
            .compactMap { content -> String? in
                switch content.type {
                case .plainText, .linkedText: content.text
                case .singleLink: content.link?.absoluteString
                default: nil
                }
            }
            .joined()
    }
}

public struct CommentContent: Identifiable, Codable, Sendable, Hashable {
    public var id: UUID
    public let type: CommentContentType
    public var text: String?
    public var link, imgURL, secondLink, secondImgURL: URL?

    public init(
        id: UUID = .init(), type: CommentContentType, text: String? = nil, link: URL? = nil,
        imgURL: URL? = nil, secondLink: URL? = nil, secondImgURL: URL? = nil
    ) {
        self.id = id
        self.type = type
        self.text = text
        self.link = link
        self.imgURL = imgURL
        self.secondLink = secondLink
        self.secondImgURL = secondImgURL
    }
}

public enum CommentContentType: Int, Codable, Sendable, Hashable {
    case singleImg, doubleImg, linkedImg, doubleLinkedImg, plainText, linkedText, singleLink
}

public struct GalleryArchive: Codable, Sendable, Hashable {
    public let hathArchives: [HathArchive]
    public init(hathArchives: [HathArchive]) { self.hathArchives = hathArchives }

    public struct HathArchive: Codable, Sendable, Hashable, Identifiable {
        public var id: String { resolution.rawValue }
        public let resolution: ArchiveResolution
        public let fileSize, gpPrice: String
        public init(resolution: ArchiveResolution, fileSize: String, gpPrice: String) {
            self.resolution = resolution
            self.fileSize = fileSize
            self.gpPrice = gpPrice
        }
        public var isValid: Bool { fileSize != "N/A" && gpPrice != "N/A" }
    }
}

public enum ArchiveResolution: String, Codable, Sendable, Hashable, CaseIterable {
    case x780 = "780x", x980 = "980x", x1280 = "1280x", x1600 = "1600x", x2400 = "2400x"
    case original = "Original"
    public var parameter: String { self == .original ? "org" : String(rawValue.dropLast()) }
}

public struct GalleryTorrent: Identifiable, Codable, Sendable, Hashable {
    public var id: UUID
    public let postedDate: Date
    public let fileSize, uploader, fileName, hash: String
    public let seedCount, peerCount, downloadCount: Int
    public let torrentURL: URL

    public init(
        id: UUID = .init(), postedDate: Date, fileSize: String, seedCount: Int, peerCount: Int,
        downloadCount: Int, uploader: String, fileName: String, hash: String, torrentURL: URL
    ) {
        self.id = id
        self.postedDate = postedDate
        self.fileSize = fileSize
        self.seedCount = seedCount
        self.peerCount = peerCount
        self.downloadCount = downloadCount
        self.uploader = uploader
        self.fileName = fileName
        self.hash = hash
        self.torrentURL = torrentURL
    }

    public var magnetURL: String { "magnet:?xt=urn:btih:\(hash)" }
}

/// Persisted in Swift's synthesized enum form (`{"normal":{"rows":4}}`).
public enum PreviewConfig: Codable, Sendable, Hashable {
    case normal(rows: Int)
    case large(rows: Int)

    public var batchSize: Int {
        switch self {
        case .normal(let rows): 10 * rows
        case .large(let rows): 5 * rows
        }
    }
}

public struct PreviewPaging: Sendable, Equatable {
    public static let defaultConfig = PreviewConfig.normal(rows: 4)
    public private(set) var batchSize: Int
    public init(config: PreviewConfig?) { batchSize = max((config ?? Self.defaultConfig).batchSize, 1) }

    /// 0-based preview page (`p`) containing 1-based page `index`.
    public func previewPage(for index: Int) -> Int { (max(index, 1) - 1) / batchSize }

    public mutating func learn(listed: some Collection<Int>, onPreviewPage number: Int, pageCount: Int) -> Bool {
        guard let lowest = listed.min(), let highest = listed.max() else { return false }
        var learned = batchSize
        if number == 0 {
            if lowest == 1, highest < pageCount { learned = highest }
        } else if lowest > 1, (lowest - 1) % number == 0 {
            learned = (lowest - 1) / number
        }
        guard learned > 0, learned != batchSize else { return false }
        batchSize = learned
        return true
    }
}

public struct PreviewPage: Sendable, Equatable {
    public var previewURLs, pageURLs: [Int: URL]
    public init(previewURLs: [Int: URL] = [:], pageURLs: [Int: URL] = [:]) {
        self.previewURLs = previewURLs
        self.pageURLs = pageURLs
    }
    public var indices: Set<Int> { Set(previewURLs.keys).union(pageURLs.keys) }
    public var isEmpty: Bool { previewURLs.isEmpty && pageURLs.isEmpty }
}

/// Sprite-sheet preview URL carrying private tile crop query items; `parse(_:)` recovers the sheet URL.
public struct CombinedPreviewURL: Sendable, Equatable {
    public var plainURL: URL
    public var width, height, offset: Int

    public static func url(plainURL: URL, width: String, height: String, offset: String) -> URL {
        guard var components = URLComponents(url: plainURL, resolvingAgainstBaseURL: false) else { return plainURL }
        components.queryItems = (components.queryItems ?? []) + [
            .init(name: "spriteWidth", value: width), .init(name: "spriteHeight", value: height),
            .init(name: "spriteOffset", value: offset)
        ]
        return components.url ?? plainURL
    }

    /// Direct UTF-8 scan for `spriteWidth`/`spriteHeight`/`spriteOffset`; drops the entire query on `plainURL`.
    public static func parse(_ url: URL) -> CombinedPreviewURL? {
        let raw = url.absoluteString, utf8 = raw.utf8
        guard let question = utf8.firstIndex(of: 0x3F) else { return nil }
        let queryStart = utf8.index(after: question)
        let fragment = utf8[queryStart...].firstIndex(of: 0x23)
        guard let tile = extractTile(in: raw, queryRange: queryStart..<(fragment ?? utf8.endIndex)) else { return nil }
        let plain = fragment.map { String(raw[..<question]) + String(raw[$0...]) } ?? String(raw[..<question])
        guard let plainURL = URL(string: plain) else { return nil }
        return CombinedPreviewURL(plainURL: plainURL, width: tile.width, height: tile.height, offset: tile.offset)
    }

    private static func extractTile(
        in raw: String, queryRange: Range<String.Index>
    ) -> (width: Int, height: Int, offset: Int)? {
        let utf8 = raw.utf8
        var width, height, offset: Int?
        var seenWidth = false, seenHeight = false, seenOffset = false
        var cursor = queryRange.lowerBound
        while cursor < queryRange.upperBound {
            let itemEnd = utf8[cursor..<queryRange.upperBound].firstIndex(of: 0x26) ?? queryRange.upperBound
            if let equals = utf8[cursor..<itemEnd].firstIndex(of: 0x3D) {
                let value = raw[utf8.index(after: equals)..<itemEnd]
                switch raw[cursor..<equals] {
                case "spriteWidth" where !seenWidth: (seenWidth, width) = (true, Int(value))
                case "spriteHeight" where !seenHeight: (seenHeight, height) = (true, Int(value))
                case "spriteOffset" where !seenOffset: (seenOffset, offset) = (true, Int(value))
                default: break
                }
            }
            guard itemEnd < queryRange.upperBound else { break }
            cursor = utf8.index(after: itemEnd)
        }
        guard let width, let height, let offset else { return nil }
        return (width, height, offset)
    }
}
