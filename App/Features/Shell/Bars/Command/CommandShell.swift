import EhCore
import EhFeatures
import EhModels
import SwiftUI

/// The `command` bar shell: one home stack with the morphing command bar at its bottom and a
/// full-screen search surface cover above it.
struct CommandShell: View {
    let model: AppModel
    @State private var searchScope: SearchScope?

    var body: some View {
        let router = model.router
        HomeStackHost(router: router.home, hasBar: true, isCovered: searchScope != nil) { control, perform in
            CommandBar(router: router, control: control, perform: perform) { scope in
                searchScope = scope
            }
        }
        .searchSurfaceCover(scope: $searchScope, over: router.home)
    }
}

/// Three morphing glass shapes in the bottom chrome container: place menu, search field, and
/// screen-provided trailing control (filter, sort, More, or Index paste).
struct CommandBar: View {
    let router: AppRouter
    let control: BarControl?
    let perform: (BarAction) -> Void
    let openSearch: (SearchScope) -> Void

    @GestureState(resetTransaction: Transaction(animation: .snappy(duration: 0.25))) private var pull: CGFloat = 0
    @State private var steps = 0

    @Environment(AccountSession.self) private var accountSession
    @Environment(SettingsStore.self) private var settings
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var heightClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.layoutDirection) private var layoutDirection

    var body: some View {
        let places = CommandBarPlaces(
            start: StartStructure.style(settings),
            hasLeadingColumn: StartStructure.hasLeadingColumn(settings)
                && StartStructure.leadingColumnFits(width: sizeClass, height: heightClass)
        )
        let top = router.home.path.last
        let place = places.shown(router.place)
        let field = places.field(top: top, place: router.place, isSignedIn: accountSession.isLoggedIn)
        let showsMenu = places.showsMenu(isAtRoot: top == nil)
        HStack(spacing: ActionDock.spacing) {
            if showsMenu {
                CommandBarPlaceMenu(
                    places: places, place: place, offset: labelOffset(in: places, at: place),
                    showsName: !typeSize.isAccessibilitySize,
                    choose: { switchPlace(to: $0, in: places) }, openSettings: { router.presentSettings() }
                )
                .layoutPriority(1)
            }
            CommandBarSearchField(field: field) { openSearch(field.scope) }
            if let control {
                CommandBarTrailingControl(control: control, perform: perform)
            }
        }
        .frame(height: ActionDock.height)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .contentShape(.rect)
        .highPriorityGesture(swipe(in: places, from: place))
        .animation(.smooth(duration: 0.4), value: showsMenu)
        .sensoryFeedback(.selection, trigger: steps)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Localizable.Shell.Bar.accessibility)
    }

    private func switchPlace(to entry: Place, in places: CommandBarPlaces) {
        router.go(to: places.destination(for: entry, from: router.place), start: places.start)
    }

    private var isRightToLeft: Bool { layoutDirection == .rightToLeft }

    private func swipe(in places: CommandBarPlaces, from place: Place) -> some Gesture {
        DragGesture(minimumDistance: CommandBarSwipe.minimumDistance)
            .updating($pull) { value, pull, _ in
                pull = CommandBarSwipe.pull(value.translation)
            }
            .onEnded { value in
                guard
                    let step = CommandBarSwipe.step(
                        predictedEnd: value.predictedEndTranslation, isRightToLeft: isRightToLeft
                    ),
                    let next = places.neighbour(of: place, by: step)
                else { return }
                steps += 1
                switchPlace(to: next, in: places)
            }
    }

    private func labelOffset(in places: CommandBarPlaces, at place: Place) -> CGFloat {
        guard pull != 0 else { return 0 }
        let heading = CommandBarSwipe.heading(pull: pull, isRightToLeft: isRightToLeft)
        return CommandBarSwipe.labelOffset(pull: pull, hasNeighbour: places.neighbour(of: place, by: heading) != nil)
    }
}

// MARK: - Controls & Place Menu

private struct CommandBarSearchField: View {
    let field: CommandBarField
    let open: () -> Void

    @ScaledMetric(relativeTo: .body) private var minimumWidth: CGFloat = 112
    @Environment(\.look) private var look

    var body: some View {
        Button(action: open) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(look.secondaryLabel)
                text
            }
            .font(.body)
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(minWidth: minimumWidth, maxWidth: .infinity, minHeight: ActionDock.height, alignment: .leading)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .chromeShape(.centre, in: .capsule)
        .accessibilityLabel(field.prompt.text)
        .accessibilityValue(field.keyword ?? "")
        .accessibilityShowsLargeContentViewer {
            Label(field.keyword ?? field.prompt.text, systemImage: "magnifyingglass")
        }
    }

    @ViewBuilder
    private var text: some View {
        if let keyword = field.keyword {
            Text(keyword)
                .lookSyntaxDesign()
                .foregroundStyle(look.label)
                .truncationMode(.tail)
        } else if let short = field.prompt.shortText {
            ViewThatFits(in: .horizontal) {
                Text(field.prompt.text)
                Text(short)
            }
            .foregroundStyle(look.secondaryLabel)
        } else {
            Text(field.prompt.text)
                .foregroundStyle(look.secondaryLabel)
        }
    }
}

private struct CommandBarTrailingControl: View {
    let control: BarControl
    let perform: (BarAction) -> Void

