import Kingfisher
import SwiftUI

extension KFImage {
    /// A picture of the site's: its file is kept on disk and only the bitmap in memory, a
    /// placeholder of its shape stands in until it fades in, and the load is cancelled when the
    /// view goes away.
    static func picture(
        _ url: URL, processor: some ImageProcessor, aspectRatio: CGFloat, cornerRadius: CGFloat
    ) -> KFImage {
        KFImage(url)
            .setProcessor(processor)
            .cacheOriginalImage()
            .cacheMemoryOnly()
            .cancelOnDisappear(true)
            .fade(duration: Tokens.Duration.imageFade)
            .placeholder {
                ImagePlaceholder(aspectRatio: aspectRatio, cornerRadius: cornerRadius, style: .activity)
            }
            .onFailureView {
                ImagePlaceholder(aspectRatio: aspectRatio, cornerRadius: cornerRadius, style: .failure)
            }
            .resizable()
    }
}

/// A picture in a comment or a tag's description, decoded at its display size. Decorative to
/// VoiceOver.
struct RemoteImage: View {
    let url: URL
    /// With a height, the box the picture fits into. Without one, the largest width it can be
    /// shown at: the view takes the width it is offered and the height follows the picture.
    let width: CGFloat
    var height: CGFloat?
    var cornerRadius = Tokens.Radius.image

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let size = CGSize(width: width, height: height ?? 0)
        KFImage.picture(
            url, processor: DownsampleProcessor(size: size, scale: displayScale, mode: .fit),
            aspectRatio: height.map { width / $0 } ?? Tokens.Aspect.cover, cornerRadius: cornerRadius
        )
        .aspectRatio(contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .frame(width: height == nil ? nil : width, height: height)
        .accessibilityHidden(true)
    }
}
