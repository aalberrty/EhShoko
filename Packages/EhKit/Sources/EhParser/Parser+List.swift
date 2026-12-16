import EhModels
import Foundation
import Kanna

// Note: Kanna evaluates an XPath that starts with `//` on a non-root node as `.//`, i.e. within
// that node. Queries are kept verbatim from legacy.

// MARK: Galleries

extension Parser {
    /// Parses any gallery list page (front page, watched, popular, favorites, toplists) in
    /// whichever display mode the site rendered it.
    ///
    /// - Throws: `AppError.ipBanned` when the page is empty because of an IP ban.
    public static func parseGalleries(doc: HTMLDocument) throws -> [Gallery] {
        let galleries: [Gallery]
        switch try? ListParser.parseDisplayMode(doc: doc) {
        case "Minimal":
            galleries = ListParser.parseMinimalModeGalleries(doc: doc, parsesTags: false)
        case "Minimal+":
            galleries = ListParser.parseMinimalModeGalleries(doc: doc, parsesTags: true)
        case "Compact":
            galleries = ListParser.parseCompactModeGalleries(doc: doc)
        case "Extended":
            galleries = ListParser.parseExtendedModeGalleries(doc: doc)
        case "Thumbnail":
            galleries = ListParser.parseThumbnailModeGalleries(doc: doc)
        default:
            // Toplists doesn't have a display mode selector and it's compact mode
            galleries = ListParser.parseCompactModeGalleries(doc: doc)
        }

        if galleries.isEmpty, let banInterval = parseBanInterval(doc: doc) {
            throw AppError.ipBanned(banInterval)
        }
        return galleries
    }
}

// MARK: Favourite marks

extension Parser {
    /// Which galleries on a list page are in the user's favourites, keyed by gid.
    ///
    /// The folder comes from the border colour of the gallery's `posted_<gid>` date, which the
    /// site draws in the folder's colour on every list page. On favourites pages the date it
    /// was favourited comes from the `glfav` cell (Minimal, Minimal+, Compact) or the
    /// "Favorited:" line (Extended); the Thumbnail mode shows none.
    public static func parseFavoriteMarks(doc: HTMLDocument) -> [String: FavoriteMark] {
        var marks = [String: FavoriteMark]()
        for node in doc.xpath("//div[starts-with(@id, 'posted_')]") {
            guard let id = node["id"], let style = node["style"],
                  let folder = ListParser.parseFavoriteFolder(style: style)
            else { continue }
            let gid = String(id.dropFirst("posted_".count))
            guard !gid.isEmpty, marks[gid] == nil else { continue }
            marks[gid] = FavoriteMark(folder: folder, favoritedDate: ListParser.parseFavoritedDate(near: node))
        }
        return marks
    }
}

// MARK: Display modes

enum ListParser {
    static func parseMinimalModeGalleries(doc: HTMLDocument, parsesTags: Bool) -> [Gallery] {
        var galleries = [Gallery]()
        for link in doc.xpath("//tr") {
            guard let gl2mNode = link.descendant("td", class: "gl2m"),
                  let gl3mNode = link.descendant("td", class: "gl3m glname"),
                  let panel = try? parseThumbnailPanel(node: gl2mNode),
                  let (galleryTitle, galleryURL) = try? parseGalleryTitle(node: gl3mNode)
            else { continue }
            let tagsNode = parsesTags ? link.descendant("div", class: "gltm") : nil
            galleries.append(
                makeGallery(
                    title: galleryTitle, url: galleryURL, panel: panel,
                    tags: (try? parseGalleryTags(node: tagsNode)) ?? [], uploader: try? parseUploader(node: link)
                )
            )
        }
        return galleries
    }

    static func parseCompactModeGalleries(doc: HTMLDocument) -> [Gallery] {
        var galleries = [Gallery]()
        for link in doc.xpath("//tr") {
            guard let gl2cNode = link.descendant("td", class: "gl2c"),
                  let gl3cNode = link.descendant("td", class: "gl3c glname"),
                  let panel = try? parseThumbnailPanel(node: gl2cNode),
                  let (galleryTitle, galleryURL) = try? parseGalleryTitle(node: gl3cNode)
            else { continue }
            galleries.append(
                makeGallery(
                    title: galleryTitle, url: galleryURL, panel: panel,
                    tags: (try? parseGalleryTags(node: gl3cNode)) ?? [],
                    uploader: try? parseUploader(node: link)
                )
            )
        }
        return galleries
    }

    static func parseExtendedModeGalleries(doc: HTMLDocument) -> [Gallery] {
        var galleries = [Gallery]()
        for link in doc.xpath("//tr") {
            guard let gl3eSiblingNode = link.descendant("div", class: "gl3e")?.nextSibling,
                  let panel = try? parseThumbnailPanel(node: link),
                  let (galleryTitle, galleryURL) = try? parseGalleryTitle(node: gl3eSiblingNode)
            else { continue }
            galleries.append(
                makeGallery(
                    title: galleryTitle, url: galleryURL, panel: panel,
                    tags: (try? parseGalleryTags(node: gl3eSiblingNode)) ?? [],
                    uploader: panel.uploader
                )
            )
        }
        return galleries
    }

