#if DEBUG || HARNESS
import EhCore
import EhModels
import SwiftUI

/// The moving preview, `PresetStage`, playing in a sheet as the wizard's first step and the
/// offer hold it, for recording what it costs: `-Harness previews`, the block `stage` of
/// `Scripts/measure_session.sh`. It has its own settings store, so it never touches the app's.
struct PresetStageHarness: View {
    @State private var selection: DesignStyle?
    @State private var isPresented = false
    @State private var store = SettingsStore(
        defaults: UserDefaults(suiteName: "app.ehshoko.preview-harness") ?? .standard
    )

    var body: some View {
        Button { isPresented = true } label: { Text(verbatim: "Open the moving preview") }
            .sheet(isPresented: $isPresented) {
                PresetStage(selection: $selection)
                    .lookEnvironment(.shelf, accent: .systemBlue)
                    .environment(store)
            }
            // Not as the initial state: the iOS 18 simulator showed no sheet requested before
            // the root was in a window.
            .task { isPresented = true }
    }
}
#endif
