import Kingfisher
import SwiftUI

/// One page preview cut out of a sprite sheet (the site packs up to 20 previews into one image).
///
/// Every thumbnail of a sheet loads the same URL: Kingfisher merges the concurrent downloads and
/// keeps the sheet on disk once, and each crop is cached in memory only, under its own processor
/// key (`SpriteCropProcessor`). The view fills the proposed width at the preview aspect and fits
/// the crop inside it.
struct SpriteThumbnail: View {
    /// The sheet, without any crop parameters.
    let sheetURL: URL
    /// The thumbnail's rectangle in sheet pixels, origin at the top left.
    let cropRect: CGRect
    var cornerRadius = Tokens.Radius.image

    var body: some View {
        Color.clear
            .aspectRatio(Tokens.Aspect.preview, contentMode: .fit)
            .overlay {
                KFImage.picture(
                    sheetURL, processor: SpriteCropProcessor(sheetURL: sheetURL, rect: cropRect),
                    aspectRatio: Tokens.Aspect.preview, cornerRadius: cornerRadius
                )
                .aspectRatio(contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            }
            .accessibilityHidden(true)
    }
}

/// A page's preview that is an image of its own rather than a tile of a sprite sheet. It fills
/// the proposed width at the preview aspect and covers that box.
struct StandalonePreview: View {
    let url: URL
    var cornerRadius = Tokens.Radius.image

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Color.clear
            .aspectRatio(Tokens.Aspect.preview, contentMode: .fit)
            .overlay {
                KFImage.picture(
                    url, processor: DownsampleProcessor.preview,
                    aspectRatio: Tokens.Aspect.preview, cornerRadius: cornerRadius
                )
                .aspectRatio(contentMode: .fill)
            }
            .clipShape(shape)
            .contentShape(shape)
            .accessibilityHidden(true)
    }
}
