import EhFeatures
import EhModels
import SwiftUI

/// A translated tag's description, images and links.
struct TagDetailSheet: View {
    let detail: TagDetail

    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Tokens.Spacing.xLarge) {
                    Text(detail.description)
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal)
                    VStack(alignment: .leading, spacing: Tokens.Spacing.small) {
                        header(L10n.Localizable.TagDetailView.Section.Title.images)
                        images
                    }
                    VStack(alignment: .leading, spacing: Tokens.Spacing.small) {
                        header(L10n.Localizable.TagDetailView.Section.Title.links)
                        links
                    }
                }
                .padding(.vertical)
            }
            .navigationTitle(detail.title.removingEmojiPresentation)
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }

    private func header(_ title: String) -> some View {
        Text(title)
            .font(.title3.bold())
            .padding(.horizontal)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var images: some View {
        if detail.imageURLs.isEmpty {
            EmptyStateView()
        } else {
            let width: CGFloat = sizeClass == .regular ? 200 : 110
            ScrollView(.horizontal) {
                LazyHStack(spacing: Tokens.Spacing.small) {
                    ForEach(detail.imageURLs, id: \.self) { url in
                        RemoteImage(url: url, width: width, height: width / Tokens.Aspect.preview)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, Tokens.Spacing.large, for: .scrollContent)
        }
    }

    /// Links open in the system browser.
    @ViewBuilder
    private var links: some View {
        if detail.links.isEmpty {
            EmptyStateView()
        } else {
            VStack(alignment: .leading, spacing: Tokens.Spacing.small) {
                ForEach(detail.links, id: \.self) { url in
                    Link(destination: url) {
                        Text(url.absoluteString)
                            .font(.callout.bold())
                            .multilineTextAlignment(.leading)
                    }
                    .tint(.secondary)
                }
            }
            .padding(.horizontal)
        }
    }
}
