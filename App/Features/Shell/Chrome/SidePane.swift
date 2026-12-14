import EhFeatures
import EhModels
import SwiftUI

/// The trailing side pane of the browse stacks (`Design/designs/README.md` section 5.8,
/// rule 3; `spikes/S5.md` sections 1, 2 and 6): an `inspector` holding the gallery a stack's
/// router opened beside its list, with a stack and a bottom chrome host of its own.
///
/// It goes around the container of the stacks it serves, never on a stack inside it, and
/// holds the gallery of one of them (`router`):
/// - under `command`, around the list column's `BottomChrome`, or around Ledger's whole split
///   view: the command bar then stays centred in the list area and the pane is a full-height
///   column;
/// - under `tabs`, around the tab view, holding the selected tab's gallery. Inside a tab the
///   system builds again whatever the stack's root screen presents when the width class
///   changes (a reader opened from a list, when a large phone comes upright), and closes the
///   pane when the tab bar becomes the sidebar (an iPad turned to landscape).
///
/// The stacks inside learn from it where their galleries open (`UnderSidePane`). The inspector
/// is a modifier of its own (`SidePaneInspector`), which a measurement does not update.
struct SidePane: ViewModifier {
    /// The stack whose gallery the pane holds.
    let router: StackRouter
    let design: DesignStyle
    let placement: GalleryPlacement

    /// Where the container lies across the window, measured on the view that carries the
    /// inspector: it does not change when the pane opens.
    @State private var container: ClosedRange<CGFloat>?
    /// Where the stack holding the pane lies, which that stack tells, and where the open pane is.
    @State private var spans = SidePaneSpans()
    /// Where the content ends, in the window: the pane lies over the content when the system has
    /// not made room for it (iOS 18 in portrait).
    @State private var contentEnd: CGFloat = 0
    /// The stacks' width with the pane closed, from measurements of one layout
    /// (`SidePaneRoom`). Zero until the first, so a container that has just been built never
    /// presents a pane during its first layout, which UIKit asserts on.
    @State private var room = SidePaneRoom()
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.chrome) private var chrome

    private var width: CGFloat { room.width }

    private var hasRoom: Bool {
        sizeClass == .regular && width >= GalleryPlacement.minimumContainerWidth
    }

    private var opensInPane: Bool { placement == .sidePane && hasRoom }

    private var paneWidth: CGFloat { design.sidePaneWidth(in: width) }

    /// The inspector's column width. A closed pane's does not follow the room, so a window that
    /// changes its width class does not update the inspector (`SidePaneInspector`).
    private var columnWidth: CGFloat { isOpen ? paneWidth : design.sidePaneWidth(in: 0) }

    /// The open pane lies over the content: the system dims the content, and its first tap only
    /// closes the pane.
    ///
    /// Only a pane wholly inside the content's span counts: one that slides in beside the
    /// content passes through positions where it overlaps the content's old edge.
    private var coversContent: Bool {
        guard isOpen, let pane = spans.pane else { return false }
        return pane.lowerBound < contentEnd - 1 && pane.upperBound <= contentEnd + 1
    }

    private var state: SidePaneState {
        SidePaneState(
            holder: ObjectIdentifier(router),
            opensInPane: opensInPane,
            width: isOpen ? paneWidth : 0,
            coversContent: coversContent
        )
    }

    func body(content: Content) -> some View {
        content
            .environment(\.sidePane, state)
            .environment(\.sidePaneSpans, spans)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxX } action: { contentEnd = $0 }
            // Forgotten when the pane closes, not when its view goes: on iOS 18 the pane's view is
            // laid out before it opens, and one view can go after another has measured.
            .onChange(of: isOpen) { _, isOpen in
                if !isOpen { spans.pane = nil }
            }
            .modifier(SidePaneInspector(
                router: router, isOpen: isOpen, width: columnWidth,
                chrome: chrome.presented(isSidePane: true), spans: spans
            ))
            .onGeometryChange(for: ClosedRange<CGFloat>.self) { geometry in
                let frame = geometry.frame(in: .global)
                return frame.minX...max(frame.minX, frame.maxX)
            } action: { container = $0 }
            .onChange(of: measures, initial: true) { _, measures in
                guard let container = measures.container, let stack = measures.stack else { return }
                room.measured(container: container, stack: stack, column: measures.column)
            }
            .onChange(of: PaneState(
                holder: ObjectIdentifier(router), hasGallery: router.sideGallery != nil,
                allows: opensInPane, isMeasured: width > 0
            )) { _, state in
                // A pane that lost its place (a Split View drag, a window resize, a compact
                // width, a gallery design that pushes) moves onto the stack with its screens.
                if state.isMeasured, state.hasGallery, !state.allows {
                    router.moveSidePaneOntoStack()
                }
            }
    }

    private var measures: Measures {
        Measures(container: container, stack: spans.stack, column: isOpen ? paneWidth : 0)
    }

    private var isOpen: Bool { router.sideGallery != nil && opensInPane }

    nonisolated private struct Measures: Equatable {
        let container: ClosedRange<CGFloat>?
        let stack: ClosedRange<CGFloat>?
        let column: CGFloat
    }

    nonisolated private struct PaneState: Equatable {
        /// Under `tabs` the stack changes with the selected tab, and its pane is judged anew.
        let holder: ObjectIdentifier
        let hasGallery: Bool
        let allows: Bool
        let isMeasured: Bool
    }
}

