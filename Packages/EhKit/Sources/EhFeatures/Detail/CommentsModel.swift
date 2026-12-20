import Dependencies
import EhCore
import EhDatabase
import EhModels
import EhNetworking
import Foundation
import Observation
import Synchronization

// MARK: - Prepared comments

/// A comment prepared off the main actor with linkified attributed blocks and trimmed summary.
public nonisolated struct CommentItem: Identifiable, Equatable, Sendable {
    public let comment: GalleryComment
    public let author: String
    public let blocks: [CommentBlock]
    public let summary: String

    public var id: String { comment.commentID }
    public var isUploaderComment: Bool { comment.commentID == Self.uploaderCommentID }

    static let uploaderCommentID = "0"

    // `NSDataDetector` wraps a `DDScannerRef` with internal locking; pooling avoids cross-thread contention.
    private static let detectorPool = Mutex<[NSDataDetector]>([])
    private static let maxPooledDetectors = 4

    private static func checkoutDetector() -> NSDataDetector? {
        if let cached = detectorPool.withLock({ $0.popLast() }) { return cached }
        return try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    }

    private static func returnDetector(_ detector: NSDataDetector?) {
        guard let detector else { return }
        detectorPool.withLock { pool in
            if pool.count < maxPooledDetectors { pool.append(detector) }
        }
    }

    public init(comment: GalleryComment, detector: NSDataDetector?) {
        self.comment = comment
        author = comment.author.trimmingCharacters(in: .whitespacesAndNewlines)
        blocks = CommentBlock.blocks(for: comment.contents, detector: detector)
        summary = comment.contents
            .filter { [.plainText, .linkedText].contains($0.type) }
            .compactMap(\.text)
            .joined(separator: " ")
            .split(whereSeparator: \.isNewline)
            .filter { !$0.allSatisfy(\.isWhitespace) }
            .joined(separator: "\n")
    }

    @concurrent
    public static func make(from comments: [GalleryComment]) async -> [CommentItem] {
        let detector = checkoutDetector()
        defer { returnDetector(detector) }
        return comments.map { CommentItem(comment: $0, detector: detector) }
    }
}

public nonisolated enum CommentBlock: Equatable, Sendable {
    case text(AttributedString)
    case images([CommentImage])

    static func blocks(for contents: [CommentContent], detector: NSDataDetector?) -> [CommentBlock] {
        contents.compactMap { content in
            switch content.type {
            case .plainText:
                content.text.map { .text(linkified($0, detector: detector)) }
            case .linkedText:
                content.text.map { text in
                    var string = AttributedString(text)
                    string.link = content.link
                    return .text(string)
                }
            case .singleLink:
                content.link.map { link in
                    var string = AttributedString(link.absoluteString)
                    string.link = link
                    return .text(string)
                }
            case .singleImg, .linkedImg, .doubleImg, .doubleLinkedImg:
                images(of: content).map(CommentBlock.images)
            }
        }
    }

    private static func images(of content: CommentContent) -> [CommentImage]? {
        guard let first = content.imgURL else { return nil }
        if let second = content.secondImgURL {
            let linked = content.link != nil && content.secondLink != nil
            return [
                CommentImage(imageURL: first, link: linked ? content.link : nil),
                CommentImage(imageURL: second, link: linked ? content.secondLink : nil)
            ]
        }
        return [CommentImage(imageURL: first, link: content.link)]
    }

    private static func linkified(_ text: String, detector: NSDataDetector?) -> AttributedString {
        var string = AttributedString(text)
        guard let detector, text.utf8.contains(UInt8(ascii: ".")) || text.contains("://") else { return string }
        let range = NSRange(text.startIndex..., in: text)
        for match in detector.matches(in: text, range: range) {
            guard let url = match.url, let textRange = Range(match.range, in: text),
                  let lower = AttributedString.Index(textRange.lowerBound, within: string),
                  let upper = AttributedString.Index(textRange.upperBound, within: string)
            else { continue }
            string[lower..<upper].link = url
        }
        return string
    }
}

public nonisolated struct CommentImage: Equatable, Sendable {
    public let imageURL: URL
    public let link: URL?
}

// MARK: - Comments screen model

/// Comments screen model adding composing/editing, voting, link handling and target scrolling.
@Observable
public final class CommentsModel {
    public let detail: GalleryDetailModel

    public private(set) var scrollTarget: String?
    public private(set) var highlightedCommentID: String?
    public private(set) var highlightOpacity: Double = 1
    public private(set) var linkState: LinkState?
    public private(set) var submitError: AppError?
    public var composer: CommentComposer?

    public enum LinkState: Equatable, Sendable {
        case resolving
        case failed(AppError)
    }

    @ObservationIgnored private var pendingScrollTarget: String?
    @ObservationIgnored private var linkGeneration = 0
    @ObservationIgnored private let tasks = ModelTasks()

