import Foundation

extension Identifiable where Self: RawRepresentable {
    public var id: RawValue { rawValue }
}

// MARK: - Tags

public enum TagNamespace: String, Codable, Sendable, Hashable, CaseIterable {
    case reclass, language, parody, character, group, artist
    case male, female, mixed, cosplayer, other, temp

    private static let weights: [TagNamespace: Float] = [
        .reclass: 1, .language: 2, .parody: 3.3, .character: 2.8, .group: 2.2, .artist: 2.5,
        .male: 8.5, .female: 9, .mixed: 8, .cosplayer: 2.4, .other: 10, .temp: 0.1
    ]
    private static let abbrs: [TagNamespace: String] = [
        .reclass: "r", .language: "l", .parody: "p", .character: "c", .group: "g", .artist: "a",
        .male: "m", .female: "f", .mixed: "x", .cosplayer: "cos", .other: "o"
    ]
    public static let abbreviations: [String: String] = .init(
        uniqueKeysWithValues: abbrs.map { ($0.key.rawValue, $0.value) }
    )
    public var weight: Float { Self.weights[self] ?? 0 }
    public var abbreviation: String? { Self.abbrs[self] }
}

public struct TagTranslation: Codable, Sendable, Hashable {
    public let namespace: TagNamespace
    public let key, value: String
    public var description, linksString: String?

    public init(
        namespace: TagNamespace, key: String, value: String,
        description: String? = nil, linksString: String? = nil
    ) {
        self.namespace = namespace
        self.key = key
        self.value = value
        self.description = description
        self.linksString = linksString
    }

    public var searchKeyword: String {
        let prefix = namespace.abbreviation ?? namespace.rawValue
        let term = key.contains(" ") ? "\"\(key)$\"" : "\(key)$"
        return "\(prefix):\(term)"
    }
    /// Scores against `keyword`, favouring short values and prefix matches via an ASCII/CJK UTF-8 fast path.
    public func getSuggestion(keyword: String, originalKeyword: String, matchesNamespace: Bool) -> TagSuggestion {
        let keyRange = Self.fastCaseInsensitiveRange(of: keyword, in: key)
        let valueRange = Self.fastCaseInsensitiveRange(of: keyword, in: value)
        var weight: Float = .zero
        if keyRange != nil || valueRange != nil {
            let factor = namespace.weight * Float(keyword.count + 1)
            if let range = keyRange {
                weight += factor / Float(Self.fastCharCount(key)) * (range.lowerBound == key.startIndex ? 2.0 : 1.0)
            }
            if let range = valueRange {
                weight += factor / Float(Self.fastCharCount(value)) * (range.lowerBound == value.startIndex ? 2.0 : 1.0)
            }
        }
        return TagSuggestion(
            tag: self, weight: weight, keyRange: keyRange, valueRange: valueRange,
            originalKeyword: originalKeyword, matchesNamespace: matchesNamespace
        )
    }

    private enum FastMatch { case found(Int), notFound, fallback }
    private static func fastCharCount(_ text: String) -> Int {
        text.utf8.contains { $0 >= 0x80 || $0 == 0x0D } ? text.count : text.utf8.count
    }
    /// Pure-Swift UTF-8 search when both strings contain only ASCII (no CR) and CJK Unified Ideographs
    /// (`U+4000...U+9FFF`, zero case mappings or combining marks); falls back to Foundation otherwise.
    private static func fastCaseInsensitiveRange(of needle: String, in haystack: String) -> Range<String.Index>? {
        guard !needle.isEmpty else { return nil }
        let outcome: FastMatch = haystack.utf8.withContiguousStorageIfAvailable { hBuf in
            needle.utf8.withContiguousStorageIfAvailable { nBuf -> FastMatch in
                guard isFastFoldSafe(nBuf), isFastFoldSafe(hBuf) else { return .fallback }
                return findASCIIFolded(needle: nBuf, in: hBuf).map(FastMatch.found) ?? .notFound
            } ?? .fallback
        } ?? .fallback
        switch outcome {
        case .found(let offset):
            let start = haystack.utf8.index(haystack.utf8.startIndex, offsetBy: offset)
            return start..<haystack.utf8.index(start, offsetBy: needle.utf8.count)
        case .notFound: return nil
        case .fallback: return haystack.range(of: needle, options: .caseInsensitive)
        }
    }
    private static func isFastFoldSafe(_ buffer: UnsafeBufferPointer<UInt8>) -> Bool {
        var idx = 0
        while idx < buffer.count {
            let byte = buffer[idx]
            if byte < 0x80 && byte != 0x0D { idx += 1 } else if byte >= 0xE4 && byte <= 0xE9 { idx += 3 } else {
                return false
            }
        }
        return true
    }
    private static func findASCIIFolded(
        needle: UnsafeBufferPointer<UInt8>, in haystack: UnsafeBufferPointer<UInt8>
    ) -> Int? {
        let nCount = needle.count
        guard nCount > 0, nCount <= haystack.count else { return nil }
        let first = foldASCII(needle[0])
        for idx in 0...(haystack.count - nCount) where foldASCII(haystack[idx]) == first {
            if matchesAt(idx, needle: needle, haystack: haystack) { return idx }
        }
        return nil
    }
    private static func matchesAt(
        _ base: Int, needle: UnsafeBufferPointer<UInt8>, haystack: UnsafeBufferPointer<UInt8>
    ) -> Bool {
        for sub in 1..<needle.count where foldASCII(haystack[base + sub]) != foldASCII(needle[sub]) { return false }
        return true
    }
    @inline(__always)
    private static func foldASCII(_ byte: UInt8) -> UInt8 {
        (byte >= 0x41 && byte <= 0x5A) ? (byte | 0x20) : byte
    }
}

