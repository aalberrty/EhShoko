import EhCore
import EhDatabase
import EhFeatures
import EhModels
import SwiftUI

private typealias MenuTitles = L10n.Localizable.DetailView.ContextMenu.Button

// MARK: - Ledger Ruled Primitives

struct LedgerRule: View {
    enum Axis { case horizontal, vertical }
    var axis: Axis = .horizontal

    @Environment(\.look) private var look
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let thickness = 1 / max(displayScale, 1)
        switch axis {
        case .horizontal: Rectangle().fill(look.separator).frame(height: thickness)
        case .vertical: Rectangle().fill(look.separator).frame(width: thickness)
        }
    }
}

struct LedgerRuledTable<Item: Identifiable, Cell: View>: View {
    let items: [Item]
    let columns: Int
    @ViewBuilder let cell: (Item) -> Cell

    var body: some View {
        let rows = Array(stride(from: 0, to: items.count, by: max(columns, 1)))
        VStack(spacing: 0) {
            ForEach(rows, id: \.self) { start in
                LedgerRule()
                HStack(alignment: .top, spacing: 0) {
                    ForEach(0..<columns, id: \.self) { column in
                        if column > 0 { LedgerRule(axis: .vertical) }
                        Group {
                            if start + column < items.count {
                                cell(items[start + column])
                            } else {
                                Color.clear
                            }
                        }
                        .padding(.leading, column > 0 ? 12 : 0)
                        .padding(.trailing, column < columns - 1 ? 12 : 0)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            LedgerRule()
        }
    }
}

struct LedgerLabelledCell<Value: View>: View {
    let label: String
    @ViewBuilder let value: Value

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).ledgerSmallCaps().lineLimit(1)
            value
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct LedgerSectionHeading<Trailing: View>: View {
    let title: String
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).lookSectionHeader()
            Spacer(minLength: 12)
            trailing.font(.subheadline)
        }
    }
}

// MARK: - LedgerGalleryTags

/// Ledger's ruled tag lines: one `TagText` per namespace with link-based search/vote actions.
struct LedgerGalleryTags: View {
    let model: GalleryDetailModel

    @Environment(SettingsStore.self) private var settings
    @Environment(StackRouter.self) private var stack: StackRouter?
    @Environment(\.onTint) private var onTint
    @State private var isVoting = false
    @State private var menuChip: DetailTagChip?
    @State private var searchHaptic = DetailTagSearchHaptic()

    var body: some View {
        let rows = model.tagRows
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                LedgerSectionHeading(
                    title: L10n.Localizable.Gallery.Tags.count(model.totalTagCount)
                ) {
                    if model.isLoggedIn { voteButton }
                }
                .padding(.bottom, isVoting ? 4 : 6)
                if isVoting {
                    Text(L10n.Localizable.Gallery.Tags.voteHint)
                        .font(.caption)
                        .foregroundStyle(.tint)
                        .padding(.bottom, 6)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    LedgerTagRowView(model: model, row: row, rowIndex: index)
                        .equatable()
                }
            }
            .environment(\.openURL, OpenURLAction { url in
                guard let chip = LedgerTagLink.chip(for: url, in: rows) else { return .systemAction }
                if isVoting {
                    menuChip = chip
                } else {
                    searchHaptic.fire()
                    stack?.push(.search(keyword: chip.searchKeyword))
                }
                return .handled
            })
            .confirmationDialog(
                menuChip.map { chipText($0) } ?? "",
                isPresented: Binding(get: { menuChip != nil }, set: { if !$0 { menuChip = nil } }),
                titleVisibility: .visible, presenting: menuChip
            ) { chip in
                ForEach(chip.votes) { vote in
                    Button(vote.title) { model.voteTag(chip, vote: vote.id) }
                }
                if settings.translatesTags, let detail = chip.detail {
                    Button(MenuTitles.detail) { model.showTagDetail(detail) }
                }
            }
            .detailTagSearchHaptic(searchHaptic)
            .sensoryFeedback(.selection, trigger: isVoting)
            .onChange(of: model.isLoggedIn) { _, isLoggedIn in
                if !isLoggedIn { isVoting = false }
            }
        }
    }

    private var voteButton: some View {
        Button {
            withAnimation(.snappy) { isVoting.toggle() }
        } label: {
            Text(isVoting ? L10n.Localizable.EhSettingView.ToolbarItem.Button.done : L10n.Localizable.Gallery.Tags.vote)
                .fontWeight(isVoting ? .semibold : .regular)
                .foregroundStyle(isVoting ? AnyShapeStyle(onTint) : AnyShapeStyle(.tint))
                .padding(.horizontal, isVoting ? 10 : 0)
                .padding(.vertical, isVoting ? 3 : 0)
                .background { if isVoting { Capsule().fill(.tint) } }
                .hitAreaOutset(HitArea.shortWord)
        }
        .buttonStyle(.plain)
        .hitAreaOutsetReturned(HitArea.shortWord)
        .accessibilityAddTraits(isVoting ? .isSelected : [])
    }

    private func chipText(_ chip: DetailTagChip) -> String {
        let translation = settings.translatesTags ? model.translation(for: chip) : nil
        return chip.content.chipText(translation: translation, showsImages: false)
    }
}

