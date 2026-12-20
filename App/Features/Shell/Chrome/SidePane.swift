import EhFeatures
import EhModels
import SwiftUI

/// Trailing side pane (`inspector`) hosting a gallery page beside its list on regular width.
///
/// Platform invariants:
/// - Under `tabs`, attaches around the outer `TabView` (never inside a tab) so width-class shifts
///   on rotation do not tear down presented covers or close the pane when the tab bar adapts.
/// - `SidePaneInspector` inputs stay strictly identical while closed so iOS 18 never updates the
///   inspector during rotation (updating an inspector on iOS 18 recreates covers over the list).
/// - All geometry measurements (`container`, `stack`, `pane`, `contentEnd`) live in a non-observable
///   `SidePaneTracker` and only mutate `@State` when `opensInPane`, `width`, `coversContent`, or
///   eviction actually changes (1 pass on phones instead of 4× on cold launch).
struct SidePane: ViewModifier {
    let router: StackRouter
    let design: DesignStyle
    let placement: GalleryPlacement

    @State private var tracker = SidePaneTracker()
    @State private var output = SidePaneOutput()
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.chrome) private var chrome

    func body(content: Content) -> some View {
        // Read `output` synchronously so SwiftUI registers a dependency on geometry changes.
        let _ = output
        let isRightToLeft = layoutDirection == .rightToLeft
        let live = computeOutput(isRightToLeft: isRightToLeft)
        let isOpen = router.sideGallery != nil && live.opensInPane
        // While closed, hold columnWidth constant so `SidePaneInspector` never updates on resize.
        let columnWidth = isOpen ? live.paneWidth : design.sidePaneWidth(in: 0)
        let state = SidePaneState(
            holder: ObjectIdentifier(router),
            opensInPane: live.opensInPane,
            width: isOpen ? live.paneWidth : 0,
            coversContent: live.coversContent
        )
        let _ = tracker.configure(column: isOpen ? live.paneWidth : 0, isRightToLeft: isRightToLeft) {
            let next = computeOutput(isRightToLeft: isRightToLeft)
            if next != live || next != output { output = next }
        }
        return content
            .environment(\.sidePane, state)
            .environment(\.sidePaneTracker, tracker)
            .onGeometryChange(for: ClosedRange<CGFloat>.self) { $0.horizontalSpan } action: {
                tracker.setContent($0)
            }
            .onChange(of: isOpen) { _, open in
                if !open { tracker.setPane(nil) }
            }
            .modifier(SidePaneInspector(
                router: router, isOpen: isOpen, width: columnWidth,
                chrome: chrome.presented(isSidePane: true), tracker: tracker
            ))
            .onGeometryChange(for: ClosedRange<CGFloat>.self) { $0.horizontalSpan } action: {
                tracker.setContainer($0)
            }
            .onChange(of: live.needsEviction, initial: true) { _, needsEviction in
                // Pane lost room or design switched to pushed: preserve the gallery on the stack.
                if needsEviction {
                    router.moveSidePaneOntoStack()
                }
            }
    }

    private func computeOutput(isRightToLeft: Bool) -> SidePaneOutput {
        let roomWidth = tracker.room.width
        // Gate opening on `roomWidth > 0` (via `minimumContainerWidth`) so a freshly built container
        // never presents an inspector during its first layout pass (which UIKit asserts on).
        let hasRoom = sizeClass == .regular && roomWidth >= GalleryPlacement.minimumContainerWidth
        let opensInPane = placement == .sidePane && hasRoom
        let isOpen = router.sideGallery != nil && opensInPane
        let paneWidth = isOpen ? design.sidePaneWidth(in: roomWidth) : 0
        let coversContent = tracker.coversContent(isOpen: isOpen, isRightToLeft: isRightToLeft)
        let needsEviction = roomWidth > 0 && router.sideGallery != nil && !opensInPane
        return SidePaneOutput(
            opensInPane: opensInPane, paneWidth: paneWidth,
            coversContent: coversContent, needsEviction: needsEviction
        )
    }
}

private nonisolated struct SidePaneOutput: Equatable {
    var opensInPane = false
    var paneWidth: CGFloat = 0
    var coversContent = false
    var needsEviction = false
}

/// Non-observable geometry collector for `SidePane`. Absorbs all 3 `onGeometryChange` updates
/// without invalidating SwiftUI until a derived output actually changes.
final class SidePaneTracker {
    private var container: ClosedRange<CGFloat>?
    private var stack: ClosedRange<CGFloat>?
    private var pane: ClosedRange<CGFloat>?
    private var content: ClosedRange<CGFloat>?
    private var currentColumn: CGFloat = 0
    private var isRightToLeft = false
    private var recomputePending = false
    private var onOutputCheck: (() -> Void)?
    private(set) var room = SidePaneRoom()

