import EhModels
import EhParser
import Foundation

// MARK: Lists & account

extension EhClient {
    public func galleryList(_ request: @Sendable (EhRequestBuilder) -> URLRequest) async throws -> GalleryListPage {
        try await perform { builder in
            let outgoing = request(builder)
            let data = try await body(outgoing)
            let document = try Parser.htmlDocument(data: data)
            let isFavorites = outgoing.url?.path == builder.favoritesURL.path
            return GalleryListPage(
                galleries: try Parser.parseGalleries(doc: document),
                pageNumber: Parser.parsePageNum(doc: document),
                favoriteMarks: Parser.parseFavoriteMarks(doc: document),
                sortOrder: isFavorites ? Parser.parseFavoritesSortOrder(doc: document) : nil,
                folders: isFavorites ? Parser.parseFavoriteFolders(doc: document) : []
            )
        }
    }

    public func login(username: String, password: String) async throws {
        try await perform { builder in
            let response = try await send(builder.login(username: username, password: password))
            if ResponseClassifier.isChallenge(response) { throw AppError.challenged }
            cookies.setCredentials(response: response.response)
            guard cookies.didLogin else { throw AppError.loginNotAccepted }
        }
    }

    public func fetchIgneous() async throws {
        try await perform { _ in
            let response = try await send(RequestEncoding.get(EhEndpoints.exhentai))
            cookies.setCredentials(response: response.response)
            guard !cookies.hasExhentaiLogin else { return }
            cookies.removeYay()
            throw ResponseClassifier.isChallenge(response) ? AppError.challenged : AppError.exhentaiAccessDenied
        }
    }

    public func verifyEhProfile() async throws -> VerifyEhProfileResponse {
        try await perform { builder in
            let data = try await body(builder.uConfigURL)
            return try Parser.parseProfileIndex(doc: Parser.htmlDocument(data: data))
        }
    }

    public func ehProfile(
        action: EhProfileAction?, name: String? = nil, set: Int? = nil
    ) async throws -> EhSetting {
        try await perform { try await ehSetting($0.ehProfile(action: action, name: name, set: set)) }
    }

    public func ehSetting() async throws -> EhSetting {
        try await perform { try await ehSetting(RequestEncoding.get($0.uConfigURL)) }
    }

    public func submitEhSetting(_ ehSetting: EhSetting) async throws -> EhSetting {
        try await perform { try await self.ehSetting($0.submitEhSettingChanges(ehSetting)) }
    }

    public func favoriteCategories() async throws -> [Int: String] {
        try await perform { builder in
            let data = try await body(builder.uConfigURL)
            return try Parser.parseFavoriteCategories(doc: Parser.htmlDocument(data: data))
        }
    }

    public func greeting() async throws -> Greeting {
        try await perform { _ in
            let data = try await body(EhEndpoints.news)
            return try Parser.parseGreeting(doc: Parser.htmlDocument(data: data))
        }
    }

    private func ehSetting(_ request: URLRequest) async throws -> EhSetting {
        let data = try await body(request)
        return try Parser.parseEhSetting(doc: Parser.htmlDocument(data: data))
    }
}

// MARK: Gallery

extension EhClient {
    public func galleryDetail(gid: String, galleryURL: URL) async throws -> GalleryDetailResponse {
        try await onExhentaiWhenAbsent(galleryURL) { url in
            try await perform(function: "galleryDetail(gid:galleryURL:)") { builder in
                let data = try await body(builder.galleryDetail(galleryURL: url))
                let document = try Parser.htmlDocument(data: data, recoversInvalidUTF8: true)
                var response = try Parser.parseGalleryDetailResponse(doc: document, gid: gid)
                response.galleryURL = url
                return response
            }
        }
    }

    public func gallery(from url: URL) async throws -> Gallery {
        try await onExhentaiWhenAbsent(url) { link in
            try await perform(function: "gallery(from:)") { _ in
                var galleryURL = link
                if EhURL.analyze(link).isGalleryImageURL {
                    let data = try await body(link)
                    let document = try Parser.htmlDocument(data: data)
                    do {
                        galleryURL = try Parser.parseGalleryURL(doc: document)
                    } catch {
                        throw Parser.parseGalleryNotice(doc: document) ?? error
                    }
                }
                let data = try await body(galleryURL)
                let document = try Parser.htmlDocument(data: data)
                guard let gallery = Parser.parseGallery(doc: document, galleryURL: galleryURL) else {
                    throw Parser.parseGalleryNotice(doc: document) ?? AppError.parseFailed
                }
                return gallery
            }
        }
    }

