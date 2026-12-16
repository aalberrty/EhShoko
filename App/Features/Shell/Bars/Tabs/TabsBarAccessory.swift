import EhFeatures
import EhModels
import SwiftUI

/// Continue in the tab bar's accessory (`shelf.md` section 1): the cover, the title and the
/// page of the gallery read last, and how far through it the reader is; one tap opens the
/// reader there.
///
/// It draws no background: the accessory's glass is the system's, and the capsule's on the
/// systems that have no accessory, so nothing in it is glass. It has two forms: the full one,
/// and the compact one for the bar's inline slot, where the accessory moves when the bar
/// minimises.
struct TabsBarAccessory: View {
    @Environment(ContinueModel.self) private var continueModel
    @Environment(AppRouter.self) private var appRouter

    var body: some View {
        if let item = continueModel.first {
            Button {
                appRouter.reading = ReadingRequest(gallery: item.gallery, page: item.page)
            } label: {
                TabAccessoryPlacementReader { isCompact in
                    TabsBarAccessoryLabel(item: item, isCompact: isCompact)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.Localizable.Shell.Continue.reading)
            .accessibilityValue(item.spokenProgress)
            // The slot's height is the system's and the text in it stops growing, so the
            // largest sizes read it the way they read a tab: held, in the large content viewer.
            .accessibilityShowsLargeContentViewer {
                Label(item.title.core, systemImage: "play.fill")
            }
        }
    }
}

/// The accessory's content at the slot's size: 48 pt high, 360 pt wide on a 402 pt phone and
/// 234 pt in the inline slot, as wide as the window on an iPad.
private struct TabsBarAccessoryLabel: View {
    let item: ContinueItem
    /// The inline slot: the cover, the title and the ring only.
    let isCompact: Bool

    @Environment(\.look) private var look

    /// The slot's height on every system. Never an unlimited height: in the capsule's bottom
    /// inset that would take the screen.
    private static var height: CGFloat { 48 }
    private static var coverSize: CGSize { CGSize(width: 25, height: 36) }

    var body: some View {
        HStack(spacing: 10) {
            CoverImage(url: item.gallery.coverURL, size: Self.coverSize, cornerRadius: 5)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title.core)
                    .font(.subheadline.weight(.semibold))
                    .lookTitleDesign()
                    .foregroundStyle(look.label)
                if !isCompact {
                    Text(L10n.Localizable.Shell.Continue.page(item.page, item.pageCount))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(look.secondaryLabel)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            TabsBarProgressRing(fraction: item.fraction)
        }
        // The ring is concentric with the capsule's end; the cover's corners stay inside the
        // curve of the other end.
        .padding(.leading, 9)
        .padding(.trailing, 7)
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
        // Two lines fit the slot up to this size.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .contentShape(.rect)
        // On the content, inside the accessory's glass: a marker around glass does nothing
        // (`spikes/S4.md`).
        .readerSource(.continueBar(gid: item.id))
    }
}
