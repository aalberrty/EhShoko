import EhModels
import Foundation

private enum SiteImageURL {
    static let torrentDownload = "https://ehgt.org/g/t.png"
    static let torrentDownloadInvalid = "https://ehgt.org/g/td.png"
}

// MARK: Date & Rating Stars

extension Parser {
    /// Parses a site timestamp (UTC, English) using pure-integer civil-date math.
    public static func parseDate(time: String, format: String) throws -> Date {
        let parsed: Date? = switch format {
        case DateFormat.publish: DateParse.publishDate(time)
        case DateFormat.comment: DateParse.commentDate(time)
        case DateFormat.github: DateParse.githubDate(time)
        default: nil
        }
        guard let date = parsed else { throw AppError.parseFailed }
        return date
    }

    private static let starOffsets: [(StaticString, Float)] = [
        ("-80px", 0.0), ("-64px", 1.0), ("-48px", 2.0), ("-32px", 3.0), ("-16px", 4.0), ("0px", 5.0)
    ]

    static func parseStars(in slice: HTMLSlice) throws -> (rating: Float, isUserRating: Bool) {
        var found: (Float, Bool)?
        slice.scanTags { tag, _ in
            guard tag.name.equalsLowerASCII("div"), let cls = tag.attr("class"), cls.containsASCII("ir"),
                  let style = tag.attr("style"), !style.isEmpty
            else { return true }
            found = parseStarStyle(style, isUserRating: !cls.equalsASCII("ir"))
            return found == nil
        }
        guard let result = found else { throw AppError.parseFailed }
        return result
    }

    static func parseStarStyle(_ style: HTMLSlice, isUserRating: Bool) -> (rating: Float, isUserRating: Bool)? {
        guard var rating = starOffsets.first(where: { style.containsASCII($0.0) })?.1 else { return nil }
        if style.containsASCII("-21px") { rating -= 0.5 }
        return (rating, isUserRating)
    }
}

// MARK: Galleries, Marks, Paging & Sort Order

extension Parser {
    /// Parses any gallery list page in whichever display mode the site rendered it.
    public static func parseGalleries(doc: HTMLDocument) throws -> [Gallery] {
        let galleries = doc.withHTML { root in
            ListParser.parseGalleries(in: root, displayMode: ListParser.parseDisplayMode(in: root))
        }
        if galleries.isEmpty, let banInterval = parseBanInterval(doc: doc) {
            throw AppError.ipBanned(banInterval)
        }
        return galleries
    }

    /// Which galleries on a list page are in the user's favourites, keyed by gid.
    public static func parseFavoriteMarks(doc: HTMLDocument) -> [String: FavoriteMark] {
        doc.withHTML { root in
            var marks = [String: FavoriteMark]()
            var sawPostedInRow = false
            root.forEachElement(named: "tr") { row in
                ListParser.collectFavoriteMarks(
                    in: row.inner, hasRow: true, sawPosted: &sawPostedInRow, into: &marks
                )
            }
            // Table modes carry every `posted_<gid>` inside `<tr>`; only Thumbnail mode needs a root scan.
            if !sawPostedInRow {
                ListParser.collectFavoriteMarks(
                    in: root, hasRow: false, sawPosted: &sawPostedInRow, into: &marks
                )
            }
            return marks
        }
    }

    /// Paging of a list page: numbered (`table.ptt`) or timestamp based (`div.searchnav`).
    public static func parsePageNum(doc: HTMLDocument) -> PageNumber {
        doc.withHTML { root in
            if let table = root.elem("table", cls: "ptt"),
               let currentStr = table.inner.elem("td", cls: "ptds")?.inner.textContent()
            {
                return ListParser.parseNumberedPaging(table: table.inner, currentStr: currentStr)
            }
            guard let nav = root.elem("div", cls: "searchnav") else {
                return PageNumber(isNextButtonEnabled: false)
            }
            return ListParser.parseSearchNavPaging(nav: nav.inner)
        }
    }

