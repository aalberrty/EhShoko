import EhCore
import EhFeatures
import EhModels
import SwiftUI
import UIKit

// MARK: - ReaderMoreButton & ReaderMenuGroups

struct ReaderMoreButton: UIViewRepresentable {
    let size: CGFloat
    let weight: UIImage.SymbolWeight
    let maximumTextSize: UIContentSizeCategory
    var order: UIContextMenuConfiguration.ElementOrder = .automatic
    let makeMenu: () -> [UIMenuElement]

    @Environment(\.look) private var look

    final class Coordinator {
        var makeMenu: () -> [UIMenuElement] = { [] }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIButton {
        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: "ellipsis")
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .body)
            .applying(UIImage.SymbolConfiguration(weight: weight))
        let button = UIButton(configuration: configuration)
        button.maximumContentSizeCategory = maximumTextSize
        button.showsMenuAsPrimaryAction = true
        button.preferredMenuElementOrder = order
        let coordinator = context.coordinator
        button.menu = UIMenu(children: [
            UIDeferredMenuElement.uncached { completion in
                MainActor.assumeIsolated { completion(coordinator.makeMenu()) }
            }
        ])
        button.accessibilityLabel = L10n.Localizable.List.Action.more
        return button
    }

    func updateUIView(_ button: UIButton, context: Context) {
        context.coordinator.makeMenu = makeMenu
        button.tintColor = look.uiLabel
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIButton, context: Context) -> CGSize? {
        CGSize(width: size, height: size)
    }
}

struct ReaderMenuGroups {
    let model: ReaderModel
    let settings: SettingsStore
    let offersDualPage: Bool

    private typealias Strings = L10n.Localizable.ReadingView.ToolbarItem

    func page(without excluded: ReaderImageAction? = nil) -> UIMenu {
        let page = model.currentPage
        let actions = model.imageActions(for: page).filter { $0 != excluded }
        return UIMenu(
            title: L10n.Localizable.Reader.Page.label(page), options: .displayInline,
            children: model.menuElements(for: actions, page: page)
        )
    }

    func options() -> UIMenu {
        var children = [
            action(
                L10n.Localizable.Reader.liveText, symbol: "text.viewfinder",
                isEnabled: ReaderLiveText.isSupported, isOn: model.isLiveTextEnabled
            ) { model, _ in model.isLiveTextEnabled.toggle() }
        ]
        if offersDualPage {
            children.append(action(
                Strings.Title.dualPageMode, symbol: "rectangle.split.2x1", isOn: settings.enablesDualPageMode
            ) { _, settings in settings.enablesDualPageMode.toggle() })
            children.append(action(
                Strings.Title.exceptTheCover, symbol: "book.closed",
                isEnabled: settings.enablesDualPageMode, isOn: settings.exceptCover
            ) { _, settings in settings.exceptCover.toggle() })
        }
        return group(children)
    }

    var retryFailed: UIAction {
        action(Strings.Button.retryAllFailedImages, symbol: "exclamationmark.arrow.triangle.2.circlepath") { model, _ in
            model.retryAllFailedImages()
        }
    }

    var reloadAll: UIAction {
        action(Strings.Button.reloadAllImages, symbol: "arrow.counterclockwise") { model, _ in model.reloadAllImages() }
    }

    func group(_ children: [UIMenuElement]) -> UIMenu {
        UIMenu(options: .displayInline, children: children)
    }

    func action(
        _ title: String, symbol: String? = nil, isEnabled: Bool = true, isOn: Bool = false,
        perform: @escaping (ReaderModel, SettingsStore) -> Void
    ) -> UIAction {
        UIAction(
            title: title, image: symbol.flatMap { UIImage(systemName: $0) },
            attributes: isEnabled ? [] : .disabled, state: isOn ? .on : .off
        ) { [weak model, settings] _ in
            if let model { perform(model, settings) }
        }
    }
}

