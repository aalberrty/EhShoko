import EhFeatures
import EhModels
import SwiftUI

/// Gallery infos (`ledger.md` section 4, child screens): the facts table continued, every
/// field v3 lists as a label over its value in two ruled columns (one at accessibility sizes).
/// A tap copies a value.
struct LedgerGalleryInfosView: View {
    @State private var model: GalleryInfosModel

    @Environment(\.look) private var look
    @Environment(\.dynamicTypeSize) private var typeSize

    init(gallery: Gallery, detail: GalleryDetail) {
        _model = State(initialValue: GalleryInfosModel(gallery: gallery, detail: detail))
    }

    var body: some View {
        ScrollView {
            LedgerRuledTable(
                items: model.rows(fileSize: LedgerGalleryFacts.size(of: model.detail)),
                columns: typeSize.isAccessibilitySize ? 1 : 2
            ) { row in
                Button {
                    if let value = row.value { model.copy(value) }
                } label: {
                    LedgerLabelledCell(label: row.title) {
                        Text(row.value ?? L10n.Localizable.GalleryInfosView.Value.none)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(row.value == nil ? look.tertiaryLabel : look.label)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(row.value == nil)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .background { look.background.ignoresSafeArea() }
        .galleryInfosScreen(model)
    }
}
