import Dependencies
import EhNetworking
import Synchronization

/// Passes on each refusal ExHentai answers an operation with, whichever screen sent it, to the
/// one listener that decides the site in use (`AccountSession`).
///
/// The client reports its failures from any thread; the listener is called on that thread and
/// hops to its own actor.
public final class ExhentaiRefusals: Sendable {
    private let listener = Mutex<(@Sendable () -> Void)?>(nil)

    public init() {}

    /// Replaces the listener. There is one: the app's account session.
    public func listen(_ body: @escaping @Sendable () -> Void) {
        listener.withLock { $0 = body }
    }

    /// Hand the client's `onFailure` here; failures that are not ExHentai's refusal are ignored.
    public func report(_ failure: EhClientFailure) {
        guard failure.isExhentaiRefusal else { return }
        let body = listener.withLock { $0 }
        body?()
    }
}

extension ExhentaiRefusals: DependencyKey {
    /// The relay the live client reports to.
    public static let liveValue = LiveNetwork.exhentaiRefusals

    public static var testValue: ExhentaiRefusals { ExhentaiRefusals() }
}

extension DependencyValues {
    public var exhentaiRefusals: ExhentaiRefusals {
        get { self[ExhentaiRefusals.self] }
        set { self[ExhentaiRefusals.self] = newValue }
    }
}
