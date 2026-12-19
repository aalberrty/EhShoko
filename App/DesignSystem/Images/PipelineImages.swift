import SwiftUI
import UIKit

// MARK: - PipelineImage

/// Generic native image view backed by `ImagePipeline`.
/// Draws memory-cached bitmaps synchronously on frame 0 with zero `Task` allocation, and only
/// mounts its `.task` loader on a cache miss (automatically cancelled on disappear).
struct PipelineImage<Key: Equatable>: View {
    let key: Key
    let cached: () -> UIImage?
    let load: @Sendable () async throws -> UIImage
    var contentMode: ContentMode = .fit
    var placeholderAspectRatio: CGFloat?
    var cornerRadius = Tokens.Radius.image
    var showsPlaceholder = true

    @State private var arrived: (key: Key, image: UIImage)?
    @State private var failedKey: Key?
    @State private var shownKey: Key?

    var body: some View {
        let held = arrived.flatMap { $0.key == key ? $0.image : nil }
        let image = held ?? cached()
        let isVisible = image != nil && (held == nil || shownKey == key)
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .opacity(isVisible ? 1 : 0)
            } else if failedKey == key {
                if showsPlaceholder {
                    ImagePlaceholder(aspectRatio: placeholderAspectRatio, cornerRadius: cornerRadius, style: .failure)
                }
            } else {
                if showsPlaceholder {
                    ImagePlaceholder(aspectRatio: placeholderAspectRatio, cornerRadius: cornerRadius, style: .activity)
                }
                ImageTaskLoader(id: key, load: load) { result in
                    switch result {
                    case .success(let loaded):
                        arrived = (key, loaded)
                        withAnimation(.easeOut(duration: Tokens.Duration.imageFade)) { shownKey = key }
                    case .failure:
                        failedKey = key
                    }
                }
            }
        }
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

// MARK: - CoverImage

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

private struct CoverBitmap: View, Equatable {
    let url: URL?
    let placeholder: Color
    let failureCaption: String?
    let look: Look

    @State private var arrived: (url: URL, image: UIImage)?
    @State private var failedURL: URL?
    @State private var shownURL: URL?

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.url == rhs.url && lhs.placeholder == rhs.placeholder
            && lhs.failureCaption == rhs.failureCaption && lhs.look == rhs.look
    }

    var body: some View {
        let held = arrived.flatMap { $0.url == url ? $0.image : nil }
        let image = held ?? CoverLoads.memoryImage(for: url)
        let isVisible = image != nil && (held == nil || shownURL == url)
        ZStack {
            placeholder.opacity(isVisible ? 0 : 1)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .opacity(isVisible ? 1 : 0)
            } else if url == nil || failedURL == url {
                CoverFailure(caption: failureCaption, look: look)
            } else if let url {
                CoverMissLoader(url: url) { outcome in
                    switch outcome {
                    case .image(let loaded):
                        arrived = (url, loaded)
                        withAnimation(.easeOut(duration: Tokens.Duration.imageFade)) { shownURL = url }
                    case .failed:
                        failedURL = url
                    case .cancelled:
                        break
                    }
                }
            }
        }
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
                    Image(systemName: "photo").font(.title3)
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
        PipelineImage(
            url: url, downsample: processor, displayScale: displayScale, contentMode: .fit,
            placeholderAspectRatio: height.map { width / $0 } ?? Tokens.Aspect.cover, cornerRadius: cornerRadius
        )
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

    @Environment(\.displayScale) private var displayScale

    private struct SpriteKey: Equatable {
        let url: URL
        let rect: CGRect
    }

    var body: some View {
        let url = sheetURL
        let rect = cropRect.integral
        let scale = displayScale
        Color.clear
            .aspectRatio(Tokens.Aspect.preview, contentMode: .fit)
            .overlay {
                PipelineImage(
                    key: SpriteKey(url: url, rect: rect),
                    cached: { ImagePipeline.shared.cachedSprite(sheetURL: url, rect: rect) },
                    load: {
                        try await ImagePipeline.shared.loadSprite(sheetURL: url, rect: rect, displayScale: scale)
                    },
                    contentMode: .fit, placeholderAspectRatio: Tokens.Aspect.preview, cornerRadius: cornerRadius
                )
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
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(.fill.tertiary)
            .aspectRatio(aspectRatio, contentMode: .fit)
            .overlay {
                switch style {
                case .activity: ProgressView()
                case .failure: Image(systemName: "photo").font(.title2).foregroundStyle(.tertiary)
                case .plain: EmptyView()
                }
            }
            .accessibilityHidden(true)
    }
}

extension View {
    /// Single-pass opacity shimmer without evaluating content twice; pauses under Reduce Motion.
    func shimmering() -> some View {
        modifier(ShimmerModifier())
    }
}

private struct ShimmerModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content.keyframeAnimator(initialValue: 1.0, repeating: true) { view, opacity in
                view.opacity(opacity)
            } keyframes: { _ in
                LinearKeyframe(0.42, duration: 0.7)
                LinearKeyframe(1.0, duration: 0.7)
            }
        }
    }
}
