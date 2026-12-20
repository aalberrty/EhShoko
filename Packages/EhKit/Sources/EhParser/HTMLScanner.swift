#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import EhModels
import Foundation

/// A validated UTF-8 HTML payload scanned zero-copy without building a DOM tree.
public struct HTMLDocument: Sendable {
    public let data: Data
    public init(data: Data) { self.data = data }

    func withHTML<Result>(_ body: (HTMLSlice) throws -> Result) rethrows -> Result {
        try data.withUnsafeBytes { try body(HTMLSlice(raw: $0, start: 0, end: $0.count)) }
    }

    func firstElementText(named tagName: StaticString, id elemID: StaticString) -> String? {
        withHTML { $0.elem(tagName, id: elemID)?.inner.textContent() }
    }
}

/// Scrapes E-Hentai pages and decodes its API responses into `EhModels` values.
public enum Parser {}

extension Parser {
    /// Validates UTF-8 and wraps the body in a zero-copy `HTMLDocument`.
    public static func htmlDocument(data: Data, recoversInvalidUTF8: Bool = false) throws -> HTMLDocument {
        guard !data.isEmpty else { throw AppError.parseFailed }
        if data.withUnsafeBytes(isValidUTF8) { return HTMLDocument(data: data) }
        guard recoversInvalidUTF8 else { throw AppError.parseFailed }
        let repaired = data.utf8InvalidCharactersRipped
        guard !repaired.isEmpty else { throw AppError.parseFailed }
        return HTMLDocument(data: repaired)
    }
}

extension Data {
    /// Bytes up to the first NUL, with invalid UTF-8 sequences replaced by U+FFFD.
    var utf8InvalidCharactersRipped: Data {
        Data(String(decoding: prefix { $0 != 0 }, as: UTF8.self).utf8)
    }
}

private func isValidUTF8(_ raw: UnsafeRawBufferPointer) -> Bool {
    var codec = UTF8()
    var iter = raw.makeIterator()
    while true {
        switch codec.decode(&iter) {
        case .scalarValue: continue
        case .emptyInput: return true
        case .error: return false
        }
    }
}

extension String {
    func between(_ open: String, and close: String) -> Substring? {
        guard let rangeA = range(of: open),
              let rangeB = range(of: close, range: rangeA.upperBound..<endIndex)
        else { return nil }
        return self[rangeA.upperBound..<rangeB.lowerBound]
    }
}

// MARK: Zero-Copy HTMLSlice

struct HTMLSlice {
    let raw: UnsafeRawBufferPointer
    let start: Int
    let end: Int

    var isEmpty: Bool { start >= end }
    var count: Int { max(0, end - start) }
    subscript(pos: Int) -> UInt8 { raw[pos] }
    func sub(_ low: Int, _ high: Int) -> HTMLSlice { HTMLSlice(raw: raw, start: low, end: high) }
    func decodedString() -> String { HTMLEntity.decode(self) }
    func containsASCII(_ literal: StaticString) -> Bool { indexOfASCII(literal) != nil }
    func equalsASCII(_ literal: StaticString) -> Bool {
        literal.withUTF8Buffer { count == $0.count && matches(at: start, lit: $0, lower: false) }
    }
    func equalsLowerASCII(_ literal: StaticString) -> Bool {
        literal.withUTF8Buffer { count == $0.count && matches(at: start, lit: $0, lower: true) }
    }
    func hasPrefixASCII(_ literal: StaticString) -> Bool {
        literal.withUTF8Buffer { count >= $0.count && matches(at: start, lit: $0, lower: false) }
    }
    func rawString() -> String {
        start < end ? String(decoding: UnsafeRawBufferPointer(rebasing: raw[start..<end]), as: UTF8.self) : ""
    }

    func trimmedASCII() -> HTMLSlice {
        var low = start
        var high = end
        while low < high && isASCIIWhitespace(raw[low]) { low += 1 }
        while high > low && isASCIIWhitespace(raw[high - 1]) { high -= 1 }
        return sub(low, high)
    }