/// What the side pane around a stack tells the stack (`UnderSidePane`).
nonisolated struct SidePaneState: Equatable {
    /// The stack whose gallery the pane holds: under `tabs`, the selected tab's.
    var holder: ObjectIdentifier?
    /// Galleries opened from the stacks go into the pane: the container has room, and the
    /// gallery design asks for it.
    var opensInPane = false
    /// The pane's width while it is open, zero while it is closed.
    var width: CGFloat = 0
    /// The open pane lies over its content instead of beside it.
    var coversContent = false
}

/// The inspector of a side pane. Its inputs stay the same while the container is measured and
/// turned with the pane closed, so it is not updated then: on iOS 18 an inspector updated while
/// a window takes a regular width builds again what its content presents (the reader over a
/// list, when a large phone turns on its side).
private struct SidePaneInspector: ViewModifier {
    let router: StackRouter
    let isOpen: Bool
    let width: CGFloat
    let chrome: ChromeContext
    let spans: SidePaneSpans

    func body(content: Content) -> some View {
        content.inspector(isPresented: isPresented) {
            SidePaneStack(router: router)
                // Under `tabs` the pane holds the selected tab's gallery: each stack's is a pane
                // of its own, which another tab's never takes over.
                .id(ObjectIdentifier(router))
                .environment(\.chrome, chrome)
                .onGeometryChange(for: ClosedRange<CGFloat>.self) { geometry in
                    let frame = geometry.frame(in: .global)
                    return frame.minX...max(frame.minX, frame.maxX)
                } action: { spans.pane = $0 }
                // Last, on the pane's root. One modifier with a computed value: switching between
                // width modifiers recreates the pane's page.
                .inspectorColumnWidth(width)
        }
    }

    private var isPresented: Binding<Bool> {
        Binding(
            get: { isOpen },
            // SwiftUI writes `true` once at launch; only `false` (the system's own dismissal)
            // means anything.
            set: { if !$0 { router.closeSidePane() } }
        )
    }
}

/// Where the stack that holds a side pane lies across the window, as that stack tells it, and
/// where the open pane lies. Under `tabs` the stack starts past the tab view's sidebar, which is
/// in the pane's container but leaves the stacks less room; under `command` it is the content
/// beside the pane.
@Observable
final class SidePaneSpans {
    var stack: ClosedRange<CGFloat>?
    var pane: ClosedRange<CGFloat>?
}

/// Around a stack's bottom chrome host, inside the side pane that serves it: where the stack's
/// galleries open, and what the pane tells its screens. Only the stack that holds the pane
/// sees it open.
struct UnderSidePane: ViewModifier {
    let router: StackRouter

    @Environment(\.sidePane) private var pane
    @Environment(\.sidePaneSpans) private var spans

    func body(content: Content) -> some View {
        let pane = pane ?? SidePaneState()
        let holdsPane = pane.holder == ObjectIdentifier(router)
        content
            .environment(\.openGallery, GalleryOpener(router: router, inSidePane: pane.opensInPane))
            .environment(\.sidePaneWidth, holdsPane ? pane.width : 0)
            .environment(\.isUnderSidePane, holdsPane && pane.coversContent)
            .onGeometryChange(for: ClosedRange<CGFloat>.self) { geometry in
                let frame = geometry.frame(in: .global)
                return frame.minX...max(frame.minX, frame.maxX)
            } action: { span in
                if holdsPane { spans?.stack = span }
            }
    }
}

/// The pane's content: the gallery page on the pane's own stack, with its own chrome host
/// for the page's dock and its child screens'.
private struct SidePaneStack: View {
    let router: StackRouter

    var body: some View {
        if let gallery = router.sideGallery {
            let side = router.side
            BottomChrome(router: side) {
                RoutedStack(router: side) {
                    GalleryPage(gallery: gallery, intent: router.sideIntent)
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                SheetCloseButton { router.closeSidePane() }
                            }
                        }
                        // Another gallery in the pane is another page, with its own model.
                        .id(gallery.gid)
                }
            }
            .pushesGalleries(on: side)
        }
    }
}

extension EnvironmentValues {
    /// The side pane around this content, set by the pane on the stacks it serves; `nil` where
    /// none goes around it.
    @Entry var sidePane: SidePaneState? = nil
    @Entry var sidePaneSpans: SidePaneSpans? = nil

    /// How wide the side pane around this content is while it is open, zero while it is
    /// closed. It changes in the update that opens the pane, before the pane has taken its
    /// room: Ledger's split view hides its Index then if the room left is too small.
    @Entry var sidePaneWidth: CGFloat = 0

    /// The open side pane lies over this content instead of beside it, and the system dims the
    /// content: its bottom chrome fades as it does under anything drawn over the stack.
    @Entry var isUnderSidePane = false
}

extension View {
    /// Calls `action` with the side pane's width when it opens or closes (zero).
    func onSidePaneWidthChange(_ action: @escaping (CGFloat) -> Void) -> some View {
        modifier(SidePaneWidthChange(action: action))
    }
}

private struct SidePaneWidthChange: ViewModifier {
    let action: (CGFloat) -> Void
    @Environment(\.sidePaneWidth) private var width

    func body(content: Content) -> some View {
        content.onChange(of: width) { _, new in action(new) }
    }
}
