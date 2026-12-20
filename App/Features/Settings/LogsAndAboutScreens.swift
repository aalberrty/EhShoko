import Dependencies
import EhCore
import EhFeatures
import EhModels
import SwiftUI

struct LogsScreen: View {
    @State private var model = LogsModel()
    @State private var deleteCount = 0
    @Environment(\.look) private var look

    var body: some View {
        Group {
            if model.logs.isEmpty {
                if model.loadingState.isLoading {
                    LoadingStateView()
                } else {
                    EmptyStateView(
                        title: L10n.Localizable.LogsView.Empty.title,
                        message: "",
                        systemImage: "doc.text"
                    )
                }
            } else {
                List {
                    ForEach(model.logs) { log in
                        NavigationLink(value: Route.settings(.log(log.file))) {
                            VStack(alignment: .leading, spacing: Tokens.Spacing.xSmall) {
                                HStack {
                                    Text(log.file.name).font(.callout)
                                    Spacer()
                                    if log.file == model.latestLog {
                                        Label(L10n.Localizable.LogsView.Title.latest, systemImage: "checkmark.circle")
                                            .font(.caption).foregroundStyle(look.secondaryLabel)
                                            .symbolRenderingMode(.multicolor)
                                    }
                                }
                                HStack {
                                    if let dates = dateRange(for: log) {
                                        Text(verbatim: dates).bold()
                                    }
                                    Spacer()
                                    Text(L10n.Localizable.Common.Value.records("\(log.recordCount)"))
                                }
                                .font(.caption2).foregroundStyle(look.secondaryLabel).lineLimit(1)
                            }
                            .padding(.vertical, Tokens.Spacing.xSmall)
                            .accessibilityElement(children: .combine)
                        }
                        .foregroundStyle(look.label)
                        .settingsRow()
                        .contextMenu { ShareLink(item: log.file.url) }
                        .swipeActions(allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                deleteCount += 1
                                Task { await model.delete(log) }
                            } label: {
                                Label(L10n.Localizable.ConfirmationDialog.Button.delete, systemImage: "trash")
                            }
                        }
                    }
                }
                .settingsFormStyle()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(look.surface)
        .navigationTitle(L10n.Localizable.LogsView.Title.logs)
        .sensoryFeedback(.impact(weight: .medium), trigger: deleteCount)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await model.openLogsFolder() } } label: {
                    Label(L10n.Localizable.LogsView.Button.openFolder, systemImage: "folder.badge.gearshape")
                }
            }
        }
        .task { await model.load() }
        .refreshable { await model.load() }
    }

    private func dateRange(for log: LogSummary) -> String? {
        let first = log.firstDate?.isEmpty == false ? log.firstDate : nil
        let last = log.lastDate?.isEmpty == false ? log.lastDate : nil
        switch (first, last) {
        case let (first?, last?): return "\(first) - \(last)"
        case let (first?, nil): return first
        case let (nil, last?): return last
        case (nil, nil): return nil
        }
    }
}

struct LogDetailScreen: View {
    private static let pageSize = 500

    @State private var model: LogDetailModel
    @State private var visibleCount = pageSize
    @State private var loadEarlierCount = 0
    @State private var copyCount = 0
    @State private var searchText = ""
    @State private var hud: HUDConfiguration?
    @Dependency(\.clipboardClient) private var clipboard
    @Environment(\.look) private var look

    init(file: LogFile) { _model = State(initialValue: LogDetailModel(file: file)) }