    func digits(_ origin: Int, _ len: Int) -> Int? {
        guard origin + len <= end else { return nil }
        var total = 0
        for offset in 0..<len {
            let byte = raw[origin + offset]
            guard byte >= 0x30 && byte <= 0x39 else { return nil }
            total = total * 10 + Int(byte - 0x30)
        }
        return total
    }

    func indexOfByte(_ target: UInt8, from origin: Int? = nil) -> Int? {
        let pos = origin ?? start
        guard pos < end, let base = raw.baseAddress else { return nil }
        guard let found = memchr(base + pos, Int32(target), end - pos) else { return nil }
        return base.distance(to: UnsafeRawPointer(found))
    }

    func indexOfASCII(_ literal: StaticString, from origin: Int? = nil) -> Int? {
        let base = origin ?? start
        return literal.withUTF8Buffer { lit in
            guard !lit.isEmpty else { return base }
            let limit = end - lit.count
            var pos = base
            while pos <= limit, let hit = sub(pos, limit + 1).indexOfByte(lit[0]) {
                if matches(at: hit, lit: lit, lower: false) { return hit }
                pos = hit + 1
            }
            return nil
        }
    }

    private func matches(at pos: Int, lit: UnsafeBufferPointer<UInt8>, lower: Bool) -> Bool {
        for idx in 0..<lit.count where (lower ? asciiLower(raw[pos + idx]) : raw[pos + idx]) != lit[idx] {
            return false
        }
        return true
    }

    func between(_ open: StaticString, and close: StaticString) -> HTMLSlice? {
        guard let posA = indexOfASCII(open) else { return nil }
        let valStart = posA + open.utf8CodeUnitCount
        guard let posB = indexOfASCII(close, from: valStart) else { return nil }
        return sub(valStart, posB)
    }

    func equalsCaseInsensitive(_ other: HTMLSlice) -> Bool {
        guard count == other.count else { return false }
        for idx in 0..<count where asciiLower(raw[start + idx]) != asciiLower(other.raw[other.start + idx]) {
            return false
        }
        return true
    }

    func containsWordASCII(_ word: StaticString) -> Bool {
        var pos = start
        while pos < end {
            while pos < end && isASCIIWhitespace(raw[pos]) { pos += 1 }
            let wordStart = pos
            while pos < end && !isASCIIWhitespace(raw[pos]) { pos += 1 }
            if pos > wordStart && sub(wordStart, pos).equalsASCII(word) { return true }
        }
        return false
    }
}

// MARK: Scanner Operations

extension HTMLSlice {
    func nextToken(from origin: Int) -> HTMLToken? {
        var pos = origin
        while let ltPos = indexOfByte(0x3C, from: pos) {
            guard ltPos + 1 < end else { return nil }
            let next = raw[ltPos + 1]
            if next == 0x21 { return scanBangToken(at: ltPos) }
            if next == 0x3F { return .skip(start: ltPos, end: (indexOfByte(0x3E, from: ltPos + 2) ?? end - 1) + 1) }
            if next == 0x2F {
                if let closeTok = scanCloseToken(at: ltPos) { return closeTok }
            } else if isASCIILetter(next) {
                if let openTok = scanOpenToken(at: ltPos) { return openTok }
            }
            pos = ltPos + 1
        }
        return nil
    }

    private func scanBangToken(at ltPos: Int) -> HTMLToken {
        if ltPos + 3 < end && raw[ltPos + 2] == 0x2D && raw[ltPos + 3] == 0x2D {
            return .skip(start: ltPos, end: scanCommentEnd(at: ltPos))
        }
        if ltPos + 8 < end && sub(ltPos + 2, ltPos + 9).equalsASCII("[CDATA[") {
            return .skip(start: ltPos, end: indexOfASCII("]]>", from: ltPos + 9).map { $0 + 3 } ?? end)
        }
        return .skip(start: ltPos, end: indexOfByte(0x3E, from: ltPos + 2).map { $0 + 1 } ?? end)
    }

