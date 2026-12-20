import EhCore
import EhFeatures
import Observation
import SwiftUI

// MARK: - Viewport, Frozen Box & Controls Layer

@Observable
final class ReaderViewport {
    var bottomInset: CGFloat = 0 {
        didSet {
            let has = bottomInset > 0
            if has != hasBottomInset { hasBottomInset = has }
        }
    }
    private(set) var hasBottomInset = false
    var coveredBottom: CGFloat = 0
    @ObservationIgnored var wipeDivider: ReaderWipeDividerState?
}

/// Non-observable hit zone and drag callbacks shared between `ReaderTranslationWipe` and the engine frame.
final class ReaderWipeDividerState {
    var lineX: CGFloat = 0
    var verticalRange: ClosedRange<CGFloat> = 0...0
    var handleYRange: ClosedRange<CGFloat> = 0...0
    var onBegan: ((CGFloat) -> Void)?
    var onChanged: ((CGFloat) -> Void)?
    var onEnded: (() -> Void)?

    func contains(point: CGPoint, halfWidth: CGFloat) -> Bool {
        abs(point.x - lineX) <= halfWidth
            && verticalRange.contains(point.y)
            && !handleYRange.contains(point.y)
    }
}

/// Non-observable cache box used by hidden reader controls to freeze their last rendered values
/// without registering SwiftUI `@Observable` subscriptions while `isShown == false`.
final class ReaderFrozenBox<Value> {
    var value: Value
    init(_ value: Value) { self.value = value }
}

struct ReaderControlsLayer<Content: View>: View {
    let isShown: Bool
    var spacing: CGFloat?
    @ViewBuilder let content: Content

    var body: some View {
        GlassGroup(spacing: spacing) { content }
            .opacity(isShown ? 1 : 0)
            .allowsHitTesting(isShown)
            .accessibilityHidden(!isShown)
    }
}

nonisolated enum ReaderMetrics {
    static let closeSize: CGFloat = 44
    static let edgeInset: CGFloat = Tokens.Spacing.large
    static let topInset: CGFloat = Tokens.Spacing.xSmall
}

nonisolated struct ReaderScreenShape: Equatable {
    var isLandscape = false
    private var safeBottom: CGFloat = 0

    init() {}

    init(_ geometry: GeometryProxy) {
        isLandscape = geometry.size.width > geometry.size.height
        safeBottom = geometry.safeAreaInsets.bottom
    }

    func bottom(inset: CGFloat) -> CGFloat { max(safeBottom - inset, inset) }
}

// MARK: - ReaderCloseControl & Destination Sheets

struct ReaderCloseControl: View {
    @Environment(\.dismiss) private var dismiss
    @State private var dismissals = 0

    var body: some View {
        Button {
            dismissals += 1
            dismiss()
        } label: {
            Image(systemName: "xmark")
                .font(.title3.weight(.semibold))
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .frame(width: ReaderMetrics.closeSize, height: ReaderMetrics.closeSize)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.Localizable.Common.close)
        .walkIdentifier("reader.close")
        .accessibilityShowsLargeContentViewer {
            Label(L10n.Localizable.Common.close, systemImage: "xmark")
        }
        .glassSurface(in: .circle, isInteractive: true)
        .sensoryFeedback(.impact(weight: .light), trigger: dismissals)
    }
}

extension View {
    func readerDestinationSheets(_ model: ReaderModel) -> some View {
        modifier(ReaderDestinationSheets(model: model))
    }
}

private struct ReaderDestinationSheets: ViewModifier {
    @Bindable var model: ReaderModel
    @Environment(SettingsStore.self) private var settings
    @Environment(\.look) private var look

    func body(content: Content) -> some View {
        content
            .sheet(item: $model.destination) { destination in
                switch destination {
                case .settings:
                    ReaderSettingsSheet(showsLandscapeSetting: model.showsLandscapeSetting)
                        .lookEnvironment(look, accent: settings.accentColor)
                case .share(let file):
                    ActivityView(items: [file])
                        .presentationDetents([.medium, .large])
                case .translationDownload:
                    ReaderTranslationDownloadSheet(translation: model.translation) { model.destination = nil }
                        .lookEnvironment(look, accent: settings.accentColor)
                case .translationSettings:
                    ReaderTranslationDownloadSheet(translation: model.translation, startsInSettings: true) {
                        model.destination = nil
                    }
                    .lookEnvironment(look, accent: settings.accentColor)
                }
            }
            .modifier(ReaderTranslationNote(model: model))
            #if DEBUG
            .onAppear(perform: openSampleDownloadSheet)
            #endif
    }

