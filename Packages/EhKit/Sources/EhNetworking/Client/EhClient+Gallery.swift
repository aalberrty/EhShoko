import EhModels
import EhParser
import Foundation

extension EhClient {
    /// The gallery page with all comments: detail, tags, comments, the API key, the daily
    /// greeting when the page carries one, and the gallery's first preview page (thumbnails
    /// and viewer links), which this page is.
    ///
    /// Loaded from exhentai.org when e-hentai.org does not show the gallery
    /// (`onExhentaiWhenAbsent`); the response's `galleryURL` says which address answered.
    public func galleryDetail(gid: String, galleryURL: URL) async throws -> GalleryDetailResponse {
        try await onExhentaiWhenAbsent(galleryURL) { url in
            try await detailPage(gid: gid, galleryURL: url)
        }
    }

    /// Resolves a gallery link or an image-page link (deep link, clipboard, comment link)
    /// to its gallery.
    ///
    /// An image-page link is loaded first to find its gallery URL; the gallery page is then
    /// loaded plainly (without `hc=1`). Throws the page's notice (a removal, a copyright claim)
    /// when it shows one, else `AppError.parseFailed` when that page is not a gallery, where
    /// legacy failed with `.unknown`.
    ///
    /// A link to a gallery e-hentai.org does not show is followed on exhentai.org when ExHentai
    /// is signed in (`onExhentaiWhenAbsent`); the gallery then carries its exhentai.org address.
    public func gallery(from url: URL) async throws -> Gallery {
        try await onExhentaiWhenAbsent(url) { link in
            try await perform(function: "gallery(from:)") { builder in
                var galleryURL = link
                if EhURL.analyze(link).isGalleryImageURL {
                    let data = try await body(builder.galleryReverse(url: link))
                    let document = try Parser.htmlDocument(data: data)
                    do {
                        galleryURL = try Parser.parseGalleryURL(doc: document)
                    } catch {
                        throw Parser.parseGalleryNotice(doc: document) ?? error
                    }
                }
                let data = try await body(builder.galleryReverse(url: galleryURL))
                let document = try Parser.htmlDocument(data: data)
                guard let gallery = Parser.parseGallery(doc: document, galleryURL: galleryURL)
                else { throw Parser.parseGalleryNotice(doc: document) ?? AppError.parseFailed }
                return gallery
            }
        }
    }

    /// Runs `load` on the gallery's address and, when e-hentai.org does not show the gallery
    /// (`AppError.notOnEhentai`) and the cookies hold an ExHentai login, again on the same
    /// gallery's exhentai.org address. A refusal there leaves `notOnEhentai`; anything else
    /// ExHentai says (a removal, a ban, a network failure) is what it is. The one place that
    /// moves a gallery to ExHentai: callers keep the address the answer came from.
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

    private func detailPage(gid: String, galleryURL: URL) async throws -> GalleryDetailResponse {
        try await perform(function: "galleryDetail(gid:galleryURL:)") { builder in
            let data = try await body(builder.galleryDetail(galleryURL: galleryURL))
            // Some galleries carry invalid UTF-8 in their titles or comments.
            let document = try Parser.htmlDocument(data: data, recoversInvalidUTF8: true)
            var response = try Parser.parseGalleryDetailResponse(doc: document, gid: gid)
            response.galleryURL = galleryURL
            return response
        }
    }

    public func archive(archiveURL: URL) async throws -> ArchiveInfo {
        try await perform { builder in
            let data = try await body(builder.galleryArchive(archiveURL: archiveURL))
            let document = try Parser.htmlDocument(data: data)
            let response = try Parser.parseGalleryArchiveResponse(doc: document)
            let funds = response.galleryPoints.flatMap { galleryPoints in
                response.credits.map { GalleryFunds(galleryPoints: galleryPoints, credits: $0) }
            }
            return ArchiveInfo(archive: response.archive, funds: funds)
        }
    }

