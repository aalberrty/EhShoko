import EhCore
import EhFeatures
import EhModels
import SwiftUI

struct LogsScreen: View {
    @State private var model = LogsModel()
    @Environment(StackRouter.self) private var stack
    @Environment(\.look) private var look

    var body: some View {
        Group {
            if model.logs.isEmpty {
                if model.loadingState.isLoading { LoadingStateView() } else { EmptyStateView() }
            } else {
                List {
                    ForEach(model.logs) { log in
                        Button { stack.push(.settings(.log(log.file))) } label: {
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
                        .swipeActions {
                            Button(role: .destructive) { Task { await model.delete(log) } } label: {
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
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await model.openLogsFolder() } } label: {
                    Label(L10n.Localizable.LogsView.Title.logs, systemImage: "folder.badge.gearshape")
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
    @Environment(\.look) private var look

    init(file: LogFile) { _model = State(initialValue: LogDetailModel(file: file)) }

    var body: some View {
        Group {
            if let error = model.loadingState.failed {
                ErrorStateView(error: error) { Task { await model.load() } }
            } else if model.lines.isEmpty {
                if model.loadingState.isLoading { LoadingStateView() } else { EmptyStateView() }
            } else {
                let total = model.lines.count
                let startIndex = max(total - visibleCount, 0)
                List {
                    if startIndex > 0 {
                        Button { visibleCount = min(visibleCount + Self.pageSize, total) } label: {
                            HStack {
                                Label(L10n.Localizable.List.Action.more, systemImage: "arrow.up.circle")
                                Spacer()
                                Text(L10n.Localizable.Common.Value.records("\(startIndex)"))
                                    .font(.caption).foregroundStyle(look.secondaryLabel)
                            }
                            .contentShape(.rect)
                        }
                        .settingsRow()
                    }
                    ForEach(startIndex..<total, id: \.self) { index in
                        Text(verbatim: "\(index + 1). \(model.lines[index])")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(look.label)
                            .textSelection(.enabled)
                            .padding(.vertical, Tokens.Spacing.xSmall)
                            .settingsRow()
                    }
                }
                .settingsFormStyle()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(look.surface)
        .navigationTitle(model.file.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { ShareLink(item: model.file.url) } }
        .task { await model.load() }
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

    var body: some View {
        Form {
            Section {
                linkRows([Entry(AppConst.Contact.Link.gitHub, AppConst.Contact.Text.gitHub)])
            } header: { LargeSubtitleFallback { credits.textCase(nil) } }
            .settingsRow()
            Section {
                linkRows([Entry(
                    AppConst.SpecialThanks.Link.ehTagTranslation, AppConst.SpecialThanks.Text.ehTagTranslation
                )])
            } header: { Text(L10n.Localizable.AboutView.Section.Title.specialThanks).settingsSectionHeader() }
            .settingsRow()
            Section {
                linkRows([
                    Entry(AppConst.Acknowledgement.Link.grdb, AppConst.Acknowledgement.Text.grdb),
                    Entry(AppConst.Acknowledgement.Link.kanna, AppConst.Acknowledgement.Text.kanna),
                    Entry(AppConst.Acknowledgement.Link.kingfisher, AppConst.Acknowledgement.Text.kingfisher),
                    Entry(AppConst.Acknowledgement.Link.swiftGen, AppConst.Acknowledgement.Text.swiftGen),
                    Entry(AppConst.Acknowledgement.Link.sfSafeSymbols, AppConst.Acknowledgement.Text.sfSafeSymbols),
                    Entry(
                        AppConst.Acknowledgement.Link.swiftDependencies,
                        AppConst.Acknowledgement.Text.swiftDependencies
                    ),
                    Entry(AppConst.Acknowledgement.Link.swiftyOpenCC, AppConst.Acknowledgement.Text.swiftyOpenCC)
                ])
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
