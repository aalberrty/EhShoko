#if DEBUG || HARNESS
import EhCore
import EhFeatures
import EhModels
import Observation
import SwiftUI

/// Launch options and panel state for `-Harness part`.
nonisolated struct PartHarnessOptions: Equatable, Sendable {
    var part = PartHarnessPart.shell
    var choices = DesignChoices(preset: .shelf)
    var width = 0
    var header = PartHarnessHeaderMode.absent
    var showsTags = false
    var usesLargestText = false
    var showsPanelButton = true
    var density = WallDensity.medium
    var kind = PartHarnessListKind.frontpage
    var state = PartHarnessListState.content
    var presentation = PartHarnessPresentation.pushed
    var scope = SearchScope.everywhere
    var scheme = PartHarnessScheme.system
    var memoryCheckPreset: DesignStyle?

    static let `default` = PartHarnessOptions()

    static var atLaunch: PartHarnessOptions {
        let defaults = UserDefaults.standard
        var options = PartHarnessOptions()
        func raw<Value: RawRepresentable>(_ key: String) -> Value? where Value.RawValue == String {
            defaults.string(forKey: key).flatMap(Value.init(rawValue:))
        }
        options.part = raw("HarnessPart") ?? options.part
        if let preset: DesignStyle = raw("HarnessPreset") { options.choices = DesignChoices(preset: preset) }
        options.choices.bar = raw("HarnessBar") ?? options.choices.bar
        options.choices.start = raw("HarnessStart") ?? options.choices.start
        options.choices.list = raw("HarnessList") ?? options.choices.list
        options.choices.gallery = raw("HarnessGallery") ?? options.choices.gallery
        options.choices.reader = raw("HarnessReader") ?? options.choices.reader
        options.choices.search = raw("HarnessSearch") ?? options.choices.search
        options.choices.library = raw("HarnessLibrary") ?? options.choices.library
        options.choices.look = raw("HarnessLook") ?? options.choices.look
        options.width = max(defaults.integer(forKey: "HarnessWidth"), 0)
        options.header = PartHarnessHeaderMode(argument: defaults.string(forKey: "HarnessHeader"))
        options.showsTags = defaults.bool(forKey: "HarnessTags")
        options.density = raw("HarnessDensity") ?? options.density
        options.kind = raw("HarnessKind") ?? options.kind
        options.state = raw("HarnessState") ?? options.state
        options.presentation = raw("HarnessPresentation") ?? options.presentation
        options.scope = raw("HarnessScope") ?? options.scope
        options.scheme = raw("HarnessScheme") ?? options.scheme
        options.usesLargestText = defaults.string(forKey: "HarnessTextSize") == "max"
        options.memoryCheckPreset = raw("HarnessMemoryCheck")
        if defaults.object(forKey: "HarnessPanel") != nil {
            options.showsPanelButton = defaults.bool(forKey: "HarnessPanel")
        }
        return options
    }

    var tab: AppTab {
        switch part {
        case .search: .search
        case .library: .library
        case .list where kind == .watched: .watched
        case .list where kind == .toplists: .top
        case .list, .shell, .gallery, .start: .home
        }
    }
}

nonisolated enum PartHarnessPart: String, CaseIterable, Identifiable, Sendable {
    case shell, list, gallery, start, search, library
}

nonisolated enum PartHarnessHeaderMode: String, CaseIterable, Identifiable, Sendable {
    case absent = "none", empty, tall

    init(argument: String?) {
        switch argument?.lowercased() {
        case "yes", "tall", "true", "1": self = .tall
        case "empty": self = .empty
        default: self = .absent
        }
    }
}

nonisolated enum PartHarnessListKind: String, CaseIterable, Identifiable, Sendable {
    case frontpage, popular, watched, toplists, history, folder, search, scoped
}

nonisolated enum PartHarnessListState: String, CaseIterable, Identifiable, Sendable {
    case content, loading, empty, failed, signedOut, stale, nextLoading, nextFailed, end
}

