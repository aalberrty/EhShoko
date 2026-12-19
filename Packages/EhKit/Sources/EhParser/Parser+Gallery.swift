import EhModels
import Foundation

/// Everything read from a gallery detail page.
public struct GalleryDetailResponse: Sendable {
    public let detail: GalleryDetail
    public let state: GalleryState
    public let apiKey: String
    public let greeting: Greeting?
    public var galleryURL: URL?
    public var previewPage: PreviewPage { PreviewPage(previewURLs: state.previewURLs, pageURLs: state.thumbnailURLs) }
}

// MARK: Detail, Notice, API Key & Archive URL

extension Parser {
    /// The gallery a single image page (`/s/…`) belongs to.
    public static func parseGalleryURL(doc: HTMLDocument) throws -> URL {
        let url: URL? = doc.withHTML {
            $0.elem("div", cls: "sb")?.inner.firstTag(named: "a")?.attrDecoded("href").flatMap(URL.init(string:))
        }
        guard let url else { throw AppError.parseFailed }
        return url
    }

    public static func parseGalleryDetail(doc: HTMLDocument, gid: String) throws -> (GalleryDetail, GalleryState) {
        let parsed: DetailParser.Parsed? = doc.withHTML { root in
            var result: DetailParser.Parsed?
            root.eachElem("div", cls: "gm") {
                if result == nil { result = DetailParser.parseDetail(doc: doc, gmSlice: $0.inner, gid: gid) }
            }
            return result
        }
        if let parsed {
            let state = GalleryState(
                gid: gid, tags: parsed.tags, previewURLs: parsed.previewPage.previewURLs,
                previewConfig: try? DetailParser.parsePreviewConfig(doc: doc),
                comments: parseComments(doc: doc), thumbnailURLs: parsed.previewPage.pageURLs
            )
            return (parsed.detail, state)
        }
        if let notice = parseGalleryNotice(doc: doc) { throw notice }
        if let ban = parseBanInterval(doc: doc) { throw AppError.ipBanned(ban) }
        throw AppError.parseFailed
    }

    public static func parseGalleryDetailResponse(doc: HTMLDocument, gid: String) throws -> GalleryDetailResponse {
        let (detail, state) = try parseGalleryDetail(doc: doc, gid: gid)
        return GalleryDetailResponse(
            detail: detail, state: state, apiKey: try parseAPIKey(doc: doc), greeting: try? parseGreeting(doc: doc)
        )
    }

    public static func parseGallery(doc: HTMLDocument, galleryURL: URL) -> Gallery? {
        let parts = galleryURL.pathComponents
        guard parts.count >= 4, let (detail, _) = try? parseGalleryDetail(doc: doc, gid: parts[2]) else { return nil }
        return Gallery(
            gid: parts[2], token: parts[3], title: detail.title, rating: detail.rating, tags: [],
            category: detail.category, uploader: detail.uploader, pageCount: detail.pageCount,
            postedDate: detail.postedDate, coverURL: detail.coverURL, galleryURL: galleryURL
        )
    }

    public static func parseGalleryNotice(doc: HTMLDocument) -> AppError? {
        doc.withHTML { root in
            guard let reason = root.elem("div", cls: "d")?.inner.firstElement(named: "p")?.inner.textContent()
            else { return nil }
            return reason.between("copyright claim by ", and: ".Sorry about that.")
                .map { .copyrightClaim(String($0)) } ?? .expunged(reason)
        }
    }

    public static func parseAPIKey(doc: HTMLDocument) throws -> String {
        let found: String? = doc.withHTML { root in
            var apiKey: String?
            root.forEachElement(named: "script", where: { $0.attr("type")?.equalsASCII("text/javascript") == true }) {
                if let slice = $0.inner.between(";\nvar apikey = \"", and: "\";\nvar average_rating") {
                    apiKey = slice.rawString()
                }
            }
            return apiKey
        }
        guard let found else { throw AppError.parseFailed }
        return found
    }

