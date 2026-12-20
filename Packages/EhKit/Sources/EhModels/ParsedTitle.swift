import Foundation

/// A gallery title split into `(event) [circle (artist)] title (parody) [language] [translator] [flags…]`.
/// When a title does not fit the convention, `core` is the raw title and `isParsed` is `false`.
public struct ParsedTitle: Hashable, Sendable {
    public var core: String
    public var event, circle, parody, language, translator: String?
    public var artists, flags: [String]
    public var isParsed: Bool

    public init(raw: String) { self.init(core: raw, isParsed: false) }

    public init(
        core: String, event: String? = nil, circle: String? = nil, artists: [String] = [],
        parody: String? = nil, language: String? = nil, translator: String? = nil,
        flags: [String] = [], isParsed: Bool = true
    ) {
        self.core = core
        self.event = event
        self.circle = circle
        self.artists = artists
        self.parody = parody
        self.language = language
        self.translator = translator
        self.flags = flags
        self.isParsed = isParsed
    }

    public func credit(joining joined: (_ circle: String, _ artists: String) -> String) -> String? {
        guard !artists.isEmpty else { return circle }
        let names = artists.joined(separator: ", ")
        return circle.map { joined($0, names) } ?? names
    }
}

/// Zero-copy UTF-8 parser for gallery titles.
public enum TitleParser {
    public static func parse(_ title: String) -> ParsedTitle {
        // `|` joins two versions of a title (romanised | original); neither half separates reliably.
        guard !title.utf8.contains(0x7C), let parsed = TitleScanner(title).parse() else {
            return ParsedTitle(raw: title)
        }
        return parsed
    }

    /// Reads a language group ("English", "中国翻訳", or comma/`、`-separated languages; first wins).
    public static func language(named text: String) -> Language? { language(in: text[...]) }

    fileprivate static func language(in slice: Substring) -> Language? {
        var first: Language?
        var allValid = true
        forEachListPart(in: slice) { part in
            guard allValid else { return }
            guard let lang = singleLanguage(UTF8Scan.trim(part, newlines: false)) else {
                allValid = false
                return
            }
            first = first ?? lang
        }
        return allValid ? first : nil
    }

    private static func singleLanguage(_ slice: Substring) -> Language? {
        guard let firstByte = slice.utf8.first else { return nil }
        if firstByte < 0x80 {
            // Longest Language rawValue is 10 bytes ("Indonesian"/"Portuguese"/"Vietnamese").
            guard slice.utf8.count <= 10, let lang = Language.byLowercased[asciiLowercased(slice)],
                  lang != .invalid, lang != .other else { return nil }
            return lang
        }
        if slice == "英訳" { return .english }
        if slice == "汉化" || slice == "漢化" { return .chinese }
        if slice.hasSuffix("翻訳") {
            return japaneseLanguageNames[slice[..<slice.utf8.index(slice.endIndex, offsetBy: -6)]]
        }
        if slice.hasSuffix("語") {
            return japaneseLanguageNames[slice[..<slice.utf8.index(slice.endIndex, offsetBy: -3)]]
        }
        return nil
    }

    private static let japaneseLanguageNames: [Substring: Language] = [
        "中国": .chinese, "英": .english, "英国": .english, "韓国": .korean, "日本": .japanese,
        "ロシア": .russian, "ドイツ": .german, "スペイン": .spanish, "ポルトガル": .portuguese,
        "フランス": .french, "イタリア": .italian, "インドネシア": .indonesian, "ウクライナ": .ukrainian,
        "タイ": .thai, "ベトナム": .vietnamese, "ポーランド": .polish, "オランダ": .dutch,
        "ハンガリー": .hungarian, "トルコ": .turkish, "アラビア": .arabic, "チェコ": .czech
    ]

    fileprivate static let flags: Set<String> = [
        "dl版", "digital", "decensored", "uncensored", "無修正", "censored", "colorized", "colourized",
        "カラー化", "full color", "full colour", "全彩", "incomplete", "ページ欠落", "ongoing", "進行中",
        "complete", "見本", "sample", "preview", "textless", "rewrite", "renamed", "ai generated",
        "ai-generated", "ai_generated", "hd", "修正版", "雑誌寄せ集め"
    ]

