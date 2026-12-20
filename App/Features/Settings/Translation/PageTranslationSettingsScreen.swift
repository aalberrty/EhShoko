import EhCore
import EhFeatures
import EhModels
import SwiftUI

/// There is no switch for translation itself here: it is pressed in the reader.
///
/// Opening it reads nothing from disk on the main actor: the model asks the store to look at
/// its folder, which it does elsewhere, and the figures are a static table.
struct PageTranslationSettingsScreen: View {
    @State private var model = PageTranslationSettingsModel.forScreen()
    @State private var hud: HUDConfiguration?
    @Environment(\.look) private var look

    private typealias Strings = L10n.Localizable.Settings.Translation

    var body: some View {
        List {
            PageTranslationTopCard(model: model)
            modelsSection
            PageTranslationSoundEffectsSection(model: model)
            PageTranslationStorageSection(model: model)
            PageTranslationSourceSection(model: model)
            licencesSection
        }
        .settingsFormStyle()
        .navigationTitle(L10n.Localizable.Settings.translation)
        .navigationBarTitleDisplayMode(.inline)
        .hud($hud)
        .sensoryFeedback(.success, trigger: model.sourceSaveCount)
        .onChange(of: model.sourceSaveCount) { hud = .saved }
        .task {
            #if DEBUG
            await PageTranslationSample.prepare()
            #endif
            await model.load()
        }
    }

    private var modelsSection: some View {
        Section {
            ForEach(ModelRole.allCases, id: \.self) { role in
                NavigationLink(value: child(.choices(role))) {
                    LabeledContent {
                        Text(verbatim: model.current(role).displayName)
                    } label: {
                        Text(role.title).foregroundStyle(look.label)
                    }
                }
            }
        } header: {
            Text(Strings.models).settingsSectionHeader()
        }
        .settingsRow()
    }

    private var licencesSection: some View {
        Section {
            NavigationLink(value: child(.licences)) {
                Text(Strings.licences).foregroundStyle(look.label)
            }
        }
        .settingsRow()
    }

    private func child(_ destination: PageTranslationChildRoute.Destination) -> Route {
        .settings(.pageTranslationChild(PageTranslationChildRoute(parent: model, destination: destination)))
    }
}

extension PageTranslationSettingsModel {
    /// In debug builds launched with `-PageTranslationSample`, a model over the sample store.
    static func forScreen() -> PageTranslationSettingsModel {
        #if DEBUG
        if let model = PageTranslationSample.makeModel() { return model }
        #endif
        return PageTranslationSettingsModel()
    }
}

/// Where the current models stand and their one button (Download with the size, Pause, Resume
/// or Try again).
private struct PageTranslationTopCard: View {
    let model: PageTranslationSettingsModel

    @State private var actionTicks = 0
    @Environment(\.look) private var look
    /// Black on Wall's white tint in dark mode.
    @Environment(\.onTint) private var onTint

