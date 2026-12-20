import Dependencies
import EhCore
import EhModels
import EhNetworking
import Foundation
import Observation

// MARK: - Archives sheet

/// Hentai@Home archive options and account funds.
@Observable
public final class ArchivesModel {
    public let gallery: Gallery
    public let archiveURL: URL

    public private(set) var archives: [GalleryArchive.HathArchive] = []
    public private(set) var loadingState: LoadingState = .idle
    public private(set) var selection: ArchiveResolution?
    public private(set) var selectionCount = 0
    public private(set) var download: DownloadState?
    public private(set) var feedback: OperationFeedback?

    public enum DownloadState: Equatable, Sendable {
        case communicating
        case finished(DownloadResult)
    }

    public enum DownloadResult: Equatable, Sendable {
        case success(message: String)
        case hathClientNotFound
        case hathClientNotOnline
        case invalidResolution
        case failed(AppError)

        public var isSuccess: Bool {
            if case .success = self { true } else { false }
        }
    }

    @ObservationIgnored private var feedbackCounter = FeedbackCounter()
    @ObservationIgnored private let tasks = ModelTasks()

    @ObservationIgnored @Dependency(\.ehClient) private var client
    @ObservationIgnored @Dependency(\.userStore) private var userStore

    public init(gallery: Gallery, archiveURL: URL) {
        self.gallery = gallery
        self.archiveURL = archiveURL
    }

    public func load() async {
        guard !loadingState.isLoading else { return }
        loadingState = .loading
        let outcome = await Outcome.of { [client, archiveURL] in try await client.archive(archiveURL: archiveURL) }
        switch outcome {
        case .cancelled:
            loadingState = .idle
        case .failure(let error):
            loadingState = .failed(error)
        case .success(let info) where info.archive.hathArchives.isEmpty:
            loadingState = .failed(.notFound)
        case .success(let info):
            archives = info.archive.hathArchives
            loadingState = .idle
            if let funds = info.funds {
                userStore.updateGalleryFunds(galleryPoints: funds.galleryPoints, credits: funds.credits)
            } else if client.cookies.isSameAccount, let galleryURL = gallery.galleryURL {
                await loadFunds(galleryURL: galleryURL)
            }
        }
    }

    public func retry() {
        tasks.run("load") { [weak self] in await self?.load() }
    }

    private func loadFunds(galleryURL: URL) async {
        let outcome = await Outcome.of { [client] in try await client.archiveFunds(galleryURL: galleryURL) }
        if case .success(let funds) = outcome {
            userStore.updateGalleryFunds(galleryPoints: funds.galleryPoints, credits: funds.credits)
        }
    }

    public func select(_ archive: GalleryArchive.HathArchive) {
        guard archive.isValid else { return }
        selection = archive.resolution
        selectionCount += 1
    }

    public func sendDownloadCommand() {
        guard let resolution = selection, download != .communicating else { return }
        download = .communicating
        tasks.run("download") { [weak self, client, archiveURL] in
            let outcome = await Outcome.of {
                try await client.sendDownloadCommand(archiveURL: archiveURL, resolution: resolution)
            }
            self?.finishDownload(outcome)
        }
    }

    public func dismissDownloadResult() {
        if case .finished = download { download = nil }
    }

    private func finishDownload(_ outcome: Outcome<String>) {
        let result: DownloadResult
        switch outcome {
        case .cancelled:
            download = nil
            return
        case .failure(let error):
            result = .failed(error)
        case .success(let message):
            result = Self.result(for: message)
        }
        download = .finished(result)
        feedback = feedbackCounter.next(result.isSuccess ? .success : .failure)
    }

    static func result(for message: String) -> DownloadResult {
        switch message {
        case "You must have a H@H client assigned to your account to use this feature.":
            .hathClientNotFound
        case "Your H@H client appears to be offline. Turn it on, then try again.":
            .hathClientNotOnline
        case "The requested gallery cannot be downloaded with the selected resolution.":
            .invalidResolution
        default:
            .success(message: message)
        }
    }
}

