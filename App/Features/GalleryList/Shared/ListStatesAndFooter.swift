import EhFeatures
import EhModels
import SwiftUI

// MARK: - List States

struct ListSignInState: View {
    enum Kind: Equatable, Sendable { case watched, favorites }

    let kind: Kind

    @Environment(AppRouter.self) private var appRouter
    @Environment(\.look) private var look
    @Environment(\.statusActionForm) private var actionForm
    @Environment(\.onTint) private var onTint
    @State private var requests = 0

    var body: some View {
        ViewThatFits(in: .vertical) {
            content(isScrolling: false)
            ScrollView { content(isScrolling: true) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: requests)
    }

    private func content(isScrolling: Bool) -> some View {
        VStack(spacing: Tokens.Spacing.large) {
            Image(systemName: kind == .watched ? "eye" : "heart")
                .font(.system(size: 32, weight: .medium))
                .foregroundStyle(look.secondaryLabel)
                .frame(width: 76, height: 76)
                .background(look.fill3, in: .circle)
                .accessibilityHidden(true)
            VStack(spacing: Tokens.Spacing.small) {
                Text(kind == .watched
                    ? L10n.Localizable.List.Signin.Watched.title : L10n.Localizable.List.Signin.Favorites.title)
                    .font(.title2.bold())
                    .fontDesign(look.titleDesign)
                    .foregroundStyle(look.label)
                if kind == .watched {
                    Text(L10n.Localizable.List.Signin.Watched.body)
                        .font(.subheadline)
                        .foregroundStyle(look.secondaryLabel)
                }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: Tokens.Spacing.medium) {
                signInButton(isScrolling: isScrolling)
                Button(L10n.Localizable.List.Signin.cookies) {
                    requests += 1
                    appRouter.presentSettings([.settings(.account)])
                }
                .font(.subheadline)
            }
            Text(L10n.Localizable.List.Signin.note)
                .font(.footnote)
                .foregroundStyle(look.tertiaryLabel)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, Tokens.Spacing.xxLarge)
        .padding(.vertical, Tokens.Spacing.xLarge)
        .frame(maxWidth: 440)
    }

    @ViewBuilder
    private func signInButton(isScrolling: Bool) -> some View {
        let button = Button {
            requests += 1
            appRouter.presentSignIn()
        } label: {
            Text(L10n.Localizable.NotLoginView.Button.login)
                .font(.headline)
                .padding(.horizontal, Tokens.Spacing.xLarge)
        }
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        if isScrolling || actionForm == .filled {
            button.buttonStyle(.borderedProminent).foregroundStyle(onTint)
        } else {
            button.glassProminentButtonStyle()
        }
    }
}

struct ListEmptyState: View {
    private let message: String
    private let filters: (() -> Void)?
    @Environment(\.look) private var look
    @Environment(\.statusActionForm) private var actionForm

    init(message: String = L10n.Localizable.List.empty, filters: (() -> Void)? = nil) {
        self.message = message
        self.filters = filters
    }

    var body: some View {
        ContentUnavailableView {
            Label {
                Text(message).fontDesign(look.titleDesign).foregroundStyle(look.label)
            } icon: {
                Image(systemName: "square.stack.3d.up.slash")
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(look.tertiaryLabel)
            }
        } actions: {
            if let filters {
                Button(
                    L10n.Localizable.ToolbarItem.Button.filters, systemImage: "line.3.horizontal.decrease",
                    action: filters
                )
                .statusSecondaryButtonStyle(actionForm)
                .buttonBorderShape(.capsule)
            }
        }
    }
}

struct ListFailedState: View {
    let error: AppError
    let retry: () -> Void
    var openHistory: (() -> Void)?
    @State private var taps = 0
    @Environment(\.look) private var look
    @Environment(\.statusActionForm) private var actionForm
    @Environment(\.onTint) private var onTint

