import UIKit

#if DEBUG || HARNESS
/// The real app's memory footprint once a second, for a reading in the real reader: how much
/// is left some time after the reader closed. A launch with `-HarnessFootprintLog YES` (or
/// with a reader walk, `HarnessReaderWalk`) writes `Library/Caches/ListHarness/footprint-log.txt`,
/// one line a second: seconds since the log began, the time of day, the footprint in
/// megabytes, and the marks of what happened, several joined by "; ".
///
/// The log looks at the scene's own window (the one at the normal level, whether or not it
/// is the key window: the privacy overlay is a window too) four times a second and writes a
/// mark when one of these changes:
///
/// | Mark | Meaning |
/// |---|---|
/// | `covers <n> <styles>` | How many screens are presented over the root, and each one's `UIModalPresentationStyle` (its raw value, from the root up). The reader is such a cover, over the whole screen; a tip or a menu is one too, as a popover. `covers 1 5` is where the reader opened, `covers 0` where it had gone. |
/// | `window key`, `window not key` | Whether that window is the key window. |
/// | `scene active`, `scene inactive`, `scene background` | The scene's state. |
/// | `upright`, `on its side` | The window is taller than wide, or wider than tall. |
///
/// Whoever drives the app writes marks of its own with `mark(_:)`. The log looks from
/// outside and the reader knows nothing of it. Every line is written out at once, so the
/// log is whole when the app is ended. The harness's `clean` deletes it.
actor HarnessFootprintLog {
    static let shared = HarnessFootprintLog()

    nonisolated static var fileURL: URL {
        URL.cachesDirectory.appending(path: "ListHarness/footprint-log.txt")
    }

    private var handle: FileHandle?
    private var origin = ContinuousClock.now
    private var sampling: Task<Void, Never>?

    /// Starts the log anew. A second call does nothing.
    func start() {
        guard handle == nil else { return }
        let url = Self.fileURL
        let files = FileManager.default
        try? files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? files.removeItem(at: url)
        files.createFile(atPath: url.path, contents: nil)
        handle = try? FileHandle(forWritingTo: url)
        origin = .now
        write("log began")
        sampling = Task(priority: .utility) { [weak self] in
            var last: Look?
            var quarters = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                quarters += 1
                let now = await Self.look()
                let marks = now.map { $0.marks(since: last) } ?? []
                if let now { last = now }
                if !marks.isEmpty {
                    await self?.write(marks.joined(separator: "; "))
                } else if quarters.isMultiple(of: 4) {
                    await self?.write("")
                }
            }
        }
    }

    /// Notes that something happened, now. Nothing while no log runs.
    func mark(_ text: String) {
        write(text)
    }

    /// What one look at the scene's own window finds.
    private struct Look: Equatable {
        /// The presentation styles of the screens presented over the root, from the root up.
        var covers: [Int]
        var isKey: Bool
        var scene: String
        var isOnItsSide: Bool

        /// The marks for what differs from the look before; everything at the first look
        /// but "no covers", which is where a log begins.
        func marks(since last: Look?) -> [String] {
            var marks: [String] = []
            if covers != last?.covers ?? [] {
                let styles = covers.map(String.init).joined(separator: ",")
                marks.append(covers.isEmpty ? "covers 0" : "covers \(covers.count) \(styles)")
            }
            if scene != last?.scene { marks.append("scene \(scene)") }
            if isKey != last?.isKey { marks.append(isKey ? "window key" : "window not key") }
            if isOnItsSide != last?.isOnItsSide { marks.append(isOnItsSide ? "on its side" : "upright") }
            return marks
        }
    }

    /// The scene's own window: the first at the normal level. The privacy overlay's window
    /// lies above it and may be the key one.
    @MainActor
    private static func look() -> Look? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            guard let window = scene.windows.first(where: { $0.windowLevel == .normal }) else { continue }
            var covers: [Int] = []
            var top = window.rootViewController
            while let next = top?.presentedViewController {
                covers.append(next.modalPresentationStyle.rawValue)
                top = next
            }
            let state = switch scene.activationState {
            case .foregroundActive: "active"
            case .foregroundInactive: "inactive"
            case .background: "background"
            default: "unattached"
            }
            return Look(
                covers: covers, isKey: window.isKeyWindow, scene: state,
                isOnItsSide: window.bounds.width > window.bounds.height
            )
        }
        return nil
    }

    private func write(_ mark: String) {
        guard let handle else { return }
        let moment = ContinuousClock.now
        let seconds = Double((moment - origin).components.seconds)
            + Double((moment - origin).components.attoseconds) / 1e18
        let time = Date.now.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).second(.twoDigits))
        let line = String(format: "%.1f\t%@\t%.1f\t%@\n", seconds, time, Self.megabytes(), mark)
        try? handle.write(contentsOf: Data(line.utf8))
    }

    private nonisolated static func megabytes() -> Double {
        MemoryFootprint.current().map { Double($0.current) / 1_048_576 } ?? 0
    }
}
#endif
