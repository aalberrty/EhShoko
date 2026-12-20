import SwiftUI

/// A gallery cover, decoded once at the site's size and drawn at whatever size a part shows it.
///
/// The bitmap in the cache is the same for every box (`DownsampleProcessor.cover`), so opening a
/// gallery from any list finds its cover decoded, which the zoom transition needs. A cover
/// already in memory is drawn in the view's first frame; any other is asked for through
/// `CoverLoads`, and the load is cancelled when the view disappears.
///
/// While the image is on its way the box shows `placeholder`, a flat fill, and nothing spins. A
/// cover that could not be loaded shows a photo symbol on the look's surface. Decorative to
/// VoiceOver: label the containing cell.
struct CoverImage: View {
    let url: URL?
    /// `nil` covers whatever box the view is given, such as an overlay on a cell's own tile.
    let size: CGSize?
    var cornerRadius = Tokens.Radius.image
    /// The look's `fill2` unless the part passes another, or `.clear` to let its own tile show.
    var placeholder: Color?
    /// Shown under the failure's symbol when the part gives one.
    var failureCaption: String?

    @Environment(\.look) private var look

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Color.clear
            .frame(width: size?.width, height: size?.height)
            .overlay {
                CoverBitmap(
                    url: url, placeholder: placeholder ?? look.fill2, failureCaption: failureCaption, look: look
                )
            }
            .clipShape(shape)
            .contentShape(shape)
            .accessibilityHidden(true)
    }
}

/// The image of one cover, its placeholder and its failure. Holds the bitmap that arrived for
/// its URL; a bitmap already in memory is not held but looked up, so it is drawn at once.
/// Whatever the body drew decides whether a load starts (`Request`).
private struct CoverBitmap: View {
    let url: URL?
    let placeholder: Color
    let failureCaption: String?
    let look: Look

    @State private var arrived: Arrived?
    @State private var failedURL: URL?
    /// The arrived bitmap has faded in.
    @State private var isShown = false

    private struct Arrived {
        let url: URL
        let image: UIImage
    }

    var body: some View {
        let held = arrived.flatMap { $0.url == url ? $0.image : nil }
        let image = held ?? CoverLoads.memoryImage(for: url)
        // A bitmap found in memory is there from the first frame; one that arrived fades in.
        let isVisible = image != nil && (held == nil || isShown)
        let request = Request(url: url, isDrawn: image != nil)
        ZStack {
            placeholder
                .opacity(isVisible ? 0 : 1)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .opacity(isVisible ? 1 : 0)
            } else if url == nil || failedURL == url {
                CoverFailure(caption: failureCaption, look: look)
            }
        }
        .task(id: request) { await load(request) }
    }

    /// What the load is for: the URL, and whether the body that asked drew a bitmap for it.
    ///
    /// A cover can reach memory between the body that found none and its task (a list's
    /// prefetcher stores the covers it fetches there), and nothing would run the body again. So
    /// the task does not look into memory itself; it loads whenever the body drew nothing, and a
    /// cover already in memory comes back from there at once.
    private struct Request: Equatable {
        let url: URL?
        let isDrawn: Bool
    }

    private func load(_ request: Request) async {
        guard let url = request.url, !request.isDrawn else { return }
        isShown = false
        switch await CoverLoads.shared.load(url) {
        case .image(let image):
            arrived = Arrived(url: url, image: image)
            withAnimation(.easeOut(duration: Tokens.Duration.imageFade)) { isShown = true }
        case .failed:
            failedURL = url
        case .cancelled:
            break
        }
    }
}

private struct CoverFailure: View {
    let caption: String?
    let look: Look

    var body: some View {
        look.surface
            .overlay {
                if let caption {
                    VStack(spacing: 4) {
                        Image(systemName: "photo")
                            .font(.body)
                        Text(caption)
                            .font(.caption2)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                    }
                    .padding(4)
                } else {
                    Image(systemName: "photo")
                        .font(.title3)
                }
            }
            .foregroundStyle(look.tertiaryLabel)
    }
}
