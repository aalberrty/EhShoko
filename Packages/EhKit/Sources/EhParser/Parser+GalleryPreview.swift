import EhModels
import Foundation

// MARK: Preview & Image Page

extension Parser {
    public static func parsePreviewPage(doc: HTMLDocument) throws -> PreviewPage {
        let page: PreviewPage? = doc.withHTML { root in
            root.elem("div", id: "gdt").map { parsePreviewPage(in: $0.inner) }
        }
        guard let page else { throw parseGalleryNotice(doc: doc) ?? AppError.parseFailed }
        return page
    }

    static func parsePreviewPage(in grid: HTMLSlice) -> PreviewPage {
        var (combined, standalone, pageURLs) = ([Int: URL](), [Int: URL](), [Int: URL]())
        grid.forEachElement(named: "a") { link in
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

    static func stripCSSQuotes(_ text: Substring) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count >= 2,
           (trimmed.first == "\"" && trimmed.last == "\"") || (trimmed.first == "'" && trimmed.last == "'")
        {
            return String(trimmed.dropFirst().dropLast())
        }
        return trimmed.replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "\"", with: "")
    }

    static func parseQuotedURL(_ text: Substring?) -> URL? {
        guard let text else { return nil }
        let unquoted = stripCSSQuotes(text)
        guard !unquoted.isEmpty else { return nil }
        if let direct = URL(string: unquoted, encodingInvalidCharacters: false) { return direct }
        return URL(string: percentEncodeUnescaped(unquoted))
    }

    /// Percent-encodes illegal URL bytes while preserving already-valid `%XX` escapes.
    private static func percentEncodeUnescaped(_ raw: String) -> String {
        let hex: [UInt8] = Array("0123456789ABCDEF".utf8)
        let bytes = Array(raw.utf8)
        var out = [UInt8]()
        out.reserveCapacity(bytes.count)
        var idx = 0
        while idx < bytes.count {
            let byte = bytes[idx]
            if byte == 0x25, idx + 2 < bytes.count,
               hexDigitValue(bytes[idx + 1]) != nil, hexDigitValue(bytes[idx + 2]) != nil
            {
                out.append(byte); out.append(bytes[idx + 1]); out.append(bytes[idx + 2])
                idx += 3
            } else if byte < 0x80, CharacterSet.urlQueryAllowed.contains(UnicodeScalar(byte)) {
                out.append(byte)
                idx += 1
            } else {
                out.append(0x25); out.append(hex[Int(byte >> 4)]); out.append(hex[Int(byte & 0x0F)])
                idx += 1
            }
        }
        return String(decoding: out, as: UTF8.self)
    }

    public static func parseGTX00IndexFromTitle(from title: String) -> Int? {
        title.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).first.flatMap {
            Int($0.replacingOccurrences(of: "Page ", with: "").trimmingCharacters(in: .whitespaces))
        }
    }

    public static func parsePreviewMode(doc: HTMLDocument) throws -> String {
        let mode: String? = doc.withHTML { root in
            var found: String?
            root.scanTags { tag, _ in
                guard tag.name.equalsLowerASCII("div"), let cls = tag.attr("class") else { return true }
                if cls.equalsASCII("gt100") { found = "gt100"; return false }
                if cls.equalsASCII("gt200") { found = "gt200"; return false }
                return true
            }
            return found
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
