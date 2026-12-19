import EhModels
import Foundation

private struct FieldBuffer: Sendable {
    var strings: [String]
    var bytes: [UInt8]
    var offsets: [Int32]
    var charCounts: [UInt16]

    init(count: Int, byteCapacity: Int) {
        strings = []; strings.reserveCapacity(count)
        bytes = []; bytes.reserveCapacity(byteCapacity)
        offsets = []; offsets.reserveCapacity(count + 1)
        charCounts = []; charCounts.reserveCapacity(count)
    }

    mutating func append(_ text: String, mask: inout UInt64) -> Bool {
        strings.append(text)
        offsets.append(Int32(bytes.count))
        let meta = TagIndexScan.appendFolded(text, into: &bytes, mask: &mask)
        charCounts.append(meta.charCount)
        return meta.isFast
    }

    mutating func finish() { offsets.append(Int32(bytes.count)) }
}

private struct SearchQuery {
    let term: String
    let originalKeyword: String
    let matchesNamespace: Bool
    let needleBytes: [UInt8]
    let needleMask: UInt64
    let needleIsFast: Bool
    let termFactor: Float
    let limit: Int

    init?(term: String, originalKeyword: String, matchesNamespace: Bool, limit: Int) {
        var bytes = [UInt8]()
        bytes.reserveCapacity(term.utf8.count)
        var mask: UInt64 = 0
        let meta = TagIndexScan.appendFolded(term, into: &bytes, mask: &mask)
        guard !bytes.isEmpty else { return nil }
        self.term = term
        self.originalKeyword = originalKeyword
        self.matchesNamespace = matchesNamespace
        self.needleBytes = bytes
        self.needleMask = meta.isFast ? mask : 0
        self.needleIsFast = meta.isFast
        self.termFactor = Float(Int(meta.charCount) + 1)
        self.limit = limit
    }
}

private struct ScoredHit {
    let index: Int
    let weight: Float
    let keyOffset: Int32
    let valueOffset: Int32
}

/// Contiguous Struct-of-Arrays tag index with per-namespace slices, 64-bit Bloom masks and top-K min-heap ranking.
final class TagSuggestionIndex: Sendable {
    private let namespaces: [TagNamespace]
    private let keys: FieldBuffer
    private let values: FieldBuffer
    private let fastFlags: [UInt8]
    private let charMask: [UInt64]
    private let namespaceRanges: [TagNamespace: Range<Int>]

    init(rows: [(namespace: TagNamespace, tag: String, displayValue: String)]) {
        let count = rows.count
        var keyBytesTotal = 0
        var valBytesTotal = 0
        for row in rows {
            keyBytesTotal += row.tag.utf8.count
            valBytesTotal += row.displayValue.utf8.count
        }
        var namespaces = [TagNamespace](); namespaces.reserveCapacity(count)
        var keys = FieldBuffer(count: count, byteCapacity: keyBytesTotal)
        var values = FieldBuffer(count: count, byteCapacity: valBytesTotal)
        var fastFlags = [UInt8](); fastFlags.reserveCapacity(count)
        var charMask = [UInt64](); charMask.reserveCapacity(count)
        var ranges = [TagNamespace: Range<Int>]()

        var currentNS: TagNamespace?
        var spanStart = 0
        for (idx, row) in rows.enumerated() {
            if currentNS != row.namespace {
                if let prev = currentNS { ranges[prev] = spanStart..<idx }
                currentNS = row.namespace
                spanStart = idx
            }
            namespaces.append(row.namespace)
            var mask: UInt64 = 0
            let keyFast = keys.append(row.tag, mask: &mask)
            let valFast = values.append(row.displayValue, mask: &mask)
            fastFlags.append((keyFast ? 1 : 0) | (valFast ? 2 : 0))
            charMask.append((keyFast && valFast) ? mask : ~0)
        }
        if let prev = currentNS { ranges[prev] = spanStart..<count }
        keys.finish(); values.finish()
        self.namespaces = namespaces; self.keys = keys; self.values = values
        self.fastFlags = fastFlags; self.charMask = charMask; self.namespaceRanges = ranges
    }

    func suggestions(for text: String, limit: Int = TagSuggestionEngine.candidateLimit) -> [TagSuggestion] {
        guard !namespaces.isEmpty, limit > 0 else { return [] }
        let keywords = TagSuggestionEngine.keywords(of: TagSuggestionEngine.normalizedSearchText(text))
        guard !keywords.isEmpty else { return [] }
        var seen = keywords.count > 1 ? Set<Int>() : nil
        var result = [TagSuggestion]()
        for keyword in keywords {
            guard !Task.isCancelled else { return [] }
            let (namespace, term) = TagSuggestionEngine.namespaceAndTerm(of: keyword)
            if let namespace, term.isEmpty {
                appendNamespaceOnly(namespace, keyword: keyword, limit: limit, seen: &seen, into: &result)
            } else if let query = SearchQuery(
                term: term, originalKeyword: keyword, matchesNamespace: namespace != nil, limit: limit
            ) {
                appendRanked(query, namespace: namespace, seen: &seen, into: &result)
            }
        }
        return result
    }

