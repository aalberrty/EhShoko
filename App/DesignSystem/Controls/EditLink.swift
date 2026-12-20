import SwiftUI

/// "Edit" beside a group that has its own editor.
///
/// It is the system's Edit button, whose word the system translates; the app has no string of
/// its own for it. The button never shows an editing state: switching to editing is taken as
/// the tap.
struct EditLink: View {
    let action: () -> Void

    var body: some View {
        EditButton()
            .environment(\.editMode, Binding(get: { .inactive }, set: { if $0.isEditing { action() } }))
    }
}
