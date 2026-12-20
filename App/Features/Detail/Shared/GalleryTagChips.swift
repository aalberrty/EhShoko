import EhCore
import EhFeatures
import EhModels
import SwiftUI

// MARK: - Tag Chips & Native Pipeline TagImage

nonisolated struct GalleryTagChip: Identifiable, Equatable {
    let chip: DetailTagChip
    let namespace: TagNamespace?
    let text: String
    let imageURL: URL?

    var id: String { chip.id }
}

extension GalleryDetailModel {
    func chips(of row: DetailTagRow, limit: Int, settings: SettingsStore) -> [GalleryTagChip] {
        let showsImages = settings.showsImagesInTags
        return row.chips.prefix(limit).map { chip in
            let translation = settings.translatesTags ? translation(for: chip) : nil
            return GalleryTagChip(
                chip: chip, namespace: row.tag.namespace,
                text: chip.content.chipText(translation: translation, showsImages: showsImages),
                imageURL: showsImages ? translation?.valueImageURL : nil
            )
        }
    }
}

struct GalleryTagActions {
    let search: (String) -> Void
    let vote: (DetailTagChip, Int) -> Void
    let showDetail: (TagDetail) -> Void

    init(_ model: GalleryDetailModel, search: @escaping (String) -> Void) {
        self.search = search
        vote = { chip, vote in model.voteTag(chip, vote: vote) }
        showDetail = { detail in model.showTagDetail(detail) }
    }
}

struct GalleryTagButton: View {
    let tag: GalleryTagChip
    let fill: Color
    let look: Look
    let displayScale: CGFloat
    var dotSize: CGFloat = 7
    var hasDot = false
    let offersDetail: Bool
    let isLoggedIn: Bool
    let actions: GalleryTagActions

    var body: some View {
        Button {
            actions.search(tag.chip.searchKeyword)
        } label: {
            GalleryTagLabel(
                tag: tag, fill: fill, look: look, displayScale: displayScale, dotSize: dotSize, hasDot: hasDot
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            if offersDetail, let detail = tag.chip.detail {
                Button(L10n.Localizable.DetailView.ContextMenu.Button.detail, systemImage: "doc.richtext") {
                    actions.showDetail(detail)
                }
            }
            if isLoggedIn {
                ForEach(tag.chip.votes) { vote in
                    Button(vote.title, systemImage: vote.systemImage) { actions.vote(tag.chip, vote.id) }
                }
            }
        }
    }
}

private struct GalleryTagLabel: View {
    let tag: GalleryTagChip
    let fill: Color
    let look: Look
    let displayScale: CGFloat
    let dotSize: CGFloat
    let hasDot: Bool

    var body: some View {
        let content = tag.chip.content
        HStack(spacing: hasDot ? 6 : 4) {
            if hasDot {
                Circle()
                    .fill((tag.namespace ?? .other).markColor)
                    .frame(width: dotSize, height: dotSize)
            }
            if tag.chip.hasVote {
                Image(systemName: content.votedSymbol)
                    .imageScale(.small)
                    .foregroundStyle(.tint)
            }
            Text(tag.text)
                .foregroundStyle(content.textColor ?? (content.isWeak ? look.secondaryLabel : look.label))
            if let imageURL = tag.imageURL {
                TagImage(url: imageURL, displayScale: displayScale)
            }
        }
        .font(.footnote)
        .lineLimit(1)
        .padding(.leading, hasDot ? 9 : 11)
        .padding(.trailing, 11)
        .frame(minHeight: 28)
        .background(content.backgroundColor?.color ?? fill, in: .capsule)
        .contentShape(.capsule)
        .accessibilityElement(children: .combine)
    }
}

/// Tag translation picture backed by `PipelineImage` (zero Kingfisher).
struct TagImage: View {
    let url: URL
    let displayScale: CGFloat

    var body: some View {
        Image(systemName: "photo")
            .hidden()
            .overlay {
                PipelineImage(
                    url: url,
                    downsample: DownsampleProcessor(
                        size: CGSize(width: 48, height: 48), scale: displayScale, mode: .fit
                    ),
                    displayScale: displayScale,
                    showsPlaceholder: false
                )
            }
            .accessibilityHidden(true)
    }
}

struct TagVote: Identifiable {
    let id: Int
    let title: String
    let systemImage: String
}

extension DetailTagChip {
    var votes: [TagVote] {
        typealias Title = L10n.Localizable.DetailView.ContextMenu.Button
        guard !hasVote else {
            return [TagVote(id: withdrawVote, title: Title.withdrawVote, systemImage: content.votedSymbol)]
        }
        return [
            TagVote(id: 1, title: Title.voteUp, systemImage: "hand.thumbsup"),
            TagVote(id: -1, title: Title.voteDown, systemImage: "hand.thumbsdown"),
        ]
    }
}

extension GalleryTag.Content {
    fileprivate var votedSymbol: String {
        isVotedUp ? "hand.thumbsup.fill" : "hand.thumbsdown.fill"
    }
}

/// Isolates tag-tap sensory feedback into a zero-layout leaf so tapping a tag never invalidates
/// the enclosing tags section body.
@Observable
final class DetailTagSearchHaptic {
    var count = 0
    func fire() { count += 1 }
}

extension View {
    func detailTagSearchHaptic(_ haptic: DetailTagSearchHaptic) -> some View {
        background { DetailTagSearchHapticView(haptic: haptic) }
    }
}

private struct DetailTagSearchHapticView: View {
    let haptic: DetailTagSearchHaptic

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .sensoryFeedback(.impact(flexibility: .soft), trigger: haptic.count)
    }
}
