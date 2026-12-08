import Dependencies
import EhCore
import Kingfisher
import SwiftUI

/// The forum picture the web sign-in saved (`AccountPictureStore`), decoded at its display size.
///
/// It is drawn from the saved file only, never from the forum's address: the forum refuses
/// requests that are not from a browser, and asking would send one each time Settings opens.
/// `fallback` shows while the file loads and when it cannot be read.
struct AccountPicture<Fallback: View>: View {
    let fileName: String
    let size: CGFloat
    @ViewBuilder let fallback: () -> Fallback

    @Dependency(\.accountPictures) private var pictures
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        if let url = pictures.fileURL(named: fileName) {
            KFImage(source: .provider(LocalFileImageDataProvider(fileURL: url, cacheKey: fileName)))
                .setProcessor(DownsampleProcessor(pixelSize: CGSize(width: size * displayScale, height: size * displayScale)))
                .cacheMemoryOnly()
                .scaleFactor(displayScale)
                .placeholder { fallback() }
                .onFailureView { fallback() }
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: size, height: size)
                .clipShape(.circle)
        } else {
            fallback()
        }
    }
}