    private func appendNamespaceOnly(
        _ namespace: TagNamespace, keyword: String, limit: Int,
        seen: inout Set<Int>?, into result: inout [TagSuggestion]
    ) {
        guard let range = namespaceRanges[namespace] else { return }
        var added = 0
        for idx in range {
            if seen != nil, seen?.insert(idx).inserted == false { continue }
            let tag = TagTranslation(namespace: namespace, key: keys.strings[idx], value: values.strings[idx])
            result.append(TagSuggestion(
                tag: tag, weight: 0, keyRange: nil, valueRange: nil,
                originalKeyword: keyword, matchesNamespace: true
            ))
            added += 1
            if added >= limit { break }
        }
    }

    private func appendRanked(
        _ query: SearchQuery, namespace: TagNamespace?, seen: inout Set<Int>?, into result: inout [TagSuggestion]
    ) {
        let range: Range<Int>
        if let namespace {
            guard let nsRange = namespaceRanges[namespace] else { return }
            range = nsRange
        } else {
            range = 0..<namespaces.count
        }
        var hits = scanMatches(in: range, query: query, seen: seen)
        hits.sort { $0.weight != $1.weight ? $0.weight > $1.weight : $0.index < $1.index }
        result.reserveCapacity(result.count + hits.count)
        for hit in hits {
            if seen != nil { seen?.insert(hit.index) }
            result.append(makeSuggestion(hit: hit, query: query))
        }
    }

