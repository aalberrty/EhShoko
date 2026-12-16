import EhCore
import EhFeatures
import EhModels
import SwiftUI

/// One tag as its chip shows it: translated when the user wants that, with the translation's
/// picture.
nonisolated struct GalleryTagChip: Identifiable, Equatable {
    let chip: DetailTagChip
    let namespace: TagNamespace?
    let text: String
    let imageURL: URL?

    var id: String { chip.id }
}

extension GalleryDetailModel {
    /// The first `limit` tags of `row`. A page looks their texts up here and hands them to its
    /// chips, so these are drawn again only when one of the texts changes.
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

/// What a chip's tap and its menu do.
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

/// A tag in a capsule 28 high. A tap searches it; a long press offers the tag's details, while
/// tags are translated, and, signed in, the votes.
struct GalleryTagButton: View {
    let tag: GalleryTagChip
    let fill: Color
    /// Wall marks a chip with its namespace's dot, where Shelf names the namespace beside it.
    var hasDot = false
    let offersDetail: Bool
    let isLoggedIn: Bool
    let actions: GalleryTagActions

    var body: some View {
        Button {
            actions.search(tag.chip.searchKeyword)
        } label: {
            GalleryTagLabel(tag: tag, fill: fill, hasDot: hasDot)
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
    let hasDot: Bool

    @Environment(\.look) private var look
    @ScaledMetric(relativeTo: .footnote) private var dot: CGFloat = 7

    var body: some View {
        let content = tag.chip.content
        HStack(spacing: hasDot ? 6 : 4) {
            if hasDot {
                Circle()
                    .fill((tag.namespace ?? .other).markColor)
                    .frame(width: dot, height: dot)
            }
            if tag.chip.hasVote {
                Image(systemName: content.votedSymbol)
                    .imageScale(.small)
                    .foregroundStyle(.tint)
            }
            Text(tag.text)
                .foregroundStyle(content.textColor ?? (content.isWeak ? look.secondaryLabel : look.label))
            if let imageURL = tag.imageURL {
                TagImage(url: imageURL)
            }
        }
        .font(.footnote)
        .lineLimit(1)
        .padding(.leading, hasDot ? 9 : 11)
        .padding(.trailing, 11)
        .frame(minHeight: 28)
        // A watched tag keeps the colour the site gives it.
        .background(content.backgroundColor?.color ?? fill, in: .capsule)
        .contentShape(.capsule)
        .accessibilityElement(children: .combine)
    }
}

/// A vote that can be cast on a tag. Its `id` is what the site is sent.
struct TagVote: Identifiable {
    let id: Int
    let title: String
    let systemImage: String
}

extension DetailTagChip {
    /// Withdraw the vote there is, or vote up or down.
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
