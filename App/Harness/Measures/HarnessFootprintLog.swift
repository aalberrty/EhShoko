import UIKit

#if DEBUG || HARNESS
/// The real app's memory footprint once a second, for a reading that needs a person reading
/// in the real reader: how much is left some time after the reader closed. A launch with
/// `-HarnessFootprintLog YES` writes `Library/Caches/ListHarness/footprint-log.txt`, one line a
/// second: seconds since the log began, the time of day, the footprint in megabytes, and a
/// mark where something happened. The marks are `covers <n> <styles>`: how many screens are
/// presented over the root and each one's `UIModalPresentationStyle` (its raw value, from
/// the root up), looked at four times a second and written when they change. The reader is
/// such a cover, over the whole screen, and a tip or a menu is one too, as a popover: so
/// `covers 1 0` is where the reader opened and `covers 0` where it had gone. The log looks
/// from outside and the reader knows nothing of it. Every line is written out at once, so
/// the log is whole when the app is swiped away. The harness's `clean` deletes it.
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
            var covers: [Int] = []
            var quarters = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                quarters += 1
                let now = await Self.presentedStyles()
                if now != covers {
                    covers = now
                    let styles = now.map(String.init).joined(separator: ",")
                    await self?.write(now.isEmpty ? "covers 0" : "covers \(now.count) \(styles)")
                } else if quarters.isMultiple(of: 4) {
                    await self?.write("")
                }
            }
        }
    }

    /// The presentation styles of the screens presented over the key window's root, one over
    /// the other, from the root up.
    @MainActor
    private static func presentedStyles() -> [Int] {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        var top = windows.first(where: \.isKeyWindow)?.rootViewController
        var styles: [Int] = []
        while let next = top?.presentedViewController {
            styles.append(next.modalPresentationStyle.rawValue)
            top = next
        }
        return styles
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