    var body: some View {
        Group {
            if let openHistory, error.isNetworkError {
                ContentUnavailableView {
                    Label {
                        if let headline = error.headline {
                            Text(headline).fontDesign(look.titleDesign).foregroundStyle(look.label)
                        }
                    } icon: {
                        Image(systemName: error.symbol)
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(look.tertiaryLabel)
                    }
                } description: {
                    Text(error.alertText).foregroundStyle(look.secondaryLabel)
                } actions: {
                    let retryButton = Button(L10n.Localizable.ErrorView.Button.retry) {
                        taps += 1
                        retry()
                    }
                    switch actionForm {
                    case .glass: retryButton.glassProminentButtonStyle()
                    case .filled: retryButton.buttonStyle(.borderedProminent).foregroundStyle(onTint)
                    }
                    Button(L10n.Localizable.List.Offline.history) {
                        taps += 1
                        openHistory()
                    }
                    .statusSecondaryButtonStyle(actionForm)
                }
                .buttonBorderShape(.capsule)
            } else {
                ErrorStateView(
                    error: error,
                    retry: error.isRetryable ? { taps += 1; retry() } : nil
                )
            }
        }
        .sensoryFeedback(.impact(flexibility: .soft), trigger: taps)
    }
}

struct ListFindEmptyState: View {
    let query: String
    let clear: () -> Void

    var body: some View {
        EmptyStateView(
            title: L10n.Localizable.List.Find.empty(query),
            message: "",
            systemImage: "magnifyingglass",
            actionTitle: L10n.Localizable.List.Find.clear,
            action: clear
        )
    }
}

struct ListLoadMoreFailedRow: View {
    let retry: () -> Void
    @State private var taps = 0
    @Environment(\.look) private var look

    var body: some View {
        HStack(spacing: Tokens.Spacing.small) {
            Text(L10n.Localizable.List.More.failed).foregroundStyle(look.secondaryLabel)
            Text(verbatim: "·").foregroundStyle(look.tertiaryLabel).accessibilityHidden(true)
            Button {
                taps += 1
                retry()
            } label: {
                Text(L10n.Localizable.ErrorView.Button.retry).hitAreaOutset()
            }
            .buttonStyle(.borderless)
            .fontWeight(.semibold)
            .hitAreaOutsetReturned()
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, minHeight: 50)
        .accessibilityElement(children: .combine)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: taps)
    }
}

struct ListOfflineBanner: View {
    enum Form: Equatable, Sendable { case line(String?), card }

