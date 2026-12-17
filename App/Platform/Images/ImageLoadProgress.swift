import Foundation

/// The bytes received and the bytes the server said it would send.
nonisolated struct ImageLoadProgress: Equatable, Sendable {
    var receivedBytes: Int64
    /// Always above 0: a download whose size is unknown reports no progress.
    var expectedBytes: Int64

    var fraction: Double {
        guard expectedBytes > 0 else { return 0 }
        return min(max(Double(receivedBytes) / Double(expectedBytes), 0), 1)
    }

    var isComplete: Bool { receivedBytes >= expectedBytes }
}

/// Lets a page's progress through a few times a second: the first report, then one per
/// `interval`, and the last, when every byte is in. Downloads report once per piece of data,
/// and a page can start its load again while its decode size settles; one gate per page keeps
/// the pace through both.
///
/// A report that adds no bytes to the last one let through is held back too. Kingfisher reads
/// the received count when its report reaches the main queue, so after a burst every queued
/// report says the download is complete: the page shows that once.
nonisolated struct ImageLoadProgressGate {
    static let interval: Duration = .milliseconds(250)

    private var lastAdmitted: ContinuousClock.Instant?
    private var lastBytes: Int64 = -1

    mutating func admits(_ progress: ImageLoadProgress, now: ContinuousClock.Instant = .now) -> Bool {
        guard progress.receivedBytes != lastBytes else { return false }
        if let lastAdmitted, !progress.isComplete, now - lastAdmitted < Self.interval {
            return false
        }
        lastAdmitted = now
        lastBytes = progress.receivedBytes
        return true
    }
}
