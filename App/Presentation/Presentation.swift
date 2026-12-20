import EhModels
import Foundation
import SwiftUI
import UIKit

// Disambiguates `EhModels.Category` over the Objective-C runtime's `Category` across the app module.
typealias Category = EhModels.Category

// MARK: - AppError & ErrorStateView

@MainActor
extension AppError {
    var symbol: String {
        switch self {
        case .databaseCorrupted: "exclamationmark.triangle.fill"
        case .ipBanned: "network.badge.shield.half.filled"
        case .copyrightClaim, .expunged: "trash.circle.fill"
        case .networkingFailed: "wifi.exclamationmark"
        case .parseFailed: "rectangle.and.text.magnifyingglass"
        case .exhentaiAccessDenied: "person.crop.circle.badge.xmark"
        case .loginNotAccepted: "person.crop.circle.badge.exclamationmark"
        case .challenged: "exclamationmark.shield.fill"
        case .notOnEhentai: "eye.slash.circle.fill"
        case .loginRequired: "person.crop.circle.badge.questionmark.fill"
        case .serverError: "server.rack"
        case .notFound, .unknown, .noUpdates, .webImageFailed: "questionmark.circle.fill"
        }
    }

    var headline: String? {
        typealias Headline = L10n.Localizable.ErrorView.Headline
        return switch self {
        case .databaseCorrupted: Headline.databaseCorrupted
        case .copyrightClaim: Headline.copyrightClaim
        case .ipBanned: Headline.ipBanned
        case .expunged: Headline.expunged
        case .networkingFailed: Headline.networkingFailed
        case .parseFailed: Headline.parseFailed
        case .exhentaiAccessDenied: Headline.exhentaiAccessDenied
        case .loginRequired: Headline.loginRequired
        case .loginNotAccepted: Headline.loginNotAccepted
        case .serverError: Headline.serverError
        case .challenged: Headline.challenge
        case .notOnEhentai: Headline.notOnEhentai
        case .notFound: Headline.notFound
        case .webImageFailed, .noUpdates, .unknown: Headline.unknown
        }
    }

    var alertText: String {
        typealias Title = L10n.Localizable.ErrorView.Title
        return switch self {
        case .databaseCorrupted: Title.databaseCorrupted
        case .copyrightClaim(let owner): Title.copyrightClaim(owner)
        case .ipBanned(let interval): Title.ipBanned(interval.localizedDescription)
        case .expunged(let reason):
            reason == L10n.Constant.Website.Response.galleryUnavailable ? Title.galleryUnavailable : reason
        case .networkingFailed: Title.network
        case .parseFailed: Title.parsing
        case .exhentaiAccessDenied: Title.exhentaiAccessDenied
        case .loginRequired: Title.loginRequired
        case .loginNotAccepted: L10n.Localizable.LoginView.Failed.notAccepted
        case .challenged: Title.challenge
        case .notOnEhentai: Title.notOnEhentai
        case .serverError(let status): Title.serverError("\(status)")
        case .notFound: Title.notFound
        case .noUpdates, .webImageFailed, .unknown: Title.unknown
        }
    }
}

extension ErrorStateView {
    init(
        error: AppError,
        actionTitle: String? = nil,
        secondaryAction: SecondaryAction? = nil,
        retry: (() -> Void)? = nil
    ) {
        self.init(
            title: error.headline, message: error.alertText, systemImage: error.symbol,
            actionTitle: actionTitle, secondaryAction: secondaryAction, retry: retry
        )
    }

    init(error: AppError, retryTitle: String, retry: (() -> Void)? = nil) {
        self.init(error: error, actionTitle: retryTitle, retry: retry)
    }
}

// MARK: - Categories, Tags & Gallery Metadata

extension Category {
    func color(for host: GalleryHost) -> Color { Color("\(host.rawValue)/\(rawValue)") }

    var localizedName: String {
        typealias Val = L10n.Localizable.Enum.Category.Value
        return switch self {
        case .doujinshi: Val.doujinshi
        case .manga: Val.manga
        case .artistCG: Val.artistCG
        case .gameCG: Val.gameCG
        case .western: Val.western
        case .nonH: Val.nonH
        case .imageSet: Val.imageSet
        case .cosplay: Val.cosplay
        case .asianPorn: Val.asianPorn
        case .misc: Val.misc
        case .private: Val.private
        }
    }
}

extension TagNamespace {
    var localizedName: String {
        typealias Val = L10n.Localizable.Enum.TagNamespace.Value
        return switch self {
        case .reclass: Val.reclass
        case .language: Val.language
        case .parody: Val.parody
        case .character: Val.character
        case .group: Val.group
        case .artist: Val.artist
        case .male: Val.male
        case .female: Val.female
        case .mixed: Val.mixed
        case .cosplayer: Val.cosplayer
        case .other: Val.other
        case .temp: Val.temp
        }
    }
}

extension GalleryTag.Content {
    // Fixed dark ink on light custom tag backgrounds; `.secondary` turns light in Dark Mode.
    var textColor: Color? { backgroundColor.map { $0.isLight ? Color.black.opacity(0.72) : .white } }
}

extension GalleryVisibility {
    var localizedName: String {
        switch self {
        case .yes:
            return L10n.Localizable.Enum.GalleryVisibility.Value.yes
        case .no(let reason):
            let expunged = L10n.Localizable.Enum.GalleryVisibility.Value.No.Reason.expunged
            return L10n.Localizable.Enum.GalleryVisibility.Value.no(reason == "Expunged" ? expunged : reason)
        }
    }
}