    public static func parseArchiveURL(doc: HTMLDocument) throws -> URL {
        let found: URL? = doc.withHTML { root in
            let scope = root.elem("div", id: "gd5")?.inner ?? root
            var url: URL?
            scope.forEachElement(named: "a") { link in
                guard url == nil, let onClick = link.attrDecoded("onclick"),
                      let candidate = onClick.between("popUp('", and: "',"),
                      candidate.contains("archiver.php") || link.inner.textContent().contains("Archive Download")
                else { return }
                url = URL(string: String(candidate))
            }
            return url
        }
        if let found { return found }
        if let notice = parseGalleryNotice(doc: doc) { throw notice }
        if let ban = parseBanInterval(doc: doc) { throw AppError.ipBanned(ban) }
        throw AppError.parseFailed
    }
}

// MARK: DetailParser

enum DetailParser {
    struct Parsed {
        let detail: GalleryDetail
        let tags: [GalleryTag]
        let previewPage: PreviewPage
    }

    static func parseDetail(doc: HTMLDocument, gmSlice: HTMLSlice, gid: String) -> Parsed? {
        guard let gd3 = gmSlice.elem("div", id: "gd3")?.inner,
              let gd4 = gmSlice.elem("div", id: "gd4")?.inner,
              let gd5 = gmSlice.elem("div", id: "gd5")?.inner,
              let gdd = gd3.elem("div", id: "gdd")?.inner,
              let gdr = gd3.elem("div", id: "gdr")?.inner,
              let gdf = gd3.elem("div", id: "gdf")?.inner
        else { return nil }
        guard let coverSlice = gmSlice.elem("div", id: "gd1")?.inner.between("url(", and: ")"),
              let coverURL = URL(string: coverSlice.decodedString()),
              let previewPage = try? Parser.parsePreviewPage(doc: doc),
              let arcAndTor = parseArcAndTor(in: gd5),
              let info = parseInfoPanel(in: gdd)
        else { return nil }
        return buildParsed(
            gid: gid, gmSlice: gmSlice, gd3: gd3, gdr: gdr, gdf: gdf, coverURL: coverURL,
            tags: parseGalleryTags(in: gd4), previewPage: previewPage, arcAndTor: arcAndTor, info: info
        )
    }

    private static func buildParsed(
        gid: String, gmSlice: HTMLSlice, gd3: HTMLSlice, gdr: HTMLSlice, gdf: HTMLSlice,
        coverURL: URL, tags: [GalleryTag], previewPage: PreviewPage, arcAndTor: (URL?, Int), info: [String]
    ) -> Parsed? {
        guard let visibility = try? parseVisibility(value: info[2]),
              let sizeCount = Float(info[4]), let pageCount = Int(info[6]), let favCount = Int(info[7]),
              let language = Language(rawValue: info[3]), let postedDate = DateParse.publishDate(info[0])
        else { return nil }
        guard let engTitle = gmSlice.elem("h1", id: "gn")?.inner.textContent(),
              let uploader = parseUploader(in: gd3),
              let (imgRating, textRating, hasUserRating) = parseRating(in: gdr),
              let ratingCount = Int(gdr.elem("span", id: "rating_count")?.inner.textContent() ?? ""),
              let category = EhModels.Category(rawValue: gd3.elem("div", id: "gdc")?.inner.textContent() ?? "")
        else { return nil }
        let gjText = gmSlice.elem("h1", id: "gj")?.inner.textContent()
        let isFav = gdf.elem("a", id: "favoritelink")?.inner.textContent().contains("Add to Favorites") == false
        let detail = GalleryDetail(
            gid: gid, title: engTitle, jpnTitle: gjText?.isEmpty != false ? nil : gjText,
            isFavorited: isFav, visibility: visibility, rating: hasUserRating ? textRating ?? 0.0 : imgRating,
            userRating: hasUserRating ? imgRating : 0.0, ratingCount: ratingCount,
            category: category, language: language, uploader: uploader, postedDate: postedDate,
            coverURL: coverURL, archiveURL: arcAndTor.0, parentURL: parseHTTPURL(info[1]),
            favoritedCount: favCount, pageCount: pageCount, sizeCount: sizeCount,
            sizeType: info[5], torrentCount: arcAndTor.1
        )
        return Parsed(detail: detail, tags: tags, previewPage: previewPage)
    }

