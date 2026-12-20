import EhCore
import EhFeatures
import EhModels
import SwiftUI

// MARK: - Field Bar & Scope Menu

extension View {
    func searchFieldBar(@ViewBuilder _ content: () -> some View) -> some View {
        scrollDismissesKeyboard(.interactively)
            .bottomBar(spacing: 0) { SearchFieldBar(content: content()) }
    }

    func searchListRow(insets: EdgeInsets, separator: SearchRowSeparator) -> some View {
        listRowInsets(insets)
            .listRowBackground(Color.clear)
            .listRowSeparator(separator == .none ? .hidden : .automatic, edges: .top)
            .listRowSeparator(separator == .below ? .automatic : .hidden, edges: .bottom)
    }
}

private struct SearchFieldBar<Content: View>: View {
    let content: Content

    var body: some View {
        GlassGroup(spacing: 8) {
            HStack(spacing: 8) { content }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

private enum SearchFieldControl {
    static let height: CGFloat = 52
    static func size(scaled: CGFloat) -> CGFloat { min(scaled, 64) }
}

struct SearchFieldCapsule<Leading: View, Field: View>: View {
    @ViewBuilder let leading: Leading
    @ViewBuilder let field: Field
    @ScaledMetric(relativeTo: .body) private var height = SearchFieldControl.height

    var body: some View {
        HStack(spacing: 6) {
            leading.dynamicTypeSize(...DynamicTypeSize.accessibility1)
            field
        }
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .frame(maxWidth: .infinity, minHeight: SearchFieldControl.size(scaled: height))
        .glassSurface(in: .capsule, isInteractive: true)
    }
}

struct SearchFieldCircleButton: View {
    let systemImage: String
    let title: String
    var showsDot = false
    let action: () -> Void

    @ScaledMetric(relativeTo: .body) private var height = SearchFieldControl.height
    @Environment(\.look) private var look
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let size = SearchFieldControl.size(scaled: height)
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(isEnabled ? look.label : look.tertiaryLabel)
                .frame(width: size, height: size)
                .overlay(alignment: .topTrailing) {
                    if showsDot {
                        Circle().fill(.orange).frame(width: 9, height: 9).padding(size * 0.2)
                    }
                }
                .contentShape(.circle)
        }
        .buttonStyle(.glassPress)
        .glassSurface(in: .circle, isInteractive: true)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityLabel(title)
        .accessibilityShowsLargeContentViewer { Label(title, systemImage: systemImage) }
    }
}

struct SearchFiltersButton: View {
    let model: SearchSurfaceModel

    @Environment(FilterStore.self) private var filterStore

    var body: some View {
        let summary = model.scope.filterRange.map { FilterSummary(filterStore[$0]) }
        let narrowing = summary.flatMap { $0.isDefault ? nil : $0.longText }
        SearchFieldCircleButton(
            systemImage: "line.3.horizontal.decrease",
            title: L10n.Localizable.ToolbarItem.Button.filters,
            showsDot: narrowing != nil
        ) {
            model.root.showFilters()
        }
        .accessibilityValue(narrowing ?? "")
        .disabled(model.scope.filterRange == nil)
    }
}

struct SearchScopeMenu: View {
    @Bindable var model: SearchSurfaceModel
    @Environment(\.look) private var look
    @Environment(\.lookTint) private var tint

    var body: some View {
        let isNarrowed = model.scope != .everywhere
        Menu {
            Picker(selection: $model.scope) {
                ForEach(SearchScope.allCases, id: \.self) { scope in
                    option(scope).tag(scope)
                }
            } label: {
                EmptyView()
            }
        } label: {
            HStack(spacing: 2) {
                Image(systemName: model.scope.systemImage)
                    .contentTransition(.symbolEffect(.replace))
                Image(systemName: "chevron.down").font(.caption2.weight(.bold))
            }
            .foregroundStyle(isNarrowed ? tint : look.secondaryLabel)
            .frame(minWidth: 32, minHeight: 44)
            .contentShape(.rect)
            .accessibilityHidden(true)
        }
        .accessibilityLabel(L10n.Localizable.Search.scope)
        .accessibilityValue(model.scope.localizedName)
        .sensoryFeedback(.selection, trigger: model.scope)
    }

    @ViewBuilder
    private func option(_ scope: SearchScope) -> some View {
        if model.isAvailable(scope) {
            Label(scope.localizedName, systemImage: scope.systemImage)
        } else {
            Label {
                Text(scope.localizedName)
                Text(L10n.Localizable.Search.Scope.signin)
            } icon: {
                Image(systemName: scope.systemImage)
            }
            .selectionDisabled()
        }
    }
}

// MARK: - Idle Shelves & Hint

struct QuickSearchChips: View {
    let keywords: [SearchKeyword]
    let height: CGFloat
    let ground: Color
    let margin: CGFloat

    @State private var taps = 0
    @Environment(\.searchFieldController) private var field
    @Environment(\.look) private var look

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 8) {
                ForEach(keywords, id: \.self) { keyword in
                    Button {
                        taps += 1
                        field.search(keyword.keyword)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "bookmark").foregroundStyle(.tint).accessibilityHidden(true)
                            Text(keyword.title).lookSyntaxDesign().foregroundStyle(look.label)
                        }
                        .font(.footnote)
                        .lineLimit(1)
                        .padding(.leading, 10)
                        .padding(.trailing, 13)
                        .frame(minHeight: height)
                        .background(ground, in: .capsule)
                        .padding(.vertical, (44 - height) / 2)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.cardPress)
                }
            }
        }
        .scrollIndicators(.hidden)
        .contentMargins(.horizontal, margin, for: .scrollContent)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
    }
}

struct RecentlySeenCovers: View {
    let galleries: [Gallery]
    @State private var taps = 0
    @Environment(\.openGallery) private var openGallery
    private static let cover = CGSize(width: 62, height: 89)

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 10) {
                ForEach(galleries) { gallery in
                    Button {
                        taps += 1
                        openGallery(gallery, from: .recentlySeen)
                    } label: {
                        CoverImage(url: gallery.coverURL, size: Self.cover, cornerRadius: 8)
                            .galleryZoomSource(gallery.gid, from: .recentlySeen)
                    }
                    .buttonStyle(.cardPress)
                    .accessibilityLabel(gallery.trimmedTitle)
                }
            }
        }
        .scrollIndicators(.hidden)
        .contentMargins(.horizontal, 20, for: .scrollContent)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
    }
}

struct SearchHint: View {
    @Environment(\.look) private var look

    var body: some View {
        Text(L10n.Localizable.Search.hint)
            .font(.subheadline)
            .foregroundStyle(look.secondaryLabel)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, 40)
    }
}