    /// The favorites page's current sort order, read from its "Use Posted / Use Favorited" toggle.
    public static func parseFavoritesSortOrder(doc: HTMLDocument) -> FavoritesSortOrder? {
        doc.withHTML { root in
            guard let ido = root.elem("div", cls: "ido") else { return nil }
            var found: FavoritesSortOrder?
            ido.inner.scanElements(named: "a") { link in
                switch link.inner.textContent() {
                case "Use Posted": found = .favoritedTime; return false
                case "Use Favorited": found = .lastUpdateTime; return false
                default: return true
                }
            }
            return found
        }
    }
}

// MARK: ListParser

enum ListParser {
    struct ThumbnailPanel {
        let coverURL: URL
        let category: EhModels.Category
        let rating: Float
        let publishedDate: Date
        let pageCount: Int
        let uploader: String?
    }

    static func parseGalleries(in root: HTMLSlice, displayMode: String?) -> [Gallery] {
        var galleries = [Gallery]()
        if displayMode == "Thumbnail" {
            root.eachElem("div", cls: "gl1t") { card in
                if let gallery = parseRow(card.inner, displayMode: displayMode) { galleries.append(gallery) }
            }
        } else {
            root.forEachElement(named: "tr") { row in
                if let gallery = parseRow(row.inner, displayMode: displayMode) { galleries.append(gallery) }
            }
        }
        return galleries
    }

    private static func parseRow(_ row: HTMLSlice, displayMode: String?) -> Gallery? {
        guard let regions = rowRegions(of: row, displayMode: displayMode),
              let panel = parseThumbnailPanel(in: regions.panel),
              let (title, url) = parseGalleryTitle(in: regions.title)
        else { return nil }
        let uploader: String? = switch displayMode {
        case "Extended": panel.uploader
        case "Thumbnail": nil
        default: parseUploader(in: row)
        }
        let parts = url.pathComponents
        return Gallery(
            gid: parts[2], token: parts[3], title: title, rating: panel.rating,
            tags: regions.tags.map(parseGalleryTags(in:)) ?? [], category: panel.category,
            uploader: uploader, pageCount: panel.pageCount, postedDate: panel.publishedDate,
            coverURL: panel.coverURL, galleryURL: url
        )
    }

    private static func rowRegions(
        of row: HTMLSlice, displayMode: String?
    ) -> (panel: HTMLSlice, title: HTMLSlice, tags: HTMLSlice?)? {
        switch displayMode {
        case "Minimal", "Minimal+":
            guard let panel = row.elem("td", cls: "gl2m"), let title = row.elem("td", cls: "gl3m glname")
            else { return nil }
            let tags = displayMode == "Minimal+" ? row.elem("div", cls: "gltm")?.inner : nil
            return (panel.inner, title.inner, tags)
        case "Extended":
            guard let gl3e = row.elem("div", cls: "gl3e") else { return nil }
            let titleSlice = row.sub(gl3e.outerEnd, row.end)
            return (row.sub(row.start, gl3e.outerEnd), titleSlice, titleSlice)
        case "Thumbnail":
            return (row, row, row.elem("div", cls: "gl6t")?.inner)
        default:
            guard let panel = row.elem("td", cls: "gl2c"), let title = row.elem("td", cls: "gl3c glname")
            else { return nil }
            return (panel.inner, title.inner, title.inner)
        }
    }

    static func parseDisplayMode(in root: HTMLSlice) -> String? {
        let container = root.elem("div", id: "dms") ?? root.elem("div", cls: "searchnav")
        guard let select = container?.inner.firstElement(
            named: "select", where: { $0.attr("onchange")?.containsASCII("inline_set=dm_") == true }
        ) else { return nil }
        return select.inner.firstElement(
            named: "option", where: { $0.hasAttr("selected") }
        )?.inner.textContent()
    }