    private static func parseHTTPURL(_ value: String) -> URL? {
        (value.hasPrefix("https://") || value.hasPrefix("http://")) && !value.contains(where: \.isWhitespace)
            ? URL(string: value) : nil
    }

    static func parsePreviewConfig(doc: HTMLDocument) throws -> PreviewConfig {
        let isLarge = try Parser.parsePreviewMode(doc: doc) == "gt200"
        let gpcText = doc.withHTML { $0.elem("p", cls: "gpc")?.inner.textContent() }
        guard let countStr = gpcText?.between("Showing 1 - ", and: " of "), let count = Int(countStr)
        else { throw AppError.parseFailed }
        let factor = isLarge ? 1 : 2
        let rows = switch count {
        case _ where count <= 20 * factor: 4
        case _ where count <= 40 * factor: 8
        case _ where count <= 100 * factor: 20
        case _ where count <= 200 * factor: 40
        default: 4
        }
        return isLarge ? .large(rows: rows) : .normal(rows: rows)
    }

    static func parseGalleryTags(doc: HTMLDocument) -> [GalleryTag] { doc.withHTML(parseGalleryTags(in:)) }

    static func parseGalleryTags(in slice: HTMLSlice) -> [GalleryTag] {
        var tags = [GalleryTag]()
        slice.forEachElement(named: "tr") { row in
            guard let tcText = row.inner.elem("td", cls: "tc")?.inner.textContent() else { return }
            let namespace = String(tcText.dropLast())
            var contents = [GalleryTag.Content]()
            row.inner.forEachElement(named: "div") { div in
                guard let anchor = div.inner.firstTag(named: "a") else { return }
                let aClass = anchor.attr("class")?.rawString() ?? ""
                var text = div.inner.textContent()
                if let range = text.range(of: " | ") { text = String(text[..<range.lowerBound]) }
                contents.append(.init(
                    rawNamespace: namespace, text: text, isVotedUp: aClass == "tup", isVotedDown: aClass == "tdn",
                    backgroundColor: nil, isWeak: isWeakTag(divClass: div.attr("class")?.rawString())
                ))
            }
            tags.append(.init(rawNamespace: namespace, contents: contents))
        }
        return tags
    }

    static func isWeakTag(divClass: String?) -> Bool {
        divClass?.split(separator: " ").contains { $0 == "gtl" || $0 == "gtw" } ?? false
    }

    static func parseArcAndTor(in gd5: HTMLSlice) -> (URL?, Int)? {
        var archiveURL: URL?
        var torrentCount: Int?
        gd5.eachElem("p", cls: "g2 gsp") { if archiveURL == nil { archiveURL = parseArchiveLink(in: $0.inner) } }
        gd5.eachElem("p", cls: "g2") { para in
            if let text = para.inner.firstElement(named: "a")?.inner.textContent(),
               let num = text.between("Torrent Download (", and: ")")
            {
                torrentCount = Int(num)
            }
            if archiveURL == nil { archiveURL = parseArchiveLink(in: para.inner) }
        }
        return torrentCount.map { (archiveURL, $0) }
    }

    private static func parseArchiveLink(in slice: HTMLSlice) -> URL? {
        guard let link = slice.firstElement(named: "a"), link.inner.textContent().contains("Archive Download"),
              let urlStr = link.attrDecoded("onclick")?.between("popUp('", and: "',")
        else { return nil }
        return URL(string: String(urlStr))
    }

    static func parseInfoPanel(in gdd: HTMLSlice) -> [String]? {
        var info = Array(repeating: "", count: 8)
        gdd.forEachElement(named: "tr") { row in
            guard let label = row.inner.elem("td", cls: "gdt1")?.inner.textContent(),
                  let valCell = row.inner.elem("td", cls: "gdt2")
            else { return }
            applyInfoRow(label: label, valCell: valCell.inner, into: &info)
        }
        return info.allSatisfy({ !$0.isEmpty }) ? info : nil
    }

