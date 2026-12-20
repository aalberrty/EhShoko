import EhCore
import EhModels
import os
import SwiftUI

/// Animated 150 × 240 pt preset stage: plays Shelf, Wall, and Ledger storyboards (or paged stills
/// under Reduce Motion / disabled animated images), pauses when hidden, inactive, covered, in Low
/// Power Mode, or after 72 s idle, and exposes one VoiceOver adjustable element.
struct PresetStage: View {
    static let size = CGSize(width: 150, height: 240)
    static let rowWidth: CGFloat = 260

    @Binding private var selection: DesignStyle?
    private let isCovered: Bool
    private let syncsSelection: Bool

    @State private var playback: StagePlayback
    @State private var pinned: DesignStyle?
    @State private var announcedStyle: DesignStyle
    @State private var lastSyncedSelection: DesignStyle?
    @State private var isStopped: Bool
    @State private var isOnScreen = true
    @State private var isShown = false
    @State private var page: Double = 0
    @State private var choices = 0

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityPlayAnimatedImages) private var playsAnimatedImages
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.look) private var look
    @Environment(\.lookTint) private var tint
    @Environment(SettingsStore.self) private var settings

    init(
        selection: Binding<DesignStyle?>, staysOnInitialSelection: Bool = false,
        isCovered: Bool = false, syncsSelection: Bool = false
    ) {
        _selection = selection
        self.isCovered = isCovered
        self.syncsSelection = syncsSelection
        let initial = staysOnInitialSelection ? selection.wrappedValue : nil
        let first = initial ?? .shelf
        _pinned = State(initialValue: initial)
        _announcedStyle = State(initialValue: first)
        _playback = State(initialValue: StagePlayback(first: first, takesTurns: initial == nil))
        // Start paused in Low Power Mode so the stage doesn't spin a 30 fps canvas unprompted.
        _isStopped = State(initialValue: ProcessInfo.processInfo.isLowPowerModeEnabled)
    }

    /// Under Reduce Motion or disabled animated images, switch to manual tap/swipe still paging.
    private var isStill: Bool { reduceMotion || !playsAnimatedImages }

    private var shouldPlay: Bool {
        isShown && isOnScreen && scenePhase == .active && !isCovered && !isStopped && !isStill
    }

    var body: some View {
        let palettes = StagePalettes(accent: settings.accentColor, colorScheme: colorScheme, contrast: contrast)
        VStack(spacing: 0) {
            ZStack(alignment: .bottomTrailing) {
                stage(palettes: palettes).frame(maxWidth: .infinity)
                if !isStill {
                    pauseButton.padding([.trailing, .bottom], 6)
                }
            }
            .frame(width: Self.rowWidth)
            TimelineView(StageBeatSchedule(anchor: playback.isRunning ? playback.anchor : nil)) { timeline in
                beatChrome(for: beat(at: timeline.date))
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: choices)
        .onAppear { isShown = true }
        .onDisappear {
            isShown = false
            // Free pre-rasterized layer bitmaps immediately once the stage leaves the screen.
            StageRenderer.evictCache()
        }
        .onChange(of: shouldPlay, initial: true) { _, play in
            if play { playback.run(at: .now) } else { playback.stop(at: .now) }
        }
        .onChange(of: selection) { _, value in selectionChanged(to: value) }
        .task(id: playback) { await stopWhenIdle() }
        .task { await watchLowPowerMode() }
    }

    private func beatChrome(for currentBeat: StageBeat) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 3) {
                Text(currentBeat.style.localizedName).font(.headline).foregroundStyle(look.label)
                Text(currentBeat.caption).font(.footnote).foregroundStyle(look.secondaryLabel)
            }
            .multilineTextAlignment(.center)
            .accessibilityHidden(true)
            .padding(.top, 8)
            HStack(spacing: 0) {
                ForEach(playback.storyboard(currentBeat.style).playedBeats, id: \.self) { beatIndex in
                    Capsule()
                        .fill(beatIndex == currentBeat.beat ? tint : look.fill)
                        .frame(width: 16, height: 4)
                        .frame(width: 21, height: 20)
                        .contentShape(.rect)
                        .onTapGesture { turn(by: beatIndex - currentBeat.beat) }
                        .allowsHitTesting(isStill)
                }
            }
            .accessibilityHidden(true)
            .padding(.top, 2)
            StageTiles(selection: selection, playing: currentBeat.style, choose: choose)
                .equatable()
                .padding(.top, 4)
        }
        .onChange(of: currentBeat.style) { _, newStyle in
            announcedStyle = newStyle
            if syncsSelection, pinned == nil, selection != newStyle {
                lastSyncedSelection = newStyle
                selection = newStyle
            }
        }
    }

    private func beat(at date: Date) -> StageBeat {
        if isStill { return StagePager.beat(at: page, of: playback) }
        let (style, index) = playback.beat(at: playback.time(at: date))
        return StageBeat(style: style, beat: index)
    }

    private func stage(palettes: StagePalettes) -> some View {
        ZStack {
            if isStill {
                StageStill(position: page, playback: playback, palettes: palettes)
            } else {
                StageHost(playback: playback, palettes: palettes)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .contentShape(.rect(cornerRadius: StageRenderer.cornerRadius))
        .onTapGesture {
            if isStill { turn(by: 1) } else { togglePause() }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 24).onEnded { drag in
                guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
                turn(by: drag.translation.width < 0 ? 1 : -1)
            },
            including: isStill ? .all : .subviews
        )
        .onScrollVisibilityChange(threshold: 0.5) { isOnScreen = $0 }
        .accessibilityElement()
        .accessibilityLabel(Text(announcedStyle.localizedName))
        .accessibilityValue(Text(announcedStyle.stageSummary(tabBarTucks: playback.tabBarTucks)))
        .accessibilityAddTraits(.isImage)
        .accessibilityAdjustableAction(adjust)
    }

    private var pauseButton: some View {
        Button(action: togglePause) {
            Image(systemName: isStopped ? "play.fill" : "pause.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(look.label)
                .frame(width: 38, height: 38)
                .glassSurface(in: Circle(), isInteractive: true)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(isStopped
            ? L10n.Localizable.Settings.Design.Stage.play
            : L10n.Localizable.Settings.Design.Stage.pause))
    }

    private func togglePause() {
        choices += 1
        if isStopped { playback.touch(at: .now) }
        isStopped.toggle()
    }

    private func choose(_ style: DesignStyle) {
        choices += 1
        selection = style
        pin(style)
    }

    private func turn(by pages: Int) {
        guard pages != 0 else { return }
        choices += 1
        withAnimation(.easeInOut(duration: 0.3)) { page += Double(pages) }
    }

    private func pin(_ style: DesignStyle) {
        pinned = style
        announcedStyle = style
        playback.show(style, takesTurns: false, at: .now)
        page = 0
        isStopped = false
    }

    private func selectionChanged(to value: DesignStyle?) {
        if let value, value == lastSyncedSelection {
            lastSyncedSelection = nil
            return
        }
        guard value != pinned else { return }
        if let value {
            pin(value)
        } else {
            pinned = nil
            let showing = StagePager.beat(at: page, of: playback)
            announcedStyle = showing.style
            playback.takeTurns(at: .now)
            page = Double(StagePager.page(of: showing, in: playback))
        }
    }

    private func adjust(_ direction: AccessibilityAdjustmentDirection) {
        let order = StagePlayback.order
        let index = order.firstIndex(of: beat(at: .now).style) ?? 0
        let step = direction == .increment ? 1 : order.count - 1
        playback.show(order[(index + step) % order.count], takesTurns: playback.takesTurns, at: .now)
        page = 0
    }

    /// Stops and rewinds to beat 0 after 72 s without interaction so an unattended screen doesn't
    /// keep burning GPU/CPU indefinitely.
    private func stopWhenIdle() async {
        guard let deadline = playback.idleStop else { return }
        try? await Task.sleep(for: .seconds(max(deadline.timeIntervalSinceNow, 0)))
        guard !Task.isCancelled else { return }
        isStopped = true
        playback.rewind()
    }

    private func watchLowPowerMode() async {
        let changes = NotificationCenter.default.notifications(named: .NSProcessInfoPowerStateDidChange)
        for await isLowPower in changes.map({ _ in ProcessInfo.processInfo.isLowPowerModeEnabled }) {
            if !isLowPower { playback.touch(at: .now) }
            isStopped = isLowPower
        }
    }
}

/// Equatable so beat-tick updates skip re-rendering the preset thumbnails unless the active preset
/// or user selection actually changes.
struct StageTiles: View, Equatable {
    static let size = CGSize(width: 50, height: 80)

    let selection: DesignStyle?
    let playing: DesignStyle
    let choose: (DesignStyle) -> Void

    nonisolated static func == (lhs: StageTiles, rhs: StageTiles) -> Bool {
        lhs.selection == rhs.selection && lhs.playing == rhs.playing
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ForEach(StagePlayback.order, id: \.self) { style in
                StageTile(style: style, isSelected: style == selection, isPlaying: style == playing) {
                    choose(style)
                }
            }
        }
    }
}

