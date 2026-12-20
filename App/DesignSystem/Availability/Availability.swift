import SwiftUI
import UIKit

// MARK: - SafeArea Bars

extension EnvironmentValues {
    @Entry var legacyBottomBarFade: Visibility = .automatic
    @Entry var titleIsBesideSidebarButton = false
    @Entry var titleSharesRowWithTabBar = false
    @Entry var zoomNamespace: Namespace.ID?
}

extension View {
    /// Bottom bar above scrolling content: `safeAreaBar` on iOS 26; `safeAreaInset` + gradient on iOS 18.
    func bottomBar(spacing: CGFloat? = nil, @ViewBuilder content: () -> some View) -> some View {
        modifier(BottomBar(spacing: spacing, bar: content()))
    }

    func legacyBottomBarFade(_ visibility: Visibility) -> some View {
        environment(\.legacyBottomBarFade, visibility)
    }

    /// Top bar pinned under navigation bar: `safeAreaBar` on iOS 26; `.bar` + divider on iOS 18.
    func topBar(isPresented: Bool = true, spacing: CGFloat? = nil, @ViewBuilder content: () -> some View) -> some View {
        modifier(TopBar(isPresented: isPresented, spacing: spacing, bar: content()))
    }

    /// Prevents an iOS 18 / 26.0 layout hang when an animated bottom-bar height change reaches a `List`.
    func bottomBarHeightChangesAtOnce(_ height: CGFloat) -> some View {
        modifier(BottomBarHeightChange(height: height))
    }

    func titleBesideSidebarButton(_ isBeside: Bool) -> some View {
        environment(\.titleIsBesideSidebarButton, isBeside)
    }

    func leadingLargeTitle(_ title: String) -> some View {
        modifier(LeadingLargeTitle(title: title))
    }

    func screenSubtitle(_ subtitle: String?, title: String) -> some View {
        modifier(ScreenSubtitle(title: title, subtitle: subtitle))
    }

    func largeSubtitle<Subtitle: View>(@ViewBuilder _ subtitle: () -> Subtitle) -> some View {
        modifier(LargeSubtitleItem(subtitle: subtitle()))
    }

    func tabAccessory(isEnabled: Bool, @ViewBuilder content: () -> some View) -> some View {
        modifier(TabAccessory(isEnabled: isEnabled, accessory: content()))
    }

    func tabBarMinimizesOnScroll() -> some View {
        modifier(TabBarMinimizesOnScroll())
    }

    func legacyTabAccessoryCapsule() -> some View {
        modifier(LegacyTabAccessoryCapsule())
    }

    func zoomSource(_ id: some Hashable) -> some View {
        modifier(ZoomSource(id: AnyHashable(id)))
    }

    func zoomDestination(_ id: some Hashable) -> some View {
        modifier(ZoomDestination(id: AnyHashable(id)))
    }
}

private struct BottomBar<Bar: View>: ViewModifier {
    let spacing: CGFloat?
    let bar: Bar

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content
                .safeAreaBar(edge: .bottom, spacing: spacing) { bar }
                .scrollEdgeEffectStyle(.soft, for: .bottom)
        } else {
            content.safeAreaInset(edge: .bottom, spacing: spacing) {
                bar.background { LegacyBottomBarFade() }
            }
        }
    }
}

/// Isolated so iOS 26 never subscribes to `\.look` or `\.legacyBottomBarFade`.
private struct LegacyBottomBarFade: View {
    @Environment(\.look) private var look
    @Environment(\.legacyBottomBarFade) private var fade

    var body: some View {
        if fade != .hidden {
            LinearGradient(
                colors: [look.background.opacity(0), look.background.opacity(0.92)],
                startPoint: .top, endPoint: .bottom
            )
            .padding(.top, -24)
            .ignoresSafeArea(edges: .bottom)
            .allowsHitTesting(false)
        }
    }
}

private struct BottomBarHeightChange: ViewModifier {
    let height: CGFloat

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content
        } else {
            content.transaction(value: height) { $0.animation = nil }
        }
    }
}

private struct TopBar<Bar: View>: ViewModifier {
    let isPresented: Bool
    let spacing: CGFloat?
    let bar: Bar

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.safeAreaBar(edge: .top, spacing: spacing) { if isPresented { bar } }
        } else {
            content.safeAreaInset(edge: .top, spacing: spacing) {
                if isPresented {
                    bar.frame(maxWidth: .infinity).background(.bar).overlay(alignment: .bottom) { Divider() }
                }
            }
        }
    }
}

// MARK: - Tab Accessory

enum TabAccessoryKind {
    static var usesSystemAccessory: Bool { if #available(iOS 26.1, *) { true } else { false } }
    static var isIOS26_0: Bool { if #available(iOS 26, *) { !usesSystemAccessory } else { false } }
    nonisolated static var tabBarMinimizesOnScroll: Bool { if #available(iOS 26.1, *) { true } else { false } }
}

struct TabAccessoryPlacementReader<Content: View>: View {
    @ViewBuilder let content: (_ isCompact: Bool) -> Content

    var body: some View {
        if #available(iOS 26, *), TabAccessoryKind.usesSystemAccessory {
            SystemTabAccessoryPlacement(content: content)
        } else {
            content(false)
        }
    }
}

@available(iOS 26, *)
private struct SystemTabAccessoryPlacement<Content: View>: View {
    let content: (_ isCompact: Bool) -> Content
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View { content(placement != .expanded) }
}

enum LegacyTabAccessoryMetrics {
    static var height: CGFloat { 48 }
    static var sideMargin: CGFloat { 21 }
    static var gap: CGFloat { 6 }
    static var room: CGFloat { height + gap }
}

private struct TabAccessory<Accessory: View>: ViewModifier {
    let isEnabled: Bool
    let accessory: Accessory

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: isEnabled) { accessory }
        } else {
            content
        }
    }
}