    private static func applyInfoRow(label: String, valCell: HTMLSlice, into info: inout [String]) {
        let text = valCell.textContent()
        if label.contains("Posted") { info[0] = text }
        if label.contains("Parent") { info[1] = valCell.firstTag(named: "a")?.attrDecoded("href") ?? "None" }
        if label.contains("Visible") { info[2] = text }
        if label.contains("Language"), let first = text.split(separator: " ").first {
            info[3] = first.trimmingCharacters(in: .whitespaces)
        }
        if label.contains("File Size") {
            info[4] = text.replacingOccurrences(of: " KiB", with: "")
                .replacingOccurrences(of: " MiB", with: "").replacingOccurrences(of: " GiB", with: "")
            for unit in ["KiB", "MiB", "GiB"] where text.contains(unit) { info[5] = unit }
        }
        if label.contains("Length") {
            info[6] = text.replacingOccurrences(of: " pages", with: "").replacingOccurrences(of: " page", with: "")
        }
        if label.contains("Favorited") {
            info[7] = text.replacingOccurrences(of: " times", with: "")
                .replacingOccurrences(of: "Never", with: "0").replacingOccurrences(of: "Once", with: "1")
        }
    }

    static func parseVisibility(value: String) throws -> GalleryVisibility {
        if value == "Yes" { return .yes }
        guard let reason = value.between("(", and: ")") else { throw AppError.parseFailed }
        return .no(reason: String(reason))
    }

    private static func parseUploader(in gd3: HTMLSlice) -> String? {
        guard let gdn = gd3.elem("div", id: "gdn") else { return nil }
        return gdn.inner.firstElement(named: "a")?.inner.textContent() ?? gdn.inner.textContent()
    }

    private static func parseRating(in gdr: HTMLSlice) -> (Float, Float?, Bool)? {
        guard let (stars, isUserRating) = try? Parser.parseStars(in: gdr) else { return nil }
        let text = gdr.elem("td", id: "rating_label")?.inner.textContent()
            .replacingOccurrences(of: "Average: ", with: "").replacingOccurrences(of: "Not Yet Rated", with: "0")
        return (stars, text.flatMap(Float.init), isUserRating)
    }
}

// MARK: Comments

extension Parser {
    /// The comments on a gallery detail page.
    public static func parseComments(doc: HTMLDocument) -> [GalleryComment] {
        doc.withHTML { root in
            var comments = [GalleryComment]()
            root.forEachElement(named: "div", where: { $0.attr("id")?.equalsASCII("cdiv") == true }) { cdiv in
                cdiv.inner.eachElem("div", cls: "c1") {
                    if let comment = parseComment(in: $0.inner) { comments.append(comment) }
                }
            }
            return comments
        }
    }

    private static func parseComment(in box: HTMLSlice) -> GalleryComment? {
        guard let header = box.elem("div", cls: "c3")?.inner.textContent(),
              let bodyElem = box.elem("div", cls: "c6"),
              let commentID = bodyElem.attrDecoded("id")?.replacingOccurrences(of: "comment_", with: ""),
              let rangeA = header.range(of: "Posted on "),
              let rangeB = header.range(of: " by: \u{00A0} ", range: rangeA.upperBound..<header.endIndex),
              let commentDate = DateParse.commentDate(String(header[rangeA.upperBound..<rangeB.lowerBound]))
        else { return nil }
        let score = box.elem("div", cls: "c5 nosel")?.inner.firstElement(named: "span")?.inner.textContent()
        let flags = parseCommentActions(in: box)
        return GalleryComment(
            votedUp: flags.votedUp, votedDown: flags.votedDown, votable: flags.votable, editable: flags.editable,
            score: score, author: String(header[rangeB.upperBound...]),
            contents: parseCommentContent(in: bodyElem.inner), commentID: commentID, commentDate: commentDate
        )
    }