    fileprivate static let sourceLabels: Set<String> = [
        "pixiv", "fanbox", "patreon", "fantia", "twitter", "artist", "アーティスト", "rule34", "skeb",
        "ci-en", "subscribestar", "gumroad"
    ]

    fileprivate static let translatorMarks = ["汉化", "漢化", "翻译", "翻譯", "字幕", "scan", "translat"]
}

/// Zero-copy UTF-8 scanner over a title. Only ASCII brackets delimit groups.
private struct TitleScanner {
    private let title: String
    private let utf8: String.UTF8View

    init(_ title: String) {
        self.title = title
        utf8 = title.utf8
    }

    private struct Group {
        let opener: UInt8
        let content: Substring
        let endIndex: String.Index
        let isAttached: Bool
    }
    func parse() -> ParsedTitle? {
        var result = ParsedTitle(core: "")
        var start = UTF8Scan.skipForward(in: title[...], newlines: true)
        // Chinese translations often lead with their group: "[某汉化组] (C97) [circle] title".
        if let translator = group(at: start, opener: 0x5B, closer: 0x5D, allowsParens: false) {
            let afterIt = UTF8Scan.skipForward(in: title[translator.end...], newlines: true)
            if afterIt < utf8.endIndex, utf8[afterIt] == 0x28 {
                result.translator = String(translator.content)
                start = afterIt
            }
        }
        if let event = group(at: start, opener: 0x28, closer: 0x29, allowsParens: true) {
            result.event = String(event.content)
            start = UTF8Scan.skipForward(in: title[event.end...], newlines: true)
        }
        if let credit = group(at: start, opener: 0x5B, closer: 0x5D, allowsParens: true) {
            guard applyCredit(credit.content, to: &result) else { return nil }
            start = UTF8Scan.skipForward(in: title[credit.end...], newlines: true)
        }
        guard result.event != nil || result.circle != nil || !result.artists.isEmpty,
              let (trailing, initialCoreEnd) = trailingGroups(after: start) else { return nil }
        var coreEnd = initialCoreEnd
        let firstTrailing = absorbCoreParentheses(trailing, coreEnd: &coreEnd)
        guard let coreText = core(from: start, to: coreEnd) else { return nil }
        result.core = coreText
        return classify(trailing[firstTrailing...], into: &result) ? result : nil
    }
    private func group(
        at index: String.Index, opener: UInt8, closer: UInt8, allowsParens: Bool
    ) -> (content: Substring, end: String.Index)? {
        guard index < utf8.endIndex, utf8[index] == opener else { return nil }
        var depth = 0, parenDepth = 0, cursor = index
        while cursor < utf8.endIndex {
            let byte = utf8[cursor]
            if byte == opener {
                depth += 1
                if depth > 1 && opener != 0x28 { return nil }
            } else if byte == closer {
                depth -= 1
                if depth == 0 {
                    guard parenDepth == 0, let content = trimmedSlice(utf8.index(after: index), cursor) else {
                        return nil
                    }
                    return (content, utf8.index(after: cursor))
                }
            } else if !stepInnerBracket(byte, opener: opener, allowsParens: allowsParens, parenDepth: &parenDepth) {
                return nil
            }
            cursor = utf8.index(after: cursor)
        }
        return nil
    }
    private func stepInnerBracket(_ byte: UInt8, opener: UInt8, allowsParens: Bool, parenDepth: inout Int) -> Bool {
        if opener != 0x28, byte == 0x28 || byte == 0x29 {
            guard allowsParens else { return false }
            parenDepth += byte == 0x28 ? 1 : -1
            return parenDepth >= 0
        }
        return !isBracket(byte)
    }
    private func trailingGroups(after start: String.Index) -> ([Group], String.Index)? {
        var groups: [Group] = []
        var end = utf8.endIndex
        while true {
            end = UTF8Scan.skipBackward(in: title[start..<end], newlines: true)
            guard end > start else { break }
            let closeIndex = utf8.index(before: end)
            let closer = utf8[closeIndex]
            guard isCloser(closer) else { break }
            let opener: UInt8 = closer == 0x29 ? 0x28 : closer == 0x5D ? 0x5B : 0x7B
            guard let openIndex = matchingOpener(for: closeIndex, opener: opener, limit: start),
                  let content = trimmedSlice(utf8.index(after: openIndex), closeIndex) else { return nil }
            groups.append(Group(
                opener: opener, content: content, endIndex: end, isAttached: isAttachedBefore(openIndex, limit: start)
            ))
            end = openIndex
        }
        groups.reverse()
        return (groups, end)
    }
    private func matchingOpener(for closeIndex: String.Index, opener: UInt8, limit: String.Index) -> String.Index? {
        let closer = utf8[closeIndex]
        var depth = 0, parenDepth = 0, cursor = closeIndex
        while true {
            let byte = utf8[cursor]
            if byte == closer {
                depth += 1
                if depth > 1 && closer != 0x29 { return nil }
            } else if byte == opener {
                depth -= 1
                if depth == 0 { return parenDepth == 0 ? cursor : nil }
            } else if !stepBackwardBracket(byte, closer: closer, parenDepth: &parenDepth) {
                return nil
            }
            if cursor == limit { return nil }
            cursor = utf8.index(before: cursor)
        }
    }
    private func stepBackwardBracket(_ byte: UInt8, closer: UInt8, parenDepth: inout Int) -> Bool {
        if closer != 0x29, byte == 0x28 || byte == 0x29 {
            // Scanning backward: `)` opens an inner paren group, `(` closes it.
            parenDepth += byte == 0x29 ? 1 : -1
            return parenDepth >= 0
        }
        return !isBracket(byte)
    }
    private func absorbCoreParentheses(_ groups: [Group], coreEnd: inout String.Index) -> Int {
        var firstIdx = 0
        while firstIdx < groups.count, groups[firstIdx].opener == 0x28 {
            let first = groups[firstIdx]
            let attachedBeforeParens = first.isAttached && firstIdx + 1 < groups.count
                && groups[firstIdx + 1].opener == 0x28
            guard isAllDecimalDigits(first.content) || attachedBeforeParens else { break }
            coreEnd = first.endIndex
            firstIdx += 1
        }
        return firstIdx
    }
    private func applyCredit(_ content: Substring, to result: inout ParsedTitle) -> Bool {
        if let open = matchingTrailingParen(in: content) {
            let circle = UTF8Scan.trim(content[..<open], newlines: false)
            result.circle = circle.isEmpty ? nil : String(circle)
            let inner = content[content.utf8.index(after: open)..<content.utf8.index(before: content.endIndex)]
            result.artists = Self.names(in: inner)
        } else {
            let allSource = content.split(separator: "/").allSatisfy {
                TitleParser.sourceLabels.contains(asciiLowercased(UTF8Scan.trim($0, newlines: false)))
            }
            if allSource { return false }
            result.artists = Self.names(in: content)
        }
        return result.circle != nil || !result.artists.isEmpty
    }
    /// Matches the `(` paired with a trailing `)` by paren depth (handles `[Circle (Artist (Alias))]`).
    private func matchingTrailingParen(in content: Substring) -> String.Index? {
        let bytes = content.utf8
        guard bytes.last == 0x29 else { return nil }
        var depth = 0, cursor = bytes.index(before: bytes.endIndex)
        while true {
            let byte = bytes[cursor]
            if byte == 0x29 { depth += 1 } else if byte == 0x28 {
                depth -= 1
                if depth == 0 { return cursor }
            }
            if cursor == bytes.startIndex { return nil }
            cursor = bytes.index(before: cursor)
        }
    }
    private static func names(in slice: Substring) -> [String] {
        var result: [String] = []
        forEachListPart(in: slice) { part in
            let trimmed = UTF8Scan.trim(part, newlines: false)
            if !trimmed.isEmpty { result.append(String(trimmed)) }
        }
        return result
    }
    private func core(from start: String.Index, to end: String.Index) -> String? {
        guard start < end else { return nil }
        var depth = 0
        for byte in utf8[start..<end] {
            switch byte {
            case 0x5B, 0x5D, 0x7B, 0x7D: return nil
            case 0x28: depth += 1
            case 0x29:
                depth -= 1
                if depth < 0 { return nil }
            default: break
            }
        }
        guard depth == 0, var slice = trimmedSlice(start, end) else { return nil }
        if slice.first == "-" { slice = UTF8Scan.trim(slice.dropFirst(), newlines: false) }
        return slice.isEmpty ? nil : String(slice)
    }
    private func classify(_ groups: ArraySlice<Group>, into result: inout ParsedTitle) -> Bool {
        var seenBracket = false
        for group in groups {
            switch group.opener {
            case 0x28: classifyParen(group.content, seenBracket: seenBracket, into: &result)
            case 0x7B: if result.translator == nil { result.translator = String(group.content) }
            default:
                seenBracket = true
                if !classifyBracket(group.content, into: &result) { return false }
            }
        }
        return true
    }
    private func classifyParen(_ content: Substring, seenBracket: Bool, into result: inout ParsedTitle) {
        if result.language == nil, TitleParser.language(in: content) != nil {
            result.language = String(content)
        } else if !content.utf8.contains(0x2F), TitleParser.flags.contains(asciiLowercased(content)) {
            result.flags.append(String(content))
        } else if content.utf8.contains(0x2F), let flagParts = splitFlags(content) {
            result.flags.append(contentsOf: flagParts)
        } else if result.parody == nil, !seenBracket {
            result.parody = String(content)
        } else {
            result.flags.append(String(content))
        }
    }
    private func splitFlags(_ content: Substring) -> [String]? {
        let parts = content.split(separator: "/").map { UTF8Scan.trim($0, newlines: false) }
        guard parts.allSatisfy({ TitleParser.flags.contains(asciiLowercased($0)) }) else { return nil }
        return parts.map(String.init)
    }
    private func classifyBracket(_ content: Substring, into result: inout ParsedTitle) -> Bool {
        if result.language == nil, TitleParser.language(in: content) != nil {
            result.language = String(content)
            return true
        }
        let lowered = asciiLowercased(content)
        if TitleParser.flags.contains(lowered) {
            result.flags.append(String(content))
            return true
        }
        if result.translator == nil,
           result.language != nil || TitleParser.translatorMarks.contains(where: lowered.contains) {
            result.translator = String(content)
            return true
        }
        return false
    }
    private func trimmedSlice(_ start: String.Index, _ end: String.Index) -> Substring? {
        guard start < end else { return nil }
        let slice = UTF8Scan.trim(title[start..<end], newlines: false)
        return slice.isEmpty ? nil : slice
    }
    private func isAttachedBefore(_ index: String.Index, limit: String.Index) -> Bool {
        guard index > limit else { return false }
        let byte = utf8[utf8.index(before: index)]
        if byte < 0x80 { return !UTF8Scan.isASCIISpace(byte, newlines: true) && !isCloser(byte) }
        return !title.unicodeScalars[title.unicodeScalars.index(before: index)].properties.isWhitespace
    }
    private func isCloser(_ byte: UInt8) -> Bool { byte == 0x29 || byte == 0x5D || byte == 0x7D }
    private func isBracket(_ byte: UInt8) -> Bool {
        byte == 0x28 || byte == 0x29 || byte == 0x5B || byte == 0x5D || byte == 0x7B || byte == 0x7D
    }
}

