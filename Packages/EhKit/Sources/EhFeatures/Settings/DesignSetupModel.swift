import Dependencies
import EhCore
import EhModels
import Observation

/// Setup wizard editing a draft `DesignChoices` and writing it once on `apply()`.
@Observable
public final class DesignSetupModel {
    nonisolated public enum Step: Hashable, Sendable {
        case start
        case part(DesignPart)
        case summary
    }

    nonisolated public enum DraftState: Equatable, Sendable {
        case preset(DesignStyle)
        case presetWithLook(DesignStyle, look: DesignStyle)
        case custom(changed: [DesignPart], from: DesignStyle)
    }

    public static let parts: [DesignPart] = [.look] + DesignPart.allCases.filter { $0 != .look }
    public static var stepCount: Int { parts.count + 1 }

    public var draft: DesignChoices { edited ?? startingChoices }
    public private(set) var step: Step = .start
    public private(set) var startingPoint: DesignStyle?
    public private(set) var returnsToSummary = false

    private var edited: DesignChoices?
    @ObservationIgnored @Dependency(\.settings) private var settings

    public init(startingPoint: DesignStyle? = nil) {
        self.startingPoint = startingPoint
    }

    public var current: DesignChoices { settings.designChoices }
    public var hasChanges: Bool { draft != current }

    public var stepNumber: Int? {
        switch step {
        case .start: 1
        case .part(let part): (Self.parts.firstIndex(of: part) ?? 0) + 2
        case .summary: nil
        }
    }

    public var replacesLaterChoices: Bool { draft != startingChoices }

    public func differsFromCurrent(_ part: DesignPart) -> Bool {
        draft[part] != current[part]
    }

    public func selectStartingPoint(_ preset: DesignStyle?) {
        startingPoint = preset
        edited = nil
    }

    public func select(_ option: DesignOption, for part: DesignPart) {
        var choices = draft
        choices[part] = option
        edited = choices
    }

    public func next() {
        switch step {
        case .start:
            if returnsToSummary {
                showSummary()
            } else if let first = Self.parts.first {
                step = .part(first)
            } else {
                showSummary()
            }
        case .part(let part):
            if !returnsToSummary, let following = Self.part(after: part) {
                step = .part(following)
            } else {
                showSummary()
            }
        case .summary:
            break
        }
    }

    public func skip() {
        next()
    }

    public func back() {
        switch step {
        case .start:
            break
        case .part(let part):
            step = Self.part(before: part).map(Step.part) ?? .start
        case .summary:
            step = Self.parts.last.map(Step.part) ?? .start
        }
    }

    public func jump(to part: DesignPart) {
        guard step == .summary, Self.parts.contains(part) else { return }
        step = .part(part)
        returnsToSummary = true
    }

    @discardableResult
    public func apply() -> Bool {
        guard hasChanges else { return false }
        settings.designChoices = draft
        return true
    }

    private var startingChoices: DesignChoices {
        startingPoint.map(DesignChoices.init(preset:)) ?? current
    }

    private func showSummary() {
        step = .summary
        returnsToSummary = false
    }

    private static func part(after part: DesignPart) -> DesignPart? {
        guard let index = parts.firstIndex(of: part), index + 1 < parts.count else { return nil }
        return parts[index + 1]
    }

    private static func part(before part: DesignPart) -> DesignPart? {
        guard let index = parts.firstIndex(of: part), index > 0 else { return nil }
        return parts[index - 1]
    }

    public nonisolated static func state(of choices: DesignChoices) -> DraftState {
        if let preset = choices.preset { return .preset(preset) }
        let nearest = choices.nearestPreset
        let changed = choices.differences(from: nearest)
        if changed == [.look] {
            return .presetWithLook(nearest, look: choices.look)
        }
        return .custom(changed: changed, from: nearest)
    }
}