/// Isolates per-row tag translation lookups so vote-mode toggles and tag taps skip untouched rows.
private struct LedgerTagRowView: View, Equatable {
    let model: GalleryDetailModel
    let row: DetailTagRow
    let rowIndex: Int

    @Environment(SettingsStore.self) private var settings

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.model === rhs.model && lhs.row == rhs.row && lhs.rowIndex == rhs.rowIndex
    }

    var body: some View {
        let translations = translations(of: row)
        LedgerRule()
        LedgerTagLine(
            row: row, rowIndex: rowIndex, translations: translations,
            showsImages: settings.showsImagesInTags
        )
        .equatable()
        .padding(.vertical, 8)
        .contextMenu { detailMenu(translations: translations) }
    }

    @ViewBuilder
    private func detailMenu(translations: [String: TagTranslationDisplay]) -> some View {
        if settings.translatesTags {
            let chips = row.chips.filter { $0.detail != nil }
            if !chips.isEmpty {
                Section(MenuTitles.detail) {
                    ForEach(chips) { chip in
                        if let detail = chip.detail {
                            Button(
                                chip.content.chipText(
                                    translation: translations[chip.translationKey], showsImages: false
                                ),
                                systemImage: "doc.richtext"
                            ) {
                                model.showTagDetail(detail)
                            }
                        }
                    }
                }
            }
        }
    }

    private func translations(of row: DetailTagRow) -> [String: TagTranslationDisplay] {
        guard settings.translatesTags else { return [:] }
        return row.chips.reduce(into: [:]) { result, chip in
            result[chip.translationKey] = model.translation(for: chip)
        }
    }
}

private struct LedgerTagLine: View, Equatable {
    let row: DetailTagRow
    let rowIndex: Int
    let translations: [String: TagTranslationDisplay]
    let showsImages: Bool

    @Environment(\.look) private var look
    @Environment(\.lookTint) private var tint
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption2) private var smallCapsColumn: CGFloat = 80

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.row == rhs.row && lhs.rowIndex == rhs.rowIndex
            && lhs.translations == rhs.translations && lhs.showsImages == rhs.showsImages
    }

    var body: some View {
        let name = row.tag.namespace?.localizedName ?? row.tag.rawNamespace
        let color = (row.tag.namespace ?? .other).markColor
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: Tokens.Spacing.xSmall) {
                namespaceLabel(name, color: color, inColumn: false)
                tagsText
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: Tokens.Spacing.medium) {
                namespaceLabel(name, color: color, inColumn: true)
                tagsText
            }
        }
    }

    private func namespaceLabel(_ name: String, color: Color, inColumn: Bool) -> some View {
        Text(name)
            .font(.caption2.bold())
            .tracking(0.8)
            .textCase(.uppercase)
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .frame(width: inColumn ? smallCapsColumn : nil, alignment: .leading)
    }

    private var tagsText: some View {
        Text(attributedLine)
            .font(.subheadline)
            .lineSpacing(3)
            .foregroundStyle(look.label)
            .tint(look.label)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var attributedLine: AttributedString {
        var line = AttributedString()
        var separator = AttributedString("\u{00A0}· ")
        separator.swiftUI.foregroundColor = look.tertiaryLabel
        for (index, chip) in row.chips.enumerated() {
            if index > 0 { line += separator }
            let url = LedgerTagLink.url(row: rowIndex, chip: index)
            let label = chip.content.chipText(
                translation: translations[chip.translationKey], showsImages: showsImages
            )
            var run = AttributedString(label)
            run.link = url
            if chip.content.isWeak {
                run.swiftUI.foregroundColor = look.secondaryLabel
                run.swiftUI.underlineStyle = Text.LineStyle(pattern: .dash)
            }
            line += run
            if chip.content.isVotedUp || chip.content.isVotedDown {
                var mark = AttributedString(chip.content.isVotedUp ? "\u{00A0}↑" : "\u{00A0}↓")
                mark.swiftUI.foregroundColor = chip.content.isVotedUp ? tint : .red
                mark.swiftUI.font = .caption.weight(.bold)
                line += mark
            }
        }
        return line
    }
}

private enum LedgerTagLink {
    static let scheme = "ledger-tag"

    static func url(row: Int, chip: Int) -> URL? {
        URL(string: "\(scheme):\(row).\(chip)")
    }

    static func chip(for url: URL, in rows: [DetailTagRow]) -> DetailTagChip? {
        guard url.scheme == scheme else { return nil }
        let parts = url.absoluteString.dropFirst(scheme.count + 1).split(separator: ".").compactMap { Int($0) }
        guard parts.count == 2, rows.indices.contains(parts[0]), rows[parts[0]].chips.indices.contains(parts[1])
        else { return nil }
        return rows[parts[0]].chips[parts[1]]
    }
}
