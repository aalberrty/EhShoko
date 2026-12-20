#if DEBUG || HARNESS
import EhCore
import EhFeatures
import EhModels
import Foundation
import Observation
import os
import Synchronization
import UIKit

/// Synthetic galleries for the list and part harnesses.
/// Seed `0xE4_9A_4D_A0`, epoch `1_790_000_000`, word lists, and RNG draw order are locked:
/// `UITests/Walks/Screens.swift` asserts index 0's exact generated title, circle, and page count.
nonisolated enum ListHarnessGalleries {
    @concurrent
    static func make(count: Int, session: String, coverLatency: Double) async -> [Gallery] {
        var generator = SplitMix64(seed: 0xE4_9A_4D_A0)
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        return (0..<count).map {
            gallery(index: $0, session: session, latency: coverLatency, now: now, using: &generator)
        }
    }

    private static func gallery(
        index: Int, session: String, latency: Double, now: Date, using generator: inout SplitMix64
    ) -> Gallery {
        let gid = String(3_000_000 + index * 17)
        let language = languages.randomElement(using: &generator) ?? "japanese"
        return Gallery(
            gid: gid, token: String(format: "%010x", generator.next() & 0xFF_FFFF_FFFF),
            title: title(language: language, using: &generator),
            rating: Float(Int.random(in: 1...10, using: &generator)) / 2,
            tags: tags(language: language, using: &generator),
            category: Category.allCases.filter { $0 != .private }.randomElement(using: &generator) ?? .doujinshi,
            uploader: uploaders.randomElement(using: &generator),
            pageCount: Int.random(in: 1...420, using: &generator),
            postedDate: now.addingTimeInterval(
                -Double(index) * 1_700 - Double.random(in: 0...1_500, using: &generator)
            ),
            coverURL: ListHarnessURLProtocol.coverURL(index: index, session: session, latency: latency),
            galleryURL: URL(string: "https://\(ListHarnessURLProtocol.host)/g/\(gid)/")
        )
    }

    private static func title(language: String, using generator: inout SplitMix64) -> String {
        var parts: [String] = []
        if Bool.random(using: &generator) {
            let circle = circles.randomElement(using: &generator) ?? "Circle"
            let artist = artists.randomElement(using: &generator) ?? "Artist"
            parts.append("[\(circle) (\(artist))]")
        }
        let wordCount = Int.random(in: 2...14, using: &generator)
        parts.append(
            (0..<wordCount).map { _ in words.randomElement(using: &generator) ?? "Title" }.joined(separator: " ")
        )
        if Int.random(in: 0..<3, using: &generator) == 0 {
            parts.append("(\(parodies.randomElement(using: &generator) ?? "Original"))")
        }
        if language != "japanese" { parts.append("[\(language.capitalized)]") }
        if Bool.random(using: &generator) {
            let suffix = ["[Digital]", "[Decensored]", "[Ongoing]", "[Colorized]"].randomElement(using: &generator)
            parts.append(suffix ?? "")
        }
        return parts.joined(separator: " ")
    }

    private static func tags(language: String, using generator: inout SplitMix64) -> [GalleryTag] {
        var list = [tag("language", [language])]
        let pools: [(String, [String], ClosedRange<Int>)] = [
            ("parody", parodies.map { $0.lowercased() }, 0...2), ("character", characters, 0...4),
            ("artist", artists.map { $0.lowercased() }, 0...2), ("female", femaleTags, 0...12),
            ("male", maleTags, 0...6), ("other", otherTags, 0...4)
        ]
        for (namespace, pool, range) in pools {
            let count = Int.random(in: range, using: &generator)
            if count > 0 { list.append(tag(namespace, Array(pool.shuffled(using: &generator).prefix(count)))) }
        }
        return list
    }

    private static func tag(_ namespace: String, _ texts: [String]) -> GalleryTag {
        GalleryTag(rawNamespace: namespace, contents: texts.map {
            GalleryTag.Content(
                rawNamespace: namespace, text: $0, isVotedUp: false, isVotedDown: false, backgroundColor: nil
            )
        })
    }

    private static let languages = [
        "japanese", "japanese", "japanese", "english", "english", "chinese", "korean", "spanish"
    ]
    private static let circles = [
        "Studio Kimigabuchi", "Alice no Takarabako", "Kaiki Nisshoku", "Nekomataya", "Hapoi-Dokoro"
    ]
    private static let artists = ["Kimimaru", "Mizuryu Kei", "Mizuki Gai", "Nekomata Naomi", "Tsukino Jyogi", "Asanagi"]
    private static let parodies = [
        "Original", "Touhou Project", "Kantai Collection", "Fate Grand Order", "Blue Archive"
    ]
    private static let characters = [
        "reimu hakurei", "marisa kirisame", "shimakaze", "mash kyrielight", "hoshino takanashi", "yuuka"
    ]
    private static let uploaders = ["Pokom", "nekomimi", "Hentai Hunter", "Anonymous", "mmmmmmmmmmmmmmmmmmmm", "zwarte"]
    private static let words = [
        "Summer", "Festival", "Secret", "Lesson", "After", "School", "Diary", "Night", "Memories", "Sister", "Love",
        "Story", "Princess", "Holiday", "Rain", "Morning", "Promise", "Garden", "Ribbon", "Sweet", "Days", "Zero",
        "Collection", "Vol. 2", "Chapter 7", "Extra", "Re:", "Kyou no", "Ano Hi", "Mitai na", "Monogatari"
    ]
    private static let femaleTags = [
        "sole female", "glasses", "ponytail", "twintails", "school uniform", "swimsuit", "stockings", "kemonomimi",
        "dark skin", "maid", "kimono", "nurse", "bunny girl", "pantyhose", "elf", "tomboy", "big breasts", "smell"
    ]
    private static let maleTags = ["sole male", "glasses", "dark skin", "shotacon", "muscle", "bald", "tall man"]
    private static let otherTags = [
        "full color", "story arc", "multi-work series", "uncensored", "mosaic censorship", "webtoon"
    ]
}