    var body: some View {
        let state = model.setState
        let isBusy = state == .preparing || state == .checking(.running)
        let headline = L10n.Localizable.Settings.Translation.headline(
            L10n.Localizable.Reader.Translate.target, PageTranslationDevice.name
        )
        Section {
            VStack(alignment: .leading, spacing: Tokens.Spacing.small) {
                Label {
                    Text(headline).font(.headline)
                } icon: {
                    Image(systemName: "translate")
                }
                .foregroundStyle(look.label)
                // The symbol is decoration: without this a list reads it as "Translate".
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(headline))
                .accessibilityAddTraits(.isHeader)
                HStack(spacing: Tokens.Spacing.small) {
                    Text(state.settingsStatusText)
                        .font(.subheadline)
                        .foregroundStyle(look.secondaryLabel)
                    if isBusy {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
                if let progress = state.progress {
                    ProgressView(value: progress.fraction)
                }
                if let detail = state.settingsDetail(isConnected: model.isConnected) {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(look.secondaryLabel)
                }
                if case .notCapable(let refusal) = state {
                    PageTranslationRefusalReasons(refusal: refusal)
                }
                if model.canCheckAgain {
                    Button(L10n.Localizable.Settings.Translation.Check.again) {
                        actionTicks += 1
                        model.checkAgain()
                    }
                    .buttonStyle(.bordered)
                    .padding(.top, Tokens.Spacing.xSmall)
                }
                if let action = model.topAction {
                    Button(action.title) {
                        actionTicks += 1
                        model.performTopAction()
                    }
                    .buttonStyle(.borderedProminent)
                    .foregroundStyle(onTint)
                    .padding(.top, Tokens.Spacing.xSmall)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, Tokens.Spacing.xSmall)
        } footer: {
            if state == .ready {
                Text(L10n.Localizable.Settings.Translation.readyHint).settingsFootnote()
            }
        }
        .settingsRow()
        .sensoryFeedback(.impact(weight: .light), trigger: actionTicks)
    }
}

private struct PageTranslationStorageSection: View {
    let model: PageTranslationSettingsModel

    @State private var isConfirmingClear = false
    @State private var deleteTicks = 0
    @State private var clearTicks = 0
    @Environment(\.look) private var look

    private typealias Storage = L10n.Localizable.Settings.Translation.Storage

    var body: some View {
        Section {
            LabeledContent {
                Text(model.installedBytes.byteText)
            } label: {
                Text(Storage.models(PageTranslationDevice.name)).foregroundStyle(look.label)
            }
            ForEach(model.installedModels) { installed in
                installedRow(installed)
            }
            PageTranslationDeleteAllButton(model: model) { deleteTicks += 1 }
            translatedPages
        } header: {
            Text(L10n.Localizable.Settings.Translation.storage).settingsSectionHeader()
        }
        .settingsRow()
        .sensoryFeedback(.impact(weight: .medium), trigger: deleteTicks)
        .sensoryFeedback(.success, trigger: clearTicks)
    }

    private func installedRow(_ installed: InstalledPageTranslationModel) -> some View {
        LabeledContent {
            Text(installed.bytes.byteText)
        } label: {
            Text(verbatim: installed.choice?.displayName ?? installed.name)
                .foregroundStyle(look.label)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(L10n.Localizable.ConfirmationDialog.Button.delete, systemImage: "trash", role: .destructive) {
                deleteTicks += 1
                Task { await model.delete(installed.id) }
            }
        }
    }

    @ViewBuilder
    private var translatedPages: some View {
        LabeledContent {
            if model.isClearingTranslatedPages || model.translatedPagesBytes == nil {
                ProgressView()
            } else if let bytes = model.translatedPagesBytes {
                Text(bytes.byteText)
            }
        } label: {
            Text(Storage.pages).foregroundStyle(look.label)
        }
        Button(Storage.clearPages) { isConfirmingClear = true }
            .disabled((model.translatedPagesBytes ?? 0) == 0 || model.isClearingTranslatedPages)
            .confirmationDialog(
                Storage.ClearPages.confirm, isPresented: $isConfirmingClear,
                titleVisibility: .visible
            ) {
                Button(L10n.Localizable.ConfirmationDialog.Button.clear, role: .destructive) {
                    Task {
                        await model.clearTranslatedPages()
                        clearTicks += 1
                    }
                }
            }
    }
}

/// Isolated from `PageTranslationStorageSection` so download byte-progress ticks only re-evaluate
/// this button's enabled state instead of the entire Storage section at 8–30 Hz.
private struct PageTranslationDeleteAllButton: View {
    let model: PageTranslationSettingsModel
    let onDelete: () -> Void
    @State private var isConfirming = false

    private typealias Storage = L10n.Localizable.Settings.Translation.Storage

    var body: some View {
        Button(Storage.deleteAll, role: .destructive) { isConfirming = true }
            .disabled(!model.canDeleteAll)
            .confirmationDialog(
                Storage.DeleteAll.message, isPresented: $isConfirming, titleVisibility: .visible
            ) {
                Button(L10n.Localizable.ConfirmationDialog.Button.delete, role: .destructive) {
                    onDelete()
                    Task { await model.deleteAll() }
                }
            }
    }
}

/// Optional: what is missing shows in the row (an address that cannot be a store, no token)
/// and, when no source offers the models at all, on the top card. The token is never shown
/// back.
private struct PageTranslationSourceSection: View {
    @Bindable var model: PageTranslationSettingsModel

    private enum Field: Hashable {
        case address, token
    }

    @State private var token = ""
    @State private var removeTicks = 0
    @FocusState private var focus: Field?
    @Environment(\.look) private var look

    private typealias Source = L10n.Localizable.Settings.Translation.Source

    var body: some View {
        Section {
            addressRow
            tokenRow
            if model.hasToken {
                Button(Source.removeToken, role: .destructive) {
                    removeTicks += 1
                    Task { await model.removeToken() }
                }
            }
        } header: {
            Text(L10n.Localizable.Settings.Translation.source).settingsSectionHeader()
        } footer: {
            Text(Source.footer).settingsFootnote()
        }
        .settingsRow()
        .animation(.default, value: model.hasToken)
        .sensoryFeedback(.impact(weight: .light), trigger: removeTicks)
        .onChange(of: focus) { previous, _ in
            switch previous {
            case .address: model.commitAddress()
            case .token: saveToken()
            case nil: break
            }
        }
        .onDisappear {
            model.commitAddress()
            saveToken()
        }
    }

    private var addressRow: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.xxSmall) {
            LabeledContent {
                TextField(Source.address, text: $model.addressDraft, prompt: Text(verbatim: "https://"))
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .multilineTextAlignment(.trailing)
                    .submitLabel(.done)
                    .focused($focus, equals: .address)
                    .onSubmit { model.commitAddress() }
            } label: {
                Text(Source.address).foregroundStyle(look.label)
            }
            if model.addressState == .invalid {
                // Inline, not a `Label`: a list puts a label's symbol in its icon column.
                Text("\(Image(systemName: "exclamationmark.triangle.fill")) \(Source.Address.invalid)")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
    }

    private var tokenRow: some View {
        LabeledContent {
            SecureField(
                Source.token, text: $token,
                prompt: model.hasToken
                    ? Text(verbatim: "••••••••")
                    : Text(L10n.Localizable.Struct.CookieValue.LocalizedString.none)
            )
            // VoiceOver would read the bullets of the prompt one by one.
            .accessibilityValue(model.hasToken && token.isEmpty ? Text(Source.Token.kept) : Text(verbatim: ""))
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .multilineTextAlignment(.trailing)
            .submitLabel(.done)
            .focused($focus, equals: .token)
            .onSubmit { saveToken() }
        } label: {
            Text(Source.token).foregroundStyle(look.label)
        }
    }

    /// Keeps what was typed and empties the field: the token is never shown back.
    private func saveToken() {
        let typed = token
        guard !typed.isEmpty else { return }
        token = ""
        Task { await model.saveToken(typed) }
    }
}
