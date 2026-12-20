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
        let result = try parseGalleryDetailCore(doc: doc, gid: gid, includeResponseFields: false)
        return (result.detail, result.state)
    }

    public static func parseGalleryDetailResponse(doc: HTMLDocument, gid: String) throws -> GalleryDetailResponse {
        let result = try parseGalleryDetailCore(doc: doc, gid: gid, includeResponseFields: true)
        guard let apiKey = result.apiKey else { throw AppError.parseFailed }
        return GalleryDetailResponse(
            detail: result.detail, state: result.state, apiKey: apiKey, greeting: result.greeting
        )
    }

    private static func parseGalleryDetailCore(
        doc: HTMLDocument, gid: String, includeResponseFields: Bool
    ) throws -> (detail: GalleryDetail, state: GalleryState, apiKey: String?, greeting: Greeting?) {
        let found: (GalleryDetail, GalleryState, String?, Greeting?)? = doc.withHTML { root in
            let sections = DetailPageSections.scan(in: root, includeResponseFields: includeResponseFields)
            var parsed: DetailParser.Parsed?
            for gmSlice in sections.gmSlices where parsed == nil {
                parsed = DetailParser.parseDetail(gmSlice: gmSlice, gdtSlice: sections.gdtSlice, gid: gid)
            }
            guard let parsed else { return nil }
            let previewConfig = try? DetailParser.parsePreviewConfig(
                mode: sections.previewMode, gpcText: sections.gpcText
            )
            let state = GalleryState(
                gid: gid, tags: parsed.tags, previewURLs: parsed.previewPage.previewURLs,
                previewConfig: previewConfig, comments: parseComments(in: sections.cdivSlices),
                thumbnailURLs: parsed.previewPage.pageURLs
            )
            let greeting = includeResponseFields
                ? sections.eventpaneSlice.flatMap { try? parseGreeting(in: $0) }
                : nil
            return (parsed.detail, state, sections.apiKey, greeting)
        }
        if let found { return found }
        if let notice = parseGalleryNotice(doc: doc) { throw notice }
        if let ban = parseBanInterval(doc: doc) { throw AppError.ipBanned(ban) }
        throw AppError.parseFailed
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
            root.scanTags { tag, nextPos in
                guard tag.name.equalsLowerASCII("script"),
                      tag.attr("type")?.equalsASCII("text/javascript") == true
                else { return true }
                let elem = root.closeElement(tag)
                nextPos = elem.outerEnd
                if let slice = elem.inner.between(";\nvar apikey = \"", and: "\";\nvar average_rating") {
                    apiKey = slice.rawString()
                    return false
                }
                return true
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
            scope.scanElements(named: "a") { link in
                guard let onClick = link.attrDecoded("onclick"),
                      let candidate = onClick.between("popUp('", and: "',"),
                      candidate.contains("archiver.php") || link.inner.textContent().contains("Archive Download")
                else { return true }
                url = URL(string: String(candidate))
                return url == nil
            }
            return url
        }
        if let found { return found }
        if let notice = parseGalleryNotice(doc: doc) { throw notice }
        if let ban = parseBanInterval(doc: doc) { throw AppError.ipBanned(ban) }
        throw AppError.parseFailed
    }
}

private struct DetailPageSections {
    var gmSlices = [HTMLSlice]()
    var gdtSlice: HTMLSlice?
    var previewMode: String?
    var gpcText: String?
    var cdivSlices = [HTMLSlice]()
    var apiKey: String?
    var eventpaneSlice: HTMLSlice?

