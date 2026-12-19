import Dependencies
import EhCore
import EhModels
import Foundation
import Observation

/// Manages the privacy blur overlay and auto-lock authentication policy.
@Observable
public final class AppLockModel {
    public private(set) var blurRadius: Double = 0
    public private(set) var isLocked = false
    @ObservationIgnored public var localizedReason = ""

    @ObservationIgnored private(set) var inactiveSince: Date?
    @ObservationIgnored private(set) var isAuthenticating = false
    @ObservationIgnored private var ignoresNextActivation = false
    @ObservationIgnored private(set) var isPasscodeSet = false

    @ObservationIgnored @Dependency(\.settings) private var settings
    @ObservationIgnored @Dependency(\.date) private var date
    @ObservationIgnored @Dependency(\.biometricsClient) private var biometrics

    public enum Activation: Equatable, Sendable {
        case unlocked
        case locked
        case ignored
    }

    nonisolated public init() {}

    func checkPasscode() async {
        isPasscodeSet = await Self.canAuthenticate(biometrics)
    }

    @discardableResult
    func lockAtLaunch() -> Bool {
        inactiveSince = .distantPast
        guard shouldLock(now: date.now) else {
            inactiveSince = nil
            return false
        }
        lock()
        return true
    }

    func sceneBecameInactive() {
        guard !isAuthenticating else { return }
        blurRadius = settings.backgroundBlurRadius
        if inactiveSince == nil {
            inactiveSince = date.now
        }
    }

    func sceneEnteredBackground() {
        ignoresNextActivation = false
        sceneBecameInactive()
    }

    func sceneBecameActive() -> Activation {
        guard !isAuthenticating, !ignoresNextActivation else {
            ignoresNextActivation = false
            return .ignored
        }
        if shouldLock(now: date.now) {
            lock()
            return .locked
        }
        unlock()
        return .unlocked
    }

    func authenticate() async -> Bool {
        guard isLocked, !isAuthenticating else { return false }
        isAuthenticating = true
        ignoresNextActivation = true
        let succeeded = await biometrics.authenticate(localizedReason)
        isAuthenticating = false
        if succeeded {
            unlock()
        }
        return succeeded
    }

    private func shouldLock(now: Date) -> Bool {
        let policy = settings.autoLockPolicy
        guard policy != .never, let since = inactiveSince,
              now.timeIntervalSince(since) >= Double(policy.rawValue)
        else { return false }
        return isPasscodeSet
    }

    @concurrent
    nonisolated private static func canAuthenticate(_ biometrics: BiometricsClient) async -> Bool {
        biometrics.isAvailable()
    }

    private func lock() {
        blurRadius = settings.backgroundBlurRadius
        isLocked = true
    }

    private func unlock() {
        blurRadius = 0
        isLocked = false
        inactiveSince = nil
        ignoresNextActivation = false
    }
}
