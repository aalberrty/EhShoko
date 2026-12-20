import Foundation

/// One of the user's settings profiles on the site's settings page.
public struct EhProfile: Comparable, Identifiable, Hashable, Sendable {
    public var id: Int { value }
    public let value: Int
    public let name: String
    public let isSelected: Bool

    public init(value: Int, name: String, isSelected: Bool) {
        self.value = value
        self.name = name
        self.isSelected = isSelected
    }

    public static func < (lhs: EhProfile, rhs: EhProfile) -> Bool { lhs.value < rhs.value }
    /// The site's default profile, which cannot be deleted.
    public var isDefault: Bool { value == 1 }
}

/// Raw value is the site's `profile_action` form value.
public enum EhProfileAction: String, Sendable, Hashable {
    case create, delete, rename, `default`
}

public struct VerifyEhProfileResponse: Sendable, Equatable {
    public let profileValue: Int?
    public let isProfileNotFound: Bool

    public init(profileValue: Int?, isProfileNotFound: Bool) {
        self.profileValue = profileValue
        self.isProfileNotFound = isProfileNotFound
    }
}

public struct FavoriteFolder: Sendable, Hashable, Codable, Identifiable {
    public let index, count: Int
    public let name: String
    public var id: Int { index }

    public init(index: Int, name: String, count: Int) {
        self.index = index
        self.name = name
        self.count = count
    }
}

/// Carried next to list galleries (keyed by gid) rather than inside `Gallery` because it describes the account.
public struct FavoriteMark: Sendable, Hashable, Codable {
    public let folder: Int
    public let favoritedDate: Date?

    public init(folder: Int, favoritedDate: Date? = nil) {
        self.folder = folder
        self.favoritedDate = favoritedDate
    }
}

/// Raw values are the site's `favcat` identifiers.
public enum FavoritesType: String, Codable, Sendable, Hashable, CaseIterable {
    case all = "all"
    case favorite0 = "favorite_0", favorite1 = "favorite_1", favorite2 = "favorite_2"
    case favorite3 = "favorite_3", favorite4 = "favorite_4", favorite5 = "favorite_5"
    case favorite6 = "favorite_6", favorite7 = "favorite_7", favorite8 = "favorite_8"
    case favorite9 = "favorite_9"

    /// Folder number 0–9, or `-1` for `.all`.
    public var index: Int {
        switch self {
        case .all: -1
        case .favorite0: 0
        case .favorite1: 1
        case .favorite2: 2
        case .favorite3: 3
        case .favorite4: 4
        case .favorite5: 5
        case .favorite6: 6
        case .favorite7: 7
        case .favorite8: 8
        case .favorite9: 9
        }
    }
}

public struct ForumProfile: Sendable, Equatable {
    public var displayName: String
    public var avatarURL: URL?

    public init(displayName: String, avatarURL: URL? = nil) {
        self.displayName = displayName
        self.avatarURL = avatarURL
    }
}

/// The daily login reward ("It is the dawn of a new day!").
public struct Greeting: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var gainedEXP, gainedCredits, gainedGP, gainedHath: Int?
    public var updateTime: Date?

    public init(
        id: UUID = .init(), gainedEXP: Int? = nil, gainedCredits: Int? = nil,
        gainedGP: Int? = nil, gainedHath: Int? = nil, updateTime: Date? = nil
    ) {
        self.id = id
        self.gainedEXP = gainedEXP
        self.gainedCredits = gainedCredits
        self.gainedGP = gainedGP
        self.gainedHath = gainedHath
        self.updateTime = updateTime
    }

    public var gainedNothing: Bool {
        gainedEXP == nil && gainedCredits == nil && gainedGP == nil && gainedHath == nil
    }
}

public struct User: Codable, Sendable, Equatable {
    /// Forum address; the app renders `pictureFile` instead because the forum challenges non-browser requests.
    public var avatarURL: URL?
    public var displayName, pictureFile, apikey, credits, galleryPoints: String?
    public var greeting: Greeting?
    public var favoriteCategories: [Int: String]?

    public init(
        displayName: String? = nil, avatarURL: URL? = nil, pictureFile: String? = nil,
        apikey: String? = nil, credits: String? = nil, galleryPoints: String? = nil,
        greeting: Greeting? = nil, favoriteCategories: [Int: String]? = nil
    ) {
        self.displayName = displayName
        self.avatarURL = avatarURL
        self.pictureFile = pictureFile
        self.apikey = apikey
        self.credits = credits
        self.galleryPoints = galleryPoints
        self.greeting = greeting
        self.favoriteCategories = favoriteCategories
    }
}