// MARK: - Torrents sheet

/// Gallery torrents sheet: list, magnet copy and `.torrent` file sharing.
@Observable
public final class TorrentsModel {
    public let gid: String
    public let token: String
    public let galleryURL: URL?

    public private(set) var torrents: [GalleryTorrent] = []
    public private(set) var loadingState: LoadingState = .idle
    public private(set) var copyCount = 0
    public private(set) var isDownloadingShare = false
    public private(set) var shareError: AppError?
    public private(set) var shareErrorCount = 0
    public var sharedFile: SharedFile?

    public struct SharedFile: Identifiable, Hashable, Sendable {
        public let url: URL
        public var id: URL { url }
    }

    @ObservationIgnored private let directory: URL
    @ObservationIgnored private let tasks = ModelTasks()

    @ObservationIgnored @Dependency(\.ehClient) private var client
    @ObservationIgnored @Dependency(\.clipboardClient) private var clipboard

    public init(gid: String, token: String, galleryURL: URL?, directory: URL = .cachesDirectory) {
        self.gid = gid
        self.token = token
        self.galleryURL = galleryURL
        self.directory = directory
    }

    public func load() async {
        guard !loadingState.isLoading else { return }
        loadingState = .loading
        let outcome = await Outcome.of { [client, gid, token, galleryURL] in
            try await client.torrents(gid: gid, token: token, galleryURL: galleryURL)
        }
        switch outcome {
        case .cancelled:
            loadingState = .idle
        case .failure(let error):
            loadingState = .failed(error)
        case .success(let torrents) where torrents.isEmpty:
            loadingState = .failed(.notFound)
        case .success(let torrents):
            self.torrents = torrents
            loadingState = .idle
        }
    }

    public func retry() {
        tasks.run("load") { [weak self] in await self?.load() }
    }

    public func copyMagnet(of torrent: GalleryTorrent) {
        clipboard.copyText(torrent.magnetURL)
        copyCount += 1
    }

    public func shareFile(of torrent: GalleryTorrent) {
        guard !isDownloadingShare else { return }
        isDownloadingShare = true
        shareError = nil
        tasks.run("download") { [weak self, client, directory] in
            let outcome = await Outcome.of { try await client.data(from: torrent.torrentURL) }
            guard let self else { return }
            switch outcome {
            case .cancelled:
                isDownloadingShare = false
            case .failure(let error):
                isDownloadingShare = false
                shareError = error
                shareErrorCount += 1
            case .success(let data) where data.isEmpty:
                isDownloadingShare = false
                shareError = .notFound
                shareErrorCount += 1
            case .success(let data):
                do {
                    let url = try await Self.save(data, hash: torrent.hash, in: directory)
                    isDownloadingShare = false
                    sharedFile = SharedFile(url: url)
                } catch {
                    isDownloadingShare = false
                    shareError = .unknown
                    shareErrorCount += 1
                }
            }
        }
    }

    @concurrent
    nonisolated private static func save(_ data: Data, hash: String, in directory: URL) async throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("\(hash).torrent")
        try data.write(to: url, options: .atomic)
        return url
    }
}

// MARK: - Gallery infos

/// Gallery metadata detail screen with copy support.
@Observable
public final class GalleryInfosModel {
    public let gallery: Gallery
    public let detail: GalleryDetail
    public private(set) var copyCount = 0

    @ObservationIgnored @Dependency(\.clipboardClient) private var clipboard
    @ObservationIgnored @Dependency(\.settings) private var settings

    public init(gallery: Gallery, detail: GalleryDetail) {
        self.gallery = gallery
        self.detail = detail
    }

    public var torrentURL: URL {
        EhRequestBuilder(host: settings.galleryHost).galleryTorrentsURL(gid: gallery.gid, token: gallery.token)
    }

    public func copy(_ text: String) {
        clipboard.copyText(text)
        copyCount += 1
    }
}