nonisolated enum PartHarnessPresentation: String, CaseIterable, Identifiable, Sendable { case pushed, pane, sheet }

nonisolated enum PartHarnessScheme: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark

    init(_ scheme: PreferredColorScheme) {
        switch scheme {
        case .automatic: self = .system
        case .light: self = .light
        case .dark: self = .dark
        }
    }

    var preferredColorScheme: PreferredColorScheme {
        switch self {
        case .system: .automatic
        case .light: .light
        case .dark: .dark
        }
    }
}

/// Scripted shell-list scroll configuration (`-HarnessAutoRun YES`).
nonisolated struct PartHarnessScroll: Sendable {
    var galleryCount: Int?
    var runs = 1
    var speed = 2_000.0
    var keepsCoresAwake = false
    var exitsWhenDone = false

    static let atLaunch: PartHarnessScroll? = {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: "HarnessAutoRun") else { return nil }
        let list = ListHarnessOptions.atLaunch
        let count = defaults.integer(forKey: "HarnessCount")
        return PartHarnessScroll(
            galleryCount: count > 0 ? min(count, 5_000) : nil, runs: list.runs, speed: list.speed,
            keepsCoresAwake: list.keepsCoresAwake, exitsWhenDone: list.exitsWhenDone
        )
    }()

    func name(for options: PartHarnessOptions) -> String {
        let choices = options.choices
        let wall = choices.list == .wall ? " \(options.density.rawValue)" : ""
        return "\(options.part.rawValue) of \(choices.list.rawValue)\(wall) "
            + "under \(choices.bar.rawValue), look \(choices.look.rawValue)"
    }
}

/// Part harness state, settings sync, and scripted memory/scroll checks.
@Observable
final class PartHarnessModel {
    var options: PartHarnessOptions { didSet { apply(from: oldValue) } }
    private(set) var isReady = false
    private(set) var stageID = 0

    @ObservationIgnored let settings: SettingsStore
    @ObservationIgnored let app = AppModel()
    @ObservationIgnored let continueModel = ContinueModel()
    @ObservationIgnored let fixtures = PartHarnessFixtures()
    @ObservationIgnored let scroller = ListHarnessScroller()

    private static let settingsSuite = "app.ehshoko.part-harness"

    init(options: PartHarnessOptions) {
        self.options = options
        settings = PartHarnessDependencies.settings ?? Self.makeSettings(for: options, translatesTags: false)
        fixtures.state = options.state
        selectPartTab()
    }

    static func makeSettings(for options: PartHarnessOptions, translatesTags: Bool) -> SettingsStore {
        let defaults = UserDefaults(suiteName: settingsSuite) ?? .standard
        defaults.removePersistentDomain(forName: settingsSuite)
        let settings = SettingsStore(defaults: defaults)
        settings.designChoices = options.choices
        settings.preferredColorScheme = options.scheme.preferredColorScheme
        settings.showsTagsInList = options.showsTags
        settings.wallDensity = options.density
        if translatesTags {
            settings.enablesTagsExtension = true
            settings.translatesTags = true
        }
        return settings
    }

    func settingsChanged() {
        var updated = options
        updated.choices = settings.designChoices
        updated.scheme = PartHarnessScheme(settings.preferredColorScheme)
        if updated != options { options = updated }
    }

    func prepare() async {
        guard !isReady else { return }
        await fixtures.prepare()
        await PartHarnessDependencies.seed(with: fixtures.entries)
        isReady = true
    }

    func runMemoryCheck() async {
        guard let preset = options.memoryCheckPreset else { return }
        do {
            try await Task.sleep(for: .seconds(25))
            PartHarnessHeap.writeReport(named: "part-harness-heap-1.txt")
            options.choices = DesignChoices(preset: preset)
            try await Task.sleep(for: .seconds(10))
            PartHarnessHeap.writeReport(named: "part-harness-heap-2.txt")
        } catch {}
    }

