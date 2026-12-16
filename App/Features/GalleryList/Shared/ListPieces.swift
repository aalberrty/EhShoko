import EhFeatures
import SwiftUI

// What Shelf's and Wall's lists draw besides their rows and covers. It scrolls with them, so
// nothing in it is glass.

/// Signed out, empty or failed: the shared state views, in place of the rows or covers.
struct ListPhaseState: View {
    let input: ListDesignInput
    /// Offered beside Retry when the site could not be reached.
    var openHistory: (() -> Void)?

    var body: some View {
        switch input.feed.phase {
        case .signedOut(let kind):
            ListSignInState(kind: kind)
        case .empty:
            ListEmptyState(filters: filters)
        case .failed(let error):
            ListFailedState(error: error, retry: input.feed.retry, openHistory: openHistory)
        case .loading, .content:
            EmptyView()
        }
    }

    /// "Filters" when the list's filter narrows something.
    private var filters: (() -> Void)? {
        guard let summary = input.controls.menu.filterSummary, !summary.isDefault else { return nil }
        let perform = input.perform
        return { perform(.filters) }
    }
}

extension ListFeed.Phase {
    /// The states that take the list's place, under its header if it has one: everything but
    /// galleries and their placeholders.
    var replacesList: Bool {
        switch self {
        case .signedOut, .empty, .failed: true
        case .loading, .content: false
        }
    }
}

/// A menu's choices, the current one checked.
struct ListPickerToggles: View {
    let picker: ListMenuPicker
    let choose: (Int) -> Void

    var body: some View {
        ForEach(picker.options) { option in
            Toggle(isOn: Binding(get: { option.id == picker.selection }, set: { _ in choose(option.id) })) {
                Text(option.title)
            }
        }
    }
}

/// "Page 2" between the pages of a numbered list.
struct ListPageDivider: View {
    let page: Int

    @Environment(\.look) private var look

    var body: some View {
        HStack(spacing: 10) {
            Text(L10n.Localizable.List.Page.divider(page))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(look.secondaryLabel)
                .fixedSize()
            Rectangle()
                .fill(look.separator)
                .frame(height: 1)
                .accessibilityHidden(true)
        }
        .accessibilityAddTraits(.isHeader)
    }
}

/// What follows the last gallery: nothing while more may follow (it asks for the next page
/// when it appears), a spinner while a page is on its way unless placeholders above it stand
/// for that page, "Couldn't load more · Retry", and at the end a short rule.
struct ListFooter: View {
    let feed: ListFeed
    var showsProgress = true

    @Environment(\.look) private var look

    var body: some View {
        ZStack {
            switch feed.footer {
            case .loading where showsProgress:
                ProgressView()
                    .accessibilityLabel(L10n.Localizable.LoadingView.Title.loading)
            case .more, .loading:
                Color.clear
            case .failed:
                ListLoadMoreFailedRow(retry: feed.retryNextPage)
            case .end:
                Capsule()
                    .fill(look.separator)
                    .frame(width: 36, height: 3)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: Self.minimumHeight)
        .loadsNextPage(of: feed)
    }

    /// The footer is this high at least, whatever it shows.
    static let minimumHeight: CGFloat = 50
}