    @ObservationIgnored @Dependency(\.ehClient) private var client
    @ObservationIgnored @Dependency(\.database) private var database
    @ObservationIgnored @Dependency(\.applicationClient) private var application
    @ObservationIgnored @Dependency(\.settings) private var settings
    @ObservationIgnored @Dependency(\.continuousClock) private var clock

    public init(detail: GalleryDetailModel, scrollTo commentID: String? = nil) {
        self.detail = detail
        pendingScrollTarget = commentID
    }

    public var comments: [CommentItem] { detail.comments }
    /// Pre-sorted with the uploader's comment first so views never reallocate on every `body`.
    public var commentsUploaderFirst: [CommentItem] { detail.commentsUploaderFirst }
    public var canCompose: Bool { detail.isLoggedIn }

    public var isScrollTargetReady: Bool {
        guard let pendingScrollTarget else { return false }
        return detail.comments.contains { $0.id == pendingScrollTarget }
    }

    public func scrollToTarget() async {
        guard isScrollTargetReady, let target = pendingScrollTarget else { return }
        pendingScrollTarget = nil
        do {
            try await clock.sleep(for: .milliseconds(750))
            scrollTarget = target
            highlightedCommentID = target
            highlightOpacity = 0.25
            try await clock.sleep(for: .milliseconds(500))
            highlightOpacity = 1
            try await clock.sleep(for: .milliseconds(750))
        } catch {
            highlightOpacity = 1
        }
        highlightedCommentID = nil
        scrollTarget = nil
    }

    public func compose() {
        guard canCompose else { return }
        submitError = nil
        composer = .new
    }

    public func edit(_ item: CommentItem) {
        guard item.comment.editable else { return }
        submitError = nil
        composer = .edit(commentID: item.id, text: item.comment.plainTextContent)
    }

    public func submit(_ text: String, for composer: CommentComposer) {
        self.composer = nil
        Task { _ = await submitAndWait(text, for: composer) }
    }

    public func submitAndWait(_ text: String, for composer: CommentComposer) async -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if case .edit(_, let original) = composer,
           trimmed == original.trimmingCharacters(in: .whitespacesAndNewlines) {
            submitError = nil
            self.composer = nil
            return true
        }
        submitError = nil
        let succeeded: Bool = switch composer {
        case .new: await detail.postCommentAndWait(trimmed)
        case .edit(let commentID, _): await detail.editCommentAndWait(id: commentID, text: trimmed)
        }
        if succeeded {
            self.composer = nil
        } else {
            submitError = detail.operationError ?? .unknown
        }
        return succeeded
    }

    public func vote(_ item: CommentItem, up: Bool) {
        guard item.comment.votable else { return }
        detail.voteComment(id: item.id, vote: up ? 1 : -1)
    }

    public func openLink(_ link: URL, on stack: StackRouter) {
        guard EhURL.isHandleable(link), let gid = EhURL.galleryID(of: link) else {
            Task { [application] in _ = await application.openURL(link) }
            return
        }
        let redirection = LinkRedirection(settings: settings)
        let url = redirection.redirect(link)
        let analysis = EhURL.analyze(url)
        linkGeneration += 1
        let generation = linkGeneration
        tasks.run("link") { [weak self, database, client] in
            if let stored = try? await database.gallery(gid: gid) {
                guard !Task.isCancelled, self?.linkGeneration == generation else { return }
                self?.linkState = nil
                self?.open(redirection.redirect(stored), analysis: analysis, on: stack)
                return
            }
            guard !Task.isCancelled, self?.linkGeneration == generation else { return }
            self?.linkState = .resolving
            let outcome = await Outcome.of { try await client.gallery(from: url) }
            // Monotonic generation prevents a cancelled older link from clearing a newer link's `.resolving` HUD.
            guard let self, linkGeneration == generation else { return }
            switch outcome {
            case .success(let gallery):
                linkState = nil
                open(gallery, analysis: analysis, on: stack)
            case .failure(let error):
                linkState = .failed(error)
            case .cancelled:
                linkState = nil
            }
        }
    }

    public func dismissLinkState() {
        if case .failed = linkState { linkState = nil }
    }

    private func open(_ gallery: Gallery, analysis: EhLinkAnalysis, on stack: StackRouter) {
        var intent: DetailIntent?
        if let page = analysis.pageIndex {
            Task { [database] in try? await database.updateReadingProgress(gid: gallery.gid, progress: page) }
            intent = .read(page: page)
        } else if let commentID = analysis.commentID {
            intent = .comments(scrollTo: commentID)
        }
        stack.push(.detail(gallery, intent: intent))
    }
}

public enum CommentComposer: Identifiable, Hashable, Sendable {
    case new
    case edit(commentID: String, text: String)

    public var id: Self { self }

    public var initialText: String {
        switch self {
        case .new: ""
        case .edit(_, let text): text
        }
    }

    public var isEditing: Bool {
        if case .edit = self { true } else { false }
    }
}
