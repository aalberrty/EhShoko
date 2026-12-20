import Dependencies
import Foundation
import os
import Synchronization

/// Logger that emits to cached `os.Logger` instances and appends `fileLevel+` lines to rotating files.
public struct AppLogger: Sendable {
    public enum Level: Int, Sendable, Comparable, CaseIterable {
        case debug, info, warning, error

        public static func < (lhs: Level, rhs: Level) -> Bool { lhs.rawValue < rhs.rawValue }
        var label: String { ["DEBUG", "INFO", "WARNING", "ERROR"][rawValue] }
        var osLogType: OSLogType {
            switch self {
            case .debug: .debug
            case .info: .info
            case .warning: .default
            case .error: .error
            }
        }
    }

    public static let subsystem = "app.ehshoko"
    public static let defaultCategory = "App"
    private static let osLoggers = Mutex<[String: Logger]>([:])

    public var minimumLevel: Level
    public var fileLevel: Level
    let sink: LogFileSink?

    public static func live(directory: URL, minimumLevel: Level = .debug, fileLevel: Level = .info) -> AppLogger {
        AppLogger(minimumLevel: minimumLevel, fileLevel: fileLevel, sink: LogFileSink(directory: directory))
    }
    public static func console(minimumLevel: Level = .debug) -> AppLogger {
        AppLogger(minimumLevel: minimumLevel, fileLevel: .error, sink: nil)
    }

    init(minimumLevel: Level, fileLevel: Level, sink: LogFileSink?) {
        self.minimumLevel = minimumLevel
        self.fileLevel = fileLevel
        self.sink = sink
    }

    static func osLogger(for category: String) -> Logger {
        osLoggers.withLock { cache in
            if let cached = cache[category] { return cached }
            let logger = Logger(subsystem: subsystem, category: category)
            cache[category] = logger
            return logger
        }
    }

    public func log(
        _ level: Level, _ message: @autoclosure () -> String,
        category: String = defaultCategory, fileID: StaticString = #fileID, line: UInt = #line
    ) {
        guard level >= minimumLevel else { return }
        let text = message()
        Self.osLogger(for: category).log(level: level.osLogType, "\(text, privacy: .public)")
        guard level >= fileLevel, let sink else { return }
        sink.write(
            LogRecord(date: Date(), level: level, category: category, fileID: "\(fileID)", line: line, message: text)
        )
    }

    public func info(
        _ message: @autoclosure () -> String, category: String = defaultCategory,
        fileID: StaticString = #fileID, line: UInt = #line
    ) { log(.info, message(), category: category, fileID: fileID, line: line) }

    public func warning(
        _ message: @autoclosure () -> String, category: String = defaultCategory,
        fileID: StaticString = #fileID, line: UInt = #line
    ) { log(.warning, message(), category: category, fileID: fileID, line: line) }

    public func error(
        _ message: @autoclosure () -> String, category: String = defaultCategory,
        fileID: StaticString = #fileID, line: UInt = #line
    ) { log(.error, message(), category: category, fileID: fileID, line: line) }

    public func logFiles() async -> [LogFile] { await sink?.logFiles() ?? [] }
    public func logSummaries() async -> [LogSummary] { await sink?.summaries() ?? [] }
    public func delete(_ file: LogFile) async { await sink?.delete(file) }
    public func flush() async { await sink?.flush() }
    public func lines(of file: LogFile) async throws -> [String] { try await sink?.lines(of: file) ?? [] }
}

extension AppLogger: DependencyKey {
    public static var defaultDirectory: URL {
        URL.documentsDirectory.appending(path: "logs", directoryHint: .isDirectory)
    }
    #if DEBUG
    public static let liveValue = AppLogger.live(directory: defaultDirectory)
    #else
    public static let liveValue = AppLogger.live(directory: defaultDirectory, minimumLevel: .info)
    #endif
    public static let testValue = AppLogger.console()
}

