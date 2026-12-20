#if DEBUG || HARNESS
import EhFeatures
import SwiftUI

/// Interactive and scripted reader harness screen (`-Harness reader` / Laboratory).
struct ReaderHarnessView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var session = ReaderHarnessSession()

    var body: some View {
        ZStack {
            Color(uiColor: .readerBackground).ignoresSafeArea()
            if let model = session.model { ReaderHarnessReader(model: model) { dismiss() }.id(session.readerID) }
        }
        .overlay(alignment: .bottomLeading) {
            if let status = session.status {
                Text(verbatim: status)
                    .font(.caption2).padding(6)
                    .background(.regularMaterial, in: .rect(cornerRadius: 8))
                    .padding(8).allowsHitTesting(false)
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { session.viewSize = $0 }
        .task { await session.start() }
        .onDisappear { session.stop() }
    }
}

private struct ReaderHarnessReader: View {
    let model: ReaderHarnessModel
    let close: () -> Void
    @Environment(\.look) private var appLook

    var body: some View {
        ReaderEngineView(
            configuration: model.configuration, initialPage: model.setup.startPage, proxy: model.proxy,
            dataSource: model, delegate: model, probe: model.recorder.map { recorder in { recorder.add($0) } }
        )
        .ignoresSafeArea()
        .environment(\.readerPageStyle, ReaderPageStyle(look: model.look ?? appLook))
        .overlay(alignment: .top) {
            VStack(spacing: 2) {
                Text(verbatim: model.isAtEnd ? "End" : "\(model.currentPage) / \(model.galleryPageCount)")
                    .font(.headline.monospacedDigit())
                if model.isPanelVisible {
                    ForEach(Array(model.events.enumerated()), id: \.offset) { _, event in
                        Text(verbatim: event).font(.caption2)
                    }
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(.regularMaterial, in: .rect(cornerRadius: 12))
            .padding(.top, 4).allowsHitTesting(false)
        }
        .overlay(alignment: .bottom) {
            if model.isPanelVisible {
                ReaderHarnessPanel(model: model, close: close)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.default, value: model.isPanelVisible)
        .statusBarHidden(!model.isPanelVisible)
        .onDisappear { model.stop() }
    }
}

private struct ReaderHarnessPanel: View {
    @Bindable var model: ReaderHarnessModel
    let close: () -> Void
    @State private var sliderPage = 1.0
    @State private var isDraggingSlider = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                navigation
                Divider()
                layout
                Divider()
                zoomAndLoading
                Divider()
                HStack {
                    Button("Reload all") { model.resetPages() }
                    Button("Clear image cache") { model.clearImageCache() }
                    Spacer()
                    Button("Close", role: .cancel, action: close)
                }
                .buttonStyle(.bordered)
            }
            .padding(14)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: 520)
        .containerRelativeFrame(.vertical) { height, _ in min(max(height * 0.42, 230), height - 70) }
        .background(.regularMaterial, in: .rect(cornerRadius: 20))
        .padding(.horizontal, 10).font(.footnote)
        .onAppear { sliderPage = Double(model.currentPage) }
        .onChange(of: model.currentPage) { _, page in if !isDraggingSlider { sliderPage = Double(page) } }
    }

    private var navigation: some View {
        let maxPage = Double(max(model.galleryPageCount, 2))
        let pageBinding = Binding<Double>(
            get: { min(max(sliderPage, 1), maxPage) },
            set: { raw in
                let next = min(max(raw.rounded(), 1), maxPage)
                if sliderPage != next { sliderPage = next }
            }
        )
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(verbatim: "Go to \(Int(sliderPage))").monospacedDigit()
                // Continuous slider rounded in the binding; `step: 1` draws 1,000 ticks on iOS 26.
                Slider(value: pageBinding, in: 1...maxPage) { editing in
                    isDraggingSlider = editing
                    if !editing { model.proxy.scrollToPage(Int(sliderPage.rounded())) }
                }
                .disabled(model.galleryPageCount <= 1)
            }
            HStack {
                Button("First") { model.proxy.scrollToPage(1) }
                Button("Back (animated)") { model.proxy.scrollToPage(model.currentPage - 1, animated: true) }
                Button("Next (animated)") { model.proxy.advance() }
                Button("Last") { model.proxy.scrollToPage(model.galleryPageCount) }
            }
            .buttonStyle(.bordered)
            Picker("Auto-advance", selection: $model.autoAdvanceInterval) {
                Text(verbatim: "Auto off").tag(0.0)
                ForEach([1.0, 2.0, 3.0], id: \.self) { Text(verbatim: "\(Int($0)) s").tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }

    private var layout: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("Direction", selection: $model.configuration.direction) {
                Text(verbatim: "Vertical").tag(ReaderDirection.vertical)
                Text(verbatim: "Left to right").tag(ReaderDirection.leftToRight)
                Text(verbatim: "Right to left").tag(ReaderDirection.rightToLeft)
            }
            .pickerStyle(.segmented)
            Toggle("Dual page (paged, landscape)", isOn: $model.configuration.allowsDualPage)
            Toggle("Except cover", isOn: $model.configuration.exceptCover)
            Stepper(value: $model.configuration.pageGap, in: 0...20, step: 5) {
                Text(verbatim: "Gap \(Int(model.configuration.pageGap)) pt (vertical)")
            }
            Picker("Pages", selection: Binding(get: { model.galleryPageCount }, set: { model.setPageCount($0) })) {
                ForEach([1, 2, 3, 60, 1_000], id: \.self) { Text(verbatim: "\($0)").tag($0) }
            }
            .pickerStyle(.segmented)
            Toggle("Closing page slot", isOn: $model.showsClosingSlot)
            Picker("Look", selection: $model.look) {
                Text(verbatim: "App's look").tag(Look?.none)
                ForEach(Look.allCases, id: \.self) { Text(verbatim: "\($0)").tag(Look?.some($0)) }
            }
            .pickerStyle(.segmented)
        }
    }

    private var zoomAndLoading: some View {
        VStack(alignment: .leading, spacing: 6) {
            Stepper(value: $model.configuration.maximumZoomScale, in: 1.5...10, step: 0.5) {
                Text(verbatim: "Maximum zoom \(model.configuration.maximumZoomScale.formatted())×")
            }
            Stepper(value: $model.configuration.doubleTapZoomScale, in: 1.5...5, step: 0.5) {
                Text(verbatim: "Double-tap zoom \(model.configuration.doubleTapZoomScale.formatted())×")
            }
            Stepper(value: $model.configuration.prefetchLimit, in: 6...18, step: 4) {
                Text(verbatim: "Preload limit \(model.configuration.prefetchLimit)")
            }
            Stepper(value: $model.latency, in: 0...4, step: 0.4) {
                Text(verbatim: "Latency \(model.latency.formatted()) s (resolve, then download)")
            }
            Toggle("Host knows aspect ratios", isOn: $model.knowsAspectRatios)
            Toggle(isOn: $model.configuration.isLiveTextEnabled) {
                Text(verbatim: ReaderLiveText.isSupported ? "Live Text" : "Live Text (not supported here)")
            }
            Picker("Translation", selection: $model.translationMode) {
                Text(verbatim: "Translate off").tag(ReaderHarnessTranslationMode.off)
                Text(verbatim: "Original").tag(ReaderHarnessTranslationMode.original)
                Text(verbatim: "Translated").tag(ReaderHarnessTranslationMode.translated)
            }
            .pickerStyle(.segmented)
        }
    }
}

