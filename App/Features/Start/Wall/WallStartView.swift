import EhFeatures
import EhModels
import SwiftUI

/// Wall's first screen: the current place's list, with Continue banner on Front Page when not in chrome.
struct WallStartView: View {
    @Environment(AppRouter.self) private var appRouter
    @Environment(ContinueModel.self) private var continueModel
    @Environment(\.chrome) private var chrome

    var body: some View {
        Group {
            switch chrome.bar == .command ? appRouter.rootPlace : .start {
            case .start:
                frontPage
                    .modifier(WallFrontPageTitle(isHidden: chrome.barHoldsPrimaryControl))
            case .list(.favorites):
                LibraryScreen()
            case .list(let kind):
                GalleryListScreen(context: .place(kind))
            }
        }
        .startAccountButton()
    }

    @ViewBuilder
    private var frontPage: some View {
        let context = ListContext.place(.frontpage, embedsInStart: chrome.barHoldsPrimaryControl)
        if !chrome.continueIsInChrome, let item = continueModel.first {
            GalleryListScreen(context: context) {
                WallContinueBanner(item: item)
            }
        } else {
            GalleryListScreen(context: context)
        }
    }
}

private struct WallFrontPageTitle: ViewModifier {
    let isHidden: Bool

    func body(content: Content) -> some View {
        if isHidden {
            content.hiddenBarTitle(GalleryListKind.frontpage.title)
        } else {
            content
        }
    }
}

private struct WallContinueBanner: View {
    let item: ContinueItem

    @State private var taps = 0
    @Environment(\.openContinueReader) private var openContinueReader

    var body: some View {
        Button {
            taps += 1
            openContinueReader(item, from: .card)
        } label: {
            WallContinueBannerContent(item: item)
        }
        .buttonStyle(.cardPress)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .accessibilityLabel(L10n.Localizable.Shell.Continue.reading)
        .accessibilityValue(item.spokenProgress)
        .padding(.horizontal, 6)
        .padding(.top, 6)
        .padding(.bottom, 8)
    }
}

private struct WallContinueBannerContent: View {
    let item: ContinueItem

    @Environment(\.look) private var look
    @Environment(\.lookTint) private var tint
    @Environment(\.onTint) private var onTint
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private static let height: CGFloat = 76
    private static let cornerRadius: CGFloat = 22
    private static let coverSize = CGSize(width: 42, height: 60)
    private static let playDiameter: CGFloat = 44

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
        HStack(spacing: 12) {
            ListCoverImage(url: item.gallery.coverURL, size: Self.coverSize, cornerRadius: 8, look: look)
                .readerSource(.continueCard(gid: item.gallery.gid))
            details
            Image(systemName: "play.fill")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(onTint)
                .frame(width: Self.playDiameter, height: Self.playDiameter)
                .background(tint, in: .circle)
        }
        .padding(.leading, 8)
        .padding(.trailing, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: Self.height, alignment: .leading)
        .background(look.surface, in: shape)
        .contentShape(shape)
    }

    private var details: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        return VStack(alignment: .leading, spacing: 0) {
            Text(L10n.Localizable.Shell.Continue.title)
                .font(.caption2.bold())
                .tracking(0.6)
                .textCase(.uppercase)
                .foregroundStyle(look.secondaryLabel)
                .lineLimit(1)
            Text(item.title.core)
                .font(.subheadline.weight(.semibold))
                .lookTitleDesign()
                .foregroundStyle(look.label)
                .lineLimit(isLarge ? 2 : 1)
                .padding(.top, 1)
                .padding(.bottom, 6)
            if isLarge {
                VStack(alignment: .leading, spacing: 4) {
                    ContinueProgressBar(fraction: item.fraction)
                    count
                }
            } else {
                HStack(spacing: 8) {
                    ContinueProgressBar(fraction: item.fraction)
                    count
                }
            }
        }
    }

    private var count: some View {
        Text(L10n.Localizable.Gallery.Continue.short(item.page, item.pageCount))
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(look.secondaryLabel)
            .lineLimit(1)
            .fixedSize()
    }
}