    static func parseThumbnailPanel(in slice: HTMLSlice) -> ThumbnailPanel? {
        var coverURL: URL?
        var category: EhModels.Category?
        var rating: Float?
        var publishedDate: Date?
        var pageCount: Int?
        var uploader: String?
        slice.forEachTag { tag in
            if tag.name.equalsLowerASCII("img") {
                if let url = parseCoverImg(tag) { coverURL = url }
            } else if tag.name.equalsLowerASCII("a") {
                if tag.attr("href")?.containsASCII("uploader") == true {
                    uploader = slice.closeElement(tag).inner.textContent()
                }
            } else if tag.name.equalsLowerASCII("div") {
                inspectPanelDiv(
                    tag, in: slice, category: &category, rating: &rating,
                    publishedDate: &publishedDate, pageCount: &pageCount, uploader: &uploader
                )
            }
        }
        guard let coverURL, let category, let rating, let publishedDate, let pageCount else { return nil }
        return ThumbnailPanel(
            coverURL: coverURL, category: category, rating: rating,
            publishedDate: publishedDate, pageCount: pageCount, uploader: uploader
        )
    }

    private static func parseCoverImg(_ tag: HTMLTag) -> URL? {
        guard tag.attr("alt")?.equalsASCII("T") != true,
              let urlStr = tag.attrDecoded("data-src") ?? tag.attrDecoded("src"),
              urlStr != SiteImageURL.torrentDownload, urlStr != SiteImageURL.torrentDownloadInvalid
        else { return nil }
        return URL(string: urlStr)
    }

    private static func inspectPanelDiv(
        _ tag: HTMLTag, in slice: HTMLSlice,
        category: inout EhModels.Category?, rating: inout Float?,
        publishedDate: inout Date?, pageCount: inout Int?, uploader: inout String?
    ) {
        if rating == nil, let cls = tag.attr("class"), cls.containsASCII("ir"),
           let style = tag.attr("style"), !style.isEmpty,
           let parsed = Parser.parseStarStyle(style, isUserRating: !cls.equalsASCII("ir"))
        {
            rating = parsed.rating
        }
        // Expunged galleries wrap the timestamp in `<s>2023-09-08 00:35</s>`, so posted divs still
        // need closing and `textContent()` even when their inner slice starts with `<` (`0x3C`).
        let isPostedDiv = tag.attr("onclick")?.isEmpty == false || tag.attr("id")?.hasPrefixASCII("posted_") == true
        if !isPostedDiv && (tag.openEnd >= slice.end || slice[tag.openEnd] == 0x3C) { return }
        let elem = slice.closeElement(tag)
        if isPostedDiv {
            let date = elem.inner.indexOfByte(0x3C) == nil
                ? DateParse.publishDate(elem.inner)
                : DateParse.publishDate(elem.inner.textContent())
            if let date {
                publishedDate = date
                return
            }
        }
        guard elem.inner.indexOfByte(0x3C) == nil else { return }
        if elem.inner.count >= 4 && elem.inner.count <= 12,
           let parsedCat = EhModels.Category(rawValue: elem.inner.rawString())
        {
            category = parsedCat
        } else if elem.inner.equalsASCII("(Disowned)") {
            uploader = "(Disowned)"
        } else if let pages = parsePageCount(elem.inner) {
            pageCount = pages
        }
    }

    private static func parsePageCount(_ slice: HTMLSlice) -> Int? {
        guard let spacePos = slice.indexOfByte(0x20) else { return nil }
        let suffix = slice.sub(spacePos + 1, slice.end)
        guard suffix.equalsASCII("pages") || suffix.equalsASCII("page") else { return nil }
        let num = slice.sub(slice.start, spacePos)
        return num.isEmpty ? nil : num.digits(num.start, num.count)
    }