extension DependencyValues {
    public var appLogger: AppLogger {
        get { self[AppLogger.self] }
        set { self[AppLogger.self] = newValue }
    }
}

// MARK: LogFile & LogSummary

public struct LogFile: Sendable, Hashable, Identifiable {
    public var id: String { name }
    public let name: String
    public let url: URL
    public let date: Date
    public let size: Int
}

public struct LogSummary: Sendable, Hashable, Identifiable {
    public let file: LogFile
    public let recordCount: Int
    public let firstDate: String?
    public let lastDate: String?
    public var id: String { file.id }

    public init(file: LogFile, recordCount: Int, firstDate: String?, lastDate: String?) {
        self.file = file
        self.recordCount = recordCount
        self.firstDate = firstDate
        self.lastDate = lastDate
    }

    init(file: LogFile, data: Data) {
        var count = 0
        var first: Range<Int>?
        var last: Range<Int>?
        data.withUnsafeBytes { bytes in
            var start = 0
            for index in 0...bytes.count {
                guard index == bytes.count || Self.isLineBreak(bytes[index]) else { continue }
                if index > start {
                    count += 1
                    if first == nil { first = start..<index }
                    last = start..<index
                }
                start = index + 1
            }
        }
        self.init(
            file: file, recordCount: count,
            firstDate: first.flatMap { Self.datePart(of: data, line: $0) },
            lastDate: last.flatMap { Self.datePart(of: data, line: $0) }
        )
    }

    private static func isLineBreak(_ byte: UInt8) -> Bool {
        byte == 0x0A || byte == 0x0D || byte == 0x0B || byte == 0x0C
    }

    private static func datePart(of data: Data, line: Range<Int>) -> String? {
        let slice = data[(data.startIndex + line.lowerBound)..<(data.startIndex + line.upperBound)]
        guard let space = slice.firstIndex(of: 0x20), space > slice.startIndex else { return nil }
        return String(decoding: slice[..<space], as: UTF8.self)
    }
}

enum LogFileNaming {
    static let prefix = "Log-"
    static let suffix = ".log"
    private static let stampLength = 19

    static func makePOSIXFormatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter
    }

    static func makeFormatter() -> DateFormatter { makePOSIXFormatter("yyyyMMdd-HHmmss-SSS") }

    static func fileName(for date: Date, formatter: DateFormatter, attempt: Int) -> String {
        prefix + formatter.string(from: date) + (attempt == 0 ? "" : "-\(attempt)") + suffix
    }

    static func date(fromName name: String, formatter: DateFormatter) -> Date? {
        guard name.hasPrefix(prefix), name.hasSuffix(suffix) else { return nil }
        return formatter.date(from: String(name.dropFirst(prefix.count).prefix(stampLength)))
    }

    static func list(in directory: URL, formatter: DateFormatter) -> [LogFile] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: keys, options: .skipsHiddenFiles
        )) ?? []
        return urls.compactMap { url -> LogFile? in
            let name = url.lastPathComponent
            guard let date = Self.date(fromName: name, formatter: formatter),
                  let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true
            else { return nil }
            return LogFile(name: name, url: url, date: date, size: values.fileSize ?? 0)
        }.sorted { $0.date != $1.date ? $0.date > $1.date : $0.name > $1.name }
    }
}

// MARK: LogRecord & LogFileSink

struct LogRecord: Sendable {
    let date: Date
    let level: AppLogger.Level
    let category: String
    let fileID: String
    let line: UInt
    let message: String

