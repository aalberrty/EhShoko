import EhModels
import Foundation

// MARK: Tag Translation & MPV (JSON)

extension Parser {
    /// Reads `published_at` from a GitHub "latest release" response.
    public static func parseTagTranslatorReleaseDate(data: Data, updatedDate: Date) throws -> Date {
        let publishedAt: String? = try data.withUnsafeBytes { raw in
            var scanner = JSONScanner(raw: raw, pos: 0, end: raw.count)
            return try scanner.parseReleaseDateString()
        }
        guard let publishedAt, let postedDate = DateParse.githubDate(publishedAt)
        else { throw AppError.parseFailed }
        guard postedDate > updatedDate else { throw AppError.noUpdates }
        return postedDate
    }

    /// Single-pass UTF-8 decoder for EhTagTranslation `db.raw.json`, keyed by namespace + tag.
    public static func parseTagTranslations(data: Data) throws -> [String: TagTranslation] {
        try data.withUnsafeBytes { raw in
            var scanner = JSONScanner(raw: raw, pos: 0, end: raw.count)
            return try scanner.parseTagTranslationDB()
        }
    }

    /// The multi-page viewer key and 1-based per-page image keys from the MPV page's script.
    public static func parseMPVKeys(doc: HTMLDocument) throws -> (String, [Int: String]) {
        try doc.withHTML { root in
            var mpvKey: String?
            var imgKeys = [Int: String]()
            try root.forEachElement(
                named: "script", where: { $0.attr("type")?.equalsASCII("text/javascript") == true }
            ) { script in
                let raw = script.inner
                guard let posA = raw.indexOfASCII("mpvkey = \""),
                      let posB = raw.indexOfASCII("\";\nvar imagelist = ", from: posA + 10)
                else { return }
                mpvKey = raw.sub(posA + 10, posB).rawString()
                var scanner = JSONScanner(raw: raw.raw, pos: posB + 19, end: raw.end)
                try scanner.parseMPVImageList(into: &imgKeys)
            }
            guard let mpvKey, !imgKeys.isEmpty else { throw AppError.parseFailed }
            return (mpvKey, imgKeys)
        }
    }

    /// Decodes the `imagedispatch` API response into `(imageURL, originalURL, skipServerID)`.
    public static func parseGalleryMPVImageURL(data: Data, host: GalleryHost) throws -> (URL, URL?, String) {
        try data.withUnsafeBytes { raw in
            var scanner = JSONScanner(raw: raw, pos: 0, end: raw.count)
            return try scanner.parseMPVImageDispatch(host: host)
        }
    }
}

// MARK: HTML5 Entity Decoder

enum HTMLEntity {
    private static let named: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}",
        "ndash": "–", "mdash": "—", "hellip": "…", "lsquo": "‘", "rsquo": "’", "ldquo": "“",
        "rdquo": "”", "laquo": "«", "raquo": "»", "bull": "•", "middot": "·", "copy": "©",
        "reg": "®", "trade": "™", "times": "×", "divide": "÷", "plusmn": "±", "deg": "°",
        "cent": "¢", "pound": "£", "yen": "¥", "euro": "€", "sect": "§", "para": "¶",
        "shy": "\u{00AD}", "larr": "←", "rarr": "→", "uarr": "↑", "darr": "↓", "hearts": "♥",
        "spades": "♠", "clubs": "♣", "diams": "♦", "star": "☆", "frac12": "½", "frac14": "¼",
        "frac34": "¾", "ensp": "\u{2002}", "emsp": "\u{2003}", "thinsp": "\u{2009}",
        "zwnj": "\u{200C}", "zwj": "\u{200D}"
    ]

    static func decode(_ slice: HTMLSlice) -> String {
        guard slice.indexOfByte(0x26) != nil else { return slice.rawString() }
        var out = [UInt8]()
        out.reserveCapacity(slice.count)
        var pos = slice.start
        while pos < slice.end {
            guard let ampPos = slice.indexOfByte(0x26, from: pos) else {
                out.append(contentsOf: UnsafeRawBufferPointer(rebasing: slice.raw[pos..<slice.end]))
                break
            }
            if ampPos > pos { out.append(contentsOf: UnsafeRawBufferPointer(rebasing: slice.raw[pos..<ampPos])) }
            if let (decoded, nextPos) = parseEntity(slice, at: ampPos) {
                out.append(contentsOf: decoded.utf8)
                pos = nextPos
            } else {
                out.append(0x26)
                pos = ampPos + 1
            }
        }
        return String(decoding: out, as: UTF8.self)
    }

    private static func parseEntity(_ slice: HTMLSlice, at ampPos: Int) -> (String, Int)? {
        let limit = min(slice.end, ampPos + 16)
        var semiPos = ampPos + 1
        while semiPos < limit {
            let byte = slice[semiPos]
            if byte == 0x3B { break }
            if byte == 0x26 || byte == 0x3C || isASCIIWhitespace(byte) { return nil }
            semiPos += 1
        }
        guard semiPos < limit, slice[semiPos] == 0x3B, semiPos > ampPos + 1 else { return nil }
        let body = slice.sub(ampPos + 1, semiPos)
        let decoded: String? = (body[body.start] == 0x23) ? decodeNumeric(body) : named[body.rawString()]
        return decoded.map { ($0, semiPos + 1) }
    }

    private static func decodeNumeric(_ body: HTMLSlice) -> String? {
        guard body.count >= 2 else { return nil }
        let isHex = body[body.start + 1] == 0x78 || body[body.start + 1] == 0x58
        let digits = body.sub(body.start + (isHex ? 2 : 1), body.end)
        guard !digits.isEmpty else { return nil }
        var total: UInt32 = 0
        for pos in digits.start..<digits.end {
            guard let digit = isHex ? hexDigitValue(digits[pos]) : decDigitValue(digits[pos]) else { return nil }
            total = isHex ? ((total &<< 4) | digit) : (total &* 10 &+ digit)
            if total > 0x10FFFF { return nil }
        }
        guard total > 0, let scalar = Unicode.Scalar(total) else { return nil }
        return String(scalar)
    }
}

