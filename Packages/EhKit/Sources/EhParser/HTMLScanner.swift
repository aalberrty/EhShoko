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

// MARK: Zero-Copy HTMLSlice, Tag & Element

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
        var pos = origin ?? start
        while pos < end {
            if raw[pos] == target { return pos }
            pos += 1
        }
        return nil
    }

    func indexOfASCII(_ literal: StaticString, from origin: Int? = nil) -> Int? {
        let base = origin ?? start
        return literal.withUTF8Buffer { lit in
            guard !lit.isEmpty else { return base }
            let limit = end - lit.count
            var pos = base
            while pos <= limit {
                if raw[pos] == lit[0] && matches(at: pos, lit: lit, lower: false) { return pos }
                pos += 1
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

struct HTMLTag {
    let name: HTMLSlice
    let attrs: HTMLSlice
    let openStart: Int
    let openEnd: Int
    let isSelfClosing: Bool

    func attrDecoded(_ target: StaticString) -> String? { attr(target)?.decodedString() }

    func attr(_ target: StaticString) -> HTMLSlice? {
        var pos = attrs.start
        while pos < attrs.end {
            while pos < attrs.end && (isASCIIWhitespace(attrs[pos]) || attrs[pos] == 0x2F) { pos += 1 }
            let nameStart = pos
            while pos < attrs.end && isAttrNameByte(attrs[pos]) { pos += 1 }
            guard pos > nameStart else {
                pos += 1
                continue
            }
            let attrName = attrs.sub(nameStart, pos)
            while pos < attrs.end && isASCIIWhitespace(attrs[pos]) { pos += 1 }
            let attrVal = (pos < attrs.end && attrs[pos] == 0x3D) ? readAttrValue(attrs, pos: &pos) : attrName
            if attrName.equalsLowerASCII(target) { return attrVal }
        }
        return nil
    }
}

private func readAttrValue(_ attrs: HTMLSlice, pos: inout Int) -> HTMLSlice {
    pos += 1
    while pos < attrs.end && isASCIIWhitespace(attrs[pos]) { pos += 1 }
    guard pos < attrs.end else { return attrs.sub(pos, pos) }
    let byte = attrs[pos]
    if byte == 0x22 || byte == 0x27 {
        pos += 1
        let valStart = pos
        while pos < attrs.end && attrs[pos] != byte { pos += 1 }
        let slice = attrs.sub(valStart, pos)
        if pos < attrs.end { pos += 1 }
        return slice
    }
    let valStart = pos
    while pos < attrs.end && !isASCIIWhitespace(attrs[pos]) { pos += 1 }
    return attrs.sub(valStart, pos)
}

struct HTMLElement {
    let tag: HTMLTag
    let inner: HTMLSlice
    let outerEnd: Int
    func attr(_ target: StaticString) -> HTMLSlice? { tag.attr(target) }
    func attrDecoded(_ target: StaticString) -> String? { tag.attrDecoded(target) }
}

enum HTMLToken {
    case open(HTMLTag)
    case close(name: HTMLSlice, start: Int, end: Int)
    case skip(start: Int, end: Int)
    var start: Int {
        switch self {
        case .open(let tag): tag.openStart
        case .close(_, let start, _), .skip(let start, _): start
        }
    }
}

// MARK: Scanner Operations

extension HTMLSlice {
    private static let voidTags: [StaticString] = [
        "area", "base", "br", "col", "embed", "hr", "img",
        "input", "link", "meta", "param", "source", "track", "wbr"
    ]
    private static let paraCloseTags: [StaticString] = [
        "div", "p", "table", "tr", "td", "th", "form", "body", "html",
        "h1", "h2", "h3", "h4", "h5", "h6", "ul", "ol", "hr"
    ]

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
            return .skip(start: ltPos, end: indexOfASCII("-->", from: ltPos + 4).map { $0 + 3 } ?? end)
        }
        return .skip(start: ltPos, end: indexOfByte(0x3E, from: ltPos + 2).map { $0 + 1 } ?? end)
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
        let slashClose = attrEnd > nameEnd && raw[attrEnd - 1] == 0x2F
        if slashClose { attrEnd -= 1 }
        let tagName = sub(ltPos + 1, nameEnd)
        let selfClose = slashClose || Self.voidTags.contains { tagName.equalsLowerASCII($0) }
        return .open(HTMLTag(
            name: tagName, attrs: sub(nameEnd, attrEnd), openStart: ltPos, openEnd: gtPos + 1, isSelfClosing: selfClose
        ))
    }

    private func scanTagCloseGT(from origin: Int) -> Int? {
        var pos = origin
        var quote: UInt8 = 0
        while pos < end {
            let byte = raw[pos]
            if quote != 0 { if byte == quote { quote = 0 } }
            else if byte == 0x22 || byte == 0x27 { quote = byte }
            else if byte == 0x3E { return pos }
            pos += 1
        }
        return nil
    }

    func closeElement(_ tag: HTMLTag) -> HTMLElement {
        if tag.isSelfClosing {
            return HTMLElement(tag: tag, inner: sub(tag.openEnd, tag.openEnd), outerEnd: tag.openEnd)
        }
        if isRawText(tag.name) || tag.name.equalsLowerASCII("textarea") { return closeRawText(tag) }
        let isPara = tag.name.equalsLowerASCII("p")
        let isOpt = tag.name.equalsLowerASCII("option")
        var depth = 1
        var pos = tag.openEnd
        while let token = nextToken(from: pos) {
            if let done = advanceClose(token, tag: tag, isPara: isPara, isOpt: isOpt, depth: &depth, pos: &pos) {
                return done
            }
        }
        return HTMLElement(tag: tag, inner: sub(tag.openEnd, end), outerEnd: end)
    }

    private func advanceClose(
        _ token: HTMLToken, tag: HTMLTag, isPara: Bool, isOpt: Bool, depth: inout Int, pos: inout Int
    ) -> HTMLElement? {
        switch token {
        case .skip(_, let skipEnd):
            pos = skipEnd
            return nil
        case .open(let innerTag):
            return advanceCloseOpen(innerTag, tag: tag, isPara: isPara, isOpt: isOpt, depth: &depth, pos: &pos)
        case .close(let closeName, let closeStart, let closeEnd):
            if closeName.equalsCaseInsensitive(tag.name) {
                depth -= 1
                if depth == 0 { return HTMLElement(tag: tag, inner: sub(tag.openEnd, closeStart), outerEnd: closeEnd) }
            } else if depth == 1 && isImplicitClose(closeName, isPara: isPara, isOpt: isOpt, closing: true) {
                return HTMLElement(tag: tag, inner: sub(tag.openEnd, closeStart), outerEnd: closeStart)
            }
            pos = closeEnd
            return nil
        }
    }

    private func advanceCloseOpen(
        _ innerTag: HTMLTag, tag: HTMLTag, isPara: Bool, isOpt: Bool, depth: inout Int, pos: inout Int
    ) -> HTMLElement? {
        if !innerTag.isSelfClosing && isRawText(innerTag.name) {
            pos = closeRawText(innerTag).outerEnd
            return nil
        }
        if depth == 1 && isImplicitClose(innerTag.name, isPara: isPara, isOpt: isOpt, closing: false) {
            return HTMLElement(tag: tag, inner: sub(tag.openEnd, innerTag.openStart), outerEnd: innerTag.openStart)
        }
        if !innerTag.isSelfClosing && innerTag.name.equalsCaseInsensitive(tag.name) { depth += 1 }
        pos = innerTag.openEnd
        return nil
    }

    private func isImplicitClose(_ name: HTMLSlice, isPara: Bool, isOpt: Bool, closing: Bool) -> Bool {
        (isPara && Self.paraCloseTags.contains { name.equalsLowerASCII($0) })
            || (isOpt && name.equalsLowerASCII(closing ? "select" : "option"))
    }

    private func isRawText(_ name: HTMLSlice) -> Bool {
        name.equalsLowerASCII("script") || name.equalsLowerASCII("style")
    }

    private func skipRaw(_ target: StaticString?) -> Bool {
        guard let target else { return true }
        return !target.withUTF8Buffer { buf in
            isRawText(HTMLSlice(raw: UnsafeRawBufferPointer(buf), start: 0, end: buf.count))
        }
    }

    private func advancePast(_ tag: HTMLTag, skipRaw: Bool) -> Int {
        (skipRaw && !tag.isSelfClosing && isRawText(tag.name)) ? closeRawText(tag).outerEnd : tag.openEnd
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
            case .open(let tag): pos = advancePast(tag, skipRaw: true)
            case .close(_, _, let tokenEnd), .skip(_, let tokenEnd): pos = tokenEnd
            }
        }
        if pos < end { output.append(sub(pos, end).decodedString()) }
        return output
    }

    private func scanTags(skipRaw: Bool, _ body: (HTMLTag, inout Int) throws -> Bool) rethrows {
        var pos = start
        while let token = nextToken(from: pos) {
            switch token {
            case .open(let tag):
                var nextPos = advancePast(tag, skipRaw: skipRaw)
                if !(try body(tag, &nextPos)) { return }
                pos = nextPos
            case .close(_, _, let tokenEnd), .skip(_, let tokenEnd): pos = tokenEnd
            }
        }
    }

    func forEachTag(named target: StaticString? = nil, _ body: (HTMLTag) throws -> Void) rethrows {
        try scanTags(skipRaw: skipRaw(target)) { tag, _ in
            if target.map(tag.name.equalsLowerASCII) ?? true { try body(tag) }
            return true
        }
    }

    func firstTag(named target: StaticString, where pred: (HTMLTag) -> Bool = { _ in true }) -> HTMLTag? {
        var found: HTMLTag?
        scanTags(skipRaw: skipRaw(target)) { tag, _ in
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
        try scanTags(skipRaw: skipRaw(target)) { tag, nextPos in
            if tag.name.equalsLowerASCII(target) && pred(tag) {
                let elem = closeElement(tag)
                try body(elem)
                nextPos = elem.outerEnd
            }
            return true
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

// MARK: ASCII Helpers

func asciiLower(_ byte: UInt8) -> UInt8 { (byte >= 0x41 && byte <= 0x5A) ? (byte | 0x20) : byte }
func isASCIIWhitespace(_ byte: UInt8) -> Bool {
    byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D || byte == 0x0C
}
func isASCIILetter(_ byte: UInt8) -> Bool { (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A) }
func isTagNameByte(_ byte: UInt8) -> Bool {
    isASCIILetter(byte) || (byte >= 0x30 && byte <= 0x39) || byte == 0x2D || byte == 0x5F || byte == 0x3A
}
func isAttrNameByte(_ byte: UInt8) -> Bool {
    !isASCIIWhitespace(byte) && byte != 0x3D && byte != 0x2F && byte != 0x3E
}
func decDigitValue(_ byte: UInt8) -> UInt32? { (byte >= 0x30 && byte <= 0x39) ? UInt32(byte - 0x30) : nil }
func hexDigitValue(_ byte: UInt8) -> UInt32? {
    if byte >= 0x30 && byte <= 0x39 { return UInt32(byte - 0x30) }
    if byte >= 0x41 && byte <= 0x46 { return UInt32(byte - 0x37) }
    if byte >= 0x61 && byte <= 0x66 { return UInt32(byte - 0x57) }
    return nil
}