/// Stand-in closing-slot content with height toggling for the vertical walk check.
struct ReaderHarnessStandIn: View {
    let model: ReaderHarnessModel

    static func makeController(model: ReaderHarnessModel) -> UIViewController {
        let host = UIHostingController(rootView: ReaderHarnessStandIn(model: model))
        host.sizingOptions = .preferredContentSize
        host.view.backgroundColor = .clear
        return host
    }

    var body: some View {
        let counts = model.standInTaps.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }
        let taps = counts.isEmpty ? "no taps yet" : counts.joined(separator: " · ")
        VStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 9).fill(.tint.opacity(0.35)).frame(width: 84, height: 120)
            Text(verbatim: "THE END · \(model.galleryPageCount) PAGES")
                .font(.caption.bold())
                .foregroundStyle(.secondary)
            Text(verbatim: "Stand-in for the closing page")
                .font(.title3.bold()).multilineTextAlignment(.center).lineLimit(2, reservesSpace: true)
            HStack(spacing: 10) {
                tile("Favourite", symbol: "heart")
                tile("Comments", symbol: "bubble.left")
                tile("Gallery", symbol: "doc.text")
            }
            Button { model.standInWasTapped("more") } label: { Text(verbatim: "More by this artist ›") }
                .accessibilityIdentifier("standin.more")
            Button {
                model.isStandInTall.toggle()
                model.standInWasTapped("height")
            } label: {
                Text(verbatim: model.isStandInTall ? "Shorter" : "Taller")
            }
            .accessibilityIdentifier("standin.height")
            Text(verbatim: taps).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            if model.isStandInTall { Color.clear.frame(height: 240) }
        }
        .padding(.horizontal, 24).padding(.vertical, 16)
        .frame(maxWidth: 420).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemBackground))
    }

    private func tile(_ title: String, symbol: String) -> some View {
        Button { model.standInWasTapped(title.lowercased()) } label: {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                Text(verbatim: title).font(.caption)
            }
            .frame(maxWidth: .infinity).frame(height: 66)
            .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 18))
        }
        .buttonStyle(.plain).accessibilityIdentifier("standin.\(title.lowercased())")
    }
}

struct ReaderHarnessLauncher: View {
    private static var hasOpenedAtLaunch = false
    @State private var isPresented = false

    var body: some View {
        Button("Reader harness") { isPresented = true }
            .fullScreenCover(isPresented: $isPresented) { ReaderHarnessView() }
            .onAppear {
                guard !Self.hasOpenedAtLaunch, UserDefaults.standard.bool(forKey: "ReaderHarness") else { return }
                Self.hasOpenedAtLaunch = true
                isPresented = true
            }
    }
}
#endif