    private func scanCommentEnd(at ltPos: Int) -> Int {
        // HTML5 abrupt-closing comments `<!-->` and `<!--->`.
        if ltPos + 4 < end && raw[ltPos + 4] == 0x3E { return ltPos + 5 }
        if ltPos + 5 < end && raw[ltPos + 4] == 0x2D && raw[ltPos + 5] == 0x3E { return ltPos + 6 }
        return indexOfASCII("-->", from: ltPos + 4).map { $0 + 3 } ?? end
    }

    private func scanCloseToken(at ltPos: Int) -> HTMLToken? {
        var nameEnd = ltPos + 2
        while nameEnd < end && isTagNameByte(raw[nameEnd]) { nameEnd += 1 }
        guard nameEnd > ltPos + 2 else { return nil }
        let gtPos = indexOfByte(0x3E, from: nameEnd) ?? (end - 1)
        return .close(name: sub(ltPos + 2, nameEnd), start: ltPos, end: min(end, gtPos + 1))
    }

    private func scanOpenToken(at ltPos: Int) -> HTMLToken? {
        var nameEnd = ltPos + 1
        while nameEnd < end && isTagNameByte(raw[nameEnd]) { nameEnd += 1 }
        guard let gtPos = scanTagCloseGT(from: nameEnd) else { return nil }
        var attrEnd = gtPos
        while attrEnd > nameEnd && isASCIIWhitespace(raw[attrEnd - 1]) { attrEnd -= 1 }
        // Only treat trailing `/` as self-closing when detached from an unquoted attr value
        // (so `<a href=https://e-hentai.org/g/123/abc/>` keeps its trailing `/` in `href`).
        let slashClose: Bool
        if attrEnd > nameEnd && raw[attrEnd - 1] == 0x2F {
            let prev = attrEnd - 2
            slashClose = prev < nameEnd || isASCIIWhitespace(raw[prev]) || raw[prev] == 0x22 || raw[prev] == 0x27
        } else {
            slashClose = false
        }
        if slashClose { attrEnd -= 1 }
        let tagName = sub(ltPos + 1, nameEnd)
        let selfClose = slashClose || isVoidTag(tagName)
        return .open(HTMLTag(
            name: tagName, attrs: sub(nameEnd, attrEnd), openStart: ltPos, openEnd: gtPos + 1, isSelfClosing: selfClose
        ))
    }

    private enum AttrScanState { case normal, afterEquals, unquoted, quoted(UInt8) }

    private func scanTagCloseGT(from origin: Int) -> Int? {
        // Only enter quoted mode when `"`/`'` immediately follows `=` (+ optional whitespace),
        // so apostrophes inside unquoted attributes (e.g. `title=don't`) do not swallow `>`.
        var state = AttrScanState.normal
        var pos = origin
        while pos < end {
            let byte = raw[pos]
            if case .quoted(let quote) = state {
                if byte == quote { state = .normal }
            } else if byte == 0x3E {
                return pos
            } else {
                state = nextAttrScanState(state, byte: byte)
            }
            pos += 1
        }
        return nil
    }

    private func nextAttrScanState(_ state: AttrScanState, byte: UInt8) -> AttrScanState {
        switch state {
        case .normal: byte == 0x3D ? .afterEquals : .normal
        case .afterEquals:
            (byte == 0x22 || byte == 0x27) ? .quoted(byte) : (isASCIIWhitespace(byte) ? .afterEquals : .unquoted)
        case .unquoted: isASCIIWhitespace(byte) ? .normal : .unquoted
        case .quoted: state
        }
    }

    func closeElement(_ tag: HTMLTag) -> HTMLElement {
        if tag.isSelfClosing {
            return HTMLElement(tag: tag, inner: sub(tag.openEnd, tag.openEnd), outerEnd: tag.openEnd)
        }
        if isRawText(tag.name) || isRCDATA(tag.name) { return closeRawText(tag) }
        let kind = CloseKind(tag.name)
        var (depth, scopeDepth, pos) = (1, 0, tag.openEnd)
        while let token = nextToken(from: pos) {
            if let done = advanceClose(
                token, tag: tag, kind: kind, depth: &depth, scopeDepth: &scopeDepth, pos: &pos
            ) {
                return done
            }
        }
        return HTMLElement(tag: tag, inner: sub(tag.openEnd, end), outerEnd: end)
    }

