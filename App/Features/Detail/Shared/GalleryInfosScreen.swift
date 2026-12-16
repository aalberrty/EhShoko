import EhFeatures
import EhModels
import SwiftUI

/// Every field of a gallery as a grouped list; a tap on a value copies it.
struct GalleryInfosScreen: View {
    @State private var model: GalleryInfosModel

    @Environment(\.look) private var look

    init(gallery: Gallery, detail: GalleryDetail) {
        _model = State(initialValue: GalleryInfosModel(gallery: gallery, detail: detail))
    }

    var body: some View {
        List(model.rows(fileSize: model.detail.sizeCount.formatted() + " " + model.detail.sizeType)) { row in
            Button {
                if let value = row.value { model.copy(value) }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: Tokens.Spacing.medium) {
                    Text(row.title)
                        .foregroundStyle(look.label)
                    Spacer(minLength: Tokens.Spacing.small)
                    Text(row.value ?? L10n.Localizable.GalleryInfosView.Value.none)
                        .font(.subheadline)
                        .foregroundStyle(row.value == nil ? look.tertiaryLabel : look.secondaryLabel)
                        .lineLimit(3)
                        .multilineTextAlignment(.trailing)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(row.value == nil)
            .listRowBackground(look.raised)
            .listRowSeparatorTint(look.separator)
            .accessibilityHint(row.value == nil ? "" : L10n.Localizable.ReadingView.ContextMenu.Button.copy)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(look.surface)
        .galleryInfosScreen(model)
    }
}

extension View {
    /// The title of a gallery's infos, and the confirmation of a copied value.
    func galleryInfosScreen(_ model: GalleryInfosModel) -> some View {
        modifier(GalleryInfosFrame(model: model))
    }
}

private struct GalleryInfosFrame: ViewModifier {
    let model: GalleryInfosModel
    @State private var hud: HUDConfiguration?

    func body(content: Content) -> some View {
        content
            .navigationTitle(L10n.Localizable.GalleryInfosView.Title.galleryInfos)
            .navigationBarTitleDisplayMode(.inline)
            .hud($hud)
            .onChange(of: model.copyCount) { hud = .copiedToClipboard }
            .sensoryFeedback(.success, trigger: model.copyCount)
    }
}

struct GalleryInfoRow: Identifiable {
    let title: String
    let value: String?

    var id: String { title }

    fileprivate init(_ title: String, _ value: String?) {
        self.title = title
        self.value = value
    }
}

extension GalleryInfosModel {
    func rows(fileSize: String) -> [GalleryInfoRow] {
        typealias Title = L10n.Localizable.GalleryInfosView.Title
        typealias Value = L10n.Localizable.GalleryInfosView.Value
        return [
            GalleryInfoRow(Title.id, detail.gid),
            GalleryInfoRow(Title.token, gallery.token),
            GalleryInfoRow(Title.title, detail.title),
            GalleryInfoRow(Title.japaneseTitle, detail.jpnTitle),
            GalleryInfoRow(Title.galleryURL, gallery.galleryURL?.absoluteString),
            GalleryInfoRow(Title.coverURL, detail.coverURL?.absoluteString),
            GalleryInfoRow(Title.archiveURL, detail.archiveURL?.absoluteString),
            GalleryInfoRow(Title.torrentURL, torrentURL.absoluteString),
            GalleryInfoRow(Title.parentURL, detail.parentURL?.absoluteString),
            GalleryInfoRow(Title.category, detail.category.localizedName),
            GalleryInfoRow(Title.uploader, detail.uploader),
            GalleryInfoRow(Title.postedDate, detail.postedDate.shortDateAndTime),
            GalleryInfoRow(Title.visibility, detail.visibility.localizedName),
            GalleryInfoRow(Title.language, detail.language.localizedName),
            GalleryInfoRow(Title.pageCount, String(detail.pageCount)),
            GalleryInfoRow(Title.fileSize, fileSize),
            GalleryInfoRow(Title.favoritedTimes, String(detail.favoritedCount)),
            GalleryInfoRow(Title.favorited, detail.isFavorited ? Value.yes : Value.no),
            GalleryInfoRow(Title.ratingCount, String(detail.ratingCount)),
            GalleryInfoRow(Title.averageRating, detail.rating.formatted(.number.precision(.fractionLength(2)))),
            GalleryInfoRow(Title.myRating, detail.userRating == 0 ? nil : detail.userRating.formatted()),
            GalleryInfoRow(Title.torrentCount, String(detail.torrentCount)),
        ]
    }
}