public struct TagSuggestion: Sendable, Hashable, Identifiable {
    public let id: UUID
    public let tag: TagTranslation
    public let weight: Float
    public let keyRange, valueRange: Range<String.Index>?
    public let originalKeyword: String
    public let matchesNamespace: Bool

    public init(
        id: UUID = .init(), tag: TagTranslation, weight: Float, keyRange: Range<String.Index>?,
        valueRange: Range<String.Index>?, originalKeyword: String, matchesNamespace: Bool
    ) {
        self.id = id
        self.tag = tag
        self.weight = weight
        self.keyRange = keyRange
        self.valueRange = valueRange
        self.originalKeyword = originalKeyword
        self.matchesNamespace = matchesNamespace
    }

    /// Splits `string` around `range`, bounds-checking each part independently.
    public static func segments(
        of string: String, around range: Range<String.Index>?
    ) -> (before: String, match: String, after: String) {
        guard let range else { return (string, "", "") }
        let before = string.endIndex >= range.lowerBound
            ? String(string[string.startIndex..<range.lowerBound]) : string
        let match = range.upperBound <= string.endIndex && range.lowerBound >= string.startIndex
            ? String(string[range]) : ""
        let after = range.upperBound < string.endIndex ? String(string[range.upperBound..<string.endIndex]) : ""
        return (before, match, after)
    }
}

public struct TagDetail: Sendable, Hashable {
    public let title, description: String
    public let imageURLs, links: [URL]
    public init(title: String, description: String, imageURLs: [URL], links: [URL]) {
        self.title = title
        self.description = description
        self.imageURLs = imageURLs
        self.links = links
    }
}

public enum TranslatableLanguage: Sendable, Hashable, CaseIterable {
    case english, japanese, simplifiedChinese, traditionalChinese

    public static func matching(preferredLanguage: String) -> TranslatableLanguage? {
        allCases.first { preferredLanguage.contains($0.languageCode) }
    }
    public var languageCode: String {
        switch self {
        case .english: "en"
        case .japanese: "ja"
        case .simplifiedChinese: "zh-Hans"
        case .traditionalChinese: "zh-Hant"
        }
    }
    public var repoName: String {
        switch self {
        case .english: "EhPanda-Team/EhTagTranslation_Database_EN"
        case .japanese: "EhPanda-Team/EhTagTranslation_Database_JPN"
        case .simplifiedChinese, .traditionalChinese: "EhTagTranslation/Database"
        }
    }
    public var remoteFilename: String { "db.raw.json" }
}

/// The `db.raw.json` release asset of the EhTagTranslation database.
public struct EhTagTranslationDatabaseResponse: Codable, Sendable {
    public let data: [Model]

    /// Direct single-pass build keyed by namespace raw value + tag key (first entry wins on collision).
    public var tagTranslations: [String: TagTranslation] {
        var total = 0
        for model in data where TagNamespace(rawValue: model.namespace) != nil { total += model.data.count }
        var result = [String: TagTranslation](minimumCapacity: total)
        for model in data {
            guard let namespace = TagNamespace(rawValue: model.namespace) else { continue }
            let prefix = namespace.rawValue
            for (key, item) in model.data {
                let composite = prefix + key
                if result[composite] == nil {
                    result[composite] = TagTranslation(
                        namespace: namespace, key: key, value: item.name,
                        description: item.intro, linksString: item.links
                    )
                }
            }
        }
        return result
    }
    public struct Item: Codable, Sendable {
        public let name: String
        public var intro, links: String?
    }
    public struct Model: Codable, Sendable {
        public let namespace: String
        public let data: [String: Item]
        public var tagTranslations: [TagTranslation] {
            guard let namespace = TagNamespace(rawValue: namespace) else { return [] }
            return data.map {
                .init(namespace: namespace, key: $0, value: $1.name, description: $1.intro, linksString: $1.links)
            }
        }
    }
}

