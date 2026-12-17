import EhFeatures
import EhModels
import SwiftUI

/// The archive options as a ruled table on the sheet's own glass, the account's funds under
/// them and the download command at the bottom edge.
struct LedgerArchivesSheet: View {
    let gallery: Gallery
    let archiveURL: URL

    @Environment(\.look) private var look

    var body: some View {
        ArchivesSheet(gallery: gallery, archiveURL: archiveURL, hasCloseButton: true) { model in
            table(model)
        } failure: {
            SheetFailure(error: $0, retry: $1)
        }
    }

    private func table(_ model: ArchivesModel) -> some View {
        List {
            Section {
                ForEach(model.archives) { archive in
                    Button { model.select(archive) } label: {
                        row(archive, isSelected: archive.resolution == model.selection)
                    }
                    .disabled(!archive.isValid)
                }
            } footer: {
                ArchiveFunds()
                    .font(.subheadline.weight(.semibold))
                    .padding(.top, 8)
            }
            .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .bottom) {
            Button(action: model.sendDownloadCommand) {
                Text(L10n.Localizable.ArchivesView.Button.downloadToHathClient)
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            // A fill on the sheet's glass, not glass on glass.
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .disabled(model.selection == nil)
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
    }

    private func row(_ archive: GalleryArchive.HathArchive, isSelected: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(look.tertiaryLabel))
            Text(archive.resolution.localizedName)
                .font(.body.weight(.semibold))
                .foregroundStyle(archive.isValid ? look.label : look.tertiaryLabel)
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(archive.fileSize)
                    .font(.subheadline)
                    .foregroundStyle(look.label)
                Text(archive.price)
                    .font(.caption)
                    .foregroundStyle(look.secondaryLabel)
            }
            .monospacedDigit()
            .lineLimit(1)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