    private func scanMatches(in range: Range<Int>, query: SearchQuery, seen: Set<Int>?) -> [ScoredHit] {
        var heap = [ScoredHit]()
        heap.reserveCapacity(min(query.limit, range.count))
        query.needleBytes.withUnsafeBufferPointer { needle in
            charMask.withUnsafeBufferPointer { masks in
                fastFlags.withUnsafeBufferPointer { flags in
                    keys.bytes.withUnsafeBufferPointer { kBytes in
                        keys.offsets.withUnsafeBufferPointer { kOff in
                            values.bytes.withUnsafeBufferPointer { vBytes in
                                values.offsets.withUnsafeBufferPointer { vOff in
                                    for idx in range {
                                        if (masks[idx] & query.needleMask) != query.needleMask { continue }
                                        if let seen, seen.contains(idx) { continue }
                                        let flag = flags[idx]
                                        let keyHit = matchField(
                                            idx: idx, fast: query.needleIsFast && (flag & 1) != 0,
                                            needle: needle, hay: (kBytes, kOff, keys.strings[idx]), term: query.term
                                        )
                                        let valHit = matchField(
                                            idx: idx, fast: query.needleIsFast && (flag & 2) != 0,
                                            needle: needle, hay: (vBytes, vOff, values.strings[idx]), term: query.term
                                        )
                                        if keyHit == -2 && valHit == -2 { continue }
                                        let weight = scoreHit(
                                            idx: idx, keyHit: keyHit, valHit: valHit, termFactor: query.termFactor
                                        )
                                        if weight > 0 {
                                            TagIndexScan.pushTopK(
                                                ScoredHit(
                                                    index: idx, weight: weight,
                                                    keyOffset: Int32(keyHit), valueOffset: Int32(valHit)
                                                ),
                                                into: &heap, limit: query.limit
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        return heap
    }

    @inline(__always)
    private func matchField(
        idx: Int, fast: Bool, needle: UnsafeBufferPointer<UInt8>,
        hay: (bytes: UnsafeBufferPointer<UInt8>, offsets: UnsafeBufferPointer<Int32>, text: String), term: String
    ) -> Int {
        if fast {
            let span = Int(hay.offsets[idx])..<Int(hay.offsets[idx + 1])
            return TagIndexScan.findBytes(needle: needle, in: hay.bytes, range: span)
        }
        guard let found = hay.text.range(of: term, options: .caseInsensitive) else { return -2 }
        return found.lowerBound == hay.text.startIndex ? 0 : -1
    }

    @inline(__always)
    private func scoreHit(idx: Int, keyHit: Int, valHit: Int, termFactor: Float) -> Float {
        let factor = namespaces[idx].weight * termFactor
        var weight: Float = 0
        if keyHit != -2, keys.charCounts[idx] > 0 {
            weight += factor / Float(keys.charCounts[idx]) * (keyHit == 0 ? 2.0 : 1.0)
        }
        if valHit != -2, values.charCounts[idx] > 0 {
            weight += factor / Float(values.charCounts[idx]) * (valHit == 0 ? 2.0 : 1.0)
        }
        return weight
    }

    private func makeSuggestion(hit: ScoredHit, query: SearchQuery) -> TagSuggestion {
        let key = keys.strings[hit.index], val = values.strings[hit.index]
        let flag = fastFlags[hit.index]
        let keyRange = hit.keyOffset == -2 ? nil : resolveRange(
            in: key, offset: Int(hit.keyOffset), fast: query.needleIsFast && (flag & 1) != 0, query: query
        )
        let valRange = hit.valueOffset == -2 ? nil : resolveRange(
            in: val, offset: Int(hit.valueOffset), fast: query.needleIsFast && (flag & 2) != 0, query: query
        )
        return TagSuggestion(
            tag: TagTranslation(namespace: namespaces[hit.index], key: key, value: val),
            weight: hit.weight, keyRange: keyRange, valueRange: valRange,
            originalKeyword: query.originalKeyword, matchesNamespace: query.matchesNamespace
        )
    }

    private func resolveRange(
        in text: String, offset: Int, fast: Bool, query: SearchQuery
    ) -> Range<String.Index>? {
        guard fast, offset >= 0 else { return text.range(of: query.term, options: .caseInsensitive) }
        let start = text.utf8.index(text.utf8.startIndex, offsetBy: offset)
        return start..<text.utf8.index(start, offsetBy: query.needleBytes.count)
    }
}

private enum TagIndexScan {
    static func appendFolded(
        _ text: String, into bytes: inout [UInt8], mask: inout UInt64
    ) -> (charCount: UInt16, isFast: Bool) {
        let utf8 = text.utf8
        var isFast = true
        var charCount = 0
        var cursor = utf8.startIndex
        while cursor < utf8.endIndex {
            let byte = utf8[cursor]
            if byte < 0x80 {
                if byte == 0x0D { isFast = false }
                let folded = (byte >= 0x41 && byte <= 0x5A) ? (byte | 0x20) : byte
                bytes.append(folded)
                mask |= asciiBit(folded)
                charCount += 1
                cursor = utf8.index(after: cursor)
            } else if byte >= 0xE4 && byte <= 0xE9 {
                let idx1 = utf8.index(after: cursor)
                let idx2 = utf8.index(after: idx1)
                let byte1 = utf8[idx1], byte2 = utf8[idx2]
                bytes.append(byte); bytes.append(byte1); bytes.append(byte2)
                mask |= cjkBits(byte, byte1, byte2)
                charCount += 1
                cursor = utf8.index(after: idx2)
            } else {
                isFast = false
                bytes.append(byte)
                cursor = utf8.index(after: cursor)
            }
        }
        return (UInt16(min(isFast ? charCount : text.count, Int(UInt16.max))), isFast)
    }

    @inline(__always)
    static func asciiBit(_ folded: UInt8) -> UInt64 {
        let bit: UInt64 = switch folded {
        case 0x61...0x7A: UInt64(folded - 0x61)
        case 0x30...0x39: UInt64(folded - 0x30 + 26)
        case 0x20: 36
        case 0x2D: 37
        case 0x5F: 38
        default: 39 + UInt64(folded % 25)
        }
        return UInt64(1) << bit
    }

    @inline(__always)
    static func cjkBits(_ byte0: UInt8, _ byte1: UInt8, _ byte2: UInt8) -> UInt64 {
        let code = (UInt32(byte0 & 0x0F) << 12) | (UInt32(byte1 & 0x3F) << 6) | UInt32(byte2 & 0x3F)
        let hash1 = (code &* 2_654_435_761) >> 26
        let hash2 = (code &* 2_246_822_519) >> 26
        return (UInt64(1) << hash1) | (UInt64(1) << hash2)
    }

    @inline(__always)
    static func findBytes(
        needle: UnsafeBufferPointer<UInt8>, in haystack: UnsafeBufferPointer<UInt8>, range: Range<Int>
    ) -> Int {
        let len = needle.count
        guard len <= range.count else { return -2 }
        let first = needle[0]
        let lastStart = range.upperBound - len
        var pos = range.lowerBound
        while pos <= lastStart {
            if haystack[pos] == first {
                var matched = true
                var offset = 1
                while offset < len {
                    if haystack[pos + offset] != needle[offset] { matched = false; break }
                    offset += 1
                }
                if matched { return pos - range.lowerBound }
            }
            pos += 1
        }
        return -2
    }

    @inline(__always)
    static func isWorse(_ lhs: ScoredHit, _ rhs: ScoredHit) -> Bool {
        lhs.weight != rhs.weight ? lhs.weight < rhs.weight : lhs.index > rhs.index
    }

    static func pushTopK(_ hit: ScoredHit, into heap: inout [ScoredHit], limit: Int) {
        if heap.count < limit {
            heap.append(hit)
            var child = heap.count - 1
            while child > 0 {
                let parent = (child - 1) >> 1
                guard isWorse(heap[child], heap[parent]) else { break }
                heap.swapAt(child, parent)
                child = parent
            }
        } else if isWorse(heap[0], hit) {
            heap[0] = hit
            var parent = 0
            let count = heap.count
            while true {
                let left = (parent << 1) + 1
                if left >= count { break }
                let right = left + 1
                let worst = (right < count && isWorse(heap[right], heap[left])) ? right : left
                guard isWorse(heap[worst], heap[parent]) else { break }
                heap.swapAt(parent, worst)
                parent = worst
            }
        }
    }
}
