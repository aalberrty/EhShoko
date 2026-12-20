import Dependencies
import EhCore
import EhFeatures
import SwiftUI

private typealias Strings = L10n.Localizable.Reader.Translate
private typealias Download = L10n.Localizable.Translation.Download

// MARK: - Translation Mark & Accessibility Modifiers

struct ReaderTranslationMark: View {
    @Environment(\.lookTint) private var tint
    static let size: CGFloat = 7

    var body: some View {
        Circle()
            .fill(tint)
            .frame(width: Self.size, height: Self.size)
            .accessibilityHidden(true)
    }
}

extension View {
    func readerTranslationMark(_ isShown: Bool) -> some View {
        overlay(alignment: .topTrailing) {
            if isShown {
                ReaderTranslationMark()
                    .offset(x: ReaderTranslationMark.size / 2, y: -ReaderTranslationMark.size / 2)
            }
        }
    }

    func readerTranslateAccessibility(_ accessibility: ReaderTranslateAccessibility) -> some View {
        accessibilityLabel(accessibility.label)
            .accessibilityValue(accessibility.value)
    }
}

// MARK: - Translation Text & Accessibility

extension ReaderTranslationDisplayMode {
    var localizedName: String {
        switch self {
        case .original: Strings.original
        case .translated: Strings.translated
        case .compare: Strings.compare
        }
    }
}

extension ReaderTranslationStatus {
    var text: String? {
        switch self {
        case .gettingReady: Strings.Status.preparing
        case .translating(let page): Strings.Status.translating(page)
        case .failed(let page): Strings.Status.failed(page)
        case .translated, .nothingToDraw: nil
        }
    }

    var offersRetry: Bool {
        if case .failed = self { true } else { false }
    }

    var isWorking: Bool {
        switch self {
        case .gettingReady, .translating: true
        case .translated, .nothingToDraw, .failed: false
        }
    }

    static var longWaitText: String { Strings.Status.Preparing.longWait }
    static var retryTitle: String { L10n.Localizable.ErrorView.Button.retry }
}

extension ReaderTranslationAvailability {
    var installingText: String? {
        guard case .installing(let progress) = self else { return nil }
        guard let progress else { return Strings.Status.preparing }
        return Strings.Status.downloading(progress.completedBytes.byteText, progress.totalBytes.byteText)
    }

    var downloadFraction: Double? {
        guard case .installing(let progress?) = self else { return nil }
        return progress.fraction
    }
}

struct ReaderTranslateAccessibility: Equatable {
    let isOn: Bool
    let pagesTranslatedBefore: Int
    let availability: ReaderTranslationAvailability

    var label: String { L10n.Localizable.Reader.translate }

    var value: String {
        var parts = [isOn ? Strings.A11y.on : Strings.A11y.off]
        if let cached = Self.cachedText(pagesTranslatedBefore) { parts.append(cached) }
        if let installing = availability.installingText { parts.append(installing) }
        if case .notCapable = availability {
            parts.append(L10n.Localizable.Settings.Translation.Status.unavailable(PageTranslationDevice.name))
        }
        return parts.joined(separator: ", ")
    }

    static func cachedText(_ count: Int) -> String? {
        switch count {
        case ...0: nil
        case 1: Strings.A11y.Cached.one
        default: Strings.A11y.cached(count)
        }
    }
}

// MARK: - Announcements & Device Refusal Note

struct ReaderTranslationAnnouncements: View {
    let translation: ReaderTranslationModel

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onChange(of: translation.failedPagesOnScreen) { old, new in
                guard UIAccessibility.isVoiceOverRunning, let page = new.first(where: { !old.contains($0) }) else {
                    return
                }
                AccessibilityNotification.Announcement(Strings.Status.failed(page)).post()
            }
            .onChange(of: translation.isGettingReadyLong) { _, isLong in
                guard isLong, UIAccessibility.isVoiceOverRunning else { return }
                AccessibilityNotification.Announcement(ReaderTranslationStatus.longWaitText).post()
            }
    }
}

struct ReaderTranslationNote: ViewModifier {
    @Bindable var model: ReaderModel