// MARK: Zero-Copy UTF-8 JSON Scanner

struct JSONScanner {
    let raw: UnsafeRawBufferPointer
    var pos: Int
    let end: Int

    mutating func parseReleaseDateString() throws -> String? {
        try expectByte(0x7B)
        var publishedAt: String?
        var isFirst = true
        while let keySlice = try nextObjectKey(isFirst: &isFirst) {
            if keySlice.equalsASCII("published_at"), peekByte() == 0x22 { publishedAt = try readString() }
            else { try skipValue(depth: 0) }
        }
        try expectEnd()
        return publishedAt
    }

    mutating func parseTagTranslationDB() throws -> [String: TagTranslation] {
        try expectByte(0x7B)
        var translations = [String: TagTranslation]()
        var (sawData, isFirst) = (false, true)
        while let keySlice = try nextObjectKey(isFirst: &isFirst) {
            if keySlice.equalsASCII("data") {
                sawData = true
                try expectByte(0x5B)
                var firstItem = true
                while try nextArrayElement(isFirst: &firstItem) { try parseNamespaceModel(into: &translations) }
            } else {
                try skipValue(depth: 0)
            }
        }
        try expectEnd()
        guard sawData, !translations.isEmpty else { throw AppError.parseFailed }
        return translations
    }

    private mutating func parseNamespaceModel(into translations: inout [String: TagTranslation]) throws {
        try expectByte(0x7B)
        var namespace: TagNamespace?
        var sawNamespace = false
        var deferredDataPos: Int?
        var isFirst = true
        while let keySlice = try nextObjectKey(isFirst: &isFirst) {
            if keySlice.equalsASCII("namespace") {
                namespace = TagNamespace(rawValue: try readString())
                sawNamespace = true
            } else if keySlice.equalsASCII("data") {
                if sawNamespace, let validNS = namespace {
                    try parseTagEntries(namespace: validNS, into: &translations)
                } else {
                    if !sawNamespace { deferredDataPos = pos }
                    try skipValue(depth: 0)
                }
            } else {
                try skipValue(depth: 0)
            }
        }
        if let dataPos = deferredDataPos, let validNS = namespace {
            let savedPos = pos
            pos = dataPos
            try parseTagEntries(namespace: validNS, into: &translations)
            pos = savedPos
        }
    }

    private mutating func parseTagEntries(
        namespace: TagNamespace, into translations: inout [String: TagTranslation]
    ) throws {
        try expectByte(0x7B)
        let prefix = namespace.rawValue
        var isFirst = true
        while let keySlice = try nextObjectKey(isFirst: &isFirst) {
            let tagKey = try decodeRawString(keySlice)
            let item = try parseTagItem()
            let fullKey = prefix + tagKey
            if translations[fullKey] == nil {
                translations[fullKey] = TagTranslation(
                    namespace: namespace, key: tagKey, value: item.name,
                    description: item.intro, linksString: item.links
                )
            }
        }
    }

    private mutating func parseTagItem() throws -> (name: String, intro: String?, links: String?) {
        try expectByte(0x7B)
        var (name, intro, links): (String?, String?, String?) = (nil, nil, nil)
        var isFirst = true
        while let keySlice = try nextObjectKey(isFirst: &isFirst) {
            if keySlice.equalsASCII("name") { name = try readString() }
            else if keySlice.equalsASCII("intro") { intro = try readOptionalString() }
            else if keySlice.equalsASCII("links") { links = try readOptionalString() }
            else { try skipValue(depth: 0) }
        }
        guard let name else { throw AppError.parseFailed }
        return (name, intro, links)
    }

