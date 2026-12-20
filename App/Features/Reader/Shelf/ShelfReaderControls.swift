import EhCore
import EhFeatures
import EhModels
import SwiftUI

// MARK: - ShelfReaderControls

/// Shelf's floating reader controls: top bar and bottom panel in glass containers.
/// Dynamic observation (`sliderPage`, `previewURLs`, translation status) is gated behind `isShown`
/// so hidden controls perform zero work on page turns while staying mounted for smooth fade transitions.
struct ShelfReaderControls: View {
    let model: ReaderModel
    let viewport: ReaderViewport

    @Environment(SettingsStore.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shape = ReaderScreenShape()

    var body: some View {
        let isShown = model.showsPanel
        let slide = reduceMotion ? 0 : ShelfReaderMetrics.slide
        VStack(spacing: 0) {
            ReaderControlsLayer(isShown: isShown, spacing: ShelfReaderMetrics.topSpacing) {
                ShelfReaderTopBar(model: model, spreads: spreads, isShown: isShown)
            }
            .padding(.horizontal, ReaderMetrics.edgeInset)
            .padding(.top, ReaderMetrics.topInset)
            .offset(y: isShown ? 0 : -slide)

            Spacer(minLength: 0)

            ReaderControlsLayer(isShown: isShown) {
                ShelfReaderBottom(
                    model: model, isReversed: settings.readingDirection == .rightToLeft, isShown: isShown
                )
            }
            .frame(maxWidth: ShelfReaderMetrics.panelMaximumWidth)
            .padding(.horizontal, ShelfReaderMetrics.panelInset)
            .padding(.bottom, shape.bottom(inset: ShelfReaderMetrics.panelInset))
            .offset(y: isShown ? 0 : slide)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .ignoresSafeArea(.container, edges: .bottom)
        .onGeometryChange(for: ReaderScreenShape.self) { ReaderScreenShape($0) } action: { shape = $0 }
        .animation(.smooth(duration: 0.3), value: isShown)
        .background { ReaderStripThumbnailLoader(model: model, isShown: isShown) }
        .readerDestinationSheets(model)
    }

    private var spreads: ReaderSpreads {
        ReaderSpreads(isLandscape: shape.isLandscape, settings: settings)
    }
}

nonisolated enum ShelfReaderMetrics {
    static let topSpacing: CGFloat = 8
    static let panelInset: CGFloat = 12
    static let panelMaximumWidth: CGFloat = 560
    static let panelCornerRadius: CGFloat = 34
    static let slide: CGFloat = 40
}

// MARK: - Top Bar

private struct ShelfReaderTopBar: View {
    let model: ReaderModel
    let spreads: ReaderSpreads
    let isShown: Bool

    var body: some View {
        HStack(spacing: ShelfReaderMetrics.topSpacing) {
            ReaderCloseControl()
            ShelfReaderTitleCapsule(model: model, spreads: spreads, isShown: isShown)
            ShelfReaderActionGroup(model: model, offersDualPage: spreads.offersDualPage, isShown: isShown)
        }
    }
}

private struct ShelfReaderTitleCapsule: View {
    private struct Snapshot {
        var title = ""
        var subtitle = ""
    }

    let model: ReaderModel
    let spreads: ReaderSpreads
    let isShown: Bool

    @Environment(SettingsStore.self) private var settings
    @Environment(\.look) private var look
    @State private var frozen = ReaderFrozenBox(Snapshot())

    var body: some View {
        let shown: Snapshot
        if isShown {
            let fresh = Snapshot(
                title: model.shortTitle(prefersJapanese: settings.displaysJapaneseTitle),
                subtitle: spreads.text(for: ReaderPagePosition(model: model))
            )
            frozen.value = fresh
            shown = fresh
        } else {
            shown = frozen.value
        }
        return VStack(spacing: 1) {
            Text(shown.title)
                .font(.footnote.weight(.semibold))
                .fontDesign(look.titleDesign)
                .foregroundStyle(look.label)
            Text(shown.subtitle)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(look.secondaryLabel)
        }
        .lineLimit(1)
        .padding(.horizontal, Tokens.Spacing.large)
        .padding(.vertical, Tokens.Spacing.xSmall)
        .frame(maxWidth: .infinity, minHeight: ReaderMetrics.closeSize)
        .glassSurface(in: .capsule)
        .accessibilityElement(children: .combine)
    }
}

private struct ShelfReaderActionGroup: View {
    private struct Snapshot {
        var hasImage = false
        var isAtEnd = false
    }

    let model: ReaderModel
    let offersDualPage: Bool
    let isShown: Bool

    @Environment(SettingsStore.self) private var settings
    @Environment(\.look) private var look
    @State private var frozen = ReaderFrozenBox(Snapshot())

    var body: some View {
        let shown: Snapshot
        if isShown {
            let fresh = Snapshot(hasImage: model.currentPageHasImage, isAtEnd: model.isAtEnd)
            frozen.value = fresh
            shown = fresh
        } else {
            shown = frozen.value
        }
        let canShare = shown.isAtEnd ? model.gallery.galleryURL != nil : shown.hasImage
        return HStack(spacing: 0) {
            Button(action: share) {
                Image(systemName: "square.and.arrow.up")
                    .foregroundStyle(canShare ? look.label : look.tertiaryLabel)
                    .frame(width: ReaderMetrics.closeSize, height: ReaderMetrics.closeSize)
                    .contentShape(.rect)
            }
            .disabled(!canShare)
            .accessibilityLabel(L10n.Localizable.ReadingView.ContextMenu.Button.share)
            .accessibilityShowsLargeContentViewer {
                Label(L10n.Localizable.ReadingView.ContextMenu.Button.share, systemImage: "square.and.arrow.up")
            }
            ReaderMoreButton(
                size: ReaderMetrics.closeSize, weight: .medium, maximumTextSize: .extraExtraExtraLarge
            ) { [model, settings, offersDualPage] in
                let groups = ReaderMenuGroups(model: model, settings: settings, offersDualPage: offersDualPage)
                return [
                    groups.page(without: .share),
                    groups.options(),
                    groups.group([groups.retryFailed, groups.reloadAll]),
                ]
            }
        }
        .buttonStyle(.plain)
        .font(.body.weight(.medium))
        .foregroundStyle(look.label)
        .glassSurface(in: .capsule, isInteractive: true)
    }

    private func share() {
        if model.isAtEnd {
            if let url = model.gallery.galleryURL {
                model.destination = .share(url)
            }
        } else {
            model.perform(.share, page: model.currentPage)
        }
    }
}

// MARK: - Bottom Panel & Buttons

private struct ShelfReaderBottom: View {
    let model: ReaderModel
    let isReversed: Bool
    let isShown: Bool

    var body: some View {
        ShelfReaderPanel(model: model, isReversed: isReversed, isShown: isShown)
            .overlay(alignment: .top) {
                ShelfTranslationCapsuleSlot(model: model, isShown: isShown)
                    .alignmentGuide(.top) { $0[.bottom] + Tokens.Spacing.medium }
            }
    }
}

private struct ShelfReaderPanel: View {
    let model: ReaderModel
    let isReversed: Bool
    let isShown: Bool

    @Environment(\.lookTint) private var tint
    private static let shape = RoundedRectangle(cornerRadius: ShelfReaderMetrics.panelCornerRadius, style: .continuous)
    private static let padding = EdgeInsets(top: 12, leading: 14, bottom: 10, trailing: 14)

    var body: some View {
        let hasStrip = model.pageCount > 1
        VStack(spacing: 0) {
            if hasStrip {
                ReaderThumbnailStrip(
                    model: model, length: 9, isReversed: isReversed,
                    width: 36, currentWidth: 45, outline: tint, outlineOffset: 1.5,
                    othersOpacity: 0.72, spacing: 6, isShown: isShown
                )
                .fixedSize()
                .frame(maxWidth: .infinity)
                .frame(height: 66)
                .padding(.horizontal, -Self.padding.leading)
                ReaderSliderRow(model: model, isReversed: isReversed, isShown: isShown)
                    .frame(minHeight: 36)
            }
            ShelfReaderButtonRow(model: model, isShown: isShown)
                .padding(.top, hasStrip ? 6 : 0)
        }
        .padding(Self.padding)
        .clipShape(Self.shape)
        .glassSurface(in: Self.shape, isInteractive: true)
    }
}

private struct ShelfReaderButtonRow: View {
    let model: ReaderModel
    let isShown: Bool

    var body: some View {
        HStack(spacing: 6) {
            ReaderAutoPlayMenu(model: model, isShown: isShown, select: model.setAutoPlay) { policy in
                let title = policy.seconds.map { "\($0)s" } ?? L10n.Localizable.Reader.autoplay
                ShelfPanelButtonLabel(title: title, symbol: "timer", isOn: policy != .off)
            }
            ShelfDirectionButton()
            ShelfTranslateSlot(model: model, isShown: isShown)
            Button {
                model.showSettings()
            } label: {
                ShelfPanelButtonLabel(title: L10n.Localizable.Reader.settings, symbol: "slider.horizontal.3")
            }
        }
        .buttonStyle(.plain)
    }
}

private struct ShelfDirectionButton: View {
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        let direction = settings.readingDirection
        Menu {
            Section(L10n.Localizable.ReadingSettingView.Title.direction) {
                Picker(L10n.Localizable.ReadingSettingView.Title.direction, selection: $settings.readingDirection) {
                    ForEach(ReadingDirection.allCases) { direction in
                        Label(direction.localizedName, systemImage: direction.symbolName).tag(direction)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
        } label: {
            ShelfPanelButtonLabel(title: direction.localizedName, symbol: direction.symbolName)
        }
        .accessibilityLabel(L10n.Localizable.ReadingSettingView.Title.direction)
        .accessibilityValue(direction.localizedName)
    }
}

struct ShelfPanelButtonLabel: View {
    let title: String
    let symbol: String
    var isOn = false
    var isMarked = false

    @Environment(\.look) private var look
    @Environment(\.lookTint) private var tint
    private static let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.title3)
                .readerTranslationMark(isMarked)
                .frame(height: 24)
            Text(title)
                .font(.caption2.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(isOn ? tint : look.label)
        .padding(.horizontal, Tokens.Spacing.xSmall)
        .frame(maxWidth: .infinity, minHeight: 54)
        .background { Self.shape.fill(isOn ? tint.opacity(0.2) : .clear) }
        .contentShape(Self.shape)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityShowsLargeContentViewer { Label(title, systemImage: symbol) }
    }
}