    func runScroll() async {
        guard let scroll = PartHarnessScroll.atLaunch else { return }
        await ListHarnessResult.removeLast()
        var results: [ListHarnessResult] = []
        for index in 1...scroll.runs {
            while !isReady {
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled else { return }
            }
            if index > 1 {
                await HarnessImageCache.empty()
                fixtures.startOver()
                app.router.resetNavigation()
                selectPartTab()
                stageID += 1
            }
            let decodes = CoverDecodeCounter.value
            let served = ListHarnessURLProtocol.servedCount.withLock { $0 }
            try? await Task.sleep(for: .seconds(ListHarnessOptions.settleDelay))
            guard !Task.isCancelled else { break }
            let measured = await ListHarnessAwake.during(scroll.keepsCoresAwake) {
                await scroller.run(speed: scroll.speed)
            }
            guard let measured else { break }
            var listOptions = ListHarnessOptions()
            listOptions.showsTags = options.showsTags
            listOptions.speed = scroll.speed
            listOptions.keepsCoresAwake = scroll.keepsCoresAwake
            results.append(ListHarnessResult(
                slot: scroll.name(for: options), options: listOptions, galleryCount: fixtures.entries.count,
                metrics: measured, byHand: false, footprint: MemoryFootprint.current(),
                coversServed: ListHarnessURLProtocol.servedCount.withLock { $0 } - served,
                coversDecoded: CoverDecodeCounter.value - decodes
            ))
            await ListHarnessResult.write(results)
        }
        if scroll.exitsWhenDone {
            try? await Task.sleep(for: .milliseconds(500))
            exit(0)
        }
    }

    private func selectPartTab() {
        guard options.part != .shell, options.choices.bar == .tabs,
              app.router.selectedTab != options.tab else { return }
        app.router.select(options.tab)
    }

    func open() {
        guard options.part == .gallery, let gallery = fixtures.gallery else { return }
        switch options.presentation {
        case .pushed: app.router.home.push(.detail(gallery))
        case .pane: app.router.home.open(gallery, inSidePane: true)
        case .sheet: app.router.present(gallery)
        }
    }

    private func apply(from old: PartHarnessOptions) {
        guard options != old else { return }
        if options.choices != old.choices { settings.designChoices = options.choices }
        if options.state != old.state { fixtures.state = options.state }
        if options.showsTags != old.showsTags { settings.showsTagsInList = options.showsTags }
        if options.density != old.density { settings.wallDensity = options.density }
        if options.scheme != old.scheme { settings.preferredColorScheme = options.scheme.preferredColorScheme }
        if needsStageRebuild(from: old) {
            app.router.resetNavigation()
            app.router.dismissPresentedGallery()
            selectPartTab()
            stageID += 1
        }
    }

    private func needsStageRebuild(from old: PartHarnessOptions) -> Bool {
        if options.part != old.part || options.width != old.width || options.header != old.header { return true }
        if options.kind != old.kind || options.presentation != old.presentation || options.scope != old.scope {
            return true
        }
        return options.part != .shell && options.choices.bar != old.choices.bar
    }
}

/// Logs cover decode and serve counts to `Documents/harness-decodes.txt`.
enum PartHarnessDecodeLog {
    nonisolated static var fileURL: URL { URL.documentsDirectory.appending(path: "harness-decodes.txt") }

    static func run() async {
        let start = ContinuousClock.now
        var last: (decoded: Int, served: Int)?
        await write("", replacing: true)
        while !Task.isCancelled {
            let now = (decoded: CoverDecodeCounter.value, served: ListHarnessURLProtocol.servedCount.withLock { $0 })
            if last.map({ $0 != now }) ?? true {
                last = now
                let seconds = (ContinuousClock.now - start).components.seconds
                await write("\(seconds) decoded \(now.decoded) served \(now.served)\n", replacing: false)
            }
            try? await Task.sleep(for: .seconds(1))
        }
    }

    @concurrent
    nonisolated private static func write(_ text: String, replacing: Bool) async {
        let data = Data(text.utf8)
        if replacing { HarnessFile.write(data, to: fileURL) } else { HarnessFile.append(data, to: fileURL) }
    }
}
#endif
