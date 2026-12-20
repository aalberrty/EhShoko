import SwiftUI
import UIKit

// MARK: - PipelineImage

/// Generic native image view backed by `ImagePipeline`.
/// Draws memory-cached bitmaps synchronously on frame 0 with zero `Task` allocation, and only
/// mounts its `.task` loader on a cache miss (automatically cancelled on disappear).
struct PipelineImage<Key: Equatable>: View, Equatable {
    private enum LoadState {
        case idle
        case loaded(Key, UIImage)
        case failed(Key)

        func image(for key: Key) -> UIImage? {
            if case .loaded(let loadedKey, let image) = self, loadedKey == key { return image }
            return nil
        }

        func isFailed(for key: Key) -> Bool {
            if case .failed(let failedKey) = self, failedKey == key { return true }
            return false
        }
    }

    let key: Key
    let cached: () -> UIImage?
    let load: @Sendable () async throws -> UIImage
    var contentMode: ContentMode = .fit
    var placeholderAspectRatio: CGFloat?
    var cornerRadius = Tokens.Radius.image
    var showsPlaceholder = true

    @State private var loadState: LoadState = .idle

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.key == rhs.key
            && lhs.contentMode == rhs.contentMode
            && lhs.placeholderAspectRatio == rhs.placeholderAspectRatio
            && lhs.cornerRadius == rhs.cornerRadius
            && lhs.showsPlaceholder == rhs.showsPlaceholder
    }

    var body: some View {
        let held = loadState.image(for: key)
        let isFailed = loadState.isFailed(for: key)
        let image = held ?? cached()
        ZStack {
            if image == nil, !isFailed, showsPlaceholder {
                ImagePlaceholder(aspectRatio: placeholderAspectRatio, cornerRadius: cornerRadius, style: .activity)
                    .transition(.identity)
            }
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .transition(.opacity)
            } else if isFailed {
                if showsPlaceholder {
                    ImagePlaceholder(aspectRatio: placeholderAspectRatio, cornerRadius: cornerRadius, style: .failure)
                }
            } else {
                ImageTaskLoader(id: key, load: load) { result in
                    switch result {
                    case .success(let loaded):
                        if UIAccessibility.isReduceMotionEnabled {
                            loadState = .loaded(key, loaded)
                        } else {
                            withAnimation(.easeOut(duration: Tokens.Duration.imageFade)) {
                                loadState = .loaded(key, loaded)
                            }
                        }
                    case .failure:
                        loadState = .failed(key)
                    }
                }
            }
        }
        .onChange(of: key) { if case .idle = loadState {} else { loadState = .idle } }
        .onDisappear { if case .failed = loadState { loadState = .idle } }
    }
}

struct DownsampleImageKey: Equatable {
    let url: URL
    let processor: DownsampleProcessor
}

extension PipelineImage where Key == DownsampleImageKey {
    init(
        url: URL, downsample: DownsampleProcessor, displayScale: CGFloat = 1,
        contentMode: ContentMode = .fit, placeholderAspectRatio: CGFloat? = nil,
        cornerRadius: CGFloat = Tokens.Radius.image, showsPlaceholder: Bool = true
    ) {
        self.init(
            key: DownsampleImageKey(url: url, processor: downsample),
            cached: { ImagePipeline.shared.cachedImage(for: url, downsample: downsample) },
            load: {
                try await ImagePipeline.shared.image(for: url, downsample: downsample, displayScale: displayScale)
            },
            contentMode: contentMode, placeholderAspectRatio: placeholderAspectRatio,
            cornerRadius: cornerRadius, showsPlaceholder: showsPlaceholder
        )
    }
}

private struct ImageTaskLoader<ID: Equatable>: View {
    let id: ID
    let load: @Sendable () async throws -> UIImage
    let onFinish: (Result<UIImage, any Error>) -> Void

