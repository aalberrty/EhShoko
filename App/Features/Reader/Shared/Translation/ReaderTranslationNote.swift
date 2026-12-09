import EhCore
import EhFeatures
import SwiftUI

/// The note a press of the dimmed Translate shows, the same in every design: this device
/// cannot translate pages, and the first reason (`ReaderModel.translationNote`). Open Settings
/// shows Settings › Translation over the reader, where every reason has its figure and the
/// check can be run again.
struct ReaderTranslationNote: ViewModifier {
    @Bindable var model: ReaderModel

    func body(content: Content) -> some View {
        content.alert(
            L10n.Localizable.Reader.Translate.unavailable(PageTranslationDevice.name),
            isPresented: Binding(
                get: { model.translationNote != nil },
                set: { if !$0 { model.translationNote = nil } }
            ),
            presenting: model.translationNote
        ) { _ in
            Button(L10n.Localizable.Translation.Download.openSettings) {
                model.translationNote = nil
                model.destination = .translationSettings
            }
            Button(L10n.Localizable.Common.close, role: .cancel) {}
        } message: { refusal in
            Text(refusal.noteText)
        }
    }
}
