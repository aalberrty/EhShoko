import SwiftUI

/// Gallery page bottom actions: Favourite round button, tinted primary pill, and trailing controls.
struct ActionDock: View {
    static let height: CGFloat = 52
    static let spacing: CGFloat = 8

    let content: DockContent
    let perform: (DockAction) -> Void

    var body: some View {
        HStack(spacing: Self.spacing) {
            if let leading = content.leading {
                DockRoundButton(item: leading, slot: .leading, perform: perform)
                    .favoriteTipAnchor(content.anchorsFavoriteTip)
            }
            DockPill(item: content.primary, perform: perform)
            trailing
        }
        .frame(height: Self.height)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var trailing: some View {
        switch content.trailing {
        case .buttons(let items):
            ForEach(items, id: \.action) { item in
                let slot: ChromeSlot = item.action == items.last?.action
                    ? .trailing
                    : .extra(items.firstIndex(where: { $0.action == item.action }) ?? 0)
                DockRoundButton(item: item, slot: slot, perform: perform)
            }
        case .menu(let title, let systemImage, let menu):
            Menu {
                DockMenuContent(menu: menu, perform: perform)
            } label: {
                DockSymbol(systemImage: systemImage, isDimmed: false)
            }
            .menuStyle(.button)
            .menuOrder(.fixed)
            .buttonStyle(.glassPress)
            .chromeShape(.trailing, in: .circle)
            .accessibilityLabel(title)
            .walkIdentifier("dock.menu")
            .accessibilityShowsLargeContentViewer { Label(title, systemImage: systemImage) }
        case nil:
            EmptyView()
        }
    }
}

// MARK: - Chrome Slots & Helpers

nonisolated enum ChromeSlot: Hashable, Sendable {
    case leading, centre, trailing
    case extra(Int)
}

extension EnvironmentValues {
    @Entry var chromeNamespace: Namespace.ID?
}

extension View {
    func chromeShape(_ slot: ChromeSlot, in shape: some Shape, isInteractive: Bool = true) -> some View {
        glassSurface(in: shape, isInteractive: isInteractive, fallback: .thin).chromeMorph(slot)
    }

    func chromeMorph(_ slot: ChromeSlot) -> some View {
        modifier(ChromeMorph(slot: slot))
    }

    @ViewBuilder
    func walkIdentifier(_ identifier: String) -> some View {
        #if DEBUG || HARNESS
        accessibilityIdentifier(identifier)
        #else
        self
        #endif
    }

    fileprivate func favoriteTipAnchor(_ isAnchor: Bool) -> some View {
        accessibilityIdentifier(isAnchor ? "dock.favorite.tip-anchor" : "dock.favorite")
            .favoriteTip(isAnchor: isAnchor)
    }
}

private struct ChromeMorph: ViewModifier {
    let slot: ChromeSlot
    @Environment(\.chromeNamespace) private var namespace

    func body(content: Content) -> some View {
        if let namespace { content.glassMorphID(slot, in: namespace) } else { content }
    }
}

// MARK: - Dock Controls

private struct DockRoundButton: View {
    let item: DockItem
    let slot: ChromeSlot
    let perform: (DockAction) -> Void

    var body: some View {
        control
            .buttonStyle(.glassPress)
            .disabled(!item.isEnabled)
            .chromeShape(slot, in: .circle, isInteractive: item.isEnabled)
            .accessibilityLabel(item.title)
            .accessibilityShowsLargeContentViewer { Label(item.title, systemImage: item.systemImage ?? "circle") }
    }

    @ViewBuilder
    private var control: some View {
        let symbol = DockSymbol(systemImage: item.systemImage ?? "circle", isDimmed: item.isDimmed)
        if let menu = item.menu {
            Menu { DockMenuContent(menu: menu, perform: perform) } label: { symbol } primaryAction: {
                perform(item.action)
            }
            .menuStyle(.button)
            .menuOrder(.fixed)
        } else {
            Button { perform(item.action) } label: { symbol }
        }
    }
}

private struct DockSymbol: View {
    let systemImage: String
    let isDimmed: Bool
    @Environment(\.look) private var look
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Image(systemName: systemImage)
            .font(.title3)
            .foregroundStyle(symbolStyle)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: ActionDock.height, height: ActionDock.height)
            .contentShape(.circle)
    }

    private var symbolStyle: Color {
        if !isEnabled { look.tertiaryLabel }
        else if isDimmed { look.secondaryLabel }
        else { look.label }
    }
}

private struct DockPill: View {
    let item: DockItem
    let perform: (DockAction) -> Void
    @Environment(\.lookTint) private var tint

    private static let labelHeight: CGFloat = ActionDock.height - 27

    var body: some View {
        Button { perform(item.action) } label: { markedLabel }
            .glassProminentButtonStyle()
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            // Keep enough tint opacity so white-on-black Wall light-mode dimmed pills stay legible.
            .tint(item.isDimmed ? tint.opacity(0.68) : tint)
            .accessibilityLabel(
                [item.title, item.spokenDetail ?? item.detail].compactMap(\.self).joined(separator: ", ")
            )
            .walkIdentifier("dock.pill")
            .accessibilityShowsLargeContentViewer {
                Text([item.title, item.detail].compactMap(\.self).joined(separator: " "))
            }
            .disabled(!item.isEnabled)
            .chromeMorph(.centre)
    }

    @ViewBuilder
    private var markedLabel: some View {
        if let gid = item.readerGalleryID { label.readerSource(.dock(gid: gid)) } else { label }
    }

    private var label: some View {
        ViewThatFits(in: .horizontal) {
            line(showsDetail: true)
            line(showsDetail: false)
        }
        .font(.body)
        .lineLimit(1)
        .opacity(item.isDimmed ? 0.9 : 1)
        .padding(.horizontal, Tokens.Spacing.xSmall)
        .frame(maxWidth: .infinity, minHeight: Self.labelHeight)
        .contentTransition(.interpolate)
    }

    private func line(showsDetail: Bool) -> some View {
        HStack(spacing: Tokens.Spacing.xSmall + 2) {
            if let systemImage = item.systemImage { Image(systemName: systemImage).imageScale(.small) }
            Text(item.title).fontWeight(.semibold)
            if showsDetail, let detail = item.detail { Text(detail).monospacedDigit().opacity(0.85) }
        }
    }
}

private struct DockMenuContent: View {
    let menu: DockMenu
    let perform: (DockAction) -> Void

    var body: some View {
        ForEach(menu.sections.indices, id: \.self) { index in
            let section = menu.sections[index]
            if let title = section.title {
                Section(title) { entries(section.entries) }
            } else {
                Section { entries(section.entries) }
            }
        }
    }

    private func entries(_ items: [DockMenuEntry]) -> some View {
        ForEach(items) { entry in
            Group {
                if entry.isSelected {
                    Toggle(isOn: Binding(get: { true }, set: { _ in perform(entry.action) })) { label(entry) }
                } else {
                    Button(role: entry.isDestructive ? .destructive : nil) {
                        perform(entry.action)
                    } label: {
                        label(entry)
                    }
                }
            }
            .disabled(!entry.isEnabled)
        }
    }

    @ViewBuilder
    private func label(_ entry: DockMenuEntry) -> some View {
        if let systemImage = entry.systemImage {
            Label(entry.title, systemImage: systemImage)
        } else {
            Text(entry.title)
        }
    }
}