    var body: some View {
        Group {
            switch control {
            case .button(let systemImage, _, let narrowing):
                Button { perform(.primary) } label: {
                    CommandBarSymbol(systemImage: systemImage, showsDot: narrowing != nil)
                }
                .accessibilityValue(narrowing ?? "")
            case .menu(let systemImage, _, let controls):
                Menu {
                    ListMoreMenuContent(controls: controls) { perform(.menu($0)) }
                } label: {
                    CommandBarSymbol(systemImage: systemImage, showsDot: false)
                }
                .menuOrder(.priority)
            }
        }
        .buttonStyle(.plain)
        .chromeShape(.trailing, in: .circle)
        .accessibilityLabel(title)
        .accessibilityShowsLargeContentViewer {
            Label(title, systemImage: systemImage)
        }
    }

    private var title: String {
        switch control {
        case .button(_, let title, _), .menu(_, let title, _): title
        }
    }

    private var systemImage: String {
        switch control {
        case .button(let systemImage, _, _), .menu(let systemImage, _, _): systemImage
        }
    }
}

private struct CommandBarSymbol: View {
    let systemImage: String
    let showsDot: Bool
    @Environment(\.look) private var look

    var body: some View {
        Image(systemName: systemImage)
            .font(.title3)
            .foregroundStyle(look.label)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: ActionDock.height, height: ActionDock.height)
            .overlay(alignment: .topTrailing) {
                if showsDot {
                    Circle()
                        .fill(.orange)
                        .frame(width: 9, height: 9)
                        .padding(11)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .contentShape(.circle)
    }
}

private struct CommandBarPlaceMenu: View {
    let places: CommandBarPlaces
    let place: Place
    let offset: CGFloat
    let showsName: Bool
    let choose: (Place) -> Void
    let openSettings: () -> Void

    @State private var slide: CommandBarSlide
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        places: CommandBarPlaces, place: Place, offset: CGFloat, showsName: Bool,
        choose: @escaping (Place) -> Void, openSettings: @escaping () -> Void
    ) {
        self.places = places
        self.place = place
        self.offset = offset
        self.showsName = showsName
        self.choose = choose
        self.openSettings = openSettings
        _slide = State(initialValue: CommandBarSlide(shown: place))
    }

    var body: some View {
        label
            .accessibilityHidden(true)
            .overlay { menu }
            .chromeShape(.leading, in: .capsule)
            .onChange(of: place) { _, place in
                slide.aim(at: place, direction: places.direction(from: slide.shown, to: place))
            }
            // Delay updating `shown` by one update so the outgoing label adopts the new exit transition.
            .onChange(of: slide.target) { _, target in
                withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .snappy(duration: 0.3)) {
                    slide.shown = target
                }
            }
    }

    @ViewBuilder
    private var label: some View {
        if showsName {
            ViewThatFits(in: .horizontal) {
                placeLabel(showsName: true)
                placeLabel(showsName: false)
            }
        } else {
            placeLabel(showsName: false)
        }
    }

    private func placeLabel(showsName: Bool) -> some View {
        CommandBarPlaceLabel(
            place: slide.shown, title: places.title(of: slide.shown),
            systemImage: places.systemImage(of: slide.shown),
            direction: reduceMotion ? 0 : slide.direction, offset: reduceMotion ? 0 : offset, showsName: showsName
        )
    }

    private var menu: some View {
        Menu {
            Section {
                ForEach(places.entries, id: \.self) { entry in
                    Toggle(isOn: Binding(get: { places.isCurrent(entry, at: place) }, set: { _ in choose(entry) })) {
                        Label(places.title(of: entry), systemImage: places.systemImage(of: entry))
                    }
                }
            }
            Section {
                Button(L10n.Localizable.SettingView.Title.setting, systemImage: "gearshape", action: openSettings)
            }
        } label: {
            Color.clear.contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .menuOrder(.priority)
        .accessibilityLabel(places.title(of: place))
        .accessibilityShowsLargeContentViewer {
            Label(places.title(of: place), systemImage: places.systemImage(of: place))
        }
    }
}

private nonisolated struct CommandBarSlide: Equatable {
    var shown: Place
    var target: Place
    var direction = 0

    init(shown: Place) {
        self.shown = shown
        target = shown
    }

    mutating func aim(at place: Place, direction: Int) {
        self.direction = direction
        target = place
    }
}

private struct CommandBarPlaceLabel: View {
    let place: Place
    let title: String
    let systemImage: String
    let direction: Int
    let offset: CGFloat
    let showsName: Bool
    @Environment(\.look) private var look

    var body: some View {
        HStack(spacing: 7) {
            ZStack {
                HStack(spacing: 7) {
                    Image(systemName: systemImage).font(.title3)
                    if showsName {
                        Text(title).font(.callout.weight(.semibold)).lineLimit(1)
                    }
                }
                .id(place)
                .transition(transition)
            }
            .offset(x: offset)
            .padding(.leading, showsName ? 14 : 0)
            .frame(minWidth: showsName ? nil : ActionDock.height)
            .clipped()
            if showsName {
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(look.secondaryLabel)
            }
        }
        .foregroundStyle(look.label)
        .fixedSize()
        .padding(.trailing, showsName ? 13 : 0)
        .frame(minWidth: ActionDock.height, minHeight: ActionDock.height)
    }

    private var transition: AnyTransition {
        switch direction {
        case 1: .push(from: .trailing)
        case -1: .push(from: .leading)
        default: .opacity
        }
    }
}