private struct StageTile: View {
    let style: DesignStyle
    let isSelected: Bool
    let isPlaying: Bool
    let action: () -> Void
    @Environment(\.look) private var look

    var body: some View {
        let outset: CGFloat = 5
        let radius = StageTiles.size.width * SchematicRenderer.cornerRadius / SchematicRenderer.gridWidth + outset
        Button(action: action) {
            VStack(spacing: 6) {
                DesignPreview(.firstScreen(DesignChoices(preset: style)), look: style)
                    .frame(width: StageTiles.size.width, height: StageTiles.size.height)
                    .accessibilityHidden(true)
                    .overlay {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .strokeBorder(look.secondaryLabel, lineWidth: 2)
                            .padding(-outset)
                            .opacity(isPlaying && !isSelected ? 1 : 0)
                            .accessibilityHidden(true)
                    }
                    .overlay { SelectionRing(isSelected: isSelected, width: StageTiles.size.width) }
                    .padding(outset)
                Text(style.localizedName)
                    .font(.footnote.weight(isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? look.label : look.secondaryLabel)
            }
            .contentShape(.rect)
        }
        .designChoice(isSelected: isSelected, label: style.localizedName)
    }
}

extension StageBeat {
    var caption: String {
        typealias Stage = L10n.Localizable.Settings.Design.Stage
        let list = switch style {
        case .shelf: [Stage.Shelf._1, Stage.Shelf._2, Stage.Shelf._3, Stage.Shelf._4]
        case .wall: [Stage.Wall._1, Stage.Wall._2, Stage.Wall._3, Stage.Wall._4]
        case .ledger: [Stage.Ledger._1, Stage.Ledger._2, Stage.Ledger._3, Stage.Ledger._4]
        }
        return list[min(max(beat, 0), list.count - 1)]
    }
}

/// Static flat-shape schematic preview drawn in a single `Canvas` using the cached `SchematicPalette`.
struct DesignPreview: View {
    nonisolated enum Subject: Hashable, Sendable {
        case option(DesignPart, DesignOption)
        case firstScreen(DesignChoices)
        case gallery(DesignChoices)
        case reader(DesignChoices)

        func look(given look: DesignStyle?, app: Look) -> Look {
            switch self {
            case .option(.look, .style(let style)): Look(style)
            case .option: look.map(Look.init) ?? app
            case .firstScreen(let choices), .gallery(let choices), .reader(let choices): Look(look ?? choices.look)
            }
        }
    }

