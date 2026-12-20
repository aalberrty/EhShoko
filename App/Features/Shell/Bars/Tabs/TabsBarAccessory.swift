import EhCore
import EhFeatures
import EhModels
import SwiftUI

// MARK: - Continue Accessory & Progress Ring

/// Continue bar in the tab accessory (iOS 26.1+) or legacy floating capsule (iOS 18 / 26.0).
struct TabsBarAccessory: View {
    @State private var taps = 0
    @Environment(ContinueModel.self) private var continueModel
    @Environment(\.openContinueReader) private var openContinueReader

    var body: some View {
        if let item = continueModel.first {
            Button {
                taps += 1
                openContinueReader(item, from: .bar)
            } label: {
                TabAccessoryPlacementReader { isCompact in
                    TabsBarAccessoryLabel(item: item, isCompact: isCompact)
                }
            }
            .buttonStyle(.glassPress)
            .sensoryFeedback(.impact(weight: .light), trigger: taps)
            .accessibilityLabel(L10n.Localizable.Shell.Continue.reading)
            .accessibilityValue(item.spokenProgress)
            .accessibilityShowsLargeContentViewer {
                Label(item.title.core, systemImage: "play.fill")
            }
        }
    }
}

private struct TabsBarAccessoryLabel: View {
    let item: ContinueItem
    let isCompact: Bool

    @Environment(\.look) private var look

    private static let height: CGFloat = 48
    private static let coverSize = CGSize(width: 25, height: 36)

    var body: some View {
        HStack(spacing: 10) {
            ListCoverImage(url: item.gallery.coverURL, size: Self.coverSize, cornerRadius: 5, look: look)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title.core)
                    .font(.subheadline.weight(.semibold))
                    .lookTitleDesign()
                    .foregroundStyle(look.label)
                if !isCompact {
                    Text(L10n.Localizable.Reader.Page.of(item.page, item.pageCount))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(look.secondaryLabel)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            TabsBarProgressRing(fraction: item.fraction)
        }
        .padding(.leading, 9)
        .padding(.trailing, 7)
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .contentShape(.rect)
        // Must sit INSIDE the accessory/capsule glass effect; marking outside glass breaks zoom.
        .readerSource(.continueBar(gid: item.id))
    }
}

struct TabsBarProgressRing: View {
    let fraction: Double

    @Environment(\.look) private var look
    @Environment(\.lookTint) private var tint

    private static let diameter: CGFloat = 34
    private static let lineWidth: CGFloat = 3

    var body: some View {
        ZStack {
            Circle().stroke(look.fill, lineWidth: Self.lineWidth)
            Circle()
                .trim(from: 0, to: min(max(fraction, 0), 1))
                .stroke(tint, style: StrokeStyle(lineWidth: Self.lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: "play.fill")
                .font(.caption)
                .foregroundStyle(look.label)
        }
        .padding(Self.lineWidth / 2)
        .frame(width: Self.diameter, height: Self.diameter)
        .accessibilityHidden(true)
    }
}

// MARK: - System Accessory Host (iOS 26.1+)

/// Always attached and toggled via `isEnabled` so adding/removing it never rebuilds every tab.
struct TabsBarAccessoryHost: ViewModifier {
    let router: AppRouter
    let hasLeadingColumn: Bool

    @Environment(ContinueModel.self) private var continueModel
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var heightClass

    func body(content: Content) -> some View {
        content.tabAccessory(isEnabled: isEnabled) {
            TabsBarAccessory()
        }
    }

    private var isEnabled: Bool {
        TabAccessoryKind.usesSystemAccessory && continueModel.first != nil && router.showsContinue(
            in: router.selectedTab,
            hasLeadingColumn: hasLeadingColumn
                && StartStructure.leadingColumnFits(width: sizeClass, height: heightClass)
        )
    }
}

extension AppRouter {
    func showsContinue(in tab: AppTab, hasLeadingColumn: Bool) -> Bool {
        let stack = stack(for: tab)
        guard !stack.hidesBrowseChrome, stack.sideGallery == nil else { return false }
        return switch tab {
        case .home: !hasLeadingColumn || stack.isLeadingColumnHidden
        case .search: !stack.isAtRoot
        case .watched, .top, .library: true
        }
    }
}

// MARK: - Legacy Capsule Accessory (iOS 18 & iOS 26.0)

extension EnvironmentValues {
    @Entry var tabsBarKeepsLegacyAccessory = false
    @Entry var tabsBarHoldsSearchSurface = false
    @Entry var tabsBarLegacyEdge = TabsBarLegacyEdge()
}

nonisolated struct TabsBarLegacyEdge: Equatable, Sendable {
    var inset: CGFloat = 0
    var isKeyboardUp = false
}

struct TabsBarLegacyEdgeReader: ViewModifier {
    let tab: AppTab

