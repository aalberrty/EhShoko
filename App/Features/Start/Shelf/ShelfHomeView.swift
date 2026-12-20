import EhFeatures
import EhModels
import SwiftUI

/// Shelf's Home screen: date + title, Continue and Popular shelves, and Front Page heading as
/// the header of the Front Page list.
struct ShelfHomeView: View {
    @State private var popular = HomeModel()

    @Environment(StackRouter.self) private var stack
    @Environment(AppRouter.self) private var appRouter
    @Environment(\.chrome) private var chrome
    @Environment(\.openGallery) private var openGallery
    @Environment(\.showLibraryHistory) private var showLibraryHistory
    @Environment(\.openContinueReader) private var openContinueReader
    @Environment(\.tabsBarRootReselections) private var rootReselections

    private static let top = "ShelfHomeView.top"

    var body: some View {
        let popular = popular
        ScrollViewReader { proxy in
            GalleryListScreen(context: .place(.frontpage, embedsInStart: true)) {
                ShelfHomeHeader(popular: popular, actions: actions)
                    .id(Self.top)
            }
            .onChange(of: rootReselections) {
                popular.reload()
                withAnimation { proxy.scrollTo(Self.top, anchor: .top) }
            }
        }
        .refreshable { [weak popular] in await popular?.refresh() }
        .hiddenBarTitle(L10n.Localizable.HomeView.Title.home)
        .startAccountButton()
        .onAppear { popular.loadIfNeeded() }
    }

    private var actions: ShelfHomeActions {
        ShelfHomeActions(
            openReader: { openContinueReader($0, from: .card) },
            openHistory: openHistory,
            openGallery: { openGallery($0, from: .coverShelf) },
            showPopular: { stack.push(.galleryList(.popular)) }
        )
    }

    private func openHistory() {
        switch chrome.bar {
        case .command:
            appRouter.go(to: .list(.history), start: .shelf)
        case .tabs:
            if !showLibraryHistory() { stack.push(.galleryList(.history)) }
        }
    }
}

struct ShelfHomeActions {
    let openReader: (ContinueItem) -> Void
    let openHistory: () -> Void
    let openGallery: (Gallery) -> Void
    let showPopular: () -> Void
}

// MARK: - Header, Title & Headings

struct ShelfHomeHeader: View {
    let popular: HomeModel
    let actions: ShelfHomeActions

    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let margins = ShelfHomeMargins(sizeClass)
        VStack(alignment: .leading, spacing: 0) {
            ShelfHomeTitle()
                .padding(.horizontal, margins.leading)
                .padding(.bottom, 8)
            ShelfContinueSection(margins: margins, open: actions.openReader, openHistory: actions.openHistory)
            ShelfPopularSection(
                model: popular, margins: margins, open: actions.openGallery, showAll: actions.showPopular
            )
            ShelfFrontPageHeading(margins: margins)
                .padding(.top, ShelfHomeHeading.spaceAbove)
                .accessibilityIdentifier("shelf.home.frontPageHeading")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ShelfHomeMargins: Equatable {
    let leading: CGFloat
    let trailing: CGFloat

    init(_ sizeClass: UserInterfaceSizeClass?) {
        leading = sizeClass == .regular ? 28 : 20
        trailing = sizeClass == .regular ? 28 : 16
    }
}

struct ShelfHomeTitle: View {
    @Environment(\.look) private var look
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TimelineView(ShelfMidnightSchedule()) { context in
                Text(context.date, format: .dateTime.weekday(.wide).day().month(.wide))
                    .font(.footnote.weight(.semibold))
                    .tracking(0.3)
                    .textCase(.uppercase)
                    .foregroundStyle(look.secondaryLabel)
            }
            Text(L10n.Localizable.HomeView.Title.home)
                .font(.largeTitle.bold())
                .foregroundStyle(look.label)
                .accessibilityAddTraits(.isHeader)
        }
        .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
        .minimumScaleFactor(0.8)
    }
}

private nonisolated struct ShelfMidnightSchedule: TimelineSchedule {
    func entries(from startDate: Date, mode: TimelineScheduleMode) -> Entries { Entries(upcoming: startDate) }

    struct Entries: Sequence, IteratorProtocol {
        var upcoming: Date?
        mutating func next() -> Date? {
            guard let current = upcoming else { return nil }
            upcoming = Calendar.current.nextDate(
                after: current, matching: DateComponents(hour: 0, minute: 0, second: 0), matchingPolicy: .nextTime
            )
            return current
        }
    }
}

private struct ShelfFrontPageHeading: View {
    let margins: ShelfHomeMargins
    @Environment(\.listHeadingControl) private var control
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let stacks = typeSize.isAccessibilitySize
        ShelfHomeHeading.layout(stacks: stacks) {
            Text(GalleryListKind.frontpage.title).lookSectionHeader().lineLimit(stacks ? 2 : 1)
            if !stacks { Spacer(minLength: 0) }
            if let control, case .filter(let summary) = control.control {
                ShelfListFilterPill(summary: summary) { control.perform(.filters) }.layoutPriority(1)
            }
        }
        .frame(minHeight: 44)
        .padding(.leading, margins.leading)
        .padding(.trailing, margins.trailing)
    }
}

struct ShelfHomeHeading: View {
    let title: String
    var link: String?
    var action: () -> Void = {}
    let margins: ShelfHomeMargins
    static let spaceAbove: CGFloat = 11
    @State private var linkTaps = 0
    @Environment(\.dynamicTypeSize) private var typeSize

    @ViewBuilder
    static func layout(stacks: Bool, @ViewBuilder content: () -> some View) -> some View {
        if stacks {
            VStack(alignment: .leading, spacing: 0, content: content)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 8, content: content)
        }
    }

    var body: some View {
        let stacks = typeSize.isAccessibilitySize
        Self.layout(stacks: stacks) {
            Text(title).lookSectionHeader().lineLimit(stacks ? 2 : 1)
            if !stacks { Spacer(minLength: 0) }
            if let link {
                Button {
                    linkTaps += 1
                    action()
                } label: {
                    HStack(spacing: 2) {
                        Text(link)
                        Image(systemName: "chevron.forward").imageScale(.small).fontWeight(.semibold)
                    }
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                    .padding(.leading, stacks ? 0 : 8)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .sensoryFeedback(.impact(weight: .light), trigger: linkTaps)
            }
        }
        .frame(minHeight: 44)
        .padding(.leading, margins.leading)
        .padding(.trailing, margins.trailing)
    }
}