    let subject: Subject
    var look: DesignStyle?
    @Environment(\.look) private var appLook
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(SettingsStore.self) private var settings

    init(_ subject: Subject, look: DesignStyle? = nil) {
        self.subject = subject
        self.look = look
    }

    var body: some View {
        let palette = SchematicPalette.cached(
            look: subject.look(given: look, app: appLook),
            accent: settings.accentColor, colorScheme: colorScheme, contrast: contrast
        )
        SchematicView(subject: subject, palette: palette)
            .equatable()
            .aspectRatio(5 / 8, contentMode: .fit)
            .accessibilityElement()
            .accessibilityLabel(Text(subject.accessibilityLabel))
            .accessibilityAddTraits(.isImage)
    }
}

private struct SchematicView: View, Equatable {
    let subject: DesignPreview.Subject
    let palette: SchematicPalette

    private static let signposter = OSSignposter(
        subsystem: PerformanceSignposts.subsystem, category: PerformanceSignposts.category
    )

    var body: some View {
        Canvas { context, size in
            let interval = Self.signposter.beginInterval("SchematicDraw")
            SchematicRenderer.render(subject, palette: palette, into: context, size: size)
            Self.signposter.endInterval("SchematicDraw", interval)
        }
    }
}

extension DesignPreview.Subject {
    var accessibilityLabel: String {
        typealias Part = L10n.Localizable.Settings.Design.Part
        let custom = L10n.Localizable.Settings.Design.custom
        return switch self {
        case .option(let part, let option):
            [part.localizedName, option.localizedName, part.localizedDescription(of: option)]
                .compactMap(\.self).joined(separator: ", ")
        case .firstScreen(let choices): "\(Part.start), \(choices.preset?.localizedName ?? custom)"
        case .gallery(let choices): "\(Part.gallery), \(choices.preset?.localizedName ?? custom)"
        case .reader(let choices): "\(Part.reader), \(choices.preset?.localizedName ?? custom)"
        }
    }
}

extension DesignPart {
    var localizedName: String {
        typealias Part = L10n.Localizable.Settings.Design.Part
        return switch self {
        case .bar: Part.bar
        case .start: Part.start
        case .list: Part.list
        case .gallery: Part.gallery
        case .reader: Part.reader
        case .search: Part.search
        case .library: Part.library
        case .look: Part.look
        }
    }