private struct TabBarMinimizesOnScroll: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) { content.tabBarMinimizeBehavior(.onScrollDown) } else { content }
    }
}

private struct LegacyTabAccessoryCapsule: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, minHeight: LegacyTabAccessoryMetrics.height)
            .contentShape(.capsule)
            .glassSurface(in: .capsule, isInteractive: true)
            .padding(.horizontal, LegacyTabAccessoryMetrics.sideMargin)
            .padding(.bottom, LegacyTabAccessoryMetrics.gap)
    }
}

// MARK: - Navigation Titles & Subtitles

private struct LeadingLargeTitle: ViewModifier {
    let title: String

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.modifier(IOS26LeadingLargeTitle(title: title))
        } else {
            content.modifier(LegacyLeadingLargeTitle(title: title))
        }
    }
}

@available(iOS 26, *)
private struct IOS26LeadingLargeTitle: ViewModifier {
    let title: String
    @Environment(\.titleSharesRowWithTabBar) private var sharesRow

    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbar {
                if sharesRow {
                    ToolbarItem(placement: .title) {
                        Text(title)
                            .font(.largeTitle.bold())
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
            }
    }
}

private struct LegacyLeadingLargeTitle: ViewModifier {
    let title: String
    @Environment(\.titleIsBesideSidebarButton) private var isBeside
    @Environment(\.titleSharesRowWithTabBar) private var sharesRow

    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            .toolbarTitleDisplayMode(isBeside || sharesRow ? .large : .inlineLarge)
    }
}

private struct ScreenSubtitle: ViewModifier {
    let title: String
    let subtitle: String?

    func body(content: Content) -> some View {
        let nonEmpty = subtitle.flatMap { $0.isEmpty ? nil : $0 }
        if #available(iOS 26, *) {
            content.navigationTitle(title).navigationSubtitle(nonEmpty ?? "")
        } else {
            // Keep a single structural branch around `content` so toggling `subtitle`
            // never destroys view identity or scroll state on iOS 18.
            content.navigationTitle(title).toolbar {
                if let nonEmpty {
                    ToolbarItem(placement: .principal) {
                        VStack(spacing: 0) {
                            Text(title).font(.headline)
                            Text(nonEmpty).font(.caption).foregroundStyle(.secondary)
                        }
                        .lineLimit(1)
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isHeader)
                    }
                }
            }
        }
    }
}

struct LargeSubtitleFallback<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View { if #unavailable(iOS 26) { content } }
}

private struct LargeSubtitleItem<Subtitle: View>: ViewModifier {
    let subtitle: Subtitle

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.toolbar {
                ToolbarItem(placement: .largeSubtitle) {
                    subtitle.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, Tokens.Spacing.xSmall)
                }
                ToolbarItem(placement: .subtitle) { subtitle }
            }
        } else {
            content
        }
    }
}

// MARK: - Sheet Buttons, Toolbar Spacer, Zoom & Keyboard Band

struct SheetCloseButton: View {
    let action: () -> Void

    var body: some View {
        if #available(iOS 26, *) {
            Button(role: .close, action: action)
        } else {
            Button(action: action) { Image(systemName: "xmark") }
                .accessibilityLabel(L10n.Localizable.Common.close)
        }
    }
}

struct SheetConfirmButton: View {
    let action: () -> Void

    var body: some View {
        if #available(iOS 26, *) {
            Button(role: .confirm, action: action)
        } else {
            Button(action: action) { Image(systemName: "checkmark").fontWeight(.semibold) }
                .accessibilityLabel(L10n.Localizable.EhSettingView.ToolbarItem.Button.done)
        }
    }
}

struct AlertCancelButton: View {
    let title: String

    var body: some View {
        if #available(iOS 26, *) { Button(role: .cancel) {} } else { Button(title, role: .cancel) {} }
    }
}

struct BottomToolbarSpacer: ToolbarContent {
    var body: some ToolbarContent {
        if #available(iOS 26, *) { ToolbarSpacer(.flexible, placement: .bottomBar) }
    }
}

private struct ZoomSource: ViewModifier {
    let id: AnyHashable
    @Environment(\.zoomNamespace) private var namespace

    func body(content: Content) -> some View {
        if let namespace { content.matchedTransitionSource(id: id, in: namespace) } else { content }
    }
}

private struct ZoomDestination: ViewModifier {
    let id: AnyHashable
    @Environment(\.zoomNamespace) private var namespace

    func body(content: Content) -> some View {
        if let namespace { content.navigationTransition(.zoom(sourceID: id, in: namespace)) } else { content }
    }
}

/// Backdrop behind a keyboard input accessory on iOS 18; `nil` on iOS 26 where keys are glass.
nonisolated enum KeyboardBand {
    static let color: UIColor? = {
        if #available(iOS 26, *) { return nil }
        return UIColor { traits in
            let grey: UIColor = traits.userInterfaceStyle == .dark ? .systemGray5 : .systemGray4
            return grey.resolvedColor(with: traits)
        }
    }()
}