    func configure(column: CGFloat, isRightToLeft: Bool, onOutputCheck: @escaping () -> Void) {
        self.onOutputCheck = onOutputCheck
        let changed = currentColumn != column || self.isRightToLeft != isRightToLeft
        currentColumn = column
        self.isRightToLeft = isRightToLeft
        // Defer recomputation past the active `body` pass so `onOutputCheck` never mutates `@State` re-entrantly.
        if changed, !recomputePending {
            recomputePending = true
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.recomputePending = false
                self.recomputeRoom()
            }
        }
    }

    func setContainer(_ span: ClosedRange<CGFloat>) {
        guard container != span else { return }
        container = span
        recomputeRoom()
    }

    func setStack(_ span: ClosedRange<CGFloat>) {
        guard stack != span else { return }
        stack = span
        recomputeRoom()
    }

    func setContent(_ span: ClosedRange<CGFloat>) {
        if let content,
           abs(content.lowerBound - span.lowerBound) <= 0.5,
           abs(content.upperBound - span.upperBound) <= 0.5 {
            return
        }
        content = span
        onOutputCheck?()
    }

    func setPane(_ span: ClosedRange<CGFloat>?) {
        guard pane != span else { return }
        pane = span
        onOutputCheck?()
    }

    func coversContent(isOpen: Bool, isRightToLeft: Bool) -> Bool {
        guard isOpen, let pane, let content else { return false }
        if isRightToLeft {
            let contentStart = content.lowerBound
            return pane.upperBound > contentStart + 1 && pane.lowerBound >= contentStart - 1
        }
        let contentEnd = content.upperBound
        return pane.lowerBound < contentEnd - 1 && pane.upperBound <= contentEnd + 1
    }

    private func recomputeRoom() {
        guard let container, let stack else { return }
        let previous = room.width
        // Normalize RTL spans by reflecting around `container` so `SidePaneRoom` always sees
        // the side pane at the upper bound.
        let normalizedStack = isRightToLeft ? Self.mirror(stack, in: container) : stack
        room.measured(container: container, stack: normalizedStack, column: currentColumn)
        if room.width != previous {
            onOutputCheck?()
        }
    }

    private static func mirror(
        _ span: ClosedRange<CGFloat>, in container: ClosedRange<CGFloat>
    ) -> ClosedRange<CGFloat> {
        let sum = container.lowerBound + container.upperBound
        return (sum - span.upperBound)...(sum - span.lowerBound)
    }
}

nonisolated struct SidePaneState: Equatable {
    var holder: ObjectIdentifier?
    var opensInPane = false
    var width: CGFloat = 0
    var coversContent = false
}

/// Separate modifier whose inputs remain identical while closed to avoid the iOS 18 inspector bug.
private struct SidePaneInspector: ViewModifier {
    let router: StackRouter
    let isOpen: Bool
    let width: CGFloat
    let chrome: ChromeContext
    let tracker: SidePaneTracker

    func body(content: Content) -> some View {
        content.inspector(isPresented: isPresented) {
            SidePaneStack(router: router)
                .id(ObjectIdentifier(router))
                .environment(\.chrome, chrome)
                .onGeometryChange(for: ClosedRange<CGFloat>.self) { $0.horizontalSpan } action: {
                    tracker.setPane($0)
                }
                // Single `.inspectorColumnWidth(width)` modifier: switching modifiers recreates the page.
                .inspectorColumnWidth(width)
        }
    }

    private var isPresented: Binding<Bool> {
        Binding(
            get: { isOpen },
            // SwiftUI writes `true` once at launch; only `false` represents system dismissal.
            set: { if !$0 { router.closeSidePane() } }
        )
    }
}

struct UnderSidePane: ViewModifier {
    let router: StackRouter

    @State private var latestSpan = SpanBox()
    @Environment(\.sidePane) private var pane
    @Environment(\.sidePaneTracker) private var tracker

    func body(content: Content) -> some View {
        let pane = pane ?? SidePaneState()
        let holdsPane = pane.holder == ObjectIdentifier(router)
        content
            .environment(\.openGallery, GalleryOpener(router: router, inSidePane: pane.opensInPane))
            .environment(\.sidePaneWidth, holdsPane ? pane.width : 0)
            .environment(\.isUnderSidePane, holdsPane && pane.coversContent)
            .onGeometryChange(for: ClosedRange<CGFloat>.self) { $0.horizontalSpan } action: { span in
                latestSpan.span = span
                if holdsPane { tracker?.setStack(span) }
            }
            // Push the cached span when this stack becomes the active tab so `SidePaneRoom` updates
            // even if `onGeometryChange` does not re-fire on tab switch.
            .onChange(of: holdsPane) { _, active in
                if active, let span = latestSpan.span { tracker?.setStack(span) }
            }
    }
}

private final class SpanBox {
    var span: ClosedRange<CGFloat>?
}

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
                        .id(gallery.gid)
                }
            }
            .pushesGalleries(on: side)
        }
    }
}

extension EnvironmentValues {
    @Entry var sidePane: SidePaneState? = nil
    @Entry var sidePaneTracker: SidePaneTracker? = nil
    @Entry var sidePaneWidth: CGFloat = 0
    @Entry var isUnderSidePane = false
}

extension View {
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

private extension GeometryProxy {
    nonisolated var horizontalSpan: ClosedRange<CGFloat> {
        let frame = frame(in: .global)
        return frame.minX...max(frame.minX, frame.maxX)
    }
}
