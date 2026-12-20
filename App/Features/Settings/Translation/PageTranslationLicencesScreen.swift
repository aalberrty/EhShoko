import EhCore
import EhFeatures
import EhModels
import SwiftUI

/// For every model of the catalog its credits, then the notices that licences ask to go with
/// every copy: those of the three fonts translated pages are lettered in. Names, authors and
/// legal texts are data and are not translated; the labels are.
struct PageTranslationLicencesScreen: View {
    @Bindable var model: PageTranslationSettingsModel

    var body: some View {
        let credits = model.credits
        let notices = model.notices
        List {
            ForEach(Array(credits.enumerated()), id: \.element.id) { index, credit in
                CreditSection(
                    credit: credit,
                    header: index == 0 ? L10n.Localizable.Settings.Translation.models : nil
                ) {
                    Task { await model.showLicence(of: credit.id) }
                }
                .equatable()
            }
            ForEach(Array(notices.enumerated()), id: \.element.id) { index, notice in
                NoticeSection(notice: notice, header: index == 0 ? "Fonts" : nil)
                    .equatable()
            }
        }
        .settingsFormStyle()
        .navigationTitle(L10n.Localizable.Settings.Translation.licences)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $model.licence) { licence in
            LicenceSheet(licence: licence)
        }
        .task { await model.loadNotices() }
    }
}

/// Long texts wrap: a licence can be a sentence, an author ten names.
private struct CreditSection: View, Equatable {
    let credit: PageTranslationModelCredit
    var header: String?
    let showLicenceFile: () -> Void

    @Environment(\.look) private var look

    private typealias Credit = L10n.Localizable.Settings.Translation.Credit

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.credit == rhs.credit && lhs.header == rhs.header
    }

    var body: some View {
        let details = credit.credit
        Section {
            VStack(alignment: .leading, spacing: Tokens.Spacing.xxSmall) {
                Text(verbatim: details.name)
                    .font(.headline)
                    .foregroundStyle(look.label)
                if let role = credit.choice?.role {
                    Text(role.title)
                        .font(.footnote)
                        .foregroundStyle(look.secondaryLabel)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            CreditLine(label: Credit.author, value: details.author)
            Link(destination: details.source) {
                CreditLine(
                    label: Credit.source, value: details.source.absoluteString,
                    isLink: true, accessory: "arrow.up.forward"
                )
            }
            licenceRow(details)
            if let changes = details.changes {
                CreditLine(label: Credit.changes, value: changes)
            }
            if details.nonCommercial {
                Label(Credit.nc, systemImage: "exclamationmark.circle")
                    .foregroundStyle(look.label)
            }
        } header: {
            if let header { Text(header).settingsSectionHeader() }
        }
        .settingsRow()
    }

    /// Opens the file that came with the model when it is installed, else the licence's own
    /// page.
    @ViewBuilder
    private func licenceRow(_ details: ArtifactCredit) -> some View {
        if credit.hasLicenceFile {
            Button(action: showLicenceFile) {
                CreditLine(
                    label: Credit.licence, value: details.licence,
                    isLink: true, accessory: "chevron.forward"
                )
            }
        } else {
            Link(destination: details.licenceText) {
                CreditLine(
                    label: Credit.licence, value: details.licence,
                    isLink: true, accessory: "arrow.up.forward"
                )
            }
        }
    }
}

private struct CreditLine: View {
    let label: String
    let value: String
    var isLink = false
    var accessory: String?

    @Environment(\.look) private var look

    var body: some View {
        HStack(spacing: Tokens.Spacing.small) {
            VStack(alignment: .leading, spacing: Tokens.Spacing.xxSmall) {
                Text(label)
                    .font(.footnote)
                    .foregroundStyle(look.secondaryLabel)
                Text(verbatim: value)
                    .foregroundStyle(isLink ? AnyShapeStyle(.tint) : AnyShapeStyle(look.label))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let accessory {
                Image(systemName: accessory)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(look.tertiaryLabel)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

private struct NoticeSection: View, Equatable {
    let notice: PageTranslationNotice
    var header: String?

    @Environment(\.look) private var look

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.notice == rhs.notice && lhs.header == rhs.header
    }

    var body: some View {
        Section {
            Text(verbatim: notice.name)
                .font(.headline)
                .foregroundStyle(look.label)
                .accessibilityAddTraits(.isHeader)
            if let copyright = notice.copyright {
                Text(verbatim: copyright)
                    .font(.footnote)
                    .foregroundStyle(look.label)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(verbatim: notice.text)
                .font(.caption.monospaced())
                .foregroundStyle(look.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
        } header: {
            if let header { Text(verbatim: header).settingsSectionHeader() }
        }
        .settingsRow()
    }
}

private struct LicenceSheet: View {
    let licence: LicenceText

    @Environment(\.dismiss) private var dismiss
    @Environment(\.look) private var look

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(verbatim: licence.text)
                    .font(.footnote.monospaced())
                    .foregroundStyle(look.label)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .background(look.surface)
            .navigationTitle(Text(verbatim: licence.name))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    SheetConfirmButton { dismiss() }
                }
            }
        }
    }
}