    static func parseGalleryTitle(in slice: HTMLSlice) -> (String, URL)? {
        var result: (String, URL)?
        slice.forEachElement(named: "a") { link in
            guard result == nil, let href = link.attrDecoded("href"),
                  let url = URL(string: href), url.pathComponents.count >= 4
            else { return }
            let glink = link.inner.firstElement(
                named: "div", where: { $0.attr("class")?.containsASCII("glink") == true }
            ) ?? link.inner.firstElement(named: "span", where: { $0.attr("class")?.containsASCII("glink") == true })
            if let glink { result = (glink.inner.textContent(), url) }
        }
        return result
    }

    static func parseGalleryTags(in slice: HTMLSlice) -> [GalleryTag] {
        var tags = [GalleryTag]()
        var indices = [String: Int]()
        slice.forEachTag(named: "div") { tag in
            guard let cls = tag.attr("class"), cls.equalsASCII("gt") || cls.equalsASCII("gtl"),
                  let title = tag.attrDecoded("title"), !title.isEmpty
            else { return }
            let parts = title.split(separator: ":")
            guard parts.count == 2 else { return }
            let namespace = String(parts[0])
            let content = GalleryTag.Content(
                rawNamespace: namespace, text: String(parts[1]), isVotedUp: false, isVotedDown: false,
                backgroundColor: tag.attrDecoded("style").flatMap(parseTagBackgroundColor(style:))
            )
            if let existing = indices[namespace] {
                tags[existing] = .init(rawNamespace: namespace, contents: tags[existing].contents + [content])
            } else {
                indices[namespace] = tags.count
                tags.append(.init(rawNamespace: namespace, contents: [content]))
            }
        }
        return tags
    }

    static func parseTagBackgroundColor(style: String) -> RGBColor? {
        guard let hex = style.between("background:radial-gradient(#", and: ",#"), hex.count == 6,
              let red = Int(hex.prefix(2), radix: 16),
              let green = Int(hex.prefix(4).suffix(2), radix: 16),
              let blue = Int(hex.suffix(2), radix: 16)
        else { return nil }
        return RGBColor(red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255)
    }

    static func parseUploader(in row: HTMLSlice) -> String? {
        var uploader: String?
        row.forEachElement(named: "td", where: { $0.attr("class")?.containsASCII("glhide") == true }) { cell in
            cell.inner.forEachElement(named: "div") { div in
                let text = div.inner.textContent()
                guard !text.contains("page") else { return }
                if let link = div.inner.firstElement(
                    named: "a", where: { $0.attr("href")?.containsASCII("uploader") == true }
                ) {
                    uploader = link.inner.textContent()
                } else if text == "(Disowned)" {
                    uploader = text
                }
            }
        }
        return uploader
    }

    private static let favoriteFolderPacked: [UInt32] = [
        0x303030, 0x663030, 0x666130, 0x646430, 0x303830, 0x396634, 0x346266, 0x303066, 0x353038, 0x653865
    ]

    static func collectFavoriteMarks(
        in slice: HTMLSlice, hasRow: Bool, sawPosted: inout Bool, into marks: inout [String: FavoriteMark]
    ) {
        slice.forEachTag(named: "div") { tag in
            guard let idSlice = tag.attr("id"), idSlice.hasPrefixASCII("posted_") else { return }
            sawPosted = true
            guard let styleSlice = tag.attr("style"), let folder = parseFavoriteFolder(styleSlice: styleSlice)
            else { return }
            let gid = idSlice.sub(idSlice.start + 7, idSlice.end).rawString()
            guard !gid.isEmpty, marks[gid] == nil else { return }
            marks[gid] = FavoriteMark(folder: folder, favoritedDate: hasRow ? parseFavoritedDate(in: slice) : nil)
        }
    }

    static func parseFavoriteFolder(style: String) -> Int? {
        var copy = style
        return copy.withUTF8 {
            parseFavoriteFolder(styleSlice: HTMLSlice(raw: UnsafeRawBufferPointer($0), start: 0, end: $0.count))
        }
    }