nonisolated struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

/// Synthetic thumbnail server for `ImagePipeline` (`list-harness.invalid`).
nonisolated final class ListHarnessURLProtocol: URLProtocol, @unchecked Sendable {
    static let host = "list-harness.invalid"
    static let coverSize = CGSize(width: 250, height: 354)
    static let servedCount = OSAllocatedUnfairLock(initialState: 0)

    private static let queue = DispatchQueue(
        label: "app.ehshoko.list-harness", qos: .userInitiated, attributes: .concurrent
    )
    private let isStopped = OSAllocatedUnfairLock(initialState: false)

    static func coverURL(index: Int, session: String, latency: Double) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = "/\(session)/\(index)_250.jpg"
        components.queryItems = [URLQueryItem(name: "latency", value: String(format: "%.3f", latency))]
        return components.url
    }

    static func install() { ImagePipeline.installURLProtocol(ListHarnessURLProtocol.self) }
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == host }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() { isStopped.withLock { $0 = true } }

    override func startLoading() {
        guard let url = request.url, let index = Int(url.lastPathComponent.split(separator: "_").first ?? "") else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let latency = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "latency" }?.value.flatMap(Double.init) ?? 0
        Self.queue.asyncAfter(deadline: .now() + latency) {
            guard !self.isStopped.withLock({ $0 }), let client = self.client else { return }
            guard let data = ListHarnessCovers.jpeg(index: index, size: Self.coverSize),
                  let response = HTTPURLResponse(
                    url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                    headerFields: ["Content-Type": "image/jpeg", "Content-Length": String(data.count)]
                  )
            else {
                client.urlProtocol(self, didFailWithError: URLError(.cannotDecodeContentData))
                return
            }
            Self.servedCount.withLock { $0 += 1 }
            client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client.urlProtocol(self, didLoad: data)
            client.urlProtocolDidFinishLoading(self)
        }
    }
}

nonisolated enum ListHarnessCovers {
    static func jpeg(index: Int, size: CGSize) -> Data? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cgContext = context.cgContext
            let hue = CGFloat((index * 47) % 360) / 360
            let endHue = (hue + 0.12).truncatingRemainder(dividingBy: 1)
            let colors = [
                UIColor(hue: hue, saturation: 0.55, brightness: 0.95, alpha: 1).cgColor,
                UIColor(hue: endHue, saturation: 0.7, brightness: 0.45, alpha: 1).cgColor
            ] as CFArray
            if let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]
            ) {
                cgContext.drawLinearGradient(
                    gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: []
                )
            }
            for shape in 0..<6 {
                let seed = CGFloat((index * 31 + shape * 97) % 100) / 100
                UIColor(white: shape.isMultiple(of: 2) ? 1 : 0, alpha: 0.18).setFill()
                let diameter = 40 + seed * 120
                cgContext.fillEllipse(in: CGRect(
                    x: seed * size.width - diameter / 2, y: CGFloat(shape) / 6 * size.height,
                    width: diameter, height: diameter
                ))
            }
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            ("\(index)" as NSString).draw(
                in: CGRect(x: 0, y: size.height / 2 - 48, width: size.width, height: 96),
                withAttributes: [
                    .font: UIFont.systemFont(ofSize: 72, weight: .heavy),
                    .foregroundColor: UIColor.white.withAlphaComponent(0.9), .paragraphStyle: style
                ]
            )
        }
        return image.jpegData(compressionQuality: 0.85)
    }
}