// MARK: - Support

public enum BanInterval: Sendable, Hashable {
    case days(_: Int, hours: Int?)
    case hours(_: Int, minutes: Int?)
    case minutes(_: Int, seconds: Int?)
    case unrecognized(content: String)
}

public enum AppError: Error, Sendable, Identifiable, Hashable {
    case databaseCorrupted(String?)
    case copyrightClaim(String)
    case ipBanned(BanInterval)
    case expunged(String)
    case networkingFailed, webImageFailed, parseFailed, exhentaiAccessDenied, loginRequired
    case serverError(Int)
    case challenged, notOnEhentai, loginNotAccepted, noUpdates, notFound, unknown

    public var id: String { localizedDescription }
    public var isRetryable: Bool {
        switch self {
        case .copyrightClaim, .expunged: false
        default: true
        }
    }
    public var localizedDescription: String {
        switch self {
        case .databaseCorrupted: "Database Corrupted"
        case .copyrightClaim: "Copyright Claim"
        case .ipBanned: "IP Banned"
        case .expunged: "Gallery Expunged"
        case .networkingFailed: "Network Error"
        case .webImageFailed: "Web image loading error"
        case .parseFailed: "Parse Error"
        case .exhentaiAccessDenied: "ExHentai Access Denied"
        case .loginRequired: "Login Required"
        case .serverError(let status): "Server Error \(status)"
        case .challenged: "Cloudflare Challenge"
        case .notOnEhentai: "Not on E-Hentai"
        case .loginNotAccepted: "Login Not Accepted"
        case .noUpdates: "No updates available"
        case .notFound: "Not found"
        case .unknown: "Unknown Error"
        }
    }
}

public enum LoadingState: Sendable, Hashable {
    case idle, loading, failed(AppError)
    public var isLoading: Bool { self == .loading }
    public var failed: AppError? { if case .failed(let error) = self { error } else { nil } }
}

public struct PageNumber: Sendable, Hashable, Codable {
    public var current, maximum: Int
    public var lastItemTimestamp: String?
    public var isNextButtonEnabled: Bool

    public init(
        current: Int = 0, maximum: Int = 0, lastItemTimestamp: String? = nil, isNextButtonEnabled: Bool = false
    ) {
        self.current = current
        self.maximum = maximum
        self.lastItemTimestamp = lastItemTimestamp
        self.isNextButtonEnabled = isNextButtonEnabled
    }
    public var isSinglePage: Bool { current == 0 && maximum == 0 }
    public func hasNextPage(isNumericBased: Bool = false) -> Bool {
        isNumericBased ? current < maximum : isNextButtonEnabled
    }
}

