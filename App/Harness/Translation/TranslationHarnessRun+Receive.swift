#if DEBUG || HARNESS
import CryptoKit
import Foundation

/// The `receive` run: a language model's file arrives in parts and is joined here.
///
/// A file of gigabytes is copied to a phone in parts of some hundreds of megabytes, so that
/// a copy that fails over Wi-Fi costs one part and not the file. The Mac copies the parts
/// into the folder of `-TranslationHarnessModelFile` (an app-made folder: `prepare` makes
/// `Documents/TranslationHarness/Models`), and last a list of them, `<file>.parts.json`:
///
///     {"bytes": 1259173504, "sha256": "…", "parts": [{"name": "<file>.part000", "bytes": 419430400}, …]}
///
/// The run keeps the screen awake while it waits for the list, as a copy to a locked phone
/// may fail, then joins the parts in the list's order, deleting each as it is added so the
/// file is never on the phone twice, and checks the size and the SHA-256. A file that is
/// already there and right is left as it is. `clean` deletes it with the harness's folder.
extension TranslationHarnessRun {
    nonisolated struct PartsList: Decodable, Sendable {
        struct Part: Decodable, Sendable {
            var name: String
            var bytes: Int
        }

        var bytes: Int
        var sha256: String
        var parts: [Part]
    }

    func runReceive() async throws {
        guard let path = options.modelFile else {
            throw TranslationHarnessError("receive needs -TranslationHarnessModelFile")
        }
        let file = TranslationHarnessOptions.containerURL(path)
        let folder = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Self.checkWritable(folder)
        var record = TranslationHarnessResult.Received(file: path)
        result.received = record
        await write()

        let listURL = URL(filePath: file.path + ".parts.json")
        var list: PartsList?
        while list == nil {
            guard !isPastDeadline else {
                result.stoppedBecause = "time limit (\(options.maxMinutes) min): the list of parts did not arrive"
                return
            }
            list = await Self.readPartsList(listURL)
            if list == nil {
                let arrived = await Self.bytesArrived(of: file)
                await say("waiting for \(file.lastPathComponent) · \(arrived / 1_048_576) MB here")
                try await Task.sleep(for: .milliseconds(500))
            }
        }
        guard let list else { return }
        record.listAfterS = secondsSinceStart
        record.bytes = list.bytes
        record.parts = list.parts.count

        let start = clock.now
        let hash: String
        if Self.size(of: file) == list.bytes {
            await say("checking \(file.lastPathComponent)")
            record.wasAlreadyJoined = true
            hash = try await Self.sha256(ofLargeFile: file)
        } else {
            await say("joining \(list.parts.count) parts of \(file.lastPathComponent)")
            hash = try await Self.join(list, in: folder, to: file)
        }
        record.joinMs = TranslationHarnessCalls.milliseconds(clock.now - start)
        record.sha256 = hash
        record.isVerified = hash == list.sha256.lowercased()
        result.received = record
        guard record.isVerified else {
            // A file that is not the model must not be loaded, and must not stay.
            try? FileManager.default.removeItem(at: file)
            throw TranslationHarnessError("\(file.lastPathComponent) has SHA-256 \(hash), not the list's; it was deleted")
        }
    }

    @concurrent
    nonisolated static func readPartsList(_ url: URL) async -> PartsList? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(PartsList.self, from: data)
    }

    /// The bytes of the file's parts that are in its folder now.
    @concurrent
    nonisolated static func bytesArrived(of file: URL) async -> Int {
        let folder = file.deletingLastPathComponent()
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { $0.hasPrefix(file.lastPathComponent + ".part") && !$0.hasSuffix(".json") }
            .reduce(0) { $0 + (size(of: folder.appending(path: $1)) ?? 0) }
    }

    /// Adds the parts to one file in the list's order and returns its SHA-256. Each part is
    /// deleted once it is added; a part that is missing or of the wrong size ends the join.
    @concurrent
    nonisolated static func join(_ list: PartsList, in folder: URL, to file: URL) async throws -> String {
        let manager = FileManager.default
        let joining = URL(filePath: file.path + ".joining")
        try? manager.removeItem(at: joining)
        guard manager.createFile(atPath: joining.path, contents: nil) else {
            throw TranslationHarnessError("\(joining.lastPathComponent) could not be made")
        }
        let output = try FileHandle(forWritingTo: joining)
        defer { try? output.close() }
        var hasher = SHA256()
        var written = 0
        for part in list.parts {
            try Task.checkCancellation()
            let url = folder.appending(path: part.name)
            guard size(of: url) == part.bytes else {
                throw TranslationHarnessError(
                    "\(part.name) has \(size(of: url).map(String.init) ?? "no") bytes, not \(part.bytes)"
                )
            }
            written += try append(url, to: output, hasher: &hasher)
            try manager.removeItem(at: url)
        }
        try output.synchronize()
        guard written == list.bytes else {
            throw TranslationHarnessError("the parts are \(written) bytes, not \(list.bytes)")
        }
        try? manager.removeItem(at: file)
        try manager.moveItem(at: joining, to: file)
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    @concurrent
    nonisolated static func sha256(ofLargeFile file: URL) async throws -> String {
        var hasher = SHA256()
        _ = try append(file, to: nil, hasher: &hasher)
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Reads `source` eight megabytes at a time into the hash, and into `output` if there is one.
    private nonisolated static func append(_ source: URL, to output: FileHandle?, hasher: inout SHA256) throws -> Int {
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        var count = 0
        while true {
            // Each piece is freed before the next is read.
            let read = try autoreleasepool { () throws -> Int in
                guard let data = try input.read(upToCount: 8 << 20), !data.isEmpty else { return 0 }
                hasher.update(data: data)
                try output?.write(contentsOf: data)
                return data.count
            }
            if read == 0 { break }
            count += read
        }
        return count
    }
}

nonisolated extension TranslationHarnessResult {
    struct Received: Codable, Sendable {
        var file: String
        /// What the list says the file is.
        var bytes: Int?
        var parts: Int?
        /// When the list of parts arrived: the copying took this long, seen from the app.
        var listAfterS: Double?
        /// The file was there and of the right size, so it was only checked.
        var wasAlreadyJoined = false
        /// Joining and hashing, or the hashing alone.
        var joinMs: Double?
        var sha256: String?
        var isVerified = false
    }
}
#endif
