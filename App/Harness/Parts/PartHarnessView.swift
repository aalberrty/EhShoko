#if DEBUG || HARNESS
import Dependencies
import EhCore
import EhFeatures
import EhModels
import SwiftUI

/// Root screen for `-Harness part` and Laboratory's Part harness.
struct PartHarnessView: View {
    @State private var model: PartHarnessModel
    @State private var showsPanel = false
    @Namespace private var zoom
    @Environment(\.dismiss) private var dismiss
    private let isClosable: Bool

    @Dependency(\.filterStore) private var filterStore
    @Dependency(\.userStore) private var userStore
    @Dependency(\.tagTranslationService) private var tagTranslationService
    @Dependency(\.accountSession) private var accountSession

    init(options: PartHarnessOptions = .atLaunch, isClosable: Bool = false) {
        _model = State(initialValue: PartHarnessModel(options: options))
        self.isClosable = isClosable
    }

    var body: some View {
        let options = model.options
        ZStack {
            Look(options.choices.look).surface.ignoresSafeArea()
            if model.isReady {
                PartHarnessStage(model: model)
                    .modifier(HarnessWidthModifier(width: options.width, centers: false))
                    .id(model.stageID)
                    .background { ListHarnessAnchor(scroller: model.scroller) }
            } else {
                ProgressView()
            }
        }
        .overlay(alignment: .top) {
            if options.showsPanelButton {
                Button { showsPanel = true } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.footnote).padding(8).glassSurface(in: .circle, isInteractive: true)
                }
                .accessibilityLabel(Text(verbatim: "Harness options"))
            }
        }
        .sheet(isPresented: $showsPanel) {
            PartHarnessPanel(model: model, close: isClosable ? { dismiss() } : nil)
                .presentationDetents([.medium, .large])
        }
        .lookEnvironment(Look(options.choices.look), accent: model.settings.accentColor)
        .windowLook(Look(options.choices.look))
        .preferredColorScheme(options.scheme == .system ? nil : (options.scheme == .dark ? .dark : .light))
        .dynamicTypeSize(
            options.usesLargestText
                ? DynamicTypeSize.accessibility5...DynamicTypeSize.accessibility5
                : DynamicTypeSize.xSmall...DynamicTypeSize.accessibility5
        )
        .environment(\.zoomNamespace, zoom)
        .environment(\.listFixtures, PartHarnessDependencies.loadsLists ? nil : model.fixtures)
        .environment(model.settings).environment(model.app.router).environment(model.continueModel)
        .environment(filterStore).environment(userStore)
        .environment(tagTranslationService).environment(accountSession)
        .onChange(of: model.settings.designChoices) { model.settingsChanged() }
        .onChange(of: model.settings.preferredColorScheme) { model.settingsChanged() }
        .task { await model.prepare() }
        .task { await model.continueModel.observe() }
        .task { await model.runMemoryCheck() }
        .task { await model.runScroll() }
        .task { await TipsConfiguration.configure() }
        .task { if PartHarnessDependencies.isInstalled { await PartHarnessAccount.atLaunch.signInLater() } }
        .task { if PartHarnessDependencies.isInstalled { await PartHarnessDecodeLog.run() } }
    }
}

struct PartHarnessLauncher: View {
    @State private var isPresented = false
    var body: some View {
        Button { isPresented = true } label: { Text(verbatim: "Part harness") }
            .fullScreenCover(isPresented: $isPresented) { PartHarnessView(options: .default, isClosable: true) }
    }
}

/// Hosts the selected part inside either the real shell or its chosen bar's stack.
struct PartHarnessStage: View {
    let model: PartHarnessModel

    var body: some View {
        let options = model.options
        let router = model.app.router
        if options.part == .shell {
            ShellRoot(model: model.app)
        } else {
            Group {
                switch options.choices.bar {
                case .tabs: tabs(options: options, router: router)
                case .command: PartHarnessCommandStack(model: model, router: router)
                }
            }
            .environment(\.chrome, ChromeContext(bar: options.choices.bar))
            .modifier(ShellPresentations(model: model.app, bar: options.choices.bar))
            .onAppear { model.open() }
        }
    }