    var localizedCaption: String {
        typealias Caption = L10n.Localizable.Settings.Design.Caption
        return switch self {
        case .bar: Caption.bar
        case .start: Caption.start
        case .list: Caption.list
        case .gallery: Caption.gallery
        case .reader: Caption.reader
        case .search: Caption.search
        case .library: Caption.library
        case .look: Caption.look
        }
    }

    func localizedDescription(of option: DesignOption) -> String? {
        typealias Desc = L10n.Localizable.Settings.Design.Desc
        switch (self, option) {
        case (.bar, .bar(.tabs)): return Desc.Bar.tabs
        case (.bar, .bar(.command)): return Desc.Bar.command
        case (_, .style(let style)): return styleDescriptions[style == .shelf ? 0 : style == .wall ? 1 : 2]
        default: return nil
        }
    }

    private var styleDescriptions: [String] {
        typealias Desc = L10n.Localizable.Settings.Design.Desc
        return switch self {
        case .start: [Desc.Start.shelf, Desc.Start.wall, Desc.Start.ledger]
        case .list: [Desc.List.shelf, Desc.List.wall, Desc.List.ledger]
        case .gallery: [Desc.Gallery.shelf, Desc.Gallery.wall, Desc.Gallery.ledger]
        case .reader: [Desc.Reader.shelf, Desc.Reader.wall, Desc.Reader.ledger]
        case .search: [Desc.Search.shelf, Desc.Search.wall, Desc.Search.ledger]
        case .library: [Desc.Library.shelf, Desc.Library.wall, Desc.Library.ledger]
        case .look, .bar: [Desc.Look.shelf, Desc.Look.wall, Desc.Look.ledger]
        }
    }
}

extension DesignOption {
    var localizedName: String {
        switch self {
        case .bar(.tabs): L10n.Localizable.Settings.Design.Bar.tabs
        case .bar(.command): L10n.Localizable.Settings.Design.Bar.command
        case .style(let style): style.localizedName
        }
    }

    var sourceDesign: DesignStyle {
        switch self {
        case .bar(.tabs): .shelf
        case .bar(.command): .wall
        case .style(let style): style
        }
    }
}

extension DesignStyle {
    var localizedName: String {
        switch self {
        case .shelf: "Shelf"
        case .wall: "Wall"
        case .ledger: "Ledger"
        }
    }

    func stageSummary(tabBarTucks: Bool) -> String {
        typealias Summary = L10n.Localizable.Settings.Design.Stage.A11y
        return switch self {
        case .shelf: tabBarTucks ? Summary.shelf : Summary.Shelf.still
        case .wall: Summary.wall
        case .ledger: Summary.ledger
        }
    }
}