extension String {
    package var firstLetterCapitalized: String {
        guard let firstByte = utf8.first else { return "" }
        guard firstByte < 0x80 else { return prefix(1).capitalized + dropFirst() }
        guard firstByte >= 0x61 && firstByte <= 0x7A else { return self }
        return String(unsafeUninitializedCapacity: utf8.count) { buffer in
            var offset = 0
            for byte in utf8 {
                buffer[offset] = byte
                offset += 1
            }
            buffer[0] &= ~0x20
            return offset
        }
    }
    /// Pure-Swift check that the whole string is a valid `http`/`https` URL (avoids `NSDataDetector`).
    package var isValidURL: Bool {
        let bytes = utf8
        guard let hostStart = Self.httpAuthorityStart(in: bytes) else { return false }
        var hasNonASCII = false
        for byte in bytes {
            if byte <= 0x20 || byte == 0x7F { return false }
            if byte >= 0x80 { hasNonASCII = true }
        }
        if hasNonASCII, unicodeScalars.contains(where: { $0.properties.isWhitespace }) { return false }
        return Self.hasValidHost(in: bytes, from: hostStart) && URL(string: self) != nil
    }
    private static func httpAuthorityStart(in bytes: UTF8View) -> UTF8View.Index? {
        guard bytes.count >= 10 else { return nil }
        var idx = bytes.startIndex
        func nextByte() -> UInt8 {
            let value = bytes[idx]
            idx = bytes.index(after: idx)
            return value
        }
        guard (nextByte() | 0x20) == 0x68, (nextByte() | 0x20) == 0x74,
              (nextByte() | 0x20) == 0x74, (nextByte() | 0x20) == 0x70 else { return nil }
        var sep = nextByte()
        if (sep | 0x20) == 0x73 { sep = nextByte() }
        guard sep == 0x3A, nextByte() == 0x2F, nextByte() == 0x2F else { return nil }
        return idx
    }
    private static func hasValidHost(in bytes: UTF8View, from start: UTF8View.Index) -> Bool {
        let authorityEnd = bytes[start...].firstIndex { $0 == 0x2F || $0 == 0x3F || $0 == 0x23 } ?? bytes.endIndex
        let hostStart = bytes[start..<authorityEnd].lastIndex(of: 0x40).map { bytes.index(after: $0) } ?? start
        guard hostStart < authorityEnd else { return false }
        if bytes[hostStart] == 0x5B {
            guard let close = bytes[hostStart..<authorityEnd].firstIndex(of: 0x5D) else { return false }
            let afterClose = bytes.index(after: close)
            return afterClose == authorityEnd || isValidPort(bytes, from: afterClose, to: authorityEnd)
        }
        if let colon = bytes[hostStart..<authorityEnd].firstIndex(of: 0x3A) {
            return isValidPort(bytes, from: colon, to: authorityEnd) && isValidDomain(bytes[hostStart..<colon])
        }
        return isValidDomain(bytes[hostStart..<authorityEnd])
    }
    private static func isValidPort(_ bytes: UTF8View, from colon: UTF8View.Index, to end: UTF8View.Index) -> Bool {
        let portStart = bytes.index(after: colon)
        return bytes[colon] == 0x3A && portStart < end && bytes[portStart..<end].allSatisfy { $0 >= 0x30 && $0 <= 0x39 }
    }
    private static func isValidDomain(_ host: UTF8View.SubSequence) -> Bool {
        guard !host.isEmpty, host.first != 0x2E, host.last != 0x2E else { return false }
        var hasDot = false, prevDot = false
        for byte in host {
            if byte == 0x2E {
                if prevDot { return false }
                (hasDot, prevDot) = (true, true)
            } else {
                prevDot = false
                guard isDomainByte(byte) else { return false }
            }
        }
        return hasDot
    }
    private static func isDomainByte(_ byte: UInt8) -> Bool {
        byte >= 0x80 || (byte >= 0x30 && byte <= 0x39) || (byte >= 0x41 && byte <= 0x5A)
            || (byte >= 0x61 && byte <= 0x7A) || byte == 0x2D || byte == 0x5F
    }
}

extension URL {
    package func appendingQueryItems(_ queryItems: [URLQueryItem]) -> URL {
        guard !queryItems.isEmpty, var components = URLComponents(url: self, resolvingAgainstBaseURL: false) else {
            return self
        }
        components.queryItems = (components.queryItems ?? []) + queryItems
        return components.url ?? self
    }
}

enum UTF8Scan {
    static func isASCIISpace(_ byte: UInt8, newlines: Bool) -> Bool {
        newlines ? (byte == 0x20 || (byte >= 0x09 && byte <= 0x0D)) : (byte == 0x20 || byte == 0x09)
    }
    static func skipForward(in slice: Substring, newlines: Bool) -> String.Index {
        let utf8 = slice.utf8, scalars = slice.unicodeScalars
        var cursor = utf8.startIndex
        while cursor < utf8.endIndex {
            let byte = utf8[cursor]
            if isASCIISpace(byte, newlines: newlines) {
                cursor = utf8.index(after: cursor)
            } else if byte >= 0x80, isUnicodeSpace(scalars[cursor], newlines: newlines) {
                cursor = scalars.index(after: cursor)
            } else {
                break
            }
        }
        return cursor
    }
    static func skipBackward(in slice: Substring, newlines: Bool) -> String.Index {
        let utf8 = slice.utf8, scalars = slice.unicodeScalars
        var cursor = utf8.endIndex
        while cursor > utf8.startIndex {
            let prev = utf8.index(before: cursor)
            let byte = utf8[prev]
            if isASCIISpace(byte, newlines: newlines) {
                cursor = prev
            } else if byte >= 0x80 {
                let prevScalar = scalars.index(before: cursor)
                guard isUnicodeSpace(scalars[prevScalar], newlines: newlines) else { break }
                cursor = prevScalar
            } else {
                break
            }
        }
        return cursor
    }
    static func trim(_ slice: Substring, newlines: Bool) -> Substring {
        let start = skipForward(in: slice, newlines: newlines)
        return slice[start..<skipBackward(in: slice[start...], newlines: newlines)]
    }
    private static func isUnicodeSpace(_ scalar: Unicode.Scalar, newlines: Bool) -> Bool {
        newlines ? scalar.properties.isWhitespace : scalar.properties.generalCategory == .spaceSeparator
    }
}
