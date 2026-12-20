import EhModels
import Foundation

// MARK: - Gallery detail operations & destinations

extension GalleryDetailModel {
    public func favorite(category: Int) {
        addFavorite(folder: category, kind: .chosen)
    }

    public func quickFavorite() {
        addFavorite(folder: settings.lastFavoriteFolder, kind: .quick)
    }

    private func addFavorite(folder: Int, kind: FavoriteReport.Kind) {
        guard isLoggedIn, FavoriteReport.folders.contains(folder) else { return }
        let gid = gallery.gid
        perform("favorite") { [client, gallery] in
            try await client.addFavorite(
                gid: gid, token: gallery.token, category: folder, galleryURL: gallery.galleryURL
            )
        } onSuccess: { model in
            if kind == .chosen, model.settings.lastFavoriteFolder != folder {
                model.settings.lastFavoriteFolder = folder
            }
            model.favoriteReport = model.reportCounter.next(gid: gid, folder: folder, kind: kind)
        }
    }

    public func unfavorite() {
        guard isLoggedIn else { return }
        perform("favorite") { [client, gallery] in
            try await client.removeFavorite(gid: gallery.gid, galleryURL: gallery.galleryURL)
        }
    }

    public func toggleRatingControl() {
        guard isLoggedIn else { return }
        showsRatingControl.toggle()
    }

    public func rate(_ halfStars: Int) {
        guard isLoggedIn else { return }
        userRating = halfStars
        ratingCommitCount += 1
        tasks.run("hideRating") { [weak self, clock] in
            try? await clock.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.showsRatingControl = false
        }
        guard canUseAPI else { return }
        perform("rate") { [client, gallery, apiKey] in
            try await client.rate(
                gid: gallery.gid, token: gallery.token, apiKey: apiKey,
                rating: halfStars, galleryURL: gallery.galleryURL
            )
        }
    }

    public func postComment(_ text: String) {
        guard isLoggedIn, !text.isEmpty, let galleryURL = gallery.galleryURL else { return }
        perform("comment") { [client] in try await client.postComment(text, galleryURL: galleryURL) }
    }

    public func editComment(id commentID: String, text: String) {
        guard isLoggedIn, !text.isEmpty, let galleryURL = gallery.galleryURL else { return }
        perform("comment") { [client] in
            try await client.editComment(id: commentID, content: text, galleryURL: galleryURL)
        }
    }

    public func voteComment(id commentID: String, vote: Int) {
        guard canUseAPI, Int(commentID) != nil else { return }
        perform("voteComment") { [client, gallery, apiKey] in
            try await client.voteComment(
                gid: gallery.gid, token: gallery.token, commentID: commentID, apiKey: apiKey, vote: vote,
                galleryURL: gallery.galleryURL
            )
        }
    }

    public func voteTag(_ chip: DetailTagChip, vote: Int) {
        guard isLoggedIn, canUseAPI else { return }
        perform("voteTag") { [client, gallery, apiKey] in
            try await client.voteTag(
                gid: gallery.gid, token: gallery.token, tag: chip.voteKeyword, apiKey: apiKey, vote: vote,
                galleryURL: gallery.galleryURL
            )
        }
    }

    public func openReader(page: Int? = nil) {
        openReader(page: page, from: page.map(ReaderOrigin.preview) ?? .readButton)
    }

    func openReader(page: Int?, from origin: ReaderOrigin) {
        if let page {
            Task { [database, gid = gallery.gid] in
                try? await database.updateReadingProgress(gid: gid, progress: page)
            }
        }
        readerOrigin = origin
        destination = .reader(page: page)
    }

    public func showArchives() {
        guard canOpenArchives, let archiveURL = detail?.archiveURL else { return }
        destination = .archives(archiveURL: archiveURL)
    }

    public func showTorrents() {
        guard torrentCount > 0 else { return }
        destination = .torrents
    }

    public func showTagDetail(_ detail: TagDetail) {
        destination = .tagDetail(detail)
    }

    public var pushedDestination: DetailDestination? {
        get { destination?.presentation == .push ? destination : nil }
        set { replaceDestination(of: .push, with: newValue) }
    }

    public var sheetDestination: DetailDestination? {
        get { destination?.presentation == .sheet ? destination : nil }
        set { replaceDestination(of: .sheet, with: newValue) }
    }

    public var fullScreenDestination: DetailDestination? {
        get { destination?.presentation == .fullScreen ? destination : nil }
        set { replaceDestination(of: .fullScreen, with: newValue) }
    }

    private func replaceDestination(
        of presentation: DetailDestination.Presentation, with newValue: DetailDestination?
    ) {
        if let newValue {
            destination = newValue
        } else if destination?.presentation == presentation {
            destination = nil
        }
    }

    private var canUseAPI: Bool {
        Int(gallery.gid) != nil && Int(client.cookies.memberID(for: settings.galleryHost)) != nil
    }

    func perform(
        _ key: String, _ operation: @escaping @Sendable () async throws -> Void,
        onSuccess: ((GalleryDetailModel) -> Void)? = nil
    ) {
        lastOperation = tasks.run(key) { [weak self] in
            let outcome = await Outcome.of(operation)
            self?.finishOperation(outcome, onSuccess: onSuccess)
        }
    }

