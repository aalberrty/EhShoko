import EhFeatures
import SwiftUI

/// Turns the typed text into "something is typed" after the tokens, for the screen to hold.
///
/// A view of its own reads `model.text`, so a keystroke re-evaluates this small body and
/// nothing else; the screen around it changes only when typing starts or stops.
struct SearchTypingProbe: View {
    let model: SearchSurfaceModel
    @Binding var isTyping: Bool

    var body: some View {
        let typing = !model.text.trimmingCharacters(in: .whitespaces).isEmpty
        Color.clear
            .onChange(of: typing, initial: true) { _, typing in
                if isTyping != typing { isTyping = typing }
            }
    }
}
