#if DEBUG || HARNESS
import EhCore
import EhModels
import Foundation

/// The device check's states of `-PageTranslationSample`. The models of the current choices
/// are installed (nothing for `chip`), and what the check would have found is written beside
/// them as a stored result, so no model runs. The figures are made up for the screens.
///
/// | State | What the store finds |
/// |---|---|
/// | `chip` | The device is an iPad Pro 12.9-inch of 2018 (A12X): turned down, nothing installed, no download offered |
/// | `missed` | A result: 4 of 5 balloons found, and 3 of 5 redrawn in place |
/// | `misread` | A result: 3 of 5 read as written |
/// | `untranslated` | A result: 4 of 5 translated |
/// | `misplaced` | A result: 2 of 5 redrawn in place |
/// | `slow` | A result: 9.4 s here against 2.1 s on the iPhone, three times allowed |
/// | `memory` | A result: 612 MB added, 480 MB allowed |
/// | `interrupted` | The mark of a check that was running when the app ended |
/// | `modelsFailed` | A result: the models did not load |
/// | `checking` | No result: the check runs, for an hour |
/// | `waitingHeat` | No result: the device is hot, and the check waits |
/// | `waitingLowPower` | No result: Low Power Mode is on, and the check waits |
extension PageTranslationSample {
    /// The models the settings choose, which the check states install.
    nonisolated struct ChosenSet: Sendable {
        var artifacts: [ModelArtifactID]
        var key: String
        var repaint: RepaintChoice

        @MainActor
        init(_ settings: SettingsStore) {
            let modelSet = settings.pageTranslationModelSet
            repaint = settings.pageTranslationRepaint
            artifacts = [modelSet.detector.artifact, modelSet.reader.artifact, modelSet.translator.artifact]
                + [repaint.artifact].compactMap(\.self)
            key = PageTranslationModelStore.deviceCheckKey(modelSet)
        }
    }

    private var isDeviceCheckState: Bool {
        switch self {
        case .chip, .missed, .misread, .untranslated, .misplaced, .slow, .memory, .interrupted, .modelsFailed,
             .checking, .waitingHeat, .waitingLowPower:
            true
        default:
            false
        }
    }

    /// The check of the device check's states; the other states check nothing, as before.
    var deviceCheck: PageTranslationDeviceCheckEnvironment? {
        guard isDeviceCheckState else { return nil }
        let state = self
        return PageTranslationDeviceCheckEnvironment(
            modelIdentifier: state == .chip ? "iPad8,7" : PageTranslationDeviceChip.currentModelIdentifier(),
            install: .current,
            conditions: {
                PageTranslationCheckConditions(
                    heat: state == .waitingHeat ? .serious : .nominal,
                    isLowPowerModeEnabled: state == .waitingLowPower, isInForeground: true
                )
            },
            conditionChanges: { AsyncStream { _ in } },
            measure: { _ in
                try await Task.sleep(for: .seconds(3600))
                throw CancellationError()
            },
            now: { .now }
        )
    }

    /// What the check found, as made up for each state that has a result.
    private nonisolated var failures: [PageTranslationCheckFailure]? {
        switch self {
        case .missed: [.missedBalloons(found: 4, of: 5), .misplaced(inPlace: 3, of: 5)]
        case .misread: [.misread(read: 3, of: 5)]
        case .untranslated: [.untranslated(translated: 4, of: 5)]
        case .misplaced: [.misplaced(inPlace: 2, of: 5)]
        case .slow: [.tooSlow(seconds: 9.4, reference: 2.1, factor: PageTranslationDeviceCheckLimits.speedFactor)]
        case .memory: [.tooMuchMemory(bytes: 612 * 1_048_576, limit: PageTranslationDeviceCheckLimits.memory)]
        case .modelsFailed: [.modelsFailed]
        default: nil
        }
    }

    /// Writes the result, or the mark of a check that did not end, into the sample's folder.
    nonisolated static func writeDeviceCheck(_ state: Self, chosen: ChosenSet, root: URL) {
        let layout = ModelStoreLayout(root: root)
        try? FileManager().createDirectory(at: root, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        if let failures = state.failures {
            let record = PageTranslationDeviceCheckRecord(
                install: .current, modelSetKey: chosen.key, repaint: chosen.repaint, date: .now, measurement: nil,
                reference: nil, failures: failures
            )
            try? encoder.encode(record).write(to: layout.deviceCheckURL)
        } else if state == .interrupted {
            let start = PageTranslationCheckStart(
                install: .current, modelSetKey: chosen.key, repaint: chosen.repaint, date: .now
            )
            try? encoder.encode(start).write(to: layout.deviceCheckStartURL)
        }
    }
}
#endif