    var body: some View {
        Group {
            if let error = model.loadingState.failed {
                ErrorStateView(error: error) { Task { await model.load() } }
            } else if model.lines.isEmpty {
                if model.loadingState.isLoading {
                    LoadingStateView()
                } else {
                    EmptyStateView(
                        title: L10n.Localizable.LogsView.Detail.empty,
                        message: "",
                        systemImage: "doc.text"
                    )
                }
            } else {
                entriesList
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(look.surface)
        .navigationTitle(model.file.name)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText)
        .hud($hud)
        .sensoryFeedback(.impact(weight: .light), trigger: loadEarlierCount)
        .sensoryFeedback(.success, trigger: copyCount)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    clipboard.copyText(model.lines.joined(separator: "\n"))
                    copyCount += 1
                    hud = .copiedToClipboard
                } label: {
                    Label(L10n.Localizable.ReadingView.ContextMenu.Button.copy, systemImage: "doc.on.doc")
                }
                .disabled(model.lines.isEmpty)
                ShareLink(item: model.file.url)
            }
        }
        .task { await model.load() }
    }

    @ViewBuilder
    private var entriesList: some View {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty {
            let total = model.lines.count
            let startIndex = max(total - visibleCount, 0)
            List {
                if startIndex > 0 {
                    Button {
                        visibleCount = min(visibleCount + Self.pageSize, total)
                        loadEarlierCount += 1
                    } label: {
                        HStack {
                            Label(L10n.Localizable.LogsView.Detail.loadEarlier, systemImage: "arrow.up.circle")
                            Spacer()
                            Text(L10n.Localizable.Common.Value.records("\(startIndex)"))
                                .font(.caption).foregroundStyle(look.secondaryLabel)
                        }
                        .contentShape(.rect)
                    }
                    .settingsRow()
                }
                ForEach(startIndex..<total, id: \.self) { index in
                    entryRow(index: index, line: model.lines[index])
                }
            }
            .settingsFormStyle()
        } else {
            let matches = model.lines.enumerated().filter { $0.element.localizedStandardContains(query) }
            if matches.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                List {
                    ForEach(matches.suffix(Self.pageSize), id: \.offset) { offset, line in
                        entryRow(index: offset, line: line)
                    }
                }
                .settingsFormStyle()
            }
        }
    }

    private func entryRow(index: Int, line: String) -> some View {
        Text(verbatim: "\(index + 1). \(line)")
            .font(.caption.weight(.medium))
            .foregroundStyle(look.label)
            .textSelection(.enabled)
            .padding(.vertical, Tokens.Spacing.xSmall)
            .settingsRow()
    }
}

struct AboutScreen: View {
    @Environment(\.look) private var look
    private typealias AppConst = L10n.Constant.App

    private struct Entry: Identifiable {
        let url: URL?
        let text: String
        var id: String { text }
        init(_ urlString: String, _ text: String) {
            self.text = text
            self.url = urlString.isEmpty ? nil : URL(string: urlString)
        }
    }

    private static let contactEntries = [
        Entry(AppConst.Contact.Link.gitHub, AppConst.Contact.Text.gitHub)
    ]
    private static let specialThanksEntries = [
        Entry(AppConst.SpecialThanks.Link.ehTagTranslation, AppConst.SpecialThanks.Text.ehTagTranslation)
    ]
    private static let acknowledgementEntries = [
        Entry(AppConst.Acknowledgement.Link.grdb, AppConst.Acknowledgement.Text.grdb),
        Entry(AppConst.Acknowledgement.Link.kanna, AppConst.Acknowledgement.Text.kanna),
        Entry(AppConst.Acknowledgement.Link.kingfisher, AppConst.Acknowledgement.Text.kingfisher),
        Entry(AppConst.Acknowledgement.Link.swiftGen, AppConst.Acknowledgement.Text.swiftGen),
        Entry(AppConst.Acknowledgement.Link.sfSafeSymbols, AppConst.Acknowledgement.Text.sfSafeSymbols),
        Entry(AppConst.Acknowledgement.Link.swiftDependencies, AppConst.Acknowledgement.Text.swiftDependencies),
        Entry(AppConst.Acknowledgement.Link.swiftyOpenCC, AppConst.Acknowledgement.Text.swiftyOpenCC)
    ]

    var body: some View {
        Form {
            Section {
                linkRows(Self.contactEntries)
            } header: { LargeSubtitleFallback { credits.textCase(nil) } }
            .settingsRow()
            Section {
                linkRows(Self.specialThanksEntries)
            } header: { Text(L10n.Localizable.AboutView.Section.Title.specialThanks).settingsSectionHeader() }
            .settingsRow()
            Section {
                linkRows(Self.acknowledgementEntries)
            } header: { Text(L10n.Localizable.AboutView.Section.Title.acknowledgements).settingsSectionHeader() }
            .settingsRow()
        }
        .settingsFormStyle()
        .navigationTitle(L10n.Localizable.AboutView.Title.ehShoko)
        .largeSubtitle { credits }
    }

    private var credits: some View {
        Text(Bundle.main.appVersionString)
            .font(.caption2.bold())
            .foregroundStyle(look.secondaryLabel)
            .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func linkRows(_ entries: [Entry]) -> some View {
        ForEach(entries) { entry in
            if let url = entry.url {
                Link(destination: url) {
                    HStack {
                        Text(entry.text).fontWeight(.medium)
                        Spacer()
                        Image(systemName: "arrow.up.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(look.tertiaryLabel)
                            .accessibilityHidden(true)
                    }
                    .contentShape(.rect)
                }
                .foregroundStyle(look.label)
            } else {
                Text(entry.text).fontWeight(.medium).foregroundStyle(look.label)
            }
        }
    }
}