private func asciiLowercased(_ slice: Substring) -> String {
    let utf8 = slice.utf8
    guard utf8.contains(where: { $0 >= 0x41 && $0 <= 0x5A }) else { return String(slice) }
    return String(unsafeUninitializedCapacity: utf8.count) { buffer in
        var offset = 0
        for byte in utf8 {
            buffer[offset] = (byte >= 0x41 && byte <= 0x5A) ? (byte | 0x20) : byte
            offset += 1
        }
        return offset
    }
}

private func isAllDecimalDigits(_ slice: Substring) -> Bool {
    guard !slice.isEmpty else { return false }
    for byte in slice.utf8 {
        if byte >= 0x30 && byte <= 0x39 { continue }
        if byte < 0x80 { return false }
        return slice.unicodeScalars.allSatisfy { $0.properties.generalCategory == .decimalNumber }
    }
    return true
}

/// Calls `body` with each non-empty slice separated by `,` or `、` (matching `String.split`).
private func forEachListPart(in slice: Substring, _ body: (Substring) -> Void) {
    let utf8 = slice.utf8
    var partStart = utf8.startIndex
    var idx = utf8.startIndex
    while idx < utf8.endIndex {
        let byte = utf8[idx]
        if byte == 0x2C {
            if partStart < idx { body(slice[partStart..<idx]) }
            idx = utf8.index(after: idx)
            partStart = idx
        } else if byte == 0xE3 {
            let second = utf8.index(after: idx)
            let third = utf8.index(after: second)
            let next = utf8.index(after: third)
            if utf8[second] == 0x80 && utf8[third] == 0x81 {
                if partStart < idx { body(slice[partStart..<idx]) }
                partStart = next
            }
            idx = next
        } else {
            idx = utf8.index(after: idx)
        }
    }
    if partStart < utf8.endIndex { body(slice[partStart..<utf8.endIndex]) }
}

