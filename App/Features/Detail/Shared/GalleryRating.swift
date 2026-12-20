import EhFeatures
import SwiftUI

extension View {
    /// The stars that follow a drag in half steps and send the rating on release, in a popover
    /// from the page's Rate.
    func galleryRatingPopover(_ model: GalleryDetailModel) -> some View {
        popover(
            isPresented: Binding(
                get: { model.showsRatingControl },
                set: { isShown in
                    if !isShown, model.showsRatingControl { model.toggleRatingControl() }
                }
            ),
            arrowEdge: .bottom
        ) {
            GalleryRatingPopover(model: model)
        }
    }
}

private struct GalleryRatingPopover: View {
    @Bindable var model: GalleryDetailModel

    @Environment(\.look) private var look

    var body: some View {
        RatingControl(rating: $model.userRating) { model.rate($0) }
            .font(.title)
            .foregroundStyle(look.rating)
            .padding(.horizontal, Tokens.Spacing.xLarge)
            .padding(.vertical, Tokens.Spacing.large)
            .sensoryFeedback(.impact(flexibility: .soft), trigger: model.ratingCommitCount)
            .presentationCompactAdaptation(.popover)
    }
}