    let form: Form
    var isNetworkError: Bool?
    let retry: () -> Void
    @State private var taps = 0
    @Environment(\.look) private var look
    @Environment(\.onTint) private var onTint
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            switch form {
            case .line(let text):
                line(text ?? L10n.Localizable.List.Offline.title)
                    .font(.subheadline)
                    .padding(.horizontal, Tokens.Spacing.medium)
                    .frame(minHeight: 40)
                    .background(look.surface, in: .rect(cornerRadius: Tokens.Radius.chip, style: .continuous))
            case .card:
                VStack(alignment: .leading, spacing: Tokens.Spacing.small) {
                    Label(L10n.Localizable.List.Offline.title, systemImage: symbolName)
                        .font(.headline)
                        .foregroundStyle(look.label)
                    Text(L10n.Localizable.List.Offline.body)
                        .font(.subheadline)
                        .foregroundStyle(look.secondaryLabel)
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        taps += 1
                        retry()
                    } label: {
                        Text(L10n.Localizable.ErrorView.Button.retry)
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    .foregroundStyle(onTint)
                    .padding(.top, Tokens.Spacing.xSmall)
                }
                .padding(Tokens.Spacing.large)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    let shape = RoundedRectangle(cornerRadius: Tokens.Radius.chip * 1.5, style: .continuous)
                    shape.fill(look.surface).overlay { shape.fill(Color.orange.opacity(0.16)) }
                }
            }
        }
        .sensoryFeedback(.impact(flexibility: .soft), trigger: taps)
    }

    private var symbolName: String {
        if let isNetworkError { return isNetworkError ? "wifi.slash" : "exclamationmark.triangle" }
        if case .line(let text?) = form,
           text != L10n.Localizable.List.Offline.title,
           text != L10n.Localizable.List.Offline.short,
           text != L10n.Localizable.Gallery.offline {
            return "exclamationmark.triangle"
        }
        return "wifi.slash"
    }

    @ViewBuilder
    private func line(_ text: String) -> some View {
        let symbol = Image(systemName: symbolName).foregroundStyle(look.secondaryLabel).accessibilityHidden(true)
        let retryButton = Button {
            taps += 1
            retry()
        } label: {
            Text(L10n.Localizable.ErrorView.Button.retry).hitAreaOutset()
        }
        .buttonStyle(.borderless)
        .fontWeight(.semibold)
        .hitAreaOutsetReturned()
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: Tokens.Spacing.xSmall) {
                HStack(alignment: .firstTextBaseline, spacing: Tokens.Spacing.small) {
                    symbol
                    Text(text).foregroundStyle(look.label).fixedSize(horizontal: false, vertical: true)
                }
                retryButton
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, Tokens.Spacing.small)
        } else {
            HStack(spacing: Tokens.Spacing.small) {
                symbol
                Text(text).foregroundStyle(look.label).frame(maxWidth: .infinity, alignment: .leading)
                retryButton
            }
        }
    }
}

private extension View {
    @ViewBuilder
    func statusSecondaryButtonStyle(_ form: StatusActionForm) -> some View {
        switch form {
        case .glass: glassButtonStyle()
        case .filled: buttonStyle(.bordered)
        }
    }
}

extension AppError {
    var isNetworkError: Bool { self == .networkingFailed }
}

// MARK: - Phase State, Picker Toggles, Page Divider & Footer

struct ListPhaseState: View {
    let input: ListDesignInput
    var openHistory: (() -> Void)?

    var body: some View {
        switch input.feed.phase {
        case .signedOut(let kind): ListSignInState(kind: kind)
        case .empty: ListEmptyState(filters: filters)
        case .failed(let error): ListFailedState(error: error, retry: input.feed.retry, openHistory: openHistory)
        case .loading, .content: EmptyView()
        }
    }

    private var filters: (() -> Void)? {
        guard let summary = input.controls.menu.filterSummary, !summary.isDefault else { return nil }
        let perform = input.perform
        return { perform(.filters) }
    }
}

extension ListFeed.Phase {
    var replacesList: Bool {
        switch self {
        case .signedOut, .empty, .failed: true
        case .loading, .content: false
        }
    }
}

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

struct ListPageDivider: View {
    let page: Int
    @Environment(\.look) private var look

    var body: some View {
        HStack(spacing: 10) {
            Text(L10n.Localizable.List.Page.divider(page))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(look.secondaryLabel)
                .fixedSize()
            Rectangle().fill(look.separator).frame(height: 1).accessibilityHidden(true)
        }
        .accessibilityAddTraits(.isHeader)
    }
}

struct ListFooter: View {
    let feed: ListFeed
    var showsProgress = true
    @Environment(\.look) private var look

    static let minimumHeight: CGFloat = 50

    var body: some View {
        ZStack {
            switch feed.footer {
            case .loading where showsProgress:
                ProgressView().accessibilityLabel(L10n.Localizable.LoadingView.Title.loading)
            case .more, .loading:
                Color.clear
            case .failed:
                ListLoadMoreFailedRow(retry: feed.retryNextPage)
            case .end:
                Text(L10n.Localizable.List.end)
                    .font(.footnote)
                    .foregroundStyle(look.tertiaryLabel)
            }
        }
        .frame(maxWidth: .infinity, minHeight: Self.minimumHeight)
        .loadsNextPage(of: feed)
    }
}