    private func finishOperation(_ outcome: Outcome<Void>, onSuccess: ((GalleryDetailModel) -> Void)?) {
        switch outcome {
        case .success:
            onSuccess?(self)
            feedback = feedbackCounter.next(.success)
            refetch()
        case .failure:
            feedback = feedbackCounter.next(.failure)
        case .cancelled:
            break
        }
    }
}

// MARK: - Destinations, intents & search keywords

nonisolated public enum DetailDestination: Hashable, Sendable, Identifiable {
    case comments(scrollTo: String?)
    case previews
    case galleryInfos
    case archives(archiveURL: URL)
    case torrents
    case tagDetail(TagDetail)
    case reader(page: Int?)

    public enum Presentation: Sendable {
        case push
        case sheet
        case fullScreen
    }

    public var presentation: Presentation {
        switch self {
        case .comments, .previews, .galleryInfos: .push
        case .archives, .torrents, .tagDetail: .sheet
        case .reader: .fullScreen
        }
    }

    public var id: Self { self }
}

nonisolated public enum ReaderOrigin: Hashable, Sendable {
    case readButton
    case preview(page: Int)
}

nonisolated public enum DetailIntent: Hashable, Sendable {
    case read(page: Int)
    case comments(scrollTo: String?)

    public init(_ target: GalleryLinkTarget) {
        switch target {
        case .page(let page): self = .read(page: page)
        case .comment(let commentID): self = .comments(scrollTo: commentID)
        }
    }
}

public nonisolated enum DetailSearchKeyword {
    public static func tag(_ content: GalleryTag.Content, in tag: GalleryTag) -> String {
        content.searchKeyword(tag: tag)
    }

    public static func uploader(_ uploader: String) -> String {
        "uploader:" + "\"\(uploader)\""
    }

    public static func similar(to detail: GalleryDetail) -> String {
        detail.trimmedTitle
    }
}

// MARK: - Parsed gallery titles

public nonisolated struct GalleryTitles: Equatable, Sendable {
    public let title: String
    public let parsedTitle: ParsedTitle
    public let japaneseTitle: String?
    public let parsedJapaneseTitle: ParsedTitle?

    public init(title: String, japaneseTitle: String? = nil) {
        let japanese = japaneseTitle.flatMap { $0.isEmpty ? nil : $0 }
        self.title = title
        parsedTitle = TitleParser.parse(title)
        self.japaneseTitle = japanese
        parsedJapaneseTitle = japanese.map(TitleParser.parse)
    }

    @concurrent
    static func make(for detail: GalleryDetail) async -> GalleryTitles {
        GalleryTitles(title: detail.title, japaneseTitle: detail.jpnTitle)
    }

    public func shown(prefersJapanese: Bool) -> ShownGalleryTitle {
        if prefersJapanese, let japaneseTitle, let parsedJapaneseTitle {
            return ShownGalleryTitle(full: japaneseTitle, parsed: parsedJapaneseTitle, counterpart: title)
        }
        return ShownGalleryTitle(full: title, parsed: parsedTitle, counterpart: japaneseTitle)
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.title == rhs.title && lhs.japaneseTitle == rhs.japaneseTitle
    }
}

public nonisolated struct ShownGalleryTitle: Equatable, Sendable {
    public let full: String
    public let parsed: ParsedTitle
    public let other: String?

    init(full: String, parsed: ParsedTitle, counterpart: String?) {
        self.full = full
        self.parsed = parsed
        if let counterpart, counterpart != full {
            other = counterpart
        } else if parsed.core != full {
            other = full
        } else {
            other = nil
        }
    }
}

// MARK: - Tag rows

public nonisolated struct DetailTagRow: Identifiable, Equatable, Sendable {
    public let tag: GalleryTag
    public let chips: [DetailTagChip]

    public var id: String { tag.rawNamespace }

    static func rows(for tags: [GalleryTag], details: [String: TagDetail]) -> [DetailTagRow] {
        tags.map { tag in
            DetailTagRow(tag: tag, chips: tag.contents.map { content in
                let key = DetailTagChip.key(for: content)
                return DetailTagChip(
                    content: content,
                    searchKeyword: DetailSearchKeyword.tag(content, in: tag),
                    voteKeyword: content.voteKeyword(tag: tag),
                    translationKey: key,
                    detail: details[key]
                )
            })
        }
    }

    static func translationKeys(of tags: [GalleryTag]) -> [String] {
        tags.flatMap(\.contents).map(DetailTagChip.key(for:))
    }
}

public nonisolated struct DetailTagChip: Identifiable, Equatable, Sendable {
    public let content: GalleryTag.Content
    public let searchKeyword: String
    public let voteKeyword: String
    public let translationKey: String
    public let detail: TagDetail?

    public var id: String { content.id }
    public var hasVote: Bool { content.isVotedUp || content.isVotedDown }
    public var withdrawVote: Int { content.isVotedUp ? -1 : 1 }

    static func key(for content: GalleryTag.Content) -> String {
        content.rawNamespace + content.text
    }
}