    func body(content: Content) -> some View {
        content.alert(
            Strings.unavailable(PageTranslationDevice.name),
            isPresented: Binding(
                get: { model.translationNote != nil },
                set: { if !$0 { model.translationNote = nil } }
            ),
            presenting: model.translationNote
        ) { _ in
            Button(Download.openSettings) {
                model.translationNote = nil
                model.destination = .translationSettings
            }
            Button(L10n.Localizable.Common.close, role: .cancel) {}
        } message: { refusal in
            Text(refusal.noteText)
        }
    }
}

// MARK: - Download Sheet & Panel

extension ReaderTranslationDownloadContent.Action {
    var title: String {
        switch self {
        case .download(let bytes): Download.start(bytes.byteText)
        case .pause: Download.pause
        case .resume: Download.resume
        case .retry: L10n.Localizable.ErrorView.Button.retry
        case .openSettings: Download.openSettings
        case .keepReading: Download.keepReading
        }
    }
}

extension ReaderTranslationDownloadContent.Line {
    var text: String {
        switch self {
        case .progress(let progress): progress.text
        case .paused(let progress): progress.pausedText
        case .stopped: Download.failed
        case .ready: ModelSetState.ready.statusText
        }
    }
}

extension ReaderTranslationDownloadContent.Detail {
    var text: String {
        switch self {
        case .offline: Download.offline
        case .preparing: Download.preparing
        case .noSource: Download.noSource
        case .noSpace(let needed, let available): Download.noSpace(needed.byteText, available.byteText)
        case .checksumMismatch: Download.checksum
        case .checking(let activity): activity.text
        case .notCapable(let refusal): refusal.noteText
        }
    }
}

extension Duration {
    var downloadRemainingText: String {
        Download.remaining(formatted(.units(allowed: [.hours, .minutes], width: .abbreviated, maximumUnitCount: 2)))
    }
}

struct ReaderTranslationDownloadSheet: View {
    let translation: ReaderTranslationModel
    let startsInSettings: Bool
    let close: () -> Void

    @State private var router = StackRouter()
    @State private var model = ReaderTranslationDownloadModel(store: .forDownloadSheet())
    @State private var detent: PresentationDetent

    init(translation: ReaderTranslationModel, startsInSettings: Bool = false, close: @escaping () -> Void) {
        self.translation = translation
        self.startsInSettings = startsInSettings
        self.close = close
        _detent = State(initialValue: startsInSettings ? .large : .medium)
    }

    var body: some View {
        NavigationStack(path: $router.path) {
            Group {
                if startsInSettings {
                    SettingsDestination(route: .pageTranslation)
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                SheetCloseButton(action: close)
                            }
                        }
                } else {
                    ReaderTranslationDownloadPanel(model: model, translation: translation, close: close)
                        .toolbarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                SheetCloseButton(action: close)
                            }
                        }
                }
            }
            .navigationDestination(for: Route.self) { route in
                if case .settings(let settingsRoute) = route {
                    SettingsDestination(route: settingsRoute)
                }
            }
        }
        .environment(router)
        .presentationDetents(startsInSettings ? [.large] : [.medium, .large], selection: $detent)
        .onChange(of: router.isAtRoot) { _, isAtRoot in
            if !isAtRoot { detent = .large }
        }
        .task {
            #if DEBUG
            await PageTranslationSample.prepare()
            #endif
            guard !startsInSettings else { return }
            await model.load()
        }
    }
}

extension PageTranslationModelStore {
    static func forDownloadSheet() -> PageTranslationModelStore {
        #if DEBUG
        if let store = PageTranslationSample.sampleStore { return store }
        #endif
        @Dependency(\.pageTranslationModelStore) var store
        return store
    }
}

struct ReaderTranslationDownloadPanel: View {
    let model: ReaderTranslationDownloadModel
    let translation: ReaderTranslationModel
    let close: () -> Void

    @Environment(StackRouter.self) private var router
    @Environment(\.look) private var look
    @Environment(\.onTint) private var onTint
    @State private var actionHaptic = 0