    static func parseThumbnailModeGalleries(doc: HTMLDocument) -> [Gallery] {
        var galleries = [Gallery]()
        for link in doc.xpath("//div [@class='gl1t']") {
            let gl6tNode = link.descendant("div", class: "gl6t")
            guard let panel = try? parseThumbnailPanel(node: link),
                  let (galleryTitle, galleryURL) = try? parseGalleryTitle(node: link)
            else { continue }
            galleries.append(
                makeGallery(
                    title: galleryTitle, url: galleryURL, panel: panel,
                    tags: (try? parseGalleryTags(node: gl6tNode)) ?? [], uploader: nil
                )
            )
        }
        return galleries
    }

    private static func makeGallery(
        title: String, url: URL, panel: ThumbnailPanel, tags: [GalleryTag], uploader: String?
    ) -> Gallery {
        // `parseGalleryTitle` guarantees at least four path components.
        Gallery(
            gid: url.pathComponents[2],
            token: url.pathComponents[3],
            title: title,
            rating: panel.rating,
            tags: tags,
            category: panel.category,
            uploader: uploader,
            pageCount: panel.pageCount,
            postedDate: panel.publishedDate,
            coverURL: panel.coverURL,
            galleryURL: url
        )
    }
}

// MARK: Shared pieces

extension ListParser {
    struct ThumbnailPanel {
        let coverURL: URL
        let category: EhModels.Category
        let rating: Float
        let publishedDate: Date
        let pageCount: Int
        let uploader: String?
    }

    static func parseDisplayMode(doc: HTMLDocument) throws -> String {
        guard let containerNode = doc.at_xpath("//div [@id='dms']") ?? doc.at_xpath("//div [@class='searchnav']")
        else { throw AppError.parseFailed }

        var dmsNode: Kanna.XMLElement?
        for select in containerNode.xpath("//select") where select["onchange"]?.contains("inline_set=dm_") == true {
            dmsNode = select
            break
        }
        guard let dmsNode else { throw AppError.parseFailed }

        for option in dmsNode.xpath("//option") where option["selected"] == "selected" {
            if let displayMode = option.text {
                return displayMode
            }
        }
        throw AppError.parseFailed
    }

    static func parseThumbnailPanel(node: Kanna.XMLElement) throws -> ThumbnailPanel {
        var tmpCoverURL: URL?
        var tmpCategory: EhModels.Category?
        var tmpPublishedDate: Date?
        var tmpPageCount: Int?
        var uploader: String?

        for div in node.descendants("div") {
            if let imgNode = div.descendant("img"),
               let urlString = imgNode["data-src"] ?? imgNode["src"], let url = URL(string: urlString),
               urlString != SiteImageURL.torrentDownload, urlString != SiteImageURL.torrentDownloadInvalid,
               imgNode["alt"] != "T"
            {
                tmpCoverURL = url
            }
            guard let text = div.text else { continue }
            if let category = EhModels.Category(rawValue: text) {
                tmpCategory = category
            }
            if div["onclick"]?.isEmpty == false,
               let date = try? Parser.parseDate(time: text, format: DateFormat.publish)
            {
                tmpPublishedDate = date
            }
            let words = text.split(separator: " ", maxSplits: 2)
            if words.count == 2, ["page", "pages"].contains(words[1]), let pageCount = Int(words[0]) {
                tmpPageCount = pageCount
            }
            // Extended display mode uses this
            if let aLink = div.descendant("a"), aLink["href"]?.contains("uploader") == true {
                uploader = aLink.text
            } else if text == "(Disowned)" {
                uploader = text
            }
        }

        guard let coverURL = tmpCoverURL,
              let category = tmpCategory,
              let (rating, _) = try? Parser.parseStars(node: node),
              let publishedDate = tmpPublishedDate,
              let pageCount = tmpPageCount
        else { throw AppError.parseFailed }
        return ThumbnailPanel(
            coverURL: coverURL, category: category, rating: rating,
            publishedDate: publishedDate, pageCount: pageCount, uploader: uploader
        )
    }

    static func parseGalleryTitle(node: Kanna.XMLElement) throws -> (String, URL) {
        func findTitle(glink: Kanna.XMLElement) throws -> (String, URL) {
            guard let glinkParentNode = glink.parent,
                  let glinkGrandParentNode = glinkParentNode.parent,
                  let title = glink.text,
                  let urlString = glinkParentNode["href"] ?? glinkGrandParentNode["href"],
                  let url = URL(string: urlString),
                  url.pathComponents.count >= 4
            else { throw AppError.parseFailed }
            return (title, url)
        }

        for glink in node.descendants("div") where glink.className?.contains("glink") == true {
            if let result = try? findTitle(glink: glink) {
                return result
            }
        }
        for glink in node.descendants("span") where glink.className?.contains("glink") == true {
            if let result = try? findTitle(glink: glink) {
                return result
            }
        }
        throw AppError.parseFailed
    }

