import EhCore
import SwiftUI

// MARK: - Folders

/// One favourites folder: its index (`0...9`, or `-1` for every folder), name, and count when known.
nonisolated struct LibraryFolder: Identifiable, Equatable, Sendable {
    let index: Int
    let name: String
    let count: Int?

    var id: Int { index }
}

extension UserStore {
    var libraryFolders: [LibraryFolder] {
        (0...9).map { index in
            LibraryFolder(index: index, name: favoriteFolderName(index), count: favoriteFolderCounts[index])
        }
    }

    var shortLibraryFolders: [LibraryFolder] {
        [LibraryFolder(index: -1, name: L10n.Localizable.Library.all, count: favoriteTotalCount)] + libraryFolders
    }

    func favoriteFolderName(_ index: Int) -> String {
        guard index != -1 else { return L10n.Localizable.Library.All.title }
        return customFavoriteCategoryName(index: index)
            ?? L10n.Localizable.Struct.User.FavoriteCategory.default("\(index)")
    }
}

// MARK: - Ledger Typography & Rows

extension View {
    /// Ledger's small capitals across Index, gallery pages, and search; VoiceOver reads original case.
    func ledgerSmallCaps(_ color: Color? = nil) -> some View {
        modifier(LedgerSmallCaps(color: color))
    }

    func ledgerBarTitle(
        _ title: String?, titleHeight: CGFloat = 40, isAlwaysVisible: Bool = false
    ) -> some View {
        modifier(LedgerBarTitle(title: title, titleHeight: titleHeight, isAlwaysVisible: isAlwaysVisible))
    }
}

private struct LedgerSmallCaps: ViewModifier {
    let color: Color?
    @Environment(\.look) private var look

    func body(content: Content) -> some View {
        content
            .font(.caption2.bold())
            .tracking(0.9)
            .textCase(.uppercase)
            .foregroundStyle(color ?? look.secondaryLabel)
    }
}

struct LedgerTitle: View {
    let title: String
    let isCompact: Bool

    @ScaledMetric private var pageSize: CGFloat
    @Environment(\.look) private var look

    init(_ title: String, size: CGFloat = 36, isCompact: Bool = false) {
        self.title = title
        self.isCompact = isCompact
        _pageSize = ScaledMetric(wrappedValue: size, relativeTo: .largeTitle)
    }

    var body: some View {
        Text(title)
            .font(isCompact ? .title.bold() : .system(size: pageSize, weight: .bold))
            .lookTitleDesign()
            .foregroundStyle(look.label)
            .lineLimit(1)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct LedgerBarTitle: ViewModifier {
    let title: String?
    let isAlwaysVisible: Bool

    @ScaledMetric private var titleHeight: CGFloat
    @State private var isPastTitle = false
    @Environment(\.look) private var look

    init(title: String?, titleHeight: CGFloat, isAlwaysVisible: Bool) {
        self.title = title
        self.isAlwaysVisible = isAlwaysVisible
        _titleHeight = ScaledMetric(wrappedValue: titleHeight, relativeTo: .largeTitle)
    }

    func body(content: Content) -> some View {
        if let title {
            let threshold = titleHeight
            content
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    geometry.contentOffset.y + geometry.contentInsets.top > threshold
                } action: { _, isPast in
                    isPastTitle = isPast
                }
                .navigationTitle(title)
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        let isVisible = isAlwaysVisible || isPastTitle
                        Text(title)
                            .font(.headline)
                            .lookTitleDesign()
                            .foregroundStyle(look.label)
                            .opacity(isVisible ? 1 : 0)
                            .animation(.easeInOut(duration: 0.15), value: isVisible)
                            .accessibilityHidden(!isVisible)
                    }
                }
        } else {
            content
        }
    }
}

struct LedgerLine: View, Equatable {
    enum Mark: Equatable {
        case symbol(String)
        case folder(Int)
        case allFolders
    }

    let mark: Mark
    let title: String
    var value: String?
    var isSyntax = false
    var showsChevron = true

    @ScaledMetric(relativeTo: .title3) private var markWidth = LedgerLine.markWidth
    @Environment(\.look) private var look
    @Environment(\.dynamicTypeSize) private var typeSize

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.mark == rhs.mark && lhs.title == rhs.title && lhs.value == rhs.value
            && lhs.isSyntax == rhs.isSyntax && lhs.showsChevron == rhs.showsChevron
    }

    static let markWidth: CGFloat = 24
    static let markSpacing: CGFloat = 13
    static let largestMarkSize = DynamicTypeSize.accessibility1

    static func markColumn(_ scaledWidth: CGFloat) -> CGFloat {
        min(scaledWidth, markWidth * 1.6)
    }

    var body: some View {
        HStack(spacing: Self.markSpacing) {
            markView
                .dynamicTypeSize(...Self.largestMarkSize)
                .frame(width: Self.markColumn(markWidth))
            Text(title)
                .font(isSyntax ? .footnote : .body)
                .fontDesign(isSyntax ? look.syntaxDesign : nil)
                .foregroundStyle(look.label)
                .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                .layoutPriority(isSyntax ? 0 : 1)
            Spacer(minLength: 8)
            if let value {
                Text(value)
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(look.secondaryLabel)
                    .lineLimit(1)
                    .layoutPriority(isSyntax ? 1 : 0)
            }
            if showsChevron {
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(look.tertiaryLabel)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var markView: some View {
        switch mark {
        case .symbol(let name):
            Image(systemName: name)
                .font(.title3)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
        case .folder(let index):
            LedgerFolderSwatch(color: FolderColor.color(forFolder: index))
        case .allFolders:
            LedgerFolderSwatch(color: look.tertiaryLabel)
        }
    }
}

struct LedgerFolderSwatch: View {
    let color: Color

    var body: some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(color)
            .frame(width: 10, height: 10)
            .accessibilityHidden(true)
    }
}

struct LedgerRowButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = 0
    var ground: Color?
    @Environment(\.look) private var look

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        configuration.label
            .contentShape(shape)
            .background {
                if let ground { shape.fill(ground) }
                if configuration.isPressed { shape.fill(look.fill3) }
            }
    }
}

struct LedgerFolderCell: View, Equatable {
    let folder: LibraryFolder
    let open: () -> Void

    @Environment(\.look) private var look
    @Environment(\.dynamicTypeSize) private var typeSize

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.folder == rhs.folder
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        Button(action: open) {
            HStack(spacing: 8) {
                LedgerFolderSwatch(color: FolderColor.color(forFolder: folder.index))
                Text(folder.name)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(look.label)
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                Spacer(minLength: 4)
                if let count = folder.count {
                    Text(count.formatted())
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(look.secondaryLabel)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 44)
            .overlay { shape.strokeBorder(look.separator, lineWidth: 0.5) }
        }
        .buttonStyle(LedgerRowButtonStyle(cornerRadius: 11, ground: look.raised))
        .accessibilityElement(children: .combine)
    }
}
