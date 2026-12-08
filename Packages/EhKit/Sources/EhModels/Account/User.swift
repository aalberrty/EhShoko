import Foundation

/// The signed-in user's profile as scraped from the site.
public struct User: Codable, Sendable, Equatable {
    public var displayName: String?
    /// The picture's address on the forum. The app never loads it: the forum challenges
    /// requests that are not from a browser, so the picture is drawn from `pictureFile`.
    public var avatarURL: URL?
    /// The name of the picture's file the web sign-in saved (`AccountPictureStore`).
    public var pictureFile: String?
    public var apikey: String?

    public var credits: String?
    public var galleryPoints: String?

    public var greeting: Greeting?

    /// The user's names for favorite folders 0–9.
    public var favoriteCategories: [Int: String]?

    public init(
        displayName: String? = nil,
        avatarURL: URL? = nil,
        pictureFile: String? = nil,
        apikey: String? = nil,
        credits: String? = nil,
        galleryPoints: String? = nil,
        greeting: Greeting? = nil,
        favoriteCategories: [Int: String]? = nil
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

    public static let empty = User()

    /// The user's own name for favorite folder `index`, or `nil` when the folder still has
    /// the site's default name (`"Favorites N"`) and should be shown localized instead.
    public func customFavoriteCategoryName(index: Int) -> String? {
        guard let name = favoriteCategories?[index], name != "Favorites \(index)" else { return nil }
        return name
    }
}