    #if DEBUG
    private func openSampleDownloadSheet() {
        guard UserDefaults.standard.bool(forKey: "ReaderTranslationDownloadSheet"), model.destination == nil else {
            return
        }
        if model.translationAvailability == .unavailable {
            model.destination = .translationDownload
        } else if !model.translation.isOn {
            model.toggleTranslation()
        }
    }
    #endif
}

// MARK: - Shared Controls Primitives (AutoPlay, PagePosition, Spreads, TranslationSlot)

struct ReaderAutoPlayMenu<Label: View>: View {
    let model: ReaderModel
    var isShown = true
    let select: (ReaderAutoPlayPolicy) -> Void
    @ViewBuilder let label: (_ policy: ReaderAutoPlayPolicy) -> Label

    @State private var frozen = ReaderFrozenBox(ReaderAutoPlayPolicy.off)

    var body: some View {
        let policy: ReaderAutoPlayPolicy
        if isShown {
            let fresh = model.autoPlay
            frozen.value = fresh
            policy = fresh
        } else {
            policy = frozen.value
        }
        let selection = Binding(get: { policy }, set: { select($0) })
        return Menu {
            Section(L10n.Localizable.Reader.autoplay) {
                Picker(L10n.Localizable.Reader.autoplay, selection: selection) {
                    ForEach(ReaderAutoPlayPolicy.allCases) { choice in
                        Text(choice.localizedName).tag(choice)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
        } label: {
            label(policy)
        }
        .accessibilityLabel(L10n.Localizable.Reader.autoplay)
        .accessibilityValue(policy.intervalName)
    }
}

struct ReaderPagePosition: Equatable {
    let page: Int
    let pageCount: Int
    let isAtEnd: Bool

    init(page: Int, pageCount: Int, isAtEnd: Bool) {
        self.page = min(max(page, 1), max(pageCount, 1))
        self.pageCount = pageCount
        self.isAtEnd = isAtEnd
    }

    init(model: ReaderModel) {
        self.init(page: model.sliderPage, pageCount: model.pageCount, isAtEnd: model.isAtEnd)
    }

    var long: String {
        isAtEnd ? L10n.Localizable.Reader.end : L10n.Localizable.Reader.Page.of(page, pageCount)
    }

    func long(spreadEndingAt last: Int) -> String {
        guard !isAtEnd else { return L10n.Localizable.Reader.end }
        let last = min(last, pageCount)
        return last > page ? L10n.Localizable.Reader.Pages.of(page, last, pageCount) : long
    }

    var current: String { isAtEnd ? L10n.Localizable.Reader.end : "\(page)" }
    var total: String { "\(pageCount)" }
}

struct ReaderSpreads: Equatable {
    let offersDualPage: Bool
    private let isDualPage: Bool
    private let exceptCover: Bool

    init(isLandscape: Bool, settings: SettingsStore) {
        offersDualPage = isLandscape && settings.readingDirection != .vertical
        isDualPage = offersDualPage && settings.enablesDualPageMode
        exceptCover = settings.exceptCover
    }

    func text(for position: ReaderPagePosition) -> String {
        guard isDualPage, !position.isAtEnd else { return position.long }
        let layout = ReaderSpreadLayout(pageCount: position.pageCount, isDualPage: true, exceptCover: exceptCover)
        let pages = layout.pages(inSpread: layout.spreadIndex(forPage: position.page))
        let first = ReaderPagePosition(page: pages.lowerBound, pageCount: position.pageCount, isAtEnd: false)
        return first.long(spreadEndingAt: pages.upperBound)
    }
}

struct ReaderTranslationSlot<Content: View>: View {
    let availability: ReaderTranslationAvailability
    var dimsItself = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        switch availability {
        case .unavailable: EmptyView()
        case .needsModels, .installing, .ready: content()
        case .notCapable: content().opacity(dimsItself ? 1 : ReaderTranslationDimming.opacity)
        }
    }
}

nonisolated enum ReaderTranslationDimming {
    static let opacity = 0.4

    static func opacity(for availability: ReaderTranslationAvailability) -> Double {
        if case .notCapable = availability { opacity } else { 1 }
    }
}
