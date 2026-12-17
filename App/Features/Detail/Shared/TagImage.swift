import Kingfisher
import SwiftUI

/// A translation's picture beside its tag. An invisible symbol gives it its size, so it follows
/// the text's; it is decoded no larger than 48 pt.
struct TagImage: View {
    let url: URL

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Image(systemName: "photo")
            .hidden()
            .overlay {
                KFImage(url)
                    .setProcessor(DownsampleProcessor(
                        size: CGSize(width: 48, height: 48), scale: displayScale, mode: .fit
                    ))
                    .cacheOriginalImage()
                    .cacheMemoryOnly()
                    .cancelOnDisappear(true)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            }
            .accessibilityHidden(true)
    }
}