    static func parseGalleryTags(node: Kanna.XMLElement?) throws -> [GalleryTag] {
        guard let node = node else { throw AppError.parseFailed }
        var tags = [GalleryTag]()
        for tagLink in node.descendants("div")
        where ["gt", "gtl"].contains(tagLink.className) && tagLink["title"]?.isEmpty == false {
            guard let titleComponents = tagLink["title"]?.split(separator: ":"),
                  titleComponents.count == 2
            else { continue }
            let namespace = String(titleComponents[0])
            let content = GalleryTag.Content(
                rawNamespace: namespace, text: String(titleComponents[1]),
                isVotedUp: false, isVotedDown: false,
                backgroundColor: tagLink["style"].flatMap(parseTagBackgroundColor(style:))
            )
            if let index = tags.firstIndex(where: { $0.rawNamespace == namespace }) {
                tags[index] = .init(rawNamespace: namespace, contents: tags[index].contents + [content])
            } else {
                tags.append(.init(rawNamespace: namespace, contents: [content]))
            }
        }
        return tags
    }

    /// The highlight of a watched tag, e.g. `background:radial-gradient(#ff8800,#…)`.
    /// The text colour legacy stored alongside is derived from it (`RGBColor.isLight`).
    static func parseTagBackgroundColor(style: String) -> RGBColor? {
        guard let rangeB = style.range(of: ",#"),
              let rangeA = style.range(of: "background:radial-gradient(#"),
              rangeA.upperBound <= rangeB.lowerBound
        else { return nil }
        let hex = String(style[rangeA.upperBound..<rangeB.lowerBound])
        guard hex.count == 6, let red = Int(hex.prefix(2), radix: 16),
              let green = Int(hex.prefix(4).suffix(2), radix: 16),
              let blue = Int(hex.suffix(2), radix: 16)
        else { return nil }
        return RGBColor(red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255)
    }

    static func parseUploader(node: Kanna.XMLElement) throws -> String {
        var tmpUploader: String?
        for link in node.descendants("td") where link.className?.contains("glhide") == true {
            for divLink in link.descendants("div") {
                guard let text = divLink.text, !text.contains("page") else { continue }
                if let aLink = divLink.descendant("a"), aLink["href"]?.contains("uploader") == true,
                   let aText = aLink.text
                {
                    tmpUploader = aText
                } else if text == "(Disowned)" {
                    tmpUploader = text
                }
            }
        }
        guard let uploader = tmpUploader else { throw AppError.parseFailed }
        return uploader
    }
}

// MARK: Favourite mark pieces

extension ListParser {
    /// The site's colours of folders 0–9, as the `border-color` of a favourited gallery's date.
    static let favoriteFolderColors = ["000", "f00", "fa0", "dd0", "080", "9f4", "4bf", "00f", "508", "e8e"]

    /// The folder whose colour `style` gives as its border, e.g. `border-color:#fa0;…`.
    static func parseFavoriteFolder(style: String) -> Int? {
        guard let range = style.range(of: "border-color:#") else { return nil }
        var hex = style[range.upperBound...].prefix(while: \.isHexDigit).lowercased()
        // `#ffaa00` is the same colour as `#fa0`.
        if hex.count == 6 {
            let characters = Array(hex)
            let pairs = stride(from: 0, to: 6, by: 2).map { (characters[$0], characters[$0 + 1]) }
            guard pairs.allSatisfy({ $0.0 == $0.1 }) else { return nil }
            hex = String(pairs.map(\.0))
        }
        return favoriteFolderColors.firstIndex(of: hex)
    }

    /// The favourited date in the row of a gallery's `posted_<gid>` node, if the row shows one.
    static func parseFavoritedDate(near node: Kanna.XMLElement) -> Date? {
        var ancestor = node.parent
        while let element = ancestor, element.tagName != "tr" { ancestor = element.parent }
        guard let row = ancestor else { return nil }
        let text: String?
        if let cell = row.descendants("td").first(where: { $0.className?.split(separator: " ").contains("glfav") == true }) {
            // Compact splits the date and the time into two paragraphs.
            let paragraphs = cell.children.filter { $0.tagName == "p" }.compactMap(\.text)
            text = paragraphs.isEmpty ? cell.text : paragraphs.joined(separator: " ")
        } else {
            text = row.at_xpath(".//p[normalize-space(.)='Favorited:']/following-sibling::p[1]")?.text
        }
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        return try? Parser.parseDate(time: text, format: DateFormat.publish)
    }
}