    /// Locates detail box, preview grid/mode, paging text, comments, API key, and greeting in one pass.
    static func scan(in root: HTMLSlice, includeResponseFields: Bool) -> DetailPageSections {
        var sections = DetailPageSections()
        root.scanTags { tag, nextPos in
            if tag.name.equalsLowerASCII("div") {
                sections.visitDiv(tag, in: root, includeEventpane: includeResponseFields, nextPos: &nextPos)
            } else if sections.gpcText == nil, tag.name.equalsLowerASCII("p"),
                      tag.attr("class")?.equalsASCII("gpc") == true
            {
                let elem = root.closeElement(tag)
                sections.gpcText = elem.inner.textContent()
                nextPos = elem.outerEnd
            } else if includeResponseFields, sections.apiKey == nil, tag.name.equalsLowerASCII("script"),
                      tag.attr("type")?.equalsASCII("text/javascript") == true
            {
                let elem = root.closeElement(tag)
                nextPos = elem.outerEnd
                if let slice = elem.inner.between(";\nvar apikey = \"", and: "\";\nvar average_rating") {
                    sections.apiKey = slice.rawString()
                }
            }
            return true
        }
        return sections
    }

    private mutating func visitDiv(
        _ tag: HTMLTag, in root: HTMLSlice, includeEventpane: Bool, nextPos: inout Int?
    ) {
        if let elemID = tag.attr("id") {
            // Check `#cdiv` before `.gm` because `<div id="cdiv" class="gm">` carries both.
            if elemID.equalsASCII("cdiv") {
                let elem = root.closeElement(tag); cdivSlices.append(elem.inner); nextPos = elem.outerEnd
                return
            }
            if gdtSlice == nil, elemID.equalsASCII("gdt") {
                if previewMode == nil, let cls = tag.attr("class") { recordPreviewMode(cls) }
                let elem = root.closeElement(tag); gdtSlice = elem.inner; nextPos = elem.outerEnd
                return
            }
            if includeEventpane, eventpaneSlice == nil, elemID.equalsASCII("eventpane") {
                let elem = root.closeElement(tag); eventpaneSlice = elem.inner; nextPos = elem.outerEnd
                return
            }
        }
        if let cls = tag.attr("class") {
            if cls.equalsASCII("gm") {
                let elem = root.closeElement(tag); gmSlices.append(elem.inner); nextPos = elem.outerEnd
            } else if previewMode == nil {
                recordPreviewMode(cls)
            }
        }
    }

    private mutating func recordPreviewMode(_ cls: HTMLSlice) {
        if cls.equalsASCII("gt100") { previewMode = "gt100" }
        else if cls.equalsASCII("gt200") { previewMode = "gt200" }
    }
}

// MARK: DetailParser

enum DetailParser {
    struct Parsed {
        let detail: GalleryDetail
        let tags: [GalleryTag]
        let previewPage: PreviewPage
    }

    static func parseDetail(gmSlice: HTMLSlice, gdtSlice: HTMLSlice?, gid: String) -> Parsed? {
        guard let gd3 = gmSlice.elem("div", id: "gd3")?.inner,
              let gd4 = gmSlice.elem("div", id: "gd4")?.inner,
              let gd5 = gmSlice.elem("div", id: "gd5")?.inner,
              let gdd = gd3.elem("div", id: "gdd")?.inner,
              let gdr = gd3.elem("div", id: "gdr")?.inner,
              let gdf = gd3.elem("div", id: "gdf")?.inner
        else { return nil }
        guard let coverSlice = gmSlice.elem("div", id: "gd1")?.inner.between("url(", and: ")"),
              let coverURL = URL(string: Parser.stripCSSQuotes(coverSlice.decodedString()[...])),
              let gdtSlice,
              let arcAndTor = parseArcAndTor(in: gd5),
              let info = parseInfoPanel(in: gdd)
        else { return nil }
        return buildParsed(
            gid: gid, gmSlice: gmSlice, gd3: gd3, gdr: gdr, gdf: gdf, coverURL: coverURL,
            tags: parseGalleryTags(in: gd4), previewPage: Parser.parsePreviewPage(in: gdtSlice),
            arcAndTor: arcAndTor, info: info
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
        let mode = try Parser.parsePreviewMode(doc: doc)
        let gpcText = doc.withHTML { $0.elem("p", cls: "gpc")?.inner.textContent() }
        return try parsePreviewConfig(mode: mode, gpcText: gpcText)
    }

    static func parsePreviewConfig(mode: String?, gpcText: String?) throws -> PreviewConfig {
        guard let mode else { throw AppError.parseFailed }
        let isLarge = mode == "gt200"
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
