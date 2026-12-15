import EhFeatures
import SwiftUI

/// Where a design keeps a translation control: Shelf's Translate button and state capsule,
/// Wall's leading circle, three-way pill and toast, Ledger's two buttons and its translation
/// group (`shelf.md`, `wall.md`, `ledger.md`, section 5).
///
/// While the model reports `.unavailable` (a gallery in another language) the slot puts
/// nothing in the hierarchy: the content is not even created, and takes no room. This is the
/// one place that decides whether translation shows. In every other case the content shows,
/// and a press of its Translate does what the case says (`ReaderModel.toggleTranslation()`):
///
/// | Availability | The content |
/// |---|---|
/// | `.needsModels` | The control; a press opens the download sheet |
/// | `.installing(progress)` | The control with the download's progress (`downloadFraction`, `installingText`); a press opens the sheet |
/// | `.ready` | The control; a press turns Translate on or off in this reader |
/// | `.notCapable(refusal)` | The control, dimmed; a press shows a note that says why this device cannot translate pages |
///
/// The pieces every design's content shares are in `Reader/Shared/Translation/`: the status
/// texts, the mark for pages translated before and what VoiceOver reads.
struct ReaderTranslationSlot<Content: View>: View {
    let availability: ReaderTranslationAvailability
    /// Whether the content dims its own label (`ReaderTranslationDimming`): a glass control in
    /// a glass container does, as an opacity from outside does not reach into the container.
    var dimsItself = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        switch availability {
        case .unavailable:
            EmptyView()
        case .needsModels, .installing, .ready:
            content()
        case .notCapable:
            // Still a button, so a press can say why; dimmed the same in every design.
            content().opacity(dimsItself ? 1 : ReaderTranslationDimming.opacity)
        }
    }
}

/// How a translation control is dimmed while this device cannot translate pages.
enum ReaderTranslationDimming {
    static let opacity = 0.4

    static func opacity(for availability: ReaderTranslationAvailability) -> Double {
        if case .notCapable = availability { opacity } else { 1 }
    }
}