extension ArchiveResolution {
    var localizedName: String {
        self == .original ? L10n.Localizable.Enum.ArchiveResolution.Value.original : rawValue
    }
}

extension GalleryArchive.HathArchive {
    var price: String { gpPrice == "Free" ? L10n.Localizable.Struct.HathArchive.Price.free : gpPrice }
}

extension ParsedTitle {
    var credit: String? { credit { "\($0) (\($1))" } }
    var dottedCredit: String? { credit { "\($0) · \($1)" } }
}

// MARK: - Filters, Reading, Appearance & Policies

extension FilterRange {
    var localizedName: String {
        switch self {
        case .search: L10n.Localizable.Enum.FilterRange.Value.search
        case .global: L10n.Localizable.Enum.FilterRange.Value.global
        case .watched: L10n.Localizable.Enum.FilterRange.Value.watched
        }
    }
}

extension ToplistsType {
    var localizedName: String {
        switch self {
        case .yesterday: L10n.Localizable.Enum.ToplistsType.Value.yesterday
        case .pastMonth: L10n.Localizable.Enum.ToplistsType.Value.pastMonth
        case .pastYear: L10n.Localizable.Enum.ToplistsType.Value.pastYear
        case .allTime: L10n.Localizable.Enum.ToplistsType.Value.allTime
        }
    }
}

extension ReadingDirection {
    var localizedName: String {
        switch self {
        case .vertical: L10n.Localizable.Enum.ReadingDirection.Value.vertical
        case .rightToLeft: L10n.Localizable.Enum.ReadingDirection.Value.rightToLeft
        case .leftToRight: L10n.Localizable.Enum.ReadingDirection.Value.leftToRight
        }
    }

    var symbolName: String {
        switch self {
        case .leftToRight: "arrow.right"
        case .rightToLeft: "arrow.left"
        case .vertical: "arrow.down"
        }
    }
}

extension PreferredColorScheme {
    var localizedName: String {
        switch self {
        case .automatic: L10n.Localizable.Enum.PreferredColorScheme.Value.automatic
        case .light: L10n.Localizable.Enum.PreferredColorScheme.Value.light
        case .dark: L10n.Localizable.Enum.PreferredColorScheme.Value.dark
        }
    }

    var userInterfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .automatic: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }
}

extension AutoLockPolicy {
    var localizedName: String {
        switch self {
        case .never: L10n.Localizable.Enum.AutoLockPolicy.Value.never
        case .instantly: L10n.Localizable.Enum.AutoLockPolicy.Value.instantly
        case .sec15: L10n.Localizable.Common.Value.seconds("\(rawValue)")
        case .min1: L10n.Localizable.Common.Value.minute("\(rawValue / 60)")
        case .min5, .min10, .min30: L10n.Localizable.Common.Value.minutes("\(rawValue / 60)")
        }
    }
}

// MARK: - Formatting, Greetings, Site Names & Colors

extension BanInterval {
    var localizedDescription: String {
        typealias Val = L10n.Localizable.Common.Value
        let and = L10n.Localizable.Enum.BanInterval.Description.and
        func unit(_ value: Int, _ singular: (String) -> String, _ plural: (String) -> String) -> String {
            value == 1 ? singular("\(value)") : plural("\(value)")
        }
        var parts: [String]
        switch self {
        case .days(let days, let hours):
            parts = [unit(days, Val.day, Val.days)]
            if let hours { parts += [and, unit(hours, Val.hour, Val.hours)] }
        case .hours(let hours, let minutes):
            parts = [unit(hours, Val.hour, Val.hours)]
            if let minutes { parts += [and, unit(minutes, Val.minute, Val.minutes)] }
        case .minutes(let minutes, let seconds):
            parts = [unit(minutes, Val.minute, Val.minutes)]
            if let seconds { parts += [and, unit(seconds, Val.second, Val.seconds)] }
        case .unrecognized(let content):
            parts = [content]
        }
        return parts.filter { !$0.isEmpty }.joined(separator: " ")
    }
}

extension Greeting {
    var rewards: [String] {
        [(gainedEXP, "EXP"), (gainedCredits, "Credits"), (gainedGP, "GP"), (gainedHath, "Hath")]
            .compactMap { value, unit in value.map { "\($0.formatted(.number)) \(unit)" } }
    }

    var gainContent: String? {
        let items = rewards
        guard !items.isEmpty else { return nil }
        typealias Mark = L10n.Localizable.Struct.Greeting.Mark
        let body = items.enumerated().map { idx, item in
            if idx == 0 { item }
            else if idx == items.count - 1 { Mark.and + item }
            else { Mark.separator + item }
        }.joined()
        return Mark.start + body + Mark.end
    }
}

extension Date {
    private static let shortDateAndTimeStyle = Date.FormatStyle()
        .year(.twoDigits).month(.defaultDigits).day(.defaultDigits).hour().minute()

    var shortDateAndTime: String {
        formatted(Self.shortDateAndTimeStyle)
    }
}

extension RGBColor {
    var color: Color { Color(red: red, green: green, blue: blue) }

    init?(_ color: Color) {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }
        // Clamp extended-range (Display P3 / extended sRGB) components into standard 0...1 sRGB.
        self.init(
            red: min(max(Double(red), 0), 1),
            green: min(max(Double(green), 0), 1),
            blue: min(max(Double(blue), 0), 1)
        )
    }
}

enum SiteName {
    static func localized(_ name: String) -> String {
        Bundle.main.localizedString(forKey: name, value: name, table: "SiteNames")
    }
}

extension Language {
    var localizedName: String { SiteName.localized(rawValue) }
}
