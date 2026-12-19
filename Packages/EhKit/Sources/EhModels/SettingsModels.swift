import Foundation

/// Background timeout before re-authentication (seconds; `.never` is `-1`).
public enum AutoLockPolicy: Int, Codable, Sendable, Hashable, CaseIterable, Identifiable {
    case never = -1, instantly = 0, sec15 = 15, min1 = 60, min5 = 300, min10 = 600, min30 = 1800
}

public enum PreferredColorScheme: Int, Codable, Sendable, Hashable, CaseIterable, Identifiable {
    case automatic, light, dark
}

public enum ReadingDirection: Int, Codable, Sendable, Hashable, CaseIterable, Identifiable {
    case vertical, rightToLeft, leftToRight
}

public struct QuickSearchWord: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var name, content: String

    public init(id: UUID = .init(), name: String, content: String) {
        self.id = id
        self.name = name
        self.content = content
    }

    public static var empty: Self { .init(name: "", content: "") }
}

/// Opaque sRGB colour (`0...1`), persisted as `{"red", "green", "blue"}` for legacy compatibility.
public struct RGBColor: Codable, Sendable, Hashable {
    public var red, green, blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// Parses a six-digit hex string without `#` (e.g. `"FF8800"`).
    public init?(hex: String) {
        guard hex.count == 6, let value = Int(hex, radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    public static let systemBlue = RGBColor(red: 0, green: 122 / 255, blue: 1)

    /// Perceived-brightness threshold for dark vs light tag text.
    public var isLight: Bool { (red * 0.299 + green * 0.587 + blue * 0.114) * 255 > 151 }
}

public enum GalleryHost: String, Codable, Sendable, Hashable, CaseIterable, Identifiable {
    case ehentai = "E-Hentai"
    case exhentai = "ExHentai"

    private static let ehentaiURL = URL(string: "https://e-hentai.org/")!
    private static let exhentaiURL = URL(string: "https://exhentai.org/")!
    private static let ehentaiCookieURLs = [ehentaiURL]
    private static let exhentaiCookieURLs = [exhentaiURL, URL(string: "https://s.exhentai.org/")!]

    public var url: URL { self == .ehentai ? Self.ehentaiURL : Self.exhentaiURL }
    public var cookieURLs: [URL] { self == .ehentai ? Self.ehentaiCookieURLs : Self.exhentaiCookieURLs }
}

public enum DesignStyle: String, Codable, Sendable, Hashable, CaseIterable {
    case shelf, wall, ledger
}

public enum BarStyle: String, Codable, Sendable, Hashable, CaseIterable {
    case tabs, command
}

/// Declaration order is the display order in Settings, wizard and `DesignChoices.differences(from:)`.
public enum DesignPart: String, Sendable, Hashable, CaseIterable {
    case bar, start, list, gallery, reader, search, library, look

    public var options: [DesignOption] {
        self == .bar ? BarStyle.allCases.map(DesignOption.bar) : DesignStyle.allCases.map(DesignOption.style)
    }
}

public enum DesignOption: Sendable, Hashable {
    case bar(BarStyle)
    case style(DesignStyle)
}

public struct DesignChoices: Codable, Sendable, Hashable {
    public var bar: BarStyle
    public var start, list, gallery, reader, search, library, look: DesignStyle

    public init(
        bar: BarStyle, start: DesignStyle, list: DesignStyle, gallery: DesignStyle,
        reader: DesignStyle, search: DesignStyle, library: DesignStyle, look: DesignStyle
    ) {
        self.bar = bar
        self.start = start
        self.list = list
        self.gallery = gallery
        self.reader = reader
        self.search = search
        self.library = library
        self.look = look
    }

    public init(preset: DesignStyle) {
        self.init(
            bar: preset == .shelf ? .tabs : .command,
            start: preset, list: preset, gallery: preset, reader: preset,
            search: preset, library: preset, look: preset
        )
    }

    public var preset: DesignStyle? {
        DesignStyle.allCases.first { DesignChoices(preset: $0) == self }
    }

    /// Preset with the most matching parts; ties break in `DesignStyle` order (Shelf, then Wall).
    public var nearestPreset: DesignStyle {
        var nearest = DesignStyle.shelf
        var nearestDifferences = Int.max
        for style in DesignStyle.allCases {
            let count = differences(from: style).count
            if count < nearestDifferences {
                nearest = style
                nearestDifferences = count
            }
        }
        return nearest
    }

    public func differences(from preset: DesignStyle) -> [DesignPart] {
        let reference = DesignChoices(preset: preset)
        return DesignPart.allCases.filter { self[$0] != reference[$0] }
    }

    /// Ignores an option whose kind (`.bar` vs `.style`) does not match `part`.
    public subscript(part: DesignPart) -> DesignOption {
        get {
            switch part {
            case .bar: .bar(bar)
            case .start: .style(start)
            case .list: .style(list)
            case .gallery: .style(gallery)
            case .reader: .style(reader)
            case .search: .style(search)
            case .library: .style(library)
            case .look: .style(look)
            }
        }
        set {
            switch (part, newValue) {
            case (.bar, .bar(let value)): bar = value
            case (.start, .style(let value)): start = value
            case (.list, .style(let value)): list = value
            case (.gallery, .style(let value)): gallery = value
            case (.reader, .style(let value)): reader = value
            case (.search, .style(let value)): search = value
            case (.library, .style(let value)): library = value
            case (.look, .style(let value)): look = value
            default: break
            }
        }
    }
}

public enum WallDensity: String, Codable, Sendable, Hashable, CaseIterable {
    case large, medium, small
}

/// App preferences; persisted per-field by `SettingsStore`.
public struct Setting: Sendable, Equatable {
    public var galleryHost: GalleryHost = .ehentai
    public var showsNewDawnGreeting = false

    public var enablesTagsExtension = false {
        didSet {
            if !enablesTagsExtension {
                translatesTags = false
                showsTagsSearchSuggestion = false
                showsImagesInTags = false
            }
        }
    }
    public var translatesTags = false, showsTagsSearchSuggestion = false, showsImagesInTags = false
    public var redirectsLinksToSelectedHost = false, detectsLinksFromClipboard = false
    public var backgroundBlurRadius: Double = 10
    public var autoLockPolicy: AutoLockPolicy = .never

    public var preferredColorScheme: PreferredColorScheme = .automatic
    public var accentColor: RGBColor = .systemBlue
    public var showsTagsInList = false, listTagsNumberMaximum = 0, displaysJapaneseTitle = true

    public var readingDirection: ReadingDirection = .vertical
    public var prefetchLimit = 10
    public var enablesLandscape = false, enablesDualPageMode = false, exceptCover = false
    public var contentDividerHeight: Double = 0, maximumScaleFactor: Double = 3, doubleTapScaleFactor: Double = 2
    public var bypassesSNIFiltering = false

    public var designBar: BarStyle = .tabs
    public var designStart: DesignStyle = .shelf, designList: DesignStyle = .shelf
    public var designGallery: DesignStyle = .shelf, designReader: DesignStyle = .shelf
    public var designSearch: DesignStyle = .shelf, designLibrary: DesignStyle = .shelf
    public var designLook: DesignStyle = .shelf
    public var designCustom: DesignChoices?
    public var wallDensity: WallDensity = .medium
    public var ledgerShowsCovers = true, lastFavoriteFolder = 0, experienceOfferShown = false
    public var lastPlace: GalleryListKind?

    public var pageTranslationDetector: TextDetectorChoice = .default
    public var pageTranslationReader: TextReaderChoice = .default
    public var pageTranslationTranslator: TranslatorChoice = .default
    public var pageTranslationRepaint: RepaintChoice = .default
    public var pageTranslationTranslatesSoundEffects = false
    public var pageTranslationSourceAddress = ""
    public var pageTranslationPendingDetector: TextDetectorChoice?
    public var pageTranslationPendingReader: TextReaderChoice?
    public var pageTranslationPendingTranslator: TranslatorChoice?
    public var pageTranslationPendingRepaint: RepaintChoice?

    public init() {}
}