extension ReaderModel {
    func menuElements(for actions: [ReaderImageAction], page: Int) -> [UIMenuElement] {
        actions.map { action in
            UIAction(title: action.localizedName, image: UIImage(systemName: action.symbolName)) { [weak self] _ in
                self?.perform(action, page: page)
            }
        }
    }
}

// MARK: - ReaderSliderRow (Observation-Gated when Hidden)

struct ReaderSliderRow: View {
    let model: ReaderModel
    let isReversed: Bool
    var isShown = true

    @Environment(\.look) private var look

    var body: some View {
        HStack(spacing: Tokens.Spacing.medium) {
            endLabel(isReversed ? model.pageCount : 1)
            ReaderSliderTrack(model: model, isReversed: isReversed, isShown: isShown)
            endLabel(isReversed ? 1 : model.pageCount)
        }
    }

    private func endLabel(_ page: Int) -> some View {
        Text(verbatim: "\(page)")
            .font(.caption.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(look.secondaryLabel)
            .fixedSize()
            .accessibilityHidden(true)
    }
}

struct ReaderSliderTrack: View {
    private struct Snapshot {
        var page = 1
        var pageCount = 1
        var spokenPosition = ""
    }

    let model: ReaderModel
    let isReversed: Bool
    var isShown = true

    @State private var frozen = ReaderFrozenBox(Snapshot())