    func body(content: Content) -> some View {
        // Constant for the process lifetime so this branch never alters tab identity.
        if TabAccessoryKind.usesSystemAccessory {
            content
        } else {
            content
                .modifier(TabsBarLegacyCapsuleHost(tab: tab))
                .modifier(TabsBarLegacyEdgeMeasure())
        }
    }
}

private struct TabsBarLegacyCapsuleHost: ViewModifier {
    let tab: AppTab

    @Environment(AppRouter.self) private var appRouter
    @Environment(ContinueModel.self) private var continueModel
    @Environment(SettingsStore.self) private var settings
    @Environment(\.tabsBarLegacyEdge) private var edge
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var heightClass

    func body(content: Content) -> some View {
        let isVisible = isVisible
        content.overlay(alignment: .bottom) {
            ZStack {
                if isVisible {
                    TabsBarAccessory()
                        .legacyTabAccessoryCapsule()
                        .transition(.opacity)
                }
            }
            .ignoresSafeArea(.keyboard, edges: .bottom)
            .animation(.smooth(duration: 0.25), value: isVisible)
        }
    }

    private var isVisible: Bool {
        continueModel.first != nil && !edge.isKeyboardUp && appRouter.showsContinue(
            in: tab,
            hasLeadingColumn: StartStructure.hasLeadingColumn(settings)
                && StartStructure.leadingColumnFits(width: sizeClass, height: heightClass)
        )
    }
}

private struct TabsBarLegacyEdgeMeasure: ViewModifier {
    @State private var inset: CGFloat = 0
    @State private var restingInset: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .environment(\.tabsBarLegacyEdge, TabsBarLegacyEdge(inset: inset, isKeyboardUp: inset > restingInset + 1))
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { inset = $0 }
            .background {
                Color.clear
                    .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { restingInset = $0 }
                    .ignoresSafeArea(.keyboard, edges: .bottom)
            }
    }
}

/// Reserves capsule height on iOS 18 / 26.0 screens that keep the tab bar; no-op on iOS 26.1+.
struct TabsBarLegacyAccessory: ViewModifier {
    let isAllowed: Bool
    @Environment(\.tabsBarKeepsLegacyAccessory) private var keepsAccessory

    func body(content: Content) -> some View {
        if keepsAccessory, !TabAccessoryKind.usesSystemAccessory {
            content.modifier(TabsBarCapsuleRoom(isAllowed: isAllowed))
        } else {
            content
        }
    }
}

private struct TabsBarCapsuleRoom: ViewModifier {
    let isAllowed: Bool

    @State private var screenInset: CGFloat = 0
    @Environment(\.tabsBarHoldsSearchSurface) private var holdsSearchSurface
    @Environment(\.tabsBarLegacyEdge) private var edge
    @Environment(\.chrome) private var chrome
    @Environment(\.isPresented) private var isPushed
    @Environment(StackRouter.self) private var stack
    @Environment(ContinueModel.self) private var continueModel: ContinueModel?

    func body(content: Content) -> some View {
        let isUnderBar = isAllowed && !chrome.isSidePane
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Color.clear.frame(height: isUnderBar ? room + lift : 0)
            }
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { inset in
                if isUnderBar { screenInset = inset }
            }
    }

    private var room: CGFloat {
        guard chrome.continueIsInChrome, !edge.isKeyboardUp, stack.sideGallery == nil else { return 0 }
        if holdsSearchSurface, !isPushed { return 0 }
        return continueModel?.first != nil ? LegacyTabAccessoryMetrics.room : 0
    }

    /// Compensates for iOS 26.0 retaining the hidden-bar safe area after popping back from a gallery.
    private var lift: CGFloat {
        guard TabAccessoryKind.isIOS26_0, !edge.isKeyboardUp, screenInset > 0 else { return 0 }
        let missing = edge.inset - screenInset
        return missing > 2 ? missing : 0
    }
}
