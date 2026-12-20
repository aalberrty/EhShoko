import EhModels
import Foundation
import Kanna

// MARK: Forum profile

extension Parser {
    /// The forum's address, against which the profile page's relative links resolve.
    static let forumBaseURL = URL(string: "https://forums.e-hentai.org/index.php")

    /// The name and picture on the forum's profile page (`index.php?showuser=<member id>`).
    ///
    /// Legacy `parseUserInfo`: the name is `div#profilename`, the picture the last image
    /// uploaded to the forum (`forums.e-hentai.org/uploads/`). A picture from anywhere else
    /// is not taken, since only the forum's own origin can be read in the sign-in's web view.
    ///
    /// - Throws: `AppError.parseFailed` when the page has no name, such as a challenge page.
    public static func parseForumProfile(doc: HTMLDocument) throws -> ForumProfile {
        guard let name = doc.at_xpath("//div[@id='profilename']")?.text?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !name.isEmpty
        else { throw AppError.parseFailed }

        let avatarURL = doc.xpath("//img").compactMap { image in
            image["src"].flatMap(forumUploadURL)
        }.last
        return ForumProfile(displayName: name, avatarURL: avatarURL)
    }

    /// `source` as an absolute address, when it is a file in the forum's uploads.
    static func forumUploadURL(_ source: String) -> URL? {
        let source = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: source, relativeTo: forumBaseURL)?.absoluteURL,
              url.scheme?.lowercased() == "https",
              url.host()?.lowercased() == "forums.e-hentai.org",
              url.path(percentEncoded: false).hasPrefix("/uploads/")
        else { return nil }
        return url
    }
}