    var body: some View {
        let shown: Snapshot
        if isShown {
            let fresh = Snapshot(
                page: model.sliderPage, pageCount: model.pageCount,
                spokenPosition: ReaderPagePosition(model: model).long
            )
            frozen.value = fresh
            shown = fresh
        } else {
            shown = frozen.value
        }
        return ReaderUISlider(
            page: shown.page, pageCount: shown.pageCount, isReversed: isReversed,
            spokenPosition: shown.spokenPosition,
            onEditingChanged: { model.sliderEditingChanged($0) },
            onChange: { model.setSliderPage($0) }
        )
    }
}

private struct ReaderUISlider: UIViewRepresentable {
    let page: Int
    let pageCount: Int
    let isReversed: Bool
    let spokenPosition: String
    let onEditingChanged: (Bool) -> Void
    let onChange: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UISlider {
        let slider = ReaderPageUISlider()
        slider.minimumValue = 1
        slider.accessibilityLabel = L10n.Localizable.Gallery.Figure.pages
        slider.semanticContentAttribute = .forceLeftToRight
        let coordinator = context.coordinator
        slider.addTarget(coordinator, action: #selector(Coordinator.touchDown), for: .touchDown)
        slider.addTarget(coordinator, action: #selector(Coordinator.valueChanged(_:)), for: .valueChanged)
        slider.addTarget(
            coordinator, action: #selector(Coordinator.touchUp),
            for: [.touchUpInside, .touchUpOutside, .touchCancel]
        )
        slider.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return slider
    }

    func updateUIView(_ slider: UISlider, context: Context) {
        context.coordinator.slider = self
        slider.maximumValue = Float(max(pageCount, 2))
        let transform: CGAffineTransform = isReversed ? CGAffineTransform(scaleX: -1, y: 1) : .identity
        if slider.transform != transform { slider.transform = transform }
        if !slider.isTracking, Int(slider.value.rounded()) != page {
            slider.setValue(Float(page), animated: false)
        }
        slider.accessibilityValue = spokenPosition
    }

    private final class ReaderPageUISlider: UISlider {
        override func accessibilityIncrement() { step(by: 1) }
        override func accessibilityDecrement() { step(by: -1) }
        private func step(by pages: Float) {
            setValue(value.rounded() + pages, animated: false)
            sendActions(for: .valueChanged)
        }
    }

    final class Coordinator: NSObject {
        var slider: ReaderUISlider?
        @objc func touchDown() { slider?.onEditingChanged(true) }
        @objc func valueChanged(_ control: UISlider) { slider?.onChange(Int(control.value.rounded())) }
        @objc func touchUp() { slider?.onEditingChanged(false) }
    }
}

// MARK: - ReaderThumbnailStrip (Observation-Gated when Hidden)

struct ReaderThumbnailStrip: View {
    private struct Snapshot {
        var pages: [Int] = []
        var current = 1
        var pageCount = 1
        var urls: [Int: URL] = [:]
    }

    let model: ReaderModel
    let length: Int
    let isReversed: Bool
    let width: CGFloat
    let currentWidth: CGFloat
    let outline: Color
    var outlineOffset: CGFloat = 0
    var othersOpacity: Double = 1
    var spacing: CGFloat = Tokens.Spacing.small
    var alignment: VerticalAlignment = .center
    var edgeBorder: Color?
    var isShown = true

    @State private var frozen = ReaderFrozenBox(Snapshot())

    var body: some View {
        let shown: Snapshot
        if isShown {
            let pages = model.previewStripPages
            var urls: [Int: URL] = [:]
            urls.reserveCapacity(pages.count)
            for page in pages { urls[page] = model.previewURLs[page] }
            let fresh = Snapshot(pages: pages, current: model.sliderPage, pageCount: model.pageCount, urls: urls)
            frozen.value = fresh
            shown = fresh
        } else {
            shown = frozen.value
        }
        return HStack(alignment: alignment, spacing: spacing) {
            ForEach(isReversed ? shown.pages.reversed() : shown.pages, id: \.self) { page in
                let isCurrent = page == shown.current
                ReaderThumbnail(
                    url: shown.urls[page], width: isCurrent ? currentWidth : width,
                    outline: isCurrent ? outline : nil, outlineOffset: outlineOffset,
                    opacity: isCurrent ? 1 : othersOpacity,
                    isInGallery: page >= 1 && page <= shown.pageCount, edgeBorder: edgeBorder
                )
                .equatable()
            }
        }
        .onChange(of: length, initial: true) { _, length in
            model.previewStripLength = length
        }
    }
}

struct ReaderThumbnail: View, Equatable {
    let url: URL?
    let width: CGFloat
    let outline: Color?
    let outlineOffset: CGFloat
    let opacity: Double
    let isInGallery: Bool
    var edgeBorder: Color?

    private static let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
    private static let outlineWidth: CGFloat = 2

    var body: some View {
        thumbnail
            .frame(width: width, height: width / Tokens.Aspect.preview)
            .clipShape(Self.shape)
            .overlay {
                if let edgeBorder, outline == nil {
                    Self.shape.strokeBorder(edgeBorder, lineWidth: 0.5)
                }
            }
            .overlay {
                if let outline {
                    Self.shape
                        .inset(by: -(outlineOffset + Self.outlineWidth / 2))
                        .stroke(outline, lineWidth: Self.outlineWidth)
                }
            }
            .opacity(isInGallery ? opacity : 0)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let url, let tile = CombinedPreviewURL.parse(url) {
            SpriteThumbnail(
                sheetURL: tile.plainURL,
                cropRect: CGRect(x: tile.offset, y: 0, width: tile.width, height: tile.height)
            )
        } else if let url {
            StandalonePreview(url: url, cornerRadius: 0)
        } else {
            ImagePlaceholder(aspectRatio: Tokens.Aspect.preview, style: isInGallery ? .activity : .plain)
        }
    }
}

/// Only observes `model.sliderPage` and `model.previewURLs` when `isShown == true`.
struct ReaderStripThumbnailLoader: View {
    let model: ReaderModel
    let isShown: Bool

    private struct Trigger: Equatable {
        let page: Int
        let knownThumbnails: Int
    }

    var body: some View {
        let trigger: Trigger? = isShown && model.pageCount > 1
            ? Trigger(page: model.sliderPage, knownThumbnails: model.previewURLs.count)
            : nil
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onChange(of: trigger, initial: true) { _, trigger in
                if trigger != nil { model.loadStripThumbnails() }
            }
    }
}