    public func archive(archiveURL: URL) async throws -> ArchiveInfo {
        try await perform { _ in
            let data = try await body(archiveURL)
            let response = try Parser.parseGalleryArchiveResponse(doc: Parser.htmlDocument(data: data))
            let funds = response.galleryPoints.flatMap { points in
                response.credits.map { GalleryFunds(galleryPoints: points, credits: $0) }
            }
            return ArchiveInfo(archive: response.archive, funds: funds)
        }
    }

    public func archiveFunds(galleryURL: URL) async throws -> GalleryFunds {
        try await perform { builder in
            guard let detailRequest = builder.galleryArchiveFunds(galleryURL: galleryURL) else {
                throw AppError.unknown
            }
            let archiveURL = try await archiveURL(detailRequest)
            let data = try await body(archiveURL)
            let (galleryPoints, credits) = try Parser.parseCurrentFunds(doc: Parser.htmlDocument(data: data))
            return GalleryFunds(galleryPoints: galleryPoints, credits: credits)
        }
    }

    public func sendDownloadCommand(archiveURL: URL, resolution: ArchiveResolution) async throws -> String {
        try await perform { builder in
            let request = builder.sendDownloadCommand(archiveURL: archiveURL, resolution: resolution.parameter)
            let data = try await body(request)
            return try Parser.parseDownloadCommandResponse(doc: Parser.htmlDocument(data: data))
        }
    }

    public func torrents(gid: String, token: String, galleryURL: URL?) async throws -> [GalleryTorrent] {
        try await perform(siteOf: galleryURL) { builder in
            let data = try await body(builder.galleryTorrents(gid: gid, token: token))
            return Parser.parseGalleryTorrents(doc: try Parser.htmlDocument(data: data))
        }
    }

    public func previewPage(galleryURL: URL, pageNumber: Int) async throws -> PreviewPage {
        try await onExhentaiWhenAbsent(galleryURL) { url in
            try await perform(function: "previewPage(galleryURL:pageNumber:)") { builder in
                let data = try await body(builder.galleryPreviewPage(galleryURL: url, pageNum: pageNumber))
                return try Parser.parsePreviewPage(doc: Parser.htmlDocument(data: data))
            }
        }
    }

    public func data(from url: URL) async throws -> Data {
        try await perform { _ in try await send(RequestEncoding.get(url)).data }
    }

    private func onExhentaiWhenAbsent<Value>(
        _ galleryURL: URL, _ load: (URL) async throws -> Value
    ) async throws -> Value {
        do {
            return try await load(galleryURL)
        } catch AppError.notOnEhentai {
            guard cookies.hasExhentaiLogin,
                  let exhentaiURL = EhURL.replacingHost(of: galleryURL, with: .exhentai)
            else { throw AppError.notOnEhentai }
            do {
                return try await load(exhentaiURL)
            } catch let error as AppError where error.isAccessRefusal {
                throw AppError.notOnEhentai
            }
        }
    }

    private func archiveURL(_ request: URLRequest) async throws -> URL {
        let data = try await body(request)
        return try Parser.parseArchiveURL(doc: Parser.htmlDocument(data: data))
    }
}

// MARK: Gallery operations

extension EhClient {
    public func addFavorite(gid: String, token: String, category: Int, galleryURL: URL?) async throws {
        try await perform(siteOf: galleryURL) {
            try await fire($0.favorGallery(gid: gid, token: token, favIndex: category))
        }
    }

    public func removeFavorite(gid: String, galleryURL: URL?) async throws {
        try await perform(siteOf: galleryURL) { try await fire($0.unfavorGallery(gid: gid)) }
    }

    public func rate(gid: String, token: String, apiKey: String, rating: Int, galleryURL: URL?) async throws {
        try await perform(siteOf: galleryURL) { builder in
            try await fire(builder.rateGallery(
                apiuid: memberID(for: builder.host), apikey: apiKey, gid: number(gid), token: token, rating: rating
            ))
        }
    }

    public func postComment(_ content: String, galleryURL: URL) async throws {
        try await perform { try await fire($0.commentGallery(content: content, galleryURL: galleryURL)) }
    }

    public func editComment(id commentID: String, content: String, galleryURL: URL) async throws {
        try await perform {
            try await fire($0.editGalleryComment(commentID: commentID, content: content, galleryURL: galleryURL))
        }
    }

