import EhFeatures
import SwiftUI

/// Auto-play's intervals in a menu, whose label is lit while it turns pages.
struct ReaderAutoPlayMenu<Label: View>: View {
    let model: ReaderModel
    let select: (ReaderAutoPlayPolicy) -> Void
    @ViewBuilder let label: (_ isOn: Bool) -> Label

    var body: some View {
        let policy = model.autoPlay
        let selection = Binding(get: { model.autoPlay }, set: { select($0) })
        Menu {
            // The section gives the menu its heading.
            Section(L10n.Localizable.Reader.autoplay) {
                Picker(L10n.Localizable.Reader.autoplay, selection: selection) {
                    ForEach(ReaderAutoPlayPolicy.allCases) { policy in
                        Text(policy.localizedName).tag(policy)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
        } label: {
            label(policy != .off)
        }
        .accessibilityValue(policy.intervalName)
    }
}