    mutating func parseMPVImageList(into imgKeys: inout [Int: String]) throws {
        try expectByte(0x5B)
        var (pageIndex, isFirstElem) = (1, true)
        while try nextArrayElement(isFirst: &isFirstElem) {
            try expectByte(0x7B)
            var foundKey: String?
            var isFirstPair = true
            while let keySlice = try nextObjectKey(isFirst: &isFirstPair) {
                if keySlice.equalsASCII("k") { foundKey = try readString() }
                else { try skipValue(depth: 0) }
            }
            if let foundKey { imgKeys[pageIndex] = foundKey }
            pageIndex += 1
        }
    }

    mutating func parseMPVImageDispatch(host: GalleryHost) throws -> (URL, URL?, String) {
        try expectByte(0x7B)
        var imageURL: URL?
        var (originalPath, skipServerID): (String?, String?) = (nil, nil)
        var isFirst = true
        while let keySlice = try nextObjectKey(isFirst: &isFirst) {
            if keySlice.equalsASCII("i"), peekByte() == 0x22 { imageURL = URL(string: try readString()) }
            else if keySlice.equalsASCII("s") { skipServerID = try readStringOrInt() }
            else if keySlice.equalsASCII("lf"), peekByte() == 0x22 { originalPath = try readString() }
            else { try skipValue(depth: 0) }
        }
        try expectEnd()
        guard let imageURL, let skipServerID else { throw AppError.parseFailed }
        return (imageURL, originalPath.map { host.url.appendingPathComponent($0) }, skipServerID)
    }
}

private extension JSONScanner {
    mutating func nextObjectKey(isFirst: inout Bool) throws -> HTMLSlice? {
        guard try advanceCollection(closeByte: 0x7D, isFirst: &isFirst) else { return nil }
        let keySlice = try scanStringRaw()
        try expectByte(0x3A)
        skipWS()
        return keySlice
    }

    mutating func nextArrayElement(isFirst: inout Bool) throws -> Bool {
        try advanceCollection(closeByte: 0x5D, isFirst: &isFirst)
    }

    mutating func advanceCollection(closeByte: UInt8, isFirst: inout Bool) throws -> Bool {
        skipWS()
        guard pos < end else { throw AppError.parseFailed }
        if raw[pos] == closeByte {
            pos += 1
            return false
        }
        if isFirst {
            isFirst = false
        } else {
            guard raw[pos] == 0x2C else { throw AppError.parseFailed }
            pos += 1
            skipWS()
        }
        return true
    }

    mutating func skipWS() {
        while pos < end && (raw[pos] == 0x20 || raw[pos] == 0x09 || raw[pos] == 0x0A || raw[pos] == 0x0D) {
            pos += 1
        }
    }

    mutating func peekByte() -> UInt8? {
        skipWS()
        return pos < end ? raw[pos] : nil
    }
    mutating func expectByte(_ target: UInt8) throws {
        skipWS()
        guard pos < end, raw[pos] == target else { throw AppError.parseFailed }
        pos += 1
    }
    mutating func expectEnd() throws {
        skipWS()
        guard pos == end else { throw AppError.parseFailed }
    }
    mutating func readString() throws -> String { try decodeRawString(try scanStringRaw()) }
    mutating func readOptionalString() throws -> String? {
        skipWS()
        guard pos < end else { throw AppError.parseFailed }
        if raw[pos] == 0x6E {
            try expectLiteral("null")
            return nil
        }
        return try readString()
    }

    mutating func readStringOrInt() throws -> String {
        skipWS()
        guard pos < end else { throw AppError.parseFailed }
        if raw[pos] == 0x22 { return try readString() }
        let numStart = pos
        if raw[pos] == 0x2D { pos += 1 }
        try scanIntDigits()
        if pos < end && (raw[pos] == 0x2E || raw[pos] == 0x65 || raw[pos] == 0x45) { throw AppError.parseFailed }
        let text = HTMLSlice(raw: raw, start: numStart, end: pos).rawString()
        guard Int(text) != nil else { throw AppError.parseFailed }
        return text
    }

    mutating func scanIntDigits() throws {
        guard pos < end else { throw AppError.parseFailed }
        if raw[pos] == 0x30 {
            pos += 1
            if pos < end && raw[pos] >= 0x30 && raw[pos] <= 0x39 { throw AppError.parseFailed }
        } else if raw[pos] >= 0x31 && raw[pos] <= 0x39 {
            while pos < end && raw[pos] >= 0x30 && raw[pos] <= 0x39 { pos += 1 }
        } else {
            throw AppError.parseFailed
        }
    }