    private func tabs(options: PartHarnessOptions, router: AppRouter) -> some View {
        let tab = options.tab
        let selection = Binding(get: { model.app.router.selectedTab }, set: { model.app.selectTab($0) })
        return TabView(selection: selection) {
            Tab(
                options.part.rawValue.capitalized, systemImage: "square.dashed", value: tab,
                role: tab == .search ? .search : nil
            ) {
                tabStack(tab, router: router)
                    .modifier(TabsBarStack(tab: tab))
                    .environment(\.tabsBarHoldsSearchSurface, tab == .search)
            }
            Tab("Other", systemImage: "circle", value: tab == .home ? AppTab.watched : AppTab.home) { Color.clear }
        }
        .modifier(
            TabsBarAccessoryHost(router: router, hasLeadingColumn: StartStructure.hasLeadingColumn(model.settings))
        )
        .environment(\.tabsBarKeepsLegacyAccessory, true)
    }

    @ViewBuilder
    private func tabStack(_ tab: AppTab, router: AppRouter) -> some View {
        switch tab {
        case .home where model.options.part == .start: HomeStackHost(router: router.home)
        case .library: StackHost(router: router.library) { PartHarnessLibraryTab().tabsAccountButton() }
        case .search, .top: StackHost(router: router.stack(for: tab)) { PartHarnessRoot(model: model) }
        case .home, .watched:
            StackHost(router: router.stack(for: tab)) { PartHarnessRoot(model: model).tabsAccountButton() }
        }
    }
}

private struct PartHarnessCommandStack: View {
    let model: PartHarnessModel
    let router: AppRouter
    @State private var searchScope: SearchScope?

    var body: some View {
        let bar: (BarControl?, @escaping (BarAction) -> Void) -> CommandBar = { control, perform in
            CommandBar(router: router, control: control, perform: perform) { searchScope = $0 }
        }
        Group {
            if model.options.part == .start {
                HomeStackHost(router: router.home, hasBar: true, bar: bar)
            } else {
                StackHost(router: router.home, hasBar: true, root: { PartHarnessRoot(model: model) }, bar: bar)
            }
        }
        .searchSurfaceCover(scope: $searchScope, over: router.home)
        .onAppear { if model.options.part == .search { searchScope = model.options.scope } }
    }
}

private struct PartHarnessLibraryTab: View {
    @State private var library = TabsBarLibrarySwitch()
    var body: some View { TabsBarLibraryTab(library: library) }
}

private struct PartHarnessRoot: View {
    let model: PartHarnessModel

    var body: some View {
        let options = model.options
        switch options.part {
        case .list:
            if options.header == .absent {
                GalleryListScreen(context: options.kind.context)
            } else {
                GalleryListScreen(context: options.kind.context) { PartHarnessHeader(isTall: options.header == .tall) }
            }
        case .gallery, .start, .shell:
            GalleryListScreen(context: .place(.frontpage))
        case .search:
            if options.choices.bar == .tabs {
                SearchSurface(scope: options.scope)
            } else {
                GalleryListScreen(context: .place(.frontpage))
            }
        case .library:
            LibraryScreen()
        }
    }
}

private struct PartHarnessHeader: View {
    let isTall: Bool
    @Environment(\.look) private var look

