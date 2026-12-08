import Foundation

/// What the forum's profile page says about the signed-in user.
public struct ForumProfile: Sendable, Equatable {
    public var displayName: String
    /// The picture the user uploaded to the forum, if any.
    public var avatarURL: URL?

    public init(displayName: String, avatarURL: URL? = nil) {
        self.displayName = displayName
        self.avatarURL = avatarURL
    }
}