/// Loaded single-page (or paged ranked) feed for list harness slots.
@Observable
final class ListHarnessFeed: ListFeedSource {
    private let entries: [GalleryEntry]
    private let pageSize: Int
    private let pageStarts: [PageStart]
    var feedFindText = ""
    private static var cached: ListHarnessFeed?

    private init(entries: [GalleryEntry], pageSize: Int) {
        self.entries = entries
        self.pageSize = pageSize
        pageStarts = pageSize > 0
            ? stride(from: 0, to: entries.count, by: pageSize).enumerated().map { PageStart(page: $0 + 1, index: $1) }
            : []
    }

    static func feed(for galleries: [Gallery], pageSize: Int = 0) -> ListHarnessFeed {
        if let cached, cached.entries.count == galleries.count, cached.entries.first?.id == galleries.first?.gid,
           cached.entries.first?.gallery.coverURL == galleries.first?.coverURL, cached.pageSize == pageSize {
            return cached
        }
        let now = (galleries.first?.postedDate ?? .now).addingTimeInterval(1_700)
        let feed = ListHarnessFeed(entries: galleries.map { GalleryEntry(gallery: $0, now: now) }, pageSize: pageSize)
        cached = feed
        return feed
    }

    var feedEntries: [GalleryEntry] {
        feedFindText.isEmpty
            ? entries : entries.filter { $0.gallery.title.localizedCaseInsensitiveContains(feedFindText) }
    }
    func feedPhase(signIn: ListSignInState.Kind?) -> ListFeed.Phase { .content }
    var feedStaleError: AppError? { nil }
    var feedFooter: ListFeed.Footer { .end }
    var feedPageStarts: [PageStart] { feedFindText.isEmpty ? pageStarts : [] }
    var feedLoadTrigger: ListFeedTrigger { .count(0) }
    var feedNextPageTrigger: ListFeedTrigger { .count(0) }
    func feedLoad() async {}
    func feedLoadNextPage() {}
    func feedRefresh() async {}
    func feedRetry() {}
    func feedRetryNextPage() {}
    func feedReload() {}
    func feedRefreshReadingProgress() async {}
}

/// Counts cell body runs and detects duplicate/lookahead builds during a scroll.
nonisolated enum ListHarnessCells {
    struct Tally: Equatable, Sendable {
        var bodies = 0
        var again = 0
        var ahead = 0
    }

    private struct Log {
        var places: [String: Int] = [:]
        var runs: [Int] = []
    }

    private static let count = Atomic<Int>(0)
    private static let log = Mutex(Log())
    private static let reach = 60

    static var value: Int { count.load(ordering: .relaxed) }

    static func begin(_ ids: [String]) {
        let places = Dictionary(ids.enumerated().map { ($1, $0) }) { first, _ in first }
        log.withLock { $0 = Log(places: places) }
    }

    static func note(_ id: String) {
        count.add(1, ordering: .relaxed)
        log.withLock { if let place = $0.places[id] { $0.runs.append(place) } }
    }

    static func tally(last bodies: Int) -> Tally {
        log.withLock { log in
            let first = max(log.runs.count - max(bodies, 0), 0)
            var built = Set<Int>()
            var reached = Set<Int>()
            var front = -1
            var leap: [Int] = []
            var tally = Tally(bodies: log.runs.count - first)
            for (index, place) in log.runs.enumerated() {
                if !built.insert(place).inserted, index >= first { tally.again += 1 }
                if place <= front + reach {
                    reached.insert(place)
                    front = max(front, place)
                    leap.removeAll(keepingCapacity: true)
                } else {
                    leap.append(place)
                    if leap.count > reach {
                        reached.formUnion(leap)
                        front = leap.max() ?? front
                        leap.removeAll(keepingCapacity: true)
                    }
                }
            }
            tally.ahead = built.subtracting(reached).count
            return tally
        }
    }
}
#endif