    /// Formats `yyyy-MM-dd HH:mm:ss.SSS LEVEL [category] fileID:line - message\n` via `localtime_r`.
    func appendFormatted(to out: inout [UInt8]) {
        Self.appendTimestamp(date, to: &out)
        out.append(0x20)
        out.append(contentsOf: level.label.utf8)
        out.append(0x20); out.append(0x5B)
        out.append(contentsOf: category.utf8)
        out.append(0x5D); out.append(0x20)
        out.append(contentsOf: fileID.utf8)
        out.append(0x3A)
        Self.appendUnsigned(line, to: &out)
        out.append(0x20); out.append(0x2D); out.append(0x20)
        if message.utf8.contains(where: { $0 == 0x0A || $0 == 0x0D }) {
            for byte in message.utf8 {
                if byte == 0x0D {
                    out.append(0x5C); out.append(0x72)
                } else if byte == 0x0A {
                    out.append(0x5C); out.append(0x6E)
                } else {
                    out.append(byte)
                }
            }
        } else {
            out.append(contentsOf: message.utf8)
        }
        out.append(0x0A)
    }

    // Bounds keep `time_t` conversion safe from trapping and keep 4-digit years valid across all time zones.
    private static let minTimestampSeconds: Double = -62_135_596_800 // 0001-01-01T00:00:00Z
    private static let maxTimestampSeconds: Double = 253_402_214_400 // 9999-12-30T00:00:00Z

    private static func appendTimestamp(_ date: Date, to out: inout [UInt8]) {
        let interval = date.timeIntervalSince1970
        let clamped = interval.isFinite ? min(max(interval, minTimestampSeconds), maxTimestampSeconds) : 0
        var wholeSeconds = floor(clamped)
        var millis = Int(((clamped - wholeSeconds) * 1_000.0).rounded())
        if millis >= 1_000 { millis = 0; wholeSeconds = min(wholeSeconds + 1, maxTimestampSeconds) }
        var rawTime = time_t(wholeSeconds)
        var timeInfo = tm()
        if localtime_r(&rawTime, &timeInfo) == nil {
            rawTime = 0
            localtime_r(&rawTime, &timeInfo)
        }
        appendDigits(Int(timeInfo.tm_year) + 1900, width: 4, to: &out); out.append(0x2D)
        appendDigits(Int(timeInfo.tm_mon) + 1, width: 2, to: &out); out.append(0x2D)
        appendDigits(Int(timeInfo.tm_mday), width: 2, to: &out); out.append(0x20)
        appendDigits(Int(timeInfo.tm_hour), width: 2, to: &out); out.append(0x3A)
        appendDigits(Int(timeInfo.tm_min), width: 2, to: &out); out.append(0x3A)
        appendDigits(Int(timeInfo.tm_sec), width: 2, to: &out); out.append(0x2E)
        appendDigits(millis, width: 3, to: &out)
    }

    private static func appendDigits(_ value: Int, width: Int, to out: inout [UInt8]) {
        var num = max(value, 0)
        let start = out.count
        for _ in 0..<width { out.append(UInt8(0x30 + num % 10)); num /= 10 }
        out[start..<out.count].reverse()
    }

    private static func appendUnsigned(_ value: UInt, to out: inout [UInt8]) {
        guard value > 0 else { out.append(0x30); return }
        var remaining = value
        let start = out.count
        while remaining > 0 { out.append(UInt8(0x30 + remaining % 10)); remaining /= 10 }
        out[start..<out.count].reverse()
    }

    static func makeTimestampFormatter() -> DateFormatter {
        LogFileNaming.makePOSIXFormatter("yyyy-MM-dd HH:mm:ss.SSS")
    }
}

final class LogFileSink: @unchecked Sendable {
    static let defaultMaxFileCount = 10
    static let defaultMaxFileSize = 5 * 1024 * 1024

    let directory: URL
    let maxFileCount: Int
    let maxFileSize: Int
    private let now: @Sendable () -> Date
    private let queue = DispatchQueue(label: "app.ehshoko.log-file-sink", qos: .utility)
    private let state = State()

    private final class State {
        var handle: FileHandle?
        var currentURL: URL?
        var currentSize = 0
        var lineBuffer = [UInt8]()
        let nameFormatter = LogFileNaming.makeFormatter()
    }

