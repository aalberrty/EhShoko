// MARK: Tag, Element & Token Types

struct HTMLTag {
    let name: HTMLSlice
    let attrs: HTMLSlice
    let openStart: Int
    let openEnd: Int
    let isSelfClosing: Bool

    func hasAttr(_ target: StaticString) -> Bool { attr(target) != nil }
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
    func hasAttr(_ target: StaticString) -> Bool { tag.hasAttr(target) }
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

// MARK: Tag Classification & Implicit Close Rules

enum CloseKind {
    case general, para, option, optgroup, listItem, tableRow, tableCell

    init(_ name: HTMLSlice) {
        guard !name.isEmpty else { self = .general; return }
        switch (name.count, asciiLower(name[name.start])) {
        case (1, 0x70): self = .para
        case (2, 0x6C): self = asciiLower(name[name.start + 1]) == 0x69 ? .listItem : .general
        case (2, 0x74):
            let sec = asciiLower(name[name.start + 1])
            self = sec == 0x72 ? .tableRow : ((sec == 0x64 || sec == 0x68) ? .tableCell : .general)
        case (6, 0x6F): self = name.equalsLowerASCII("option") ? .option : .general
        case (8, 0x6F): self = name.equalsLowerASCII("optgroup") ? .optgroup : .general
        default: self = .general
        }
    }

    /// Container tags that isolate nested `tr`/`td`/`th` or `li` from outer implicit-close rules.
    func isScopeTag(_ name: HTMLSlice) -> Bool {
        switch self {
        case .tableRow, .tableCell: name.equalsLowerASCII("table")
        case .listItem: name.equalsLowerASCII("ul") || name.equalsLowerASCII("ol")
        default: false
        }
    }

    func isImplicitClose(_ name: HTMLSlice, closing: Bool) -> Bool {
        closing ? isImplicitCloseOnClose(name) : isImplicitCloseOnOpen(name)
    }

    private func isImplicitCloseOnOpen(_ name: HTMLSlice) -> Bool {
        switch self {
        case .general: false
        case .para: isParaCloseTag(name)
        case .option: name.equalsLowerASCII("option") || name.equalsLowerASCII("optgroup")
        case .optgroup: name.equalsLowerASCII("optgroup")
        case .listItem: name.equalsLowerASCII("li")
        case .tableRow: name.equalsLowerASCII("tr")
        case .tableCell: name.equalsLowerASCII("td") || name.equalsLowerASCII("th") || name.equalsLowerASCII("tr")
        }
    }

    private func isImplicitCloseOnClose(_ name: HTMLSlice) -> Bool {
        switch self {
        case .general: false
        case .para: isParaCloseTag(name)
        case .option: name.equalsLowerASCII("select") || name.equalsLowerASCII("optgroup")
        case .optgroup: name.equalsLowerASCII("select")
        case .listItem: name.equalsLowerASCII("ul") || name.equalsLowerASCII("ol")
        case .tableRow: isTableContainer(name)
        case .tableCell: name.equalsLowerASCII("tr") || isTableContainer(name)
        }
    }

    private func isTableContainer(_ name: HTMLSlice) -> Bool {
        name.count == 5 && (
            name.equalsLowerASCII("table") || name.equalsLowerASCII("tbody")
                || name.equalsLowerASCII("thead") || name.equalsLowerASCII("tfoot")
        )
    }
}

func isVoidTag(_ name: HTMLSlice) -> Bool {
    guard name.count >= 2 && name.count <= 6 else { return false }
    let first = asciiLower(name[name.start])
    if name.count <= 3 {
        switch (name.count, first) {
        case (2, 0x62): return name.equalsLowerASCII("br")
        case (2, 0x68): return name.equalsLowerASCII("hr")
        case (3, 0x63): return name.equalsLowerASCII("col")
        case (3, 0x69): return name.equalsLowerASCII("img")
        case (3, 0x77): return name.equalsLowerASCII("wbr")
        default: return false
        }
    }
    return isLongVoidTag(name, first: first)
}

private func isLongVoidTag(_ name: HTMLSlice, first: UInt8) -> Bool {
    switch (name.count, first) {
    case (4, 0x61): name.equalsLowerASCII("area")
    case (4, 0x62): name.equalsLowerASCII("base")
    case (4, 0x6C): name.equalsLowerASCII("link")
    case (4, 0x6D): name.equalsLowerASCII("meta")
    case (5, 0x65): name.equalsLowerASCII("embed")
    case (5, 0x69): name.equalsLowerASCII("input")
    case (5, 0x70): name.equalsLowerASCII("param")
    case (5, 0x74): name.equalsLowerASCII("track")
    case (6, 0x73): name.equalsLowerASCII("source")
    default: false
    }
}

func isParaCloseTag(_ name: HTMLSlice) -> Bool {
    guard !name.isEmpty else { return false }
    let first = asciiLower(name[name.start])
    if name.count == 2 { return isParaCloseLen2(first, asciiLower(name[name.start + 1])) }
    switch (name.count, first) {
    case (1, 0x70): return true
    case (3, 0x64): return name.equalsLowerASCII("div")
    case (4, 0x62): return name.equalsLowerASCII("body")
    case (4, 0x66): return name.equalsLowerASCII("form")
    case (4, 0x68): return name.equalsLowerASCII("html")
    case (5, 0x74): return name.equalsLowerASCII("table")
    default: return false
    }
}

private func isParaCloseLen2(_ first: UInt8, _ second: UInt8) -> Bool {
    switch first {
    case 0x68: second == 0x72 || (0x31...0x36).contains(second)
    case 0x74: second == 0x72 || second == 0x64 || second == 0x68
    case 0x75, 0x6F: second == 0x6C
    default: false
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