    var body: some View {
        Color.clear.task(id: id) {
            do {
                let image = try await load()
                guard !Task.isCancelled else { return }
                onFinish(.success(image))
            } catch {
                guard !Task.isCancelled else { return }
                onFinish(.failure(error))
            }
        }
    }
}

// MARK: - ListCoverImage & CoverImage

/// Cover image for high-throughput scrolling list rows where `Look` is supplied explicitly,
/// avoiding an `@Environment(\.look)` subscription per cell. Frame-0 memory hits mount zero tasks.
struct ListCoverImage: View {
    let url: URL?
    let size: CGSize?
    var cornerRadius: CGFloat = Tokens.Radius.image
    var placeholder: Color?
    var failureCaption: String?
    let look: Look

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Color.clear
            .frame(width: size?.width, height: size?.height)
            .overlay {
                CoverBitmap(
                    url: url, placeholder: placeholder ?? look.fill2, failureCaption: failureCaption, look: look
                )
                .equatable()
            }
            .clipShape(shape)
            .contentShape(shape)
            .accessibilityHidden(true)
    }
}

/// A gallery cover decoded once at 250 px wide and shared across all list, header, and backdrop
/// surfaces via `CoverLoads`. Frame-0 memory hits mount zero async tasks.
struct CoverImage: View {
    let url: URL?
    let size: CGSize?
    var cornerRadius = Tokens.Radius.image
    var placeholder: Color?
    var failureCaption: String?

    @Environment(\.look) private var look

    var body: some View {
        ListCoverImage(
            url: url, size: size, cornerRadius: cornerRadius,
            placeholder: placeholder, failureCaption: failureCaption, look: look
        )
    }
}

private struct CoverBitmap: View, Equatable {
    private enum LoadState {
        case idle
        case loaded(URL, UIImage)
        case failed(URL)

        func image(for url: URL?) -> UIImage? {
            if case .loaded(let loadedURL, let image) = self, loadedURL == url { return image }
            return nil
        }

        func isFailed(for url: URL?) -> Bool {
            if case .failed(let failedURL) = self, failedURL == url { return true }
            return false
        }
    }

    let url: URL?
    let placeholder: Color
    let failureCaption: String?
    let look: Look

    @State private var loadState: LoadState = .idle

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.url == rhs.url && lhs.placeholder == rhs.placeholder
            && lhs.failureCaption == rhs.failureCaption && lhs.look == rhs.look
    }

    var body: some View {
        let held = loadState.image(for: url)
        let isFailed = loadState.isFailed(for: url)
        let image = held ?? CoverLoads.memoryImage(for: url)
        ZStack {
            if image == nil, url != nil, !isFailed {
                placeholder.transition(.identity)
            }
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .transition(.opacity)
            } else if url == nil || isFailed {
                CoverFailure(caption: failureCaption, look: look)
            } else if let url {
                CoverMissLoader(url: url) { outcome in
                    switch outcome {
                    case .image(let loaded):
                        // Read UIKit's flag on arrival so scrolling cells carry zero @Environment subscriptions.
                        if UIAccessibility.isReduceMotionEnabled {
                            loadState = .loaded(url, loaded)
                        } else {
                            withAnimation(.easeOut(duration: Tokens.Duration.imageFade)) {
                                loadState = .loaded(url, loaded)
                            }
                        }
                    case .failed:
                        loadState = .failed(url)
                    case .cancelled:
                        break
                    }
                }
            }
        }
        .onChange(of: url) { if case .idle = loadState {} else { loadState = .idle } }
        .onDisappear { if case .failed = loadState { loadState = .idle } }
    }
}

private struct CoverMissLoader: View {
    let url: URL
    let onOutcome: (CoverLoads.Outcome) -> Void

    var body: some View {
        Color.clear.task(id: url) {
            onOutcome(await CoverLoads.shared.load(url))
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
                        Image(systemName: "photo").font(.body)
                        Text(caption)
                            .font(.caption2)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                    }
                    .padding(4)
                } else {
                    Image(systemName: "photo.badge.exclamationmark").font(.title3)
                }
            }
            .foregroundStyle(look.tertiaryLabel)
    }
}

