#if DEBUG || HARNESS
import EhFeatures
import Foundation

/// Initial setup of a single reader instance in the reader harness.
struct ReaderHarnessSetup: Equatable {
    var name = "by-hand"
    var hasTrailer = true
    var direction = ReaderDirection.vertical
    var allowsDualPage = false
    var exceptCover = false
    var pageCount = 60
    var startPage = 1
    var pageGap: CGFloat = 0
    var knowsAspectRatios = false
    var isLandscape = false
    var latency = 0.8
    var hasFixedLatency = false
    var showsPanel = true
    var slotContent = ReaderHarnessSlotContent.closingPage
    var downloadLatency: Double?
    var failingPages: ReaderHarnessFailingPages?
    var look: Look?

    var configuration: ReaderConfiguration {
        ReaderConfiguration(
            direction: direction, allowsDualPage: allowsDualPage, exceptCover: exceptCover, pageGap: pageGap
        )
    }

    static func scripted(
        _ name: String, direction: ReaderDirection, pageCount: Int = 60, isDualPage: Bool = false,
        exceptCover: Bool = false, isLandscape: Bool = false
    ) -> ReaderHarnessSetup {
        ReaderHarnessSetup(
            name: name, direction: direction, allowsDualPage: isDualPage, exceptCover: exceptCover,
            pageCount: pageCount, knowsAspectRatios: true, isLandscape: isLandscape, latency: 0.05,
            hasFixedLatency: true, showsPanel: false
        )
    }

    func with(_ change: (inout ReaderHarnessSetup) -> Void) -> ReaderHarnessSetup {
        var copy = self
        change(&copy)
        return copy
    }
}

enum ReaderHarnessSlotContent: Equatable { case closingPage, standIn }

struct ReaderHarnessFailingPages: Equatable {
    var resolution: Set<Int> = []
    var image: Set<Int> = []
}

/// Launch arguments for `-Harness reader` / `-ReaderHarnessCheck`.
struct ReaderHarnessOptions {
    var check: String?
    var modes: [String] = []
    var repeatCount = 6
    var turnCount = 40
    var pose: String?
    var look: Look?

    static var atLaunch: ReaderHarnessOptions {
        let defaults = UserDefaults.standard
        let repeatArg = defaults.integer(forKey: "ReaderHarnessRepeat")
        let turnArg = defaults.integer(forKey: "ReaderHarnessTurns")
        return ReaderHarnessOptions(
            check: defaults.string(forKey: "ReaderHarnessCheck"),
            modes: (defaults.string(forKey: "ReaderHarnessModes") ?? "").split(separator: ",").map(String.init),
            repeatCount: repeatArg > 0 ? min(repeatArg, 50) : 6,
            turnCount: turnArg > 0 ? min(max(turnArg, 5), 40) : 40,
            pose: defaults.string(forKey: "ReaderHarnessPose"),
            look: Look.allCases.first { "\($0)" == defaults.string(forKey: "ReaderHarnessLook") }
        )
    }

    var posesPageStatus: Bool { pose?.hasPrefix("status") == true }

    func poseSetup() -> ReaderHarnessSetup? {
        switch pose {
        case "alone": .scripted("pose-alone", direction: .leftToRight, pageCount: 10)
        case "beside":
            .scripted("pose-beside", direction: .leftToRight, pageCount: 9, isDualPage: true, isLandscape: true)
        case "vertical": .scripted("pose-vertical", direction: .vertical, pageCount: 10)
        case "status": Self.statusSetup(startPage: 2, failing: ReaderHarnessFailingPages(resolution: [2, 4]))
        case "status-image":
            Self.statusSetup(startPage: 6, failing: ReaderHarnessFailingPages(resolution: [4], image: [7]))
        default: nil
        }
    }

    private static func statusSetup(startPage: Int, failing: ReaderHarnessFailingPages) -> ReaderHarnessSetup {
        ReaderHarnessSetup.scripted(
            "pose-status", direction: .leftToRight, pageCount: 10,
            isDualPage: true, exceptCover: true, isLandscape: true
        ).with {
            $0.startPage = startPage
            $0.downloadLatency = 120
            $0.failingPages = failing
        }
    }
}

/// Matrix of reading modes exercised by `-ReaderHarnessCheck calls`.
struct ReaderHarnessMode {
    var setup: ReaderHarnessSetup
    var isAnimated = true
    var measuresNoise = false
    var opensOnLastPage = false

    var name: String { setup.name }

    static let all: [ReaderHarnessMode] = [
        ReaderHarnessMode(setup: .scripted("ltr", direction: .leftToRight), measuresNoise: true),
        ReaderHarnessMode(setup: .scripted("rtl", direction: .rightToLeft)),
        ReaderHarnessMode(setup: .scripted("single-landscape", direction: .leftToRight, isLandscape: true)),
        ReaderHarnessMode(setup: .scripted("ltr-jumps", direction: .leftToRight), isAnimated: false),
        ReaderHarnessMode(setup: .scripted("vertical", direction: .vertical), measuresNoise: true),
        ReaderHarnessMode(setup: .scripted("vertical-jumps", direction: .vertical), isAnimated: false),
        ReaderHarnessMode(
            setup: ReaderHarnessSetup.scripted("vertical-jumps-unknown-ratios", direction: .vertical).with {
                $0.pageGap = 10
                $0.knowsAspectRatios = false
            },
            isAnimated: false
        ),
        ReaderHarnessMode(setup: .scripted("dual-alone", direction: .leftToRight, isDualPage: true, isLandscape: true)),
        ReaderHarnessMode(setup: .scripted(
            "dual-beside", direction: .leftToRight, isDualPage: true, exceptCover: true, isLandscape: true
        )),
        ReaderHarnessMode(setup: .scripted(
            "dual-beside-rtl", direction: .rightToLeft, isDualPage: true, exceptCover: true, isLandscape: true
        )),
        ReaderHarnessMode(
            setup: ReaderHarnessSetup.scripted("ltr-opened-on-last", direction: .leftToRight)
                .with { $0.startPage = 60 },
            opensOnLastPage: true
        ),
        ReaderHarnessMode(
            setup: ReaderHarnessSetup.scripted("vertical-opened-on-last-unknown-ratios", direction: .vertical).with {
                $0.startPage = 60
                $0.knowsAspectRatios = false
            },
            isAnimated: false, opensOnLastPage: true
        ),
        ReaderHarnessMode(setup: .scripted("one-page", direction: .leftToRight, pageCount: 1)),
        ReaderHarnessMode(setup: .scripted(
            "three-pages-dual", direction: .leftToRight, pageCount: 3, isDualPage: true, isLandscape: true
        ))
    ]
}
#endif