    private static func parseCommentActions(
        in box: HTMLSlice
    ) -> (votedUp: Bool, votedDown: Bool, votable: Bool, editable: Bool) {
        var (votedUp, votedDown, votable, editable) = (false, false, false, false)
        box.elem("div", cls: "c4 nosel")?.inner.forEachTag(named: "a") { link in
            guard let linkID = link.attr("id"), let style = link.attr("style") else {
                if link.attr("onclick")?.containsASCII("edit_comment") == true { editable = true }
                return
            }
            if linkID.containsASCII("vote_up") { votable = true }
            if linkID.containsASCII("vote_up") && style.containsASCII("blue") { votedUp = true }
            if linkID.containsASCII("vote_down") && style.containsASCII("blue") { votedDown = true }
        }
        return (votedUp, votedDown, votable, editable)
    }

    public static func parseCommentContent(html: String) -> [CommentContent] {
        var copy = html
        return copy.withUTF8 { buf in
            parseCommentContent(in: HTMLSlice(raw: UnsafeRawBufferPointer(buf), start: 0, end: buf.count))
        }
    }

    private static func parseCommentContent(in slice: HTMLSlice) -> [CommentContent] {
        var contents = [CommentContent]()
        var textBuf = ""
        var pos = slice.start
        while let token = slice.nextToken(from: pos) {
            if token.start > pos { textBuf.append(slice.sub(pos, token.start).decodedString()) }
            switch token {
            case .skip(_, let skipEnd), .close(_, _, let skipEnd): pos = skipEnd
            case .open(let tag): pos = handleCommentTag(tag, in: slice, textBuf: &textBuf, contents: &contents)
            }
        }
        if pos < slice.end { textBuf.append(slice.sub(pos, slice.end).decodedString()) }
        flushCommentText(&textBuf, into: &contents)
        return contents
    }
    private static func handleCommentTag(
        _ tag: HTMLTag, in slice: HTMLSlice, textBuf: inout String, contents: inout [CommentContent]
    ) -> Int {
        if tag.name.equalsLowerASCII("div") || tag.name.equalsLowerASCII("span") {
            return slice.closeElement(tag).outerEnd
        }
        if tag.name.equalsLowerASCII("br") {
            textBuf.append("\n")
            return tag.openEnd
        }
        if tag.name.equalsLowerASCII("a") {
            flushCommentText(&textBuf, into: &contents)
            let elem = slice.closeElement(tag)
            appendCommentAnchor(elem, into: &contents)
            return elem.outerEnd
        }
        if tag.name.equalsLowerASCII("img") {
            flushCommentText(&textBuf, into: &contents)
            if let src = tag.attrDecoded("src"), let url = URL(string: src) {
                if let prev = contents.last, prev.type == .singleImg {
                    contents[contents.count - 1] = CommentContent(
                        type: .doubleImg, imgURL: prev.imgURL, secondImgURL: url
                    )
                } else {
                    contents.append(CommentContent(type: .singleImg, imgURL: url))
                }
            }
        }
        return tag.openEnd
    }
    private static func flushCommentText(_ textBuf: inout String, into contents: inout [CommentContent]) {
        let trimmed = textBuf.trimmingCharacters(in: .whitespacesAndNewlines)
        textBuf.removeAll(keepingCapacity: true)
        if !trimmed.isEmpty { contents.append(CommentContent(type: .plainText, text: trimmed)) }
    }

    private static func appendCommentAnchor(_ elem: HTMLElement, into contents: inout [CommentContent]) {
        guard let href = elem.attrDecoded("href"), let url = URL(string: href) else { return }
        if let imgSrc = elem.inner.firstTag(named: "img")?.attrDecoded("src"), let imgURL = URL(string: imgSrc) {
            let item: CommentContent
            if let prev = contents.last, prev.type == .linkedImg {
                contents.removeLast()
                item = CommentContent(
                    type: .doubleLinkedImg, link: prev.link, imgURL: prev.imgURL, secondLink: url, secondImgURL: imgURL
                )
            } else {
                item = CommentContent(type: .linkedImg, link: url, imgURL: imgURL)
            }
            contents.append(item)
        } else {
            let trimmed = elem.inner.textContent().trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { contents.append(CommentContent(type: .linkedText, text: trimmed, link: url)) }
        }
    }
}