    init(
        directory: URL, maxFileCount: Int = defaultMaxFileCount,
        maxFileSize: Int = defaultMaxFileSize, now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.directory = directory
        self.maxFileCount = max(1, maxFileCount)
        self.maxFileSize = maxFileSize
        self.now = now
    }

    deinit { try? state.handle?.close() }

    func write(_ record: LogRecord) { queue.async { [self] in append(record) } }
    func flush() async { await onQueue {} }
    func logFiles() async -> [LogFile] {
        await onQueue { LogFileNaming.list(in: self.directory, formatter: self.state.nameFormatter) }
    }
    func lines(of file: LogFile) async throws -> [String] {
        try await onQueue {
            try String(contentsOf: file.url, encoding: .utf8).split(whereSeparator: \.isNewline).map(String.init)
        }
    }
    func summaries() async -> [LogSummary] {
        await onQueue {
            LogFileNaming.list(in: self.directory, formatter: self.state.nameFormatter).map { file in
                LogSummary(file: file, data: (try? Data(contentsOf: file.url, options: .mappedIfSafe)) ?? Data())
            }
        }
    }
    func delete(_ file: LogFile) async {
        await onQueue {
            if file.url.standardizedFileURL == self.state.currentURL?.standardizedFileURL { self.closeCurrentFile() }
            try? FileManager.default.removeItem(at: file.url)
        }
    }

    private func onQueue<Value: Sendable>(_ body: @escaping @Sendable () throws -> Value) async throws -> Value {
        try await withCheckedThrowingContinuation { cont in queue.async { cont.resume(with: Result { try body() }) } }
    }
    private func onQueue<Value: Sendable>(_ body: @escaping @Sendable () -> Value) async -> Value {
        await withCheckedContinuation { cont in queue.async { cont.resume(returning: body()) } }
    }

    private func append(_ record: LogRecord) {
        state.lineBuffer.removeAll(keepingCapacity: true)
        record.appendFormatted(to: &state.lineBuffer)
        let byteCount = state.lineBuffer.count
        if state.handle == nil || (state.currentSize > 0 && state.currentSize + byteCount > maxFileSize) {
            startNewFile()
        }
        guard let handle = state.handle else { return }
        do {
            try handle.write(contentsOf: state.lineBuffer)
            state.currentSize += byteCount
        } catch {
            Self.report("Failed to write log file: \(error)")
            closeCurrentFile()
        }
    }

    private func startNewFile() {
        closeCurrentFile()
        let fileManager = FileManager.default
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            let date = now()
            var attempt = 0
            var url: URL
            repeat {
                let name = LogFileNaming.fileName(for: date, formatter: state.nameFormatter, attempt: attempt)
                url = directory.appending(path: name, directoryHint: .notDirectory)
                attempt += 1
            } while fileManager.fileExists(atPath: url.path(percentEncoded: false))
            guard fileManager.createFile(atPath: url.path(percentEncoded: false), contents: nil) else {
                Self.report("Failed to create log file at \(url.path(percentEncoded: false))")
                return
            }
            state.handle = try FileHandle(forWritingTo: url)
            state.currentURL = url; state.currentSize = 0
            prune()
        } catch {
            Self.report("Failed to open log file: \(error)")
        }
    }

    private func prune() {
        let files = LogFileNaming.list(in: directory, formatter: state.nameFormatter)
        let current = state.currentURL?.standardizedFileURL
        for file in files.dropFirst(maxFileCount) where file.url.standardizedFileURL != current {
            try? FileManager.default.removeItem(at: file.url)
        }
    }

    private func closeCurrentFile() {
        try? state.handle?.close()
        state.handle = nil; state.currentURL = nil; state.currentSize = 0
    }

    private static func report(_ message: String) {
        AppLogger.osLogger(for: "Logging").error("\(message, privacy: .public)")
    }
}
