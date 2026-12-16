import EhFeatures
import SwiftUI

extension View {
    /// What every design does around its grid of a gallery's pages: it loads the previews and
    /// opens the reader at the page tapped. The grid has a zoom namespace of its own, as the
    /// gallery page's strip, below it in the stack, marks its previews with the same ids.
    ///
    /// - Parameter keepsUnderComments: whether the comments the reader's closing page leads to
    ///   open over the grid rather than over the gallery page.
    func previewsScreen(
        _ model: PreviewsModel, detail: GalleryDetailModel, keepsUnderComments: Bool = false
    ) -> some View {
        modifier(PreviewsScreen(model: model, detail: detail, keepsUnderComments: keepsUnderComments))
    }
}

private struct PreviewsScreen: ViewModifier {
    let model: PreviewsModel
    let detail: GalleryDetailModel
    let keepsUnderComments: Bool

    @Namespace private var namespace
    @Environment(StackRouter.self) private var stack: StackRouter?
    @Environment(AppRouter.self) private var appRouter: AppRouter?

    func body(content: Content) -> some View {
        content
            .navigationTitle(L10n.Localizable.PreviewsView.Title.previews)
            .navigationBarTitleDisplayMode(.inline)
            .task { await model.load() }
            .readerCover(
                item: reading, detail: detail,
                source: { request in .preview(gid: request.gallery.gid, page: request.page ?? 1) },
                onExit: leaveReader
            )
            .sensoryFeedback(.impact(weight: .light), trigger: model.readerDestination) { _, destination in
                destination != nil
            }
            .environment(\.zoomNamespace, namespace)
    }

    private var reading: Binding<ReadingRequest?> {
        Binding(
            get: {
                guard case .reader(let page)? = model.readerDestination else { return nil }
                return ReadingRequest(gallery: model.gallery, page: page)
            },
            set: { if $0 == nil { model.readerDestination = nil } }
        )
    }

    /// Where the reader's closing page leads: back to the gallery page, or on from there.
    private func leaveReader(_ exit: ReaderExit) {
        switch exit {
        case .gallery:
            stack?.pop()
        case .comments:
            if !keepsUnderComments { stack?.pop() }
            detail.destination = .comments(scrollTo: nil)
        case .search(let keyword):
            stack?.push(.search(keyword: keyword))
        case .signIn:
            appRouter?.presentSignIn()
        }
    }
}

extension PreviewsModel {
    convenience init(_ detail: GalleryDetailModel) {
        self.init(
            gallery: detail.gallery, pageCount: detail.pageCount,
            config: detail.previewConfig, previewURLs: detail.previewURLs
        )
    }
}
