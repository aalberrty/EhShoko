import EhFeatures
import EhModels
import SwiftUI

enum ReaderSourceID: Hashable, Sendable {
    case dock(gid: String)
    case continueBar(gid: String)
    case continueCard(gid: String)
    case row(gid: String)
    case preview(gid: String, page: Int)
}

enum ReaderExit: Hashable, Sendable {
    case gallery
    case comments
    case search(keyword: String)
    case signIn
}

extension View {
    func readerSource(_ id: ReaderSourceID) -> some View {
        modifier(ReaderSourceMarker(id: id))
    }

    func readerCover(
        item: Binding<ReadingRequest?>,
        detail: GalleryDetailModel? = nil,
        source: @escaping (ReadingRequest) -> ReaderSourceID? = { _ in nil },
        onExit: @escaping (ReaderExit) -> Void = { _ in },
        onDismiss: (() -> Void)? = nil
    ) -> some View {
        modifier(ReaderCover(item: item, detail: detail, source: source, onExit: onExit, onDismiss: onDismiss))
    }

    func readerCover(
        destination: Binding<DetailDestination?>,
        of model: GalleryDetailModel,
        source: ReaderSourceID? = nil,
        onExit: @escaping (ReaderExit) -> Void = { _ in },
        onDismiss: (() -> Void)? = nil
    ) -> some View {
        let item = Binding<ReadingRequest?>(
            get: {
                guard case .reader(let page)? = destination.wrappedValue else { return nil }
                return ReadingRequest(gallery: model.gallery, page: page)
            },
            set: { if $0 == nil { destination.wrappedValue = nil } }
        )
        return readerCover(item: item, detail: model, source: { _ in source }, onExit: onExit, onDismiss: onDismiss)
    }
}

private struct ReaderSourceMarker: ViewModifier {
    let id: ReaderSourceID
    @Environment(\.zoomNamespace) private var namespace

    func body(content: Content) -> some View {
        if let namespace { content.matchedTransitionSource(id: id, in: namespace) } else { content }
    }
}

private struct ReaderCover: ViewModifier {
    @Binding var item: ReadingRequest?
    let detail: GalleryDetailModel?
    let source: (ReadingRequest) -> ReaderSourceID?
    let onExit: (ReaderExit) -> Void
    let onDismiss: (() -> Void)?

    @Environment(\.zoomNamespace) private var namespace
    @State private var pendingExit: ReaderExit?

    func body(content: Content) -> some View {
        content.fullScreenCover(item: $item, onDismiss: readerDidClose) { request in
            ReaderScreen(gallery: request.gallery, initialPage: request.page, detail: detail?.detail)
                .readerClosingContext(detail: detail) { exit in
                    pendingExit = exit
                    item = nil
                }
                .modifier(ReaderZoom(sourceID: source(request), namespace: namespace))
        }
    }

    private func readerDidClose() {
        if let exit = pendingExit {
            pendingExit = nil
            onExit(exit)
        }
        onDismiss?()
    }
}

private struct ReaderZoom: ViewModifier {
    let sourceID: ReaderSourceID?
    let namespace: Namespace.ID?

    func body(content: Content) -> some View {
        if let sourceID, let namespace {
            content
                .navigationTransition(.zoom(sourceID: sourceID, in: namespace))
                .interactiveDismissDisabled()
        } else {
            content
        }
    }
}
