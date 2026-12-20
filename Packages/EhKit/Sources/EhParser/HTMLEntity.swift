import Foundation

// MARK: HTML5 Entity Decoder

enum HTMLEntity {
    /// HTML5 Windows-1252 C1 replacement table for numeric references `0x80...0x9F`.
    private static let c1Replacements: [UInt32] = [
        0x20AC, 0x0081, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021,
        0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x008D, 0x017D, 0x008F,
        0x0090, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
        0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x009D, 0x017E, 0x0178
    ]

    private static let named: [String: String] = [
        // Uppercase legacy HTML5 aliases & core punctuation
        "AMP": "&", "LT": "<", "GT": ">", "QUOT": "\"",
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}",
        "ndash": "–", "mdash": "—", "hellip": "…", "lsquo": "‘", "rsquo": "’", "ldquo": "“",
        "rdquo": "”", "sbquo": "‚", "bdquo": "„", "lsaquo": "‹", "rsaquo": "›",
        "laquo": "«", "raquo": "»", "bull": "•", "middot": "·", "dagger": "†", "Dagger": "‡",
        "permil": "‰", "prime": "′", "Prime": "″", "oline": "‾", "frasl": "⁄",
        "copy": "©", "reg": "®", "trade": "™", "sect": "§", "para": "¶", "shy": "\u{00AD}",
        "iexcl": "¡", "iquest": "¿", "cent": "¢", "pound": "£", "curren": "¤", "yen": "¥",
        "euro": "€", "brvbar": "¦", "uml": "¨", "ordf": "ª", "ordm": "º", "not": "¬",
        "macr": "¯", "deg": "°", "plusmn": "±", "sup1": "¹", "sup2": "²", "sup3": "³",
        "acute": "´", "micro": "µ", "cedil": "¸", "times": "×", "divide": "÷",
        "frac12": "½", "frac14": "¼", "frac34": "¾",
        "ensp": "\u{2002}", "emsp": "\u{2003}", "thinsp": "\u{2009}",
        "zwnj": "\u{200C}", "zwj": "\u{200D}",
        // Arrows, cards & math symbols
        "larr": "←", "rarr": "→", "uarr": "↑", "darr": "↓", "harr": "↔",
        "lArr": "⇐", "rArr": "⇒", "hArr": "⇔",
        "hearts": "♥", "spades": "♠", "clubs": "♣", "diams": "♦", "star": "☆", "loz": "◊",
        "minus": "−", "lowast": "∗", "radic": "√", "infin": "∞", "ne": "≠", "le": "≤",
        "ge": "≥", "asymp": "≈", "equiv": "≡", "sum": "∑", "prod": "∏", "empty": "∅",
        "nabla": "∇", "isin": "∈", "notin": "∉", "cap": "∩", "cup": "∪", "and": "∧",
        "or": "∨", "there4": "∴", "sim": "∼", "cong": "≅", "sub": "⊂", "sup": "⊃",
        "oplus": "⊕", "otimes": "⊗", "perp": "⊥", "sdot": "⋅",
        // Accented Latin
        "Agrave": "À", "Aacute": "Á", "Acirc": "Â", "Atilde": "Ã", "Auml": "Ä", "Aring": "Å",
        "AElig": "Æ", "Ccedil": "Ç", "Egrave": "È", "Eacute": "É", "Ecirc": "Ê", "Euml": "Ë",
        "Igrave": "Ì", "Iacute": "Í", "Icirc": "Î", "Iuml": "Ï", "ETH": "Ð", "Ntilde": "Ñ",
        "Ograve": "Ò", "Oacute": "Ó", "Ocirc": "Ô", "Otilde": "Õ", "Ouml": "Ö", "Oslash": "Ø",
        "Ugrave": "Ù", "Uacute": "Ú", "Ucirc": "Û", "Uuml": "Ü", "Yacute": "Ý", "THORN": "Þ",
        "szlig": "ß", "agrave": "à", "aacute": "á", "acirc": "â", "atilde": "ã", "auml": "ä",
        "aring": "å", "aelig": "æ", "ccedil": "ç", "egrave": "è", "eacute": "é", "ecirc": "ê",
        "euml": "ë", "igrave": "ì", "iacute": "í", "icirc": "î", "iuml": "ï", "eth": "ð",
        "ntilde": "ñ", "ograve": "ò", "oacute": "ó", "ocirc": "ô", "otilde": "õ", "ouml": "ö",
        "oslash": "ø", "ugrave": "ù", "uacute": "ú", "ucirc": "û", "uuml": "ü", "yacute": "ý",
        "thorn": "þ", "yuml": "ÿ", "OElig": "Œ", "oelig": "œ", "Scaron": "Š", "scaron": "š",
        "Yuml": "Ÿ",
        // Greek
        "Alpha": "Α", "Beta": "Β", "Gamma": "Γ", "Delta": "Δ", "Theta": "Θ", "Lambda": "Λ",
        "Pi": "Π", "Sigma": "Σ", "Phi": "Φ", "Psi": "Ψ", "Omega": "Ω",
        "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ", "epsilon": "ε", "zeta": "ζ",
        "eta": "η", "theta": "θ", "iota": "ι", "kappa": "κ", "lambda": "λ", "mu": "μ",
        "nu": "ν", "xi": "ξ", "pi": "π", "rho": "ρ", "sigma": "σ", "tau": "τ",
        "phi": "φ", "chi": "χ", "psi": "ψ", "omega": "ω"
    ]

    static func decode(_ slice: HTMLSlice) -> String {
        guard let firstAmp = slice.indexOfByte(0x26) else { return slice.rawString() }
        var out = [UInt8]()
        out.reserveCapacity(slice.count)
        var pos = slice.start
        var ampPos: Int? = firstAmp
        while let hit = ampPos {
            if hit > pos { out.append(contentsOf: UnsafeRawBufferPointer(rebasing: slice.raw[pos..<hit])) }
            if let nextPos = decodeEntity(slice, at: hit, into: &out) {
                pos = nextPos
            } else {
                out.append(0x26)
                pos = hit + 1
            }
            ampPos = pos < slice.end ? slice.indexOfByte(0x26, from: pos) : nil
        }
        if pos < slice.end { out.append(contentsOf: UnsafeRawBufferPointer(rebasing: slice.raw[pos..<slice.end])) }
        return String(decoding: out, as: UTF8.self)
    }

    private static func decodeEntity(_ slice: HTMLSlice, at ampPos: Int, into out: inout [UInt8]) -> Int? {
        let limit = min(slice.end, ampPos + 34)
        var semiPos = ampPos + 1
        while semiPos < limit {
            let byte = slice[semiPos]
            if byte == 0x3B { break }
            if byte == 0x26 || byte == 0x3C || isASCIIWhitespace(byte) { return nil }
            semiPos += 1
        }
        guard semiPos < limit, slice[semiPos] == 0x3B, semiPos > ampPos + 1 else { return nil }
        let body = slice.sub(ampPos + 1, semiPos)
        if body[body.start] == 0x23 {
            return decodeNumeric(body, into: &out) ? (semiPos + 1) : nil
        }
        if let hot = hotNamedBytes(body) {
            if hot > 0xFF { out.append(UInt8(hot >> 8)) }
            out.append(UInt8(hot & 0xFF))
            return semiPos + 1
        }
        guard let decoded = named[body.rawString()] else { return nil }
        out.append(contentsOf: decoded.utf8)
        return semiPos + 1
    }

    /// Zero-alloc fast path for the six ubiquitous HTML entities (`lt`, `gt`, `amp`, `quot`, `apos`, `nbsp`).
    private static func hotNamedBytes(_ body: HTMLSlice) -> UInt16? {
        switch (body.count, body[body.start]) {
        case (2, 0x6C): body.equalsASCII("lt") ? 0x003C : nil
        case (2, 0x67): body.equalsASCII("gt") ? 0x003E : nil
        case (3, 0x61): body.equalsASCII("amp") ? 0x0026 : nil
        case (4, 0x71): body.equalsASCII("quot") ? 0x0022 : nil
        case (4, 0x61): body.equalsASCII("apos") ? 0x0027 : nil
        case (4, 0x6E): body.equalsASCII("nbsp") ? 0xC2A0 : nil
        default: nil
        }
    }

    private static func decodeNumeric(_ body: HTMLSlice, into out: inout [UInt8]) -> Bool {
        guard body.count >= 2 else { return false }
        let isHex = body[body.start + 1] == 0x78 || body[body.start + 1] == 0x58
        var pos = body.start + (isHex ? 2 : 1)
        guard pos < body.end else { return false }
        // Strip leading zeros so e.g. `&#00000065;` decodes cleanly without overflowing.
        while pos < body.end - 1 && body[pos] == 0x30 { pos += 1 }
        guard var total = parseNumericDigits(body, from: pos, isHex: isHex) else { return false }
        if (0x80...0x9F).contains(total) { total = c1Replacements[Int(total - 0x80)] }
        guard total > 0, let scalar = Unicode.Scalar(total) else { return false }
        UTF8.encode(scalar) { out.append($0) }
        return true
    }

    private static func parseNumericDigits(_ body: HTMLSlice, from start: Int, isHex: Bool) -> UInt32? {
        var total: UInt32 = 0
        for pos in start..<body.end {
            guard let digit = isHex ? hexDigitValue(body[pos]) : decDigitValue(body[pos]) else { return nil }
            total = isHex ? ((total &<< 4) | digit) : (total &* 10 &+ digit)
            if total > 0x10FFFF { return nil }
        }
        return total
    }
}
