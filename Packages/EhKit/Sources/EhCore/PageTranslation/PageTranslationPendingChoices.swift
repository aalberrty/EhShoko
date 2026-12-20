import EhModels
import Foundation

/// What becomes of a model that was chosen while it was not installed.
///
/// Such a choice waits in the settings (`pageTranslationPending…`) while the current models
/// keep working. It is looked at again whenever someone is about to rely on the choices: the
/// Translation screen when it loads, and the translation service before it picks its models.
/// Both ask this one rule.
public enum PendingModelChoice: Sendable, Equatable {
    /// Its model is installed: it becomes the choice and stops waiting.
    case apply
    /// Its model is still on its way: both the choice and the wait stay as they are.
    case wait
    /// It is the current choice already, it needs no model, or its download ended without an
    /// install: it stops waiting. Choosing it again tries again.
    case forget

    /// - Parameters:
    ///   - isCurrent: whether the waiting choice is the one in use.
    ///   - state: where its model stands; `nil` for a choice that needs none.
    public static func verdict(isCurrent: Bool, state: ModelArtifactState?) -> PendingModelChoice {
        guard !isCurrent, let state else { return .forget }
        switch state {
        case .installed: return .apply
        case .waiting, .downloading, .paused, .installing, .preparing: return .wait
        case .missing, .failed: return .forget
        }
    }
}

extension PageTranslationModelStore {
    /// Looks at the four waiting choices of `settings` and applies or forgets each as
    /// `PendingModelChoice` says. Call it after `refresh()`, so the states are those of the
    /// folder as it is.
    public func applyPendingChoices(in settings: SettingsStore) {
        settle(\.pageTranslationPendingDetector, \.pageTranslationDetector, in: settings, current: resolvedDetector) {
            $0.artifact
        }
        settle(\.pageTranslationPendingReader, \.pageTranslationReader, in: settings, current: resolvedReader) {
            $0.artifact
        }
        settle(\.pageTranslationPendingTranslator, \.pageTranslationTranslator, in: settings, current: resolvedTranslator) {
            $0.artifact
        }
        settle(\.pageTranslationPendingRepaint, \.pageTranslationRepaint, in: settings, current: resolvedRepaint) {
            $0.artifact
        }
    }

    private func settle<Choice: Equatable>(
        _ pending: WritableKeyPath<Setting, Choice?>,
        _ chosen: WritableKeyPath<Setting, Choice>,
        in settings: SettingsStore, current: @autoclosure () -> Choice?, artifact: (Choice) -> ModelArtifactID?
    ) {
        guard let choice = settings[dynamicMember: pending] else { return }
        let isCurrent = choice == current() ?? settings[dynamicMember: chosen]
        let verdict = PendingModelChoice.verdict(isCurrent: isCurrent, state: artifact(choice).map(state(of:)))
        guard verdict != .wait else { return }
        settings[dynamicMember: pending] = nil
        if verdict == .apply { settings[dynamicMember: chosen] = choice }
    }
}