    /// The account's funds, read through e-hentai.org when the archive page did not show them.
    ///
    /// Two steps, as in legacy: the gallery page on e-hentai.org for its archive URL, then
    /// that archive page for the funds. A gallery page without an archive link throws
    /// `AppError.notFound`. A gallery only on ExHentai has no page on e-hentai.org and fails
    /// with `notOnEhentai`; trying exhentai.org would not help, because its archive page is
    /// the one that did not show the funds.
    public func archiveFunds(galleryURL: URL) async throws -> GalleryFunds {
        try await perform { builder in
            guard let detailRequest = builder.galleryArchiveFunds(galleryURL: galleryURL)
            else { throw AppError.unknown }
            let archiveURL = try await archiveURL(detailRequest, gid: EhURL.galleryID(of: galleryURL) ?? "")

            let data = try await body(builder.galleryArchive(archiveURL: archiveURL))
            let document = try Parser.htmlDocument(data: data)
            let (galleryPoints, credits) = try Parser.parseCurrentFunds(doc: document)
            return GalleryFunds(galleryPoints: galleryPoints, credits: credits)
        }
    }

    /// Asks the user's Hentai@Home client to download an archive. Returns the server's message.
    public func sendDownloadCommand(
        archiveURL: URL, resolution: ArchiveResolution
    ) async throws -> String {
        try await perform { builder in
            let request = builder.sendDownloadCommand(archiveURL: archiveURL, resolution: resolution.parameter)
            let data = try await body(request)
            let document = try Parser.htmlDocument(data: data)
            return try Parser.parseDownloadCommandResponse(doc: document)
        }
    }

    /// The torrents page of the site of `galleryURL`, the gallery's address.
    public func torrents(gid: String, token: String, galleryURL: URL?) async throws -> [GalleryTorrent] {
        try await perform(siteOf: galleryURL) { builder in
            let data = try await body(builder.galleryTorrents(gid: gid, token: token))
            let document = try Parser.htmlDocument(data: data)
            return Parser.parseGalleryTorrents(doc: document)
        }
    }

    /// One page of the gallery's preview grid: the thumbnails and the links to the viewer pages
    /// of the gallery pages it lists, by 1-based page index. `pageNumber` is the 0-based
    /// preview page; page 0 is what `galleryDetail` already returned as `previewPage`.
    ///
    /// This is the only request for a preview page. The previews grid, the reader and the
    /// reader's slider all take both halves from it, so nobody fetches the page again for the
    /// half someone else kept. A link may be a multi-page-viewer URL (`EhURL.isMPVURL`), in
    /// which case the gallery is read through the MPV operations.
    ///
    /// Loaded from exhentai.org when e-hentai.org does not show the gallery
    /// (`onExhentaiWhenAbsent`), for a reader opened from an address saved before.
    public func previewPage(galleryURL: URL, pageNumber: Int) async throws -> PreviewPage {
        try await onExhentaiWhenAbsent(galleryURL) { url in
            try await perform(function: "previewPage(galleryURL:pageNumber:)") { builder in
                let data = try await body(builder.galleryPreviewPage(galleryURL: url, pageNum: pageNumber))
                let document = try Parser.htmlDocument(data: data)
                return try Parser.parsePreviewPage(doc: document)
            }
        }
    }

    /// Raw bytes of a URL (torrent files). Not a page, so the response is not classified.
    public func data(from url: URL) async throws -> Data {
        try await perform { builder in
            try await send(builder.data(url: url)).data
        }
    }
}

private extension EhClient {
    /// The archive link on a gallery page. Legacy failed the chain without a value (shown as
    /// `.unknown`) both when the page did not parse and when it had no link; this reports the
    /// parser's error and `notFound` respectively.
    func archiveURL(_ request: URLRequest, gid: String) async throws -> URL {
        let data = try await body(request)
        let document = try Parser.htmlDocument(data: data)
        guard let archiveURL = try Parser.parseGalleryDetail(doc: document, gid: gid).0.archiveURL
        else { throw AppError.notFound }
        return archiveURL
    }
}