enum TitleTrimming {
    /// Single-pass O(N) removal of `|…` and `()`, `[]`, `{}`, `【】`, `「」` spans, trimmed.
    static func trimmed(_ title: String) -> String {
        let prefixEnd = title.utf8.firstIndex(of: 0x7C) ?? title.utf8.endIndex
        let prefix = title[..<prefixEnd]
        guard prefix.utf8.contains(where: { $0 == 0x28 || $0 == 0x5B || $0 == 0x7B || $0 == 0xE3 }) else {
            return String(UTF8Scan.trim(prefix, newlines: true))
        }
        var output: [UInt8] = []
        output.reserveCapacity(prefix.utf8.count)
        var stack: [(kind: UInt8, offset: Int)] = []
        scanBrackets(prefix.utf8, output: &output, stack: &stack)
        let stripped = String(decoding: output, as: UTF8.self)
        return String(UTF8Scan.trim(stripped[...], newlines: true))
    }

    private static func scanBrackets(
        _ bytes: String.UTF8View.SubSequence, output: inout [UInt8], stack: inout [(kind: UInt8, offset: Int)]
    ) {
        var idx = bytes.startIndex
        while idx < bytes.endIndex {
            let byte = bytes[idx]
            if byte == 0x28 || byte == 0x5B || byte == 0x7B {
                stack.append((byte, output.count))
                output.append(byte)
                idx = bytes.index(after: idx)
            } else if byte == 0x29 || byte == 0x5D || byte == 0x7D {
                let kind: UInt8 = byte == 0x29 ? 0x28 : byte == 0x5D ? 0x5B : 0x7B
                if !popMatching(kind, stack: &stack, output: &output) { output.append(byte) }
                idx = bytes.index(after: idx)
            } else if byte == 0xE3 {
                idx = handleFullWidth(bytes, at: idx, output: &output, stack: &stack)
            } else {
                output.append(byte)
                idx = bytes.index(after: idx)
            }
        }
    }
    private static func handleFullWidth(
        _ bytes: String.UTF8View.SubSequence, at idx: String.Index,
        output: inout [UInt8], stack: inout [(kind: UInt8, offset: Int)]
    ) -> String.Index {
        let second = bytes.index(after: idx)
        let third = bytes.index(after: second)
        let secondByte = bytes[second], thirdByte = bytes[third]
        if secondByte == 0x80, thirdByte == 0x8D || thirdByte == 0x91,
           popMatching(thirdByte == 0x8D ? 0x8C : 0x90, stack: &stack, output: &output) {
            return bytes.index(after: third)
        }
        if secondByte == 0x80, thirdByte == 0x8C || thirdByte == 0x90 { stack.append((thirdByte, output.count)) }
        output.append(0xE3)
        output.append(secondByte)
        output.append(thirdByte)
        return bytes.index(after: third)
    }
    private static func popMatching(
        _ kind: UInt8, stack: inout [(kind: UInt8, offset: Int)], output: inout [UInt8]
    ) -> Bool {
        guard let pos = stack.lastIndex(where: { $0.kind == kind }) else { return false }
        output.removeSubrange(stack[pos].offset...)
        stack.removeSubrange(pos...)
        return true
    }
}