    public func voteComment(
        gid: String, token: String, commentID: String, apiKey: String, vote: Int, galleryURL: URL?
    ) async throws {
        try await perform(siteOf: galleryURL) { builder in
            try await fire(builder.voteGalleryComment(
                apiuid: memberID(for: builder.host), apikey: apiKey, gid: number(gid), token: token,
                commentID: number(commentID), commentVote: vote
            ))
        }
    }

    public func voteTag(
        gid: String, token: String, tag: String, apiKey: String, vote: Int, galleryURL: URL?
    ) async throws {
        try await perform(siteOf: galleryURL) { builder in
            try await fire(builder.voteGalleryTag(
                apiuid: memberID(for: builder.host), apikey: apiKey, gid: number(gid), token: token,
                tag: tag, vote: vote
            ))
        }
    }
}

// MARK: Reader & tag translation

extension EhClient {
    public func pageImage(pageLink: URL, index: Int) async throws -> PageImage {
        try await perform { _ in
            let data = try await body(pageLink)
            return try Self.pageImage(data: data, index: index)
        }
    }

    public func refetchPageImage(index: Int, pageLink link: URL, storedImageURL: URL) async throws -> PageImage {
        try await perform(siteOf: link) { builder in
            let first = try await viewerPage(link, index: index)
            let reload = try await send(builder.galleryNormalImageURLRefetch(
                thumbnailURL: link, skipServerIdentifier: first.skipServerIdentifier
            ))
            let reloaded = try Self.pageImage(data: reload.data, index: index)
            cookies.setSkipServer(response: reload.response, host: builder.host)
            let chosen = Parser.refetchedImageURL(
                first: first.image.imageURL, reloaded: reloaded.imageURL, storedImageURL: storedImageURL
            )
            return chosen == first.image.imageURL ? first.image : reloaded
        }
    }

    public func mpvKeys(mpvURL: URL) async throws -> MPVKeys {
        try await perform { _ in
            let data = try await body(mpvURL)
            let (mpvKey, imageKeys) = try Parser.parseMPVKeys(doc: Parser.htmlDocument(data: data))
            return MPVKeys(mpvKey: mpvKey, imageKeys: imageKeys)
        }
    }

    public func mpvPageImage(
        gid: String, index: Int, mpvKey: String, imageKey: String, mpvURL: URL?, skipServerIdentifier: String? = nil
    ) async throws -> MPVPageImage {
        try await perform(siteOf: mpvURL) { builder in
            let request = builder.galleryMPVImageURL(
                gid: try number(gid), index: index, mpvKey: mpvKey, mpvImageKey: imageKey,
                skipServerIdentifier: skipServerIdentifier
            )
            let data = try await body(request)
            let (imageURL, originalImageURL, identifier) = try Parser.parseGalleryMPVImageURL(
                data: data, host: builder.host
            )
            return MPVPageImage(
                image: PageImage(index: index, imageURL: imageURL, originalImageURL: originalImageURL),
                skipServerIdentifier: identifier
            )
        }
    }

    public func tagTranslationReleaseDate(
        language: TranslatableLanguage, after updatedDate: Date
    ) async throws -> Date {
        try await perform { _ in
            let data = try await body(EhEndpoints.tagTranslatorRelease(language: language))
            return try Parser.parseTagTranslatorReleaseDate(data: data, updatedDate: updatedDate)
        }
    }

    public func tagTranslations(language: TranslatableLanguage) async throws -> [String: TagTranslation] {
        try await perform { _ in
            let data = try await body(EhEndpoints.tagTranslatorDownload(language: language))
            return try Parser.parseTagTranslations(data: data)
        }
    }

    private func viewerPage(_ link: URL, index: Int) async throws -> (image: PageImage, skipServerIdentifier: String) {
        let data = try await body(link)
        let document = try Parser.htmlDocument(data: data)
        let identifier = try Parser.parseSkipServerIdentifier(doc: document)
        let (_, imageURL, originalImageURL) = try Parser.parseGalleryNormalImageURL(doc: document, index: index)
        return (PageImage(index: index, imageURL: imageURL, originalImageURL: originalImageURL), identifier)
    }

    private static func pageImage(data: Data, index: Int) throws -> PageImage {
        let document = try Parser.htmlDocument(data: data)
        let (_, imageURL, originalImageURL) = try Parser.parseGalleryNormalImageURL(doc: document, index: index)
        return PageImage(index: index, imageURL: imageURL, originalImageURL: originalImageURL)
    }
}