    mutating func scanStringRaw() throws -> HTMLSlice {
        try expectByte(0x22)
        let innerStart = pos
        while pos < end {
            let byte = raw[pos]
            if byte == 0x22 {
                let slice = HTMLSlice(raw: raw, start: innerStart, end: pos)
                pos += 1
                return slice
            }
            if byte == 0x5C {
                pos += 2
                guard pos <= end else { throw AppError.parseFailed }
                continue
            }
            if byte < 0x20 { throw AppError.parseFailed }
            pos += 1
        }
        throw AppError.parseFailed
    }

    func decodeRawString(_ slice: HTMLSlice) throws -> String {
        guard slice.indexOfByte(0x5C) != nil else { return slice.rawString() }
        var out = [UInt8]()
        out.reserveCapacity(slice.count)
        var idx = slice.start
        while idx < slice.end {
            let byte = slice[idx]
            if byte != 0x5C {
                out.append(byte)
                idx += 1
                continue
            }
            idx += 1
            guard idx < slice.end else { throw AppError.parseFailed }
            try appendJSONEscape(slice, idx: &idx, into: &out)
        }
        return String(decoding: out, as: UTF8.self)
    }

    func appendJSONEscape(_ slice: HTMLSlice, idx: inout Int, into out: inout [UInt8]) throws {
        let esc = slice[idx]
        idx += 1
        switch esc {
        case 0x22, 0x5C, 0x2F: out.append(esc)
        case 0x62: out.append(0x08)
        case 0x66: out.append(0x0C)
        case 0x6E: out.append(0x0A)
        case 0x72: out.append(0x0D)
        case 0x74: out.append(0x09)
        case 0x75: try appendUnicodeEscape(slice, idx: &idx, into: &out)
        default: throw AppError.parseFailed
        }
    }

    func appendUnicodeEscape(_ slice: HTMLSlice, idx: inout Int, into out: inout [UInt8]) throws {
        let first = try parseHex4(slice, idx: &idx)
        if first >= 0xD800 && first <= 0xDBFF {
            guard idx + 6 <= slice.end, slice[idx] == 0x5C, slice[idx + 1] == 0x75
            else { throw AppError.parseFailed }
            idx += 2
            let second = try parseHex4(slice, idx: &idx)
            guard second >= 0xDC00 && second <= 0xDFFF,
                  let scalar = Unicode.Scalar(0x10000 + ((first - 0xD800) << 10) + (second - 0xDC00))
            else { throw AppError.parseFailed }
            out.append(contentsOf: String(scalar).utf8)
        } else {
            guard let scalar = Unicode.Scalar(first) else { throw AppError.parseFailed }
            out.append(contentsOf: String(scalar).utf8)
        }
    }

    func parseHex4(_ slice: HTMLSlice, idx: inout Int) throws -> UInt32 {
        guard idx + 4 <= slice.end else { throw AppError.parseFailed }
        var total: UInt32 = 0
        for _ in 0..<4 {
            guard let digit = hexDigitValue(slice[idx]) else { throw AppError.parseFailed }
            total = (total << 4) | digit
            idx += 1
        }
        return total
    }

    mutating func skipValue(depth: Int) throws {
        guard depth < 64 else { throw AppError.parseFailed }
        skipWS()
        guard pos < end else { throw AppError.parseFailed }
        switch raw[pos] {
        case 0x22: _ = try scanStringRaw()
        case 0x7B:
            pos += 1
            var isFirst = true
            while try nextObjectKey(isFirst: &isFirst) != nil { try skipValue(depth: depth + 1) }
        case 0x5B:
            pos += 1
            var isFirst = true
            while try nextArrayElement(isFirst: &isFirst) { try skipValue(depth: depth + 1) }
        case 0x74: try expectLiteral("true")
        case 0x66: try expectLiteral("false")
        case 0x6E: try expectLiteral("null")
        default: try skipNumber()
        }
    }

    mutating func expectLiteral(_ literal: StaticString) throws {
        let len = literal.utf8CodeUnitCount
        guard pos + len <= end, HTMLSlice(raw: raw, start: pos, end: pos + len).equalsASCII(literal)
        else { throw AppError.parseFailed }
        pos += len
    }

    mutating func skipNumber() throws {
        if pos < end && raw[pos] == 0x2D { pos += 1 }
        try scanIntDigits()
        if pos < end && raw[pos] == 0x2E {
            pos += 1
            try requireDigits()
        }
        if pos < end && (raw[pos] == 0x65 || raw[pos] == 0x45) {
            pos += 1
            if pos < end && (raw[pos] == 0x2B || raw[pos] == 0x2D) { pos += 1 }
            try requireDigits()
        }
    }

    mutating func requireDigits() throws {
        let startPos = pos
        while pos < end && raw[pos] >= 0x30 && raw[pos] <= 0x39 { pos += 1 }
        guard pos > startPos else { throw AppError.parseFailed }
    }
}