    static func parseFavoriteFolder(styleSlice: HTMLSlice) -> Int? {
        guard let marker = styleSlice.indexOfASCII("border-color:#") else { return nil }
        let hexStart = marker + 14
        var hexEnd = hexStart
        while hexEnd < styleSlice.end && hexDigitValue(styleSlice[hexEnd]) != nil { hexEnd += 1 }
        let len = hexEnd - hexStart
        let (red, green, blue): (UInt8, UInt8, UInt8)
        if len == 3 {
            (red, green, blue) = (
                asciiLower(styleSlice[hexStart]), asciiLower(styleSlice[hexStart + 1]),
                asciiLower(styleSlice[hexStart + 2])
            )
        } else if len == 6 {
            let (redHi, redLo) = (asciiLower(styleSlice[hexStart]), asciiLower(styleSlice[hexStart + 1]))
            let (grnHi, grnLo) = (asciiLower(styleSlice[hexStart + 2]), asciiLower(styleSlice[hexStart + 3]))
            let (bluHi, bluLo) = (asciiLower(styleSlice[hexStart + 4]), asciiLower(styleSlice[hexStart + 5]))
            guard redHi == redLo, grnHi == grnLo, bluHi == bluLo else { return nil }
            (red, green, blue) = (redHi, grnHi, bluHi)
        } else {
            return nil
        }
        return favoriteFolderPacked.firstIndex(of: (UInt32(red) << 16) | (UInt32(green) << 8) | UInt32(blue))
    }

    static func parseFavoritedDate(in row: HTMLSlice) -> Date? {
        let text: String?
        if let cell = row.firstElement(named: "td", where: { $0.attr("class")?.containsWordASCII("glfav") == true }) {
            var paragraphs = [String]()
            cell.inner.forEachDirectChild(named: "p") { paragraphs.append($0.inner.textContent()) }
            text = paragraphs.isEmpty ? cell.inner.textContent() : paragraphs.joined(separator: " ")
        } else {
            text = parseExtendedFavoritedText(in: row)
        }
        return text.flatMap { DateParse.publishDate($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    private static func parseExtendedFavoritedText(in row: HTMLSlice) -> String? {
        var found: String?
        row.forEachElement(named: "p") { para in
            guard found == nil,
                  para.inner.textContent().trimmingCharacters(in: .whitespacesAndNewlines) == "Favorited:",
                  case .open(let nextTag)? = row.nextToken(from: para.outerEnd),
                  nextTag.name.equalsLowerASCII("p"),
                  row.sub(para.outerEnd, nextTag.openStart).trimmedASCII().isEmpty
            else { return }
            found = row.closeElement(nextTag).inner.textContent()
        }
        return found
    }

    static func parseNumberedPaging(table: HTMLSlice, currentStr: String) -> PageNumber {
        let current = currentStr.range(of: "-").map { (Int(currentStr[$0.upperBound...]) ?? 1) - 1 }
            ?? ((Int(currentStr) ?? 1) - 1)
        var maximum = 0
        table.forEachElement(named: "a") { if let num = Int($0.inner.textContent()) { maximum = num - 1 } }
        return PageNumber(current: current, maximum: maximum)
    }

    static func parseSearchNavPaging(nav: HTMLSlice) -> PageNumber {
        var timestamp: String?
        var isEnabled = false
        nav.forEachElement(named: "a") { link in
            guard !isEnabled, link.inner.textContent().contains("Next") else { return }
            timestamp = link.attrDecoded("href").flatMap(URLComponents.init(string:))?
                .queryItems?.first(where: { $0.name == "next" })?.value?
                .split(separator: "-").last.map(String.init)
            isEnabled = true
        }
        return PageNumber(lastItemTimestamp: timestamp, isNextButtonEnabled: isEnabled)
    }
}