    private func advanceClose(
        _ token: HTMLToken, tag: HTMLTag, kind: CloseKind, depth: inout Int, scopeDepth: inout Int, pos: inout Int
    ) -> HTMLElement? {
        switch token {
        case .skip(_, let skipEnd):
            pos = skipEnd
            return nil
        case .open(let innerTag):
            return advanceCloseOpen(
                innerTag, tag: tag, kind: kind, depth: &depth, scopeDepth: &scopeDepth, pos: &pos
            )
        case .close(let closeName, let closeStart, let closeEnd):
            if scopeDepth > 0 {
                if kind.isScopeTag(closeName) { scopeDepth -= 1 }
                pos = closeEnd
                return nil
            }
            if closeName.equalsCaseInsensitive(tag.name) {
                depth -= 1
                if depth == 0 { return HTMLElement(tag: tag, inner: sub(tag.openEnd, closeStart), outerEnd: closeEnd) }
            } else if depth == 1 && kind.isImplicitClose(closeName, closing: true) {
                return HTMLElement(tag: tag, inner: sub(tag.openEnd, closeStart), outerEnd: closeStart)
            }
            pos = closeEnd
            return nil
        }
    }

    private func advanceCloseOpen(
        _ innerTag: HTMLTag, tag: HTMLTag, kind: CloseKind, depth: inout Int, scopeDepth: inout Int, pos: inout Int
    ) -> HTMLElement? {
        if !innerTag.isSelfClosing && (isRawText(innerTag.name) || isRCDATA(innerTag.name)) {
            pos = closeRawText(innerTag).outerEnd
            return nil
        }
        if !innerTag.isSelfClosing && kind.isScopeTag(innerTag.name) {
            scopeDepth += 1
            pos = innerTag.openEnd
            return nil
        }
        if scopeDepth > 0 {
            pos = innerTag.openEnd
            return nil
        }
        if depth == 1 && kind.isImplicitClose(innerTag.name, closing: false) {
            return HTMLElement(tag: tag, inner: sub(tag.openEnd, innerTag.openStart), outerEnd: innerTag.openStart)
        }
        if !innerTag.isSelfClosing && innerTag.name.equalsCaseInsensitive(tag.name) { depth += 1 }
        pos = innerTag.openEnd
        return nil
    }

    private func isRawText(_ name: HTMLSlice) -> Bool {
        name.equalsLowerASCII("script") || name.equalsLowerASCII("style")
    }

    private func isRCDATA(_ name: HTMLSlice) -> Bool {
        name.equalsLowerASCII("textarea") || name.equalsLowerASCII("title")
    }

    private func advancePast(_ tag: HTMLTag, skipRaw: Bool) -> Int {
        guard skipRaw && !tag.isSelfClosing && (isRawText(tag.name) || isRCDATA(tag.name)) else { return tag.openEnd }
        return closeRawText(tag).outerEnd
    }

    func closeRawText(_ tag: HTMLTag) -> HTMLElement {
        var pos = tag.openEnd
        let nameLen = tag.name.count
        while let ltPos = indexOfByte(0x3C, from: pos) {
            let afterName = ltPos + 2 + nameLen
            if afterName < end && raw[ltPos + 1] == 0x2F
                && sub(ltPos + 2, afterName).equalsCaseInsensitive(tag.name)
                && (raw[afterName] == 0x3E || isASCIIWhitespace(raw[afterName]))
            {
                let gtPos = indexOfByte(0x3E, from: afterName) ?? (end - 1)
                return HTMLElement(tag: tag, inner: sub(tag.openEnd, ltPos), outerEnd: min(end, gtPos + 1))
            }
            pos = ltPos + 1
        }
        return HTMLElement(tag: tag, inner: sub(tag.openEnd, end), outerEnd: end)
    }

