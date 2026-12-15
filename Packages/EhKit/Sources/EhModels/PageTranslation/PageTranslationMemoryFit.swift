import Foundation

/// Which translators leave no room in memory for the repaint model.
///
/// A language model keeps gigabytes on the GPU, and the repaint model wants some hundreds of
/// megabytes there too. A translator that was measured not to fit beside the repaint model
/// is offered with Repaint artwork off: while it is the translator, text on artwork gets the
/// fill, whatever repaint model is chosen, and that choice is kept for another translator.
///
/// It is a property of the choice, set from the measurements, and of the device: what did not
/// fit on the measured phone says nothing about a device with more memory, so there the
/// choices are left as they are.
public struct PageTranslationMemoryFit: Sendable, Equatable {
    /// The translators that did not fit beside the repaint model on the measured phone.
    public var translatorsWithoutRepaint: Set<TranslatorChoice>
    /// The memory of the phone that showed it, in bytes.
    public var measuredMemory: UInt64
    /// This device's memory, in bytes.
    public var deviceMemory: UInt64

    public init(translatorsWithoutRepaint: Set<TranslatorChoice>, measuredMemory: UInt64, deviceMemory: UInt64) {
        self.translatorsWithoutRepaint = translatorsWithoutRepaint
        self.measuredMemory = measuredMemory
        self.deviceMemory = deviceMemory
    }

    /// What was measured (`PageTranslationMeasurements`), for a device with this much memory.
    public static func measured(deviceMemory: UInt64) -> PageTranslationMemoryFit {
        PageTranslationMemoryFit(
            translatorsWithoutRepaint: PageTranslationMeasurements.translatorsWithoutRepaint,
            measuredMemory: PageTranslationMeasurements.phoneMemory, deviceMemory: deviceMemory
        )
    }

    /// A device counts as having more memory than the measured phone only when it has this
    /// much more: the same model reports a few megabytes more or less from one system
    /// version to the next, and the next size of device has gigabytes more.
    public static let sameSizeMargin: UInt64 = 512 << 20

    /// Whether the repaint model may be loaded while `translator` is the translator.
    public func allowsRepaint(with translator: TranslatorChoice) -> Bool {
        guard translatorsWithoutRepaint.contains(translator) else { return true }
        return deviceMemory > measuredMemory && deviceMemory - measuredMemory > Self.sameSizeMargin
    }
}
