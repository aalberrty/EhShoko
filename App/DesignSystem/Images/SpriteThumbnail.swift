import Kingfisher
import SwiftUI

/// One page preview cut out of a sprite sheet (the site packs up to 20 previews into one image).
///
/// Every thumbnail of a sheet loads the same URL: Kingfisher merges the concurrent downloads and
/// keeps the sheet on disk once; the sheet is decoded once and each crop is cached in memory
/// only, under its own processor key (see ``SpriteCropProcessor``). The view fills the proposed width at `aspectRatio` and fits the crop
/// inside it with rounded corners, as legacy previews did. For previews that are standalone
/// images, use ``RemoteImage`` instead.
struct SpriteThumbnail: View {
    private let sheetURL: URL?
    private let cropRect: CGRect
    private let aspectRatio: CGFloat
    private let cornerRadius: CGFloat

    /// - Parameters:
    ///   - sheetURL: The sprite sheet, without any crop parameters.
    ///   - cropRect: The thumbnail's rectangle in sheet pixels, origin at the top left.
    init(
        sheetURL: URL?, cropRect: CGRect,
        aspectRatio: CGFloat = Tokens.Aspect.preview, cornerRadius: CGFloat = Tokens.Radius.image
    ) {
        self.sheetURL = sheetURL
        self.cropRect = cropRect
        self.aspectRatio = aspectRatio
        self.cornerRadius = cornerRadius
    }

    var body: some View {
        Color.clear
            .aspectRatio(aspectRatio, contentMode: .fit)
            .overlay {
                KFImage(sheetURL)
                    .setProcessor(SpriteCropProcessor(sheetURL: sheetURL, rect: cropRect))
                    .cacheOriginalImage()
                    // The sheet is on disk; a crop is cut from it again in no time and would
                    // otherwise be re-encoded and written as a file of its own.
                    .cacheMemoryOnly()
                    .cancelOnDisappear(true)
                    .fade(duration: Tokens.Duration.imageFade)
                    .placeholder { [sheetURL, aspectRatio, cornerRadius] in
                        ImagePlaceholder(
                            aspectRatio: aspectRatio, cornerRadius: cornerRadius,
                            style: sheetURL == nil ? .plain : .activity
                        )
                    }
                    .onFailureView { [aspectRatio, cornerRadius] in
                        ImagePlaceholder(aspectRatio: aspectRatio, cornerRadius: cornerRadius, style: .failure)
                    }
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            }
            .accessibilityHidden(true)
    }
}