// MARK: - RemoteImage, SpriteThumbnail & StandalonePreview

/// A comment or tag-description image downsampled to its display box.
struct RemoteImage: View {
    let url: URL
    let width: CGFloat
    var height: CGFloat?
    var cornerRadius = Tokens.Radius.image

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let box = CGSize(width: width, height: height ?? 0)
        let processor = DownsampleProcessor(size: box, scale: displayScale, mode: .fit)
        let aspectRatio: CGFloat = if let height, height > 0, width > 0 { width / height } else { Tokens.Aspect.cover }
        PipelineImage(
            url: url, downsample: processor, displayScale: displayScale, contentMode: .fit,
            placeholderAspectRatio: aspectRatio, cornerRadius: cornerRadius
        )
        .equatable()
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .frame(width: height == nil ? nil : width, height: height)
        .accessibilityHidden(true)
    }
}

/// One page preview sliced out of a sprite sheet with synchronous frame-0 cache hits.
struct SpriteThumbnail: View {
    let sheetURL: URL
    let cropRect: CGRect
    var cornerRadius = Tokens.Radius.image

    private struct SpriteKey: Equatable {
        let url: URL
        let rect: CGRect
    }

    var body: some View {
        let url = sheetURL
        let rect = cropRect.integral
        Color.clear
            .aspectRatio(Tokens.Aspect.preview, contentMode: .fit)
            .overlay {
                PipelineImage(
                    key: SpriteKey(url: url, rect: rect),
                    cached: { ImagePipeline.shared.cachedSprite(sheetURL: url, rect: rect) },
                    load: { try await ImagePipeline.shared.loadSprite(sheetURL: url, rect: rect) },
                    contentMode: .fit, placeholderAspectRatio: Tokens.Aspect.preview, cornerRadius: cornerRadius
                )
                .equatable()
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            }
            .accessibilityHidden(true)
    }
}

/// A standalone (non-sprite) page preview image.
struct StandalonePreview: View {
    let url: URL
    var cornerRadius = Tokens.Radius.image

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Color.clear
            .aspectRatio(Tokens.Aspect.preview, contentMode: .fit)
            .overlay {
                PipelineImage(
                    url: url, downsample: .preview, contentMode: .fill,
                    placeholderAspectRatio: Tokens.Aspect.preview, cornerRadius: cornerRadius
                )
                .equatable()
            }
            .clipShape(shape)
            .contentShape(shape)
            .accessibilityHidden(true)
    }
}

// MARK: - ImagePlaceholder & Shimmer

struct ImagePlaceholder: View {
    enum Style {
        case activity
        case plain
        case failure
    }

    let aspectRatio: CGFloat?
    var cornerRadius = Tokens.Radius.image
    let style: Style

    var body: some View {
        let fill = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(.fill.tertiary)
            .aspectRatio(aspectRatio, contentMode: .fit)
        switch style {
        case .activity:
            fill.shimmering().accessibilityHidden(true)
        case .failure:
            fill
                .overlay {
                    Image(systemName: "photo.badge.exclamationmark")
                        .font(.title2)
                        .foregroundStyle(.tertiary)
                }
                .accessibilityHidden(true)
        case .plain:
            fill.accessibilityHidden(true)
        }
    }
}

extension View {
    /// Single-pass render-server opacity shimmer; pauses under Reduce Motion.
    func shimmering() -> some View {
        modifier(ShimmerModifier())
    }
}

private struct ShimmerModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dimmed = false

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            // CoreAnimation render-server pulse instead of 120 Hz SwiftUI keyframeAnimator ticks.
            content
                .opacity(dimmed ? 0.42 : 1)
                .animation(dimmed ? .easeInOut(duration: 0.7).repeatForever(autoreverses: true) : nil, value: dimmed)
                .onAppear { dimmed = true }
                .onDisappear {
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) { dimmed = false }
                }
        }
    }
}
