import Foundation

/// The text of a list of Hayai OCR tokens: byte-level BPE, as GPT-2 writes it. Each line of the
/// vocabulary (`hayai-vocab.txt`, the line's number its id) spells a token's bytes with GPT-2's
/// printable stand-ins; a special token's line is empty and adds nothing. The bytes of the
/// tokens together are UTF-8. No other post-processing.
struct HayaiText: Sendable {
    /// Each token's bytes; `nil` for the special tokens.
    let pieces: [[UInt8]?]

    init(pieces: [[UInt8]?]) {
        self.pieces = pieces
    }

    init(contentsOf url: URL) throws {
        let table = Self.byteTable()
        pieces = try String(contentsOf: url, encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line in line.isEmpty ? nil : line.unicodeScalars.map { table[$0.value] ?? 0x3F } }
    }

    func text(_ tokens: [Int]) -> String {
        var bytes: [UInt8] = []
        for token in tokens where token >= 0 && token < pieces.count {
            if let piece = pieces[token] { bytes += piece }
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// GPT-2's table from each printable stand-in to the byte it spells: the printable bytes
    /// stand for themselves, the other 68 for the scalars from U+0100 on, in order.
    static func byteTable() -> [UInt32: UInt8] {
        var bytes = Array(0x21...0x7E) + Array(0xA1...0xAC) + Array(0xAE...0xFF)
        var scalars = bytes
        var next = 0
        for byte in 0..<256 where !bytes.contains(byte) {
            bytes.append(byte)
            scalars.append(256 + next)
            next += 1
        }
        var table: [UInt32: UInt8] = [:]
        for (byte, scalar) in zip(bytes, scalars) { table[UInt32(scalar)] = UInt8(byte) }
        return table
    }
}