    var body: some View {
        let content = model.content
        ScrollView {
            VStack(spacing: 0) {
                header
                if content.isIndeterminate || content.fraction != nil || content.line != nil {
                    progress(content).padding(.top, Tokens.Spacing.xLarge)
                }
                if let detail = content.detail {
                    Text(detail.text)
                        .font(.footnote)
                        .foregroundStyle(look.secondaryLabel)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, Tokens.Spacing.small)
                }
                buttons(content).padding(.top, Tokens.Spacing.xLarge)
                footnotes.padding(.top, Tokens.Spacing.medium)
            }
            .padding(.horizontal, Tokens.Spacing.xLarge + Tokens.Spacing.xSmall)
            .padding(.top, Tokens.Spacing.small)
            .padding(.bottom, Tokens.Spacing.large)
        }
        .scrollBounceBehavior(.basedOnSize)
        .sensoryFeedback(.impact(weight: .light), trigger: actionHaptic)
        .onChange(of: content, initial: true) { model.noteProgress() }
        .onChange(of: model.isReady) { _, isReady in
            if isReady, router.isAtRoot { close() }
        }
    }

    private var header: some View {
        VStack(spacing: Tokens.Spacing.small) {
            Image(systemName: "translate")
                .font(.largeTitle)
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
                .foregroundStyle(look.label)
                .frame(width: 64, height: 64)
                .background(look.fill, in: .rect(cornerRadius: 20, style: .continuous))
                .padding(.bottom, Tokens.Spacing.xSmall)
                .accessibilityHidden(true)
            Text(Download.title(PageTranslationDevice.name))
                .font(.title2.bold())
                .foregroundStyle(look.label)
                .accessibilityAddTraits(.isHeader)
            Text(Download.body)
                .font(.subheadline)
                .foregroundStyle(look.secondaryLabel)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func progress(_ content: ReaderTranslationDownloadContent) -> some View {
        VStack(spacing: Tokens.Spacing.small) {
            if content.isIndeterminate {
                ProgressView()
                    .frame(maxWidth: .infinity)
            } else if let fraction = content.fraction {
                ProgressView(value: fraction).progressViewStyle(.linear)
            }
            if content.line != nil || (content.isTransferring && model.timeLeft != nil) {
                HStack(alignment: .firstTextBaseline) {
                    if let line = content.line {
                        Text(line.text).monospacedDigit().foregroundStyle(look.label)
                    }
                    Spacer(minLength: Tokens.Spacing.small)
                    if content.isTransferring, let timeLeft = model.timeLeft {
                        Text(timeLeft.downloadRemainingText).monospacedDigit().foregroundStyle(look.secondaryLabel)
                    }
                }
                .font(.footnote)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func buttons(_ content: ReaderTranslationDownloadContent) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Tokens.Spacing.small + Tokens.Spacing.xxSmall) {
                buttonRow(content, prominentFirst: false)
            }
            VStack(spacing: Tokens.Spacing.small + Tokens.Spacing.xxSmall) {
                buttonRow(content, prominentFirst: true)
            }
        }
        .controlSize(.large)
        .buttonBorderShape(.capsule)
    }

    @ViewBuilder
    private func buttonRow(_ content: ReaderTranslationDownloadContent, prominentFirst: Bool) -> some View {
        if prominentFirst { prominentButton(content.primary) }
        if let secondary = content.secondary {
            Button { perform(secondary) } label: { buttonLabel(secondary) }.buttonStyle(.bordered)
        }
        if !prominentFirst { prominentButton(content.primary) }
    }

    private func prominentButton(_ action: ReaderTranslationDownloadContent.Action) -> some View {
        let isDisabled: Bool = if case .download = action { !model.store.isConnected } else { false }
        return Button { perform(action) } label: { buttonLabel(action) }
            .buttonStyle(.borderedProminent)
            .foregroundStyle(onTint)
            .disabled(isDisabled)
    }

    private func buttonLabel(_ action: ReaderTranslationDownloadContent.Action) -> some View {
        Text(action.title)
            .fontWeight(.semibold)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .frame(maxWidth: .infinity)
    }

    private var footnotes: some View {
        VStack(spacing: Tokens.Spacing.small) {
            if translation.isWaitingForModels { Text(Download.footer) }
            if model.includesNonCommercial { Text(Download.nc) }
        }
        .font(.footnote)
        .foregroundStyle(look.secondaryLabel)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func perform(_ action: ReaderTranslationDownloadContent.Action) {
        switch action {
        case .openSettings: router.push(.settings(.pageTranslation))
        case .keepReading: close()
        case .download, .pause, .resume, .retry:
            actionHaptic += 1
            model.perform(action)
        }
    }
}