// MARK: Preview & Image Page

extension Parser {
    public static func parsePreviewPage(doc: HTMLDocument) throws -> PreviewPage {
        let page: PreviewPage? = doc.withHTML { root in
            guard let grid = root.elem("div", id: "gdt") else { return nil }
            var (combined, standalone, pageURLs) = ([Int: URL](), [Int: URL](), [Int: URL]())
            grid.inner.forEachElement(named: "a") { link in
                guard let preview = link.inner.firstTag(
                    named: "div", where: { $0.attr("title") != nil && $0.attr("style") != nil }
                ),
                      let title = preview.attrDecoded("title"), let style = preview.attrDecoded("style"),
                      let idx = parseGTX00IndexFromTitle(from: title)
                else { return }
                if let pageURL = link.attrDecoded("href").flatMap(URL.init(string:)) { pageURLs[idx] = pageURL }
                if let url = parseCombinedPreviewURL(style: style) { combined[idx] = url }
                else if let url = parseQuotedURL(style.between("url(", and: ")")) { standalone[idx] = url }
            }
            return PreviewPage(previewURLs: combined.isEmpty ? standalone : combined, pageURLs: pageURLs)
        }
        guard let page else { throw parseGalleryNotice(doc: doc) ?? AppError.parseFailed }
        return page
    }
    private static func parseCombinedPreviewURL(style: String) -> URL? {
        guard let width = style.between("width:", and: "px;height:"),
              let height = style.between("px;height:", and: "px;background"),
              let url = parseQuotedURL(style.between("url(", and: ") -")),
              let offset = style.between(") -", and: "px ")
        else { return nil }
        return CombinedPreviewURL.url(
            plainURL: url, width: String(width), height: String(height), offset: String(offset)
        )
    }
    private static func parseQuotedURL(_ text: Substring?) -> URL? {
        text?.replacingOccurrences(of: "'", with: "")
            .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed).flatMap(URL.init(string:))
    }
    public static func parseGTX00IndexFromTitle(from title: String) -> Int? {
        title.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).first.flatMap {
            Int($0.replacingOccurrences(of: "Page ", with: "").trimmingCharacters(in: .whitespaces))
        }
    }
    public static func parsePreviewMode(doc: HTMLDocument) throws -> String {
        let mode: String? = doc.withHTML { root in
            for cls: StaticString in ["gt100", "gt200"] {
                if root.firstTag(named: "div", where: { $0.attr("class")?.equalsASCII(cls) == true }) != nil {
                    return "\(cls)"
                }
            }
            return nil
        }
        guard let mode else { throw AppError.parseFailed }
        return mode
    }
    public static func parseSkipServerIdentifier(doc: HTMLDocument) throws -> String {
        let found = doc.withHTML { root in
            root.elem("div", id: "i6")?.inner
                .firstTag(named: "a", where: { $0.attr("id")?.equalsASCII("loadfail") == true })?
                .attrDecoded("onclick")?.between("nl('", and: "')").map(String.init)
        }
        guard let found else { throw AppError.parseFailed }
        return found
    }
    public static func parseGalleryNormalImageURL(doc: HTMLDocument, index: Int) throws -> (Int, URL, URL?) {
        let found: (URL, URL?)? = doc.withHTML { root in
            guard let src = root.elem("div", id: "i3")?.inner.firstTag(named: "img")?.attrDecoded("src"),
                  let imageURL = URL(string: src)
            else { return nil }
            let origURL = root.elem("div", id: "i7")?.inner.firstTag(named: "a")?.attrDecoded("href")
                .flatMap(URL.init(string:))
            return (imageURL, origURL)
        }
        guard let (imageURL, originalImageURL) = found else { throw AppError.parseFailed }
        return (index, imageURL, originalImageURL)
    }
    public static func refetchedImageURL(first: URL, reloaded: URL, storedImageURL: URL) -> URL {
        first != storedImageURL ? first : reloaded
    }
}
