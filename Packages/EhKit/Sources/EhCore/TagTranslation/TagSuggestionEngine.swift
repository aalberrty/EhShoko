import EhModels
import Foundation

/// Single-pass UTF-8 search query normaliser, tokeniser and namespace splitter (no per-call regexes).
public enum TagSuggestionEngine {
    static let candidateLimit = 1500

    private static let namespaceByPrefix: [String: TagNamespace] = {
        var map = [String: TagNamespace](minimumCapacity: TagNamespace.abbreviations.count * 2)
        for (rawValue, abbr) in TagNamespace.abbreviations {
            guard let namespace = TagNamespace(rawValue: rawValue) else { continue }
            map[rawValue.lowercased()] = namespace
            map[abbr.lowercased()] = namespace
        }
        return map
    }()

    /// Collapses runs of ASCII spaces to one space and replaces full-width `：` with `:`.
    public static func normalizedSearchText(_ text: String) -> String {
        let utf8 = text.utf8
        var out = [UInt8]()
        var changed = false
        var prevSpace = false
        var cursor = utf8.startIndex
        var copyStart = cursor
        while cursor < utf8.endIndex {
            let byte = utf8[cursor]
            if byte == 0x20 {
                let next = utf8.index(after: cursor)
                if prevSpace {
                    if !changed { out.reserveCapacity(utf8.count); changed = true }
                    out.append(contentsOf: utf8[copyStart..<cursor])
                    copyStart = next
                }
                prevSpace = true
                cursor = next
            } else if byte == 0xEF, let afterColon = fullWidthColonEnd(at: cursor, in: utf8) {
                if !changed { out.reserveCapacity(utf8.count); changed = true }
                out.append(contentsOf: utf8[copyStart..<cursor])
                out.append(0x3A)
                prevSpace = false
                cursor = afterColon
                copyStart = afterColon
            } else {
                prevSpace = false
                cursor = utf8.index(after: cursor)
            }
        }
        guard changed else { return text }
        out.append(contentsOf: utf8[copyStart...])
        return String(decoding: out, as: UTF8.self)
    }

    /// Single-pass scanner equivalent to `(\S+:".+?"|".+?"|\S+:\S+|\S+)`.
    static func tokens(of text: String) -> [String] {
        let utf8 = text.utf8
        var cursor = utf8.startIndex
        var result = [String]()
        while cursor < utf8.endIndex {
            cursor = scanSpace(from: cursor, in: text, wantSpace: true)
            guard cursor < utf8.endIndex else { break }
            let start = cursor
            if utf8[start] == 0x22, let close = findClosingQuote(after: start, in: text) {
                cursor = utf8.index(after: close)
                result.append(String(text[start..<cursor]))
                continue
            }
            let wsEnd = scanSpace(from: start, in: text, wantSpace: false)
            cursor = matchPrefixedQuote(start: start, wsEnd: wsEnd, in: text) ?? wsEnd
            result.append(String(text[start..<cursor]))
        }
        return result
    }

    static func keywords(of text: String) -> [String] {
        let parts = tokens(of: text)
        let lastCompleted = parts.lastIndex { $0.last == "\"" || $0.last == "$" }
        return ((lastCompleted ?? 0)..<parts.count).map { parts[$0...].joined(separator: " ") }
    }

    static func namespaceAndTerm(of keyword: String) -> (namespace: TagNamespace?, term: String) {
        let utf8 = keyword.utf8
        guard let colon = utf8.firstIndex(of: 0x3A) else { return (nil, keyword) }
        let prefixLen = utf8.distance(from: utf8.startIndex, to: colon)
        guard prefixLen > 0, prefixLen <= 9,
              let namespace = namespaceByPrefix[keyword[keyword.startIndex..<colon].lowercased()]
        else { return (nil, keyword) }
        return (namespace, String(keyword[utf8.index(after: colon)...]))
    }

    private static func fullWidthColonEnd(at idx: String.Index, in utf8: String.UTF8View) -> String.Index? {
        let next1 = utf8.index(after: idx)
        guard next1 < utf8.endIndex, utf8[next1] == 0xBC else { return nil }
        let next2 = utf8.index(after: next1)
        guard next2 < utf8.endIndex, utf8[next2] == 0x9A else { return nil }
        return utf8.index(after: next2)
    }

    private static func matchPrefixedQuote(start: String.Index, wsEnd: String.Index, in text: String) -> String.Index? {
        let utf8 = text.utf8
        var pos = utf8.index(before: wsEnd)
        while pos > start {
            let prev = utf8.index(before: pos)
            if prev > start, utf8[prev] == 0x3A, utf8[pos] == 0x22,
               let close = findClosingQuote(after: pos, in: text) {
                return utf8.index(after: close)
            }
            pos = prev
        }
        return nil
    }

    private static func findClosingQuote(after quoteIdx: String.Index, in text: String) -> String.Index? {
        let utf8 = text.utf8
        let afterOpen = utf8.index(after: quoteIdx)
        guard afterOpen < utf8.endIndex else { return nil }
        let (firstIsNL, firstNext) = newlineStep(at: afterOpen, in: text)
        guard !firstIsNL else { return nil }
        var cursor = firstNext
        while cursor < utf8.endIndex {
            if utf8[cursor] == 0x22 { return cursor }
            let (isNL, next) = newlineStep(at: cursor, in: text)
            if isNL { return nil }
            cursor = next
        }
        return nil
    }

    private static func scanSpace(from start: String.Index, in text: String, wantSpace: Bool) -> String.Index {
        let utf8 = text.utf8
        var cursor = start
        while cursor < utf8.endIndex {
            let byte = utf8[cursor]
            if byte < 0x80 {
                guard (byte == 0x20 || (byte >= 0x09 && byte <= 0x0D)) == wantSpace else { break }
                cursor = utf8.index(after: cursor)
            } else {
                guard text.unicodeScalars[cursor].properties.isWhitespace == wantSpace else { break }
                cursor = text.unicodeScalars.index(after: cursor)
            }
        }
        return cursor
    }

    private static func newlineStep(at index: String.Index, in text: String) -> (Bool, String.Index) {
        let byte = text.utf8[index]
        if byte < 0x80 { return (byte == 0x0A || byte == 0x0D, text.utf8.index(after: index)) }
        let scalar = text.unicodeScalars[index]
        let isNL = scalar == "\u{0085}" || scalar == "\u{2028}" || scalar == "\u{2029}"
        return (isNL, text.unicodeScalars.index(after: index))
    }
}
