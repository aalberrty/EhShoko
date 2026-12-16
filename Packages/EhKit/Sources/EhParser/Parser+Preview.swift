import EhModels
import Foundation
import Kanna

// MARK: Preview

extension Parser {
    /// Everything a page of a gallery's preview grid lists: each page's thumbnail and the link
    /// to its viewer page. The detail page is the first preview page, so this reads it too.
    ///
    /// Thumbnails cut from a sprite sheet come as the sheet's URL with the crop in its query
    /// (`CombinedPreviewURL`); a page that has any shows only those.
    ///
    /// - Throws: the gallery's notice (`copyrightClaim`, `expunged`) when the page shows one,
    ///   otherwise `.parseFailed` when the grid is missing.
    public static func parsePreviewPage(doc: HTMLDocument) throws -> PreviewPage {
        guard let grid = doc.at_xpath("//div [@id='gdt']")
        else { throw parseGalleryNotice(doc: doc) ?? AppError.parseFailed }

        var combinedURLs = [Int: URL]()
        var standaloneURLs = [Int: URL]()
        var pageURLs = [Int: URL]()
        for link in grid.xpath("//a") {
            guard let preview = link.at_xpath(".//div[@title and @style]"),
                  let title = preview["title"], let style = preview["style"],
                  let index = parseGTX00IndexFromTitle(from: title)
            else { continue }

            if let pageURL = link["href"].flatMap(URL.init(string:)) {
                pageURLs[index] = pageURL
            }
            if let url = parseCombinedPreviewURL(style: style) {
                combinedURLs[index] = url
            } else if let url = parseStandalonePreviewURL(style: style) {
                standaloneURLs[index] = url
            }
        }
        return PreviewPage(previewURLs: combinedURLs.isEmpty ? standaloneURLs : combinedURLs, pageURLs: pageURLs)
    }

    /// `width:100px;height:142px;background:transparent url(…) -200px 0 no-repeat`
    private static func parseCombinedPreviewURL(style: String) -> URL? {
        guard let rangeA = style.range(of: "width:"),
              let rangeB = style.range(of: "px;height:"),
              let rangeC = style.range(of: "px;background"),
              let rangeD = style.range(of: "url("),
              let rangeE = style.range(of: ") -"),
              let rangeF = style[rangeE.upperBound...].range(of: "px "),
              rangeA.upperBound <= rangeB.lowerBound,
              rangeB.upperBound <= rangeC.lowerBound,
              rangeD.upperBound <= rangeE.lowerBound,
              let url = parseQuotedURL(style[rangeD.upperBound..<rangeE.lowerBound])
        else { return nil }
        return CombinedPreviewURL.url(
            plainURL: url,
            width: String(style[rangeA.upperBound..<rangeB.lowerBound]),
            height: String(style[rangeB.upperBound..<rangeC.lowerBound]),
            offset: String(style[rangeE.upperBound..<rangeF.lowerBound])
        )
    }

    private static func parseStandalonePreviewURL(style: String) -> URL? {
        guard let rangeA = style.range(of: "url("),
              let rangeB = style.range(of: ")"),
              rangeA.upperBound <= rangeB.lowerBound
        else { return nil }
        return parseQuotedURL(style[rangeA.upperBound..<rangeB.lowerBound])
    }

    private static func parseQuotedURL(_ text: Substring) -> URL? {
        text.replacingOccurrences(of: "'", with: "")
            .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)
            .flatMap(URL.init(string:))
    }

    /// `"Page 12: name.jpg"` → `12`.
    public static func parseGTX00IndexFromTitle(from title: String) -> Int? {
        // The probable format of page title is "Page [Number]: filename"
        (
            title
                .components(separatedBy: ":")
                .first?
                .replacingOccurrences(of: "Page ", with: "")
                .trimmingCharacters(in: .whitespaces)
        )
        .flatMap(Int.init)
    }

    /// `"gt100"` (normal) or `"gt200"` (large) previews.
    public static func parsePreviewMode(doc: HTMLDocument) throws -> String {
        if doc.at_xpath("//div [@class='gt100']") != nil {
            return "gt100"
        } else if doc.at_xpath("//div [@class='gt200']") != nil {
            return "gt200"
        } else {
            throw AppError.parseFailed
        }
    }
}

// MARK: Image page

extension Parser {
    /// The `nl` value of an image page's "Reload broken image" link.
    public static func parseSkipServerIdentifier(doc: HTMLDocument) throws -> String {
        guard let text = doc.at_xpath("//div [@id='i6']")?.at_xpath("//a [@id='loadfail']")?["onclick"],
              let rangeA = text.range(of: "nl('"), let rangeB = text.range(of: "')"),
              rangeA.upperBound <= rangeB.lowerBound
        else { throw AppError.parseFailed }
        return .init(text[rangeA.upperBound..<rangeB.lowerBound])
    }

    /// The image and (if offered) original image URL on a single image page. `index` is
    /// passed through so results can be collected.
    public static func parseGalleryNormalImageURL(doc: HTMLDocument, index: Int) throws -> (Int, URL, URL?) {
        guard let i3Node = doc.at_xpath("//div [@id='i3']"),
              let imageURLString = i3Node.at_xpath("//img")?["src"],
              let imageURL = URL(string: imageURLString)
        else { throw AppError.parseFailed }

        guard let i7Node = doc.at_xpath("//div [@id='i7']"),
              let originalImageURLString = i7Node.at_xpath("//a")?["href"],
              let originalImageURL = URL(string: originalImageURLString)
        else { return (index, imageURL, nil) }

        return (index, imageURL, originalImageURL)
    }
}
