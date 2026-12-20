import EhModels
import Foundation
import Synchronization

// MARK: - Gallery detail operations & destinations

extension GalleryDetailModel {
    public func favorite(category: Int) {
        addFavorite(folder: category, kind: .chosen)
    }

    public func quickFavorite() {
        addFavorite(folder: settings.lastFavoriteFolder, kind: .quick)
    }

    private func addFavorite(folder: Int, kind: FavoriteReport.Kind) {
        guard isLoggedIn, !isFavoriteInFlight, FavoriteReport.folders.contains(folder) else { return }
        let gid = gallery.gid
        let previous = optimisticFavorite
        isFavoriteInFlight = true
        optimisticFavorite = true
        perform("favorite") { [client, gallery] in
            try await client.addFavorite(
                gid: gid, token: gallery.token, category: folder, galleryURL: gallery.galleryURL
            )
        } onSuccess: { model in
            model.isFavoriteInFlight = false
            if kind == .chosen, model.settings.lastFavoriteFolder != folder {
                model.settings.lastFavoriteFolder = folder
            }
            model.favoriteReport = model.reportCounter.next(gid: gid, folder: folder, kind: kind)
        } onFailure: { model, _ in
            model.isFavoriteInFlight = false
            model.optimisticFavorite = previous
        } onCancel: { model in
            model.isFavoriteInFlight = false
            model.optimisticFavorite = previous
        }
    }

    public func unfavorite() {
        guard isLoggedIn, !isFavoriteInFlight else { return }
        let previous = optimisticFavorite
        isFavoriteInFlight = true
        optimisticFavorite = false
        perform("favorite") { [client, gallery] in
            try await client.removeFavorite(gid: gallery.gid, galleryURL: gallery.galleryURL)
        } onSuccess: { model in
            model.isFavoriteInFlight = false
            model.unfavoriteCount += 1
        } onFailure: { model, _ in
            model.isFavoriteInFlight = false
            model.optimisticFavorite = previous
        } onCancel: { model in
            model.isFavoriteInFlight = false
            model.optimisticFavorite = previous
        }
    }

    public func toggleRatingControl() {
        guard isLoggedIn else { return }
        showsRatingControl.toggle()
    }

    public func rate(_ halfStars: Int) {
        guard isLoggedIn else { return }
        let previous = committedUserRating
        guard !isRatingInFlight else {
            userRating = previous
            return
        }
        guard canUseAPI else {
            userRating = previous
            operationError = .unknown
            operationErrorCount += 1
            showsRatingControl = false
            return
        }
        userRating = halfStars
        ratingCommitCount += 1
        isRatingInFlight = true
        tasks.run("hideRating") { [weak self, clock] in
            try? await clock.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.showsRatingControl = false
        }
        perform("rate") { [client, gallery, apiKey] in
            try await client.rate(
                gid: gallery.gid, token: gallery.token, apiKey: apiKey,
                rating: halfStars, galleryURL: gallery.galleryURL
            )
        } onSuccess: { model in
            model.committedUserRating = halfStars
            model.isRatingInFlight = false
        } onFailure: { model, _ in
            model.isRatingInFlight = false
            model.userRating = previous
        } onCancel: { model in
            model.isRatingInFlight = false
            model.userRating = previous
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

    func postCommentAndWait(_ text: String) async -> Bool {
        guard isLoggedIn else {
            recordOperationError(.loginRequired)
            return false
        }
        guard !text.isEmpty, let galleryURL = gallery.galleryURL else {
            recordOperationError(.notFound)
            return false
        }
        return await performAndWait("comment") { [client] in
            try await client.postComment(text, galleryURL: galleryURL)
        }
    }

    func editCommentAndWait(id commentID: String, text: String) async -> Bool {
        guard isLoggedIn else {
            recordOperationError(.loginRequired)
            return false
        }
        guard !text.isEmpty, let galleryURL = gallery.galleryURL else {
            recordOperationError(.notFound)
            return false
        }
        return await performAndWait("comment") { [client] in
            try await client.editComment(id: commentID, content: text, galleryURL: galleryURL)
        }
    }

    public func creditSearchKeyword(for name: String, kind: GalleryCreditSearch.Kind) -> String {
        let namespace: TagNamespace = kind == .circle ? .group : .artist
        let lowered = name.lowercased()
        let match = creditTags().first { $0.namespace == namespace }.flatMap { tag in
            tag.contents.first { $0.text.lowercased() == lowered }.map { $0.searchKeyword(tag: tag) }
        }
        return match ?? "\"\(name)\""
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
        Self.tagDetailOwner = self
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
        onSuccess: ((GalleryDetailModel) -> Void)? = nil,
        onFailure: ((GalleryDetailModel, AppError) -> Void)? = nil,
        onCancel: ((GalleryDetailModel) -> Void)? = nil
    ) {
        lastOperation = tasks.run(key) { [weak self] in
            let outcome = await Outcome.of(operation)
            self?.finishOperation(outcome, onSuccess: onSuccess, onFailure: onFailure, onCancel: onCancel)
        }
    }

    func performAndWait(_ key: String, _ operation: @escaping @Sendable () async throws -> Void) async -> Bool {
        let flag = OperationFlag()
        let task = tasks.run(key) { [weak self] in
            let outcome = await Outcome.of(operation)
            if case .success = outcome { flag.markSucceeded() }
            self?.finishOperation(outcome, onSuccess: nil, onFailure: nil, onCancel: nil)
        }
        lastOperation = task
        await task.value
        return flag.succeeded
    }

    private func recordOperationError(_ error: AppError) {
        operationError = error
        operationErrorCount += 1
        feedback = feedbackCounter.next(.failure)
    }

    private func finishOperation(
        _ outcome: Outcome<Void>,
        onSuccess: ((GalleryDetailModel) -> Void)?,
        onFailure: ((GalleryDetailModel, AppError) -> Void)?,
        onCancel: ((GalleryDetailModel) -> Void)?
    ) {
        switch outcome {
        case .success:
            onSuccess?(self)
            feedback = feedbackCounter.next(.success)
            refetch()
        case .failure(let error):
            onFailure?(self, error)
            recordOperationError(error)
        case .cancelled:
            onCancel?(self)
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

private nonisolated final class OperationFlag: Sendable {
    private let value = Mutex(false)
    func markSucceeded() { value.withLock { $0 = true } }
    var succeeded: Bool { value.withLock { $0 } }
}