    var body: some View {
        if isTall {
            VStack(alignment: .leading, spacing: 14) {
                Text(verbatim: "Header").font(.title.bold()).foregroundStyle(look.label)
                ForEach(0..<2, id: \.self) { _ in
                    ScrollView(.horizontal) {
                        HStack(spacing: 12) {
                            ForEach(0..<8, id: \.self) { _ in
                                RoundedRectangle(cornerRadius: 16).fill(look.surface).frame(width: 150, height: 104)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
    }
}

extension PartHarnessListKind {
    var context: ListContext {
        switch self {
        case .frontpage: .place(.frontpage)
        case .popular: .place(.popular)
        case .watched: .place(.watched)
        case .toplists: .top
        case .history: .place(.history)
        case .folder: ListContext(kind: .folder(3), title: "Favorites 3")
        case .search: ListContext(kind: .search(keyword: "glacier", recordsHistory: false), title: "glacier")
        case .scoped: ListContext(kind: .scopedSearch(.favorites, keyword: "glacier"), title: "glacier")
        }
    }
}

/// Interactive options sheet for the part harness.
struct PartHarnessPanel: View {
    @Bindable var model: PartHarnessModel
    let close: (() -> Void)?
    @State private var heap: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    picker("Part", $model.options.part, PartHarnessPart.allCases) { $0.rawValue }
                    picker("Width", $model.options.width, [0, 320, 430, 1_000]) { $0 == 0 ? "window" : "\($0) pt" }
                    picker("Appearance", $model.options.scheme, PartHarnessScheme.allCases) { $0.rawValue }
                    Toggle(isOn: $model.options.usesLargestText) { Text(verbatim: "Largest text") }
                }
                Section {
                    Picker(selection: Binding(
                        get: { model.options.choices.preset },
                        set: { if let style = $0 { model.options.choices = DesignChoices(preset: style) } }
                    )) {
                        ForEach(DesignStyle.allCases, id: \.self) { Text(verbatim: $0.rawValue).tag(Optional($0)) }
                        Text(verbatim: "custom").tag(DesignStyle?.none)
                    } label: { Text(verbatim: "Preset") }
                    picker("Bar", $model.options.choices.bar, BarStyle.allCases) { $0.rawValue }
                    stylePicker("First screen", $model.options.choices.start)
                    stylePicker("Lists", $model.options.choices.list)
                    stylePicker("Gallery", $model.options.choices.gallery)
                    stylePicker("Reader", $model.options.choices.reader)
                    stylePicker("Search", $model.options.choices.search)
                    stylePicker("Library", $model.options.choices.library)
                    stylePicker("Look", $model.options.choices.look)
                } header: { Text(verbatim: "Designs") }
                Section {
                    picker("Kind", $model.options.kind, PartHarnessListKind.allCases) { $0.rawValue }
                    picker("State", $model.options.state, PartHarnessListState.allCases) { $0.rawValue }
                    picker("Header", $model.options.header, PartHarnessHeaderMode.allCases) { $0.rawValue }
                    Toggle(isOn: $model.options.showsTags) { Text(verbatim: "Tags in lists") }
                    picker("Wall density", $model.options.density, WallDensity.allCases) { $0.rawValue }
                } header: { Text(verbatim: "Lists") }
                Section {
                    picker("Opens", $model.options.presentation, PartHarnessPresentation.allCases) { $0.rawValue }
                    picker("Search scope", $model.options.scope, SearchScope.allCases) { $0.rawValue }
                } header: { Text(verbatim: "Gallery and search") }
                Section {
                    Button { heap = PartHarnessHeap.writeReport() } label: {
                        Text(verbatim: "List per-design objects in memory")
                    }
                    if let heap { Text(verbatim: heap).font(.caption.monospaced()).textSelection(.enabled) }
                } header: { Text(verbatim: "Memory") }
                if let close {
                    Section { Button(role: .destructive, action: close) { Text(verbatim: "Close the harness") } }
                }
            }
            .navigationTitle(Text(verbatim: "Part harness"))
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func stylePicker(_ title: String, _ selection: Binding<DesignStyle>) -> some View {
        picker(title, selection, DesignStyle.allCases) { $0.rawValue }
    }

    private func picker<Value: Hashable>(
        _ title: String, _ selection: Binding<Value>, _ values: [Value], name: @escaping (Value) -> String
    ) -> some View {
        Picker(selection: selection) {
            ForEach(values, id: \.self) { Text(verbatim: name($0)).tag($0) }
        } label: { Text(verbatim: title) }
    }
}
#endif