    func textContent() -> String {
        guard indexOfByte(0x3C) != nil else { return decodedString() }
        var output = ""
        var pos = start
        while let token = nextToken(from: pos) {
            if token.start > pos { output.append(sub(pos, token.start).decodedString()) }
            switch token {
            case .open(let tag):
                if !tag.isSelfClosing && isRawText(tag.name) {
                    pos = closeRawText(tag).outerEnd
                } else if !tag.isSelfClosing && isRCDATA(tag.name) {
                    let rcdata = closeRawText(tag)
                    output.append(rcdata.inner.decodedString())
                    pos = rcdata.outerEnd
                } else {
                    pos = tag.openEnd
                }
            case .close(_, _, let tokenEnd), .skip(_, let tokenEnd): pos = tokenEnd
            }
        }
        if pos < end { output.append(sub(pos, end).decodedString()) }
        return output
    }

    /// Scans open tags in order; returning `false` short-circuits immediately. Setting `nextPos`
    /// jumps past a closed element; otherwise raw-text/RCDATA interiors are skipped automatically.
    func scanTags(skipRaw: Bool = true, _ body: (HTMLTag, inout Int?) throws -> Bool) rethrows {
        var pos = start
        while let token = nextToken(from: pos) {
            switch token {
            case .open(let tag):
                var nextPos: Int?
                if !(try body(tag, &nextPos)) { return }
                pos = nextPos ?? advancePast(tag, skipRaw: skipRaw)
            case .close(_, _, let tokenEnd), .skip(_, let tokenEnd): pos = tokenEnd
            }
        }
    }

    func forEachTag(named target: StaticString? = nil, _ body: (HTMLTag) throws -> Void) rethrows {
        try scanTags { tag, _ in
            if target.map(tag.name.equalsLowerASCII) ?? true { try body(tag) }
            return true
        }
    }

    func firstTag(named target: StaticString, where pred: (HTMLTag) -> Bool = { _ in true }) -> HTMLTag? {
        var found: HTMLTag?
        scanTags { tag, _ in
            if tag.name.equalsLowerASCII(target) && pred(tag) {
                found = tag
                return false
            }
            return true
        }
        return found
    }

    func firstElement(named target: StaticString, where pred: (HTMLTag) -> Bool = { _ in true }) -> HTMLElement? {
        firstTag(named: target, where: pred).map(closeElement)
    }
    func elem(_ target: StaticString, id targetID: StaticString) -> HTMLElement? {
        firstElement(named: target) { $0.attr("id")?.equalsASCII(targetID) == true }
    }
    func elem(_ target: StaticString, cls targetCls: StaticString) -> HTMLElement? {
        firstElement(named: target) { $0.attr("class")?.equalsASCII(targetCls) == true }
    }
    func eachElem(_ target: StaticString, cls targetCls: StaticString, _ body: (HTMLElement) throws -> Void) rethrows {
        try forEachElement(named: target, where: { $0.attr("class")?.equalsASCII(targetCls) == true }, body)
    }

    func forEachElement(
        named target: StaticString, where pred: (HTMLTag) -> Bool = { _ in true },
        _ body: (HTMLElement) throws -> Void
    ) rethrows {
        try scanTags { tag, nextPos in
            if tag.name.equalsLowerASCII(target) && pred(tag) {
                let elem = closeElement(tag)
                try body(elem)
                nextPos = elem.outerEnd
            }
            return true
        }
    }

    func scanElements(named target: StaticString, _ body: (HTMLElement) throws -> Bool) rethrows {
        try scanTags { tag, nextPos in
            guard tag.name.equalsLowerASCII(target) else { return true }
            let elem = closeElement(tag)
            nextPos = elem.outerEnd
            return try body(elem)
        }
    }

    func forEachDirectChild(named target: StaticString, _ body: (HTMLElement) throws -> Void) rethrows {
        try scanTags(skipRaw: false) { tag, nextPos in
            let elem = closeElement(tag)
            if tag.name.equalsLowerASCII(target) { try body(elem) }
            nextPos = elem.outerEnd
            return true
        }
    }
}
