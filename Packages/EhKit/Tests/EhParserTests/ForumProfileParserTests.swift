import EhModels
import Foundation
import Testing
@testable import EhParser

/// Invented, minimal pages in the shape of the forum's profile page.
struct ForumProfileParserTests {
    private static func page(name: String = "Example Reader", images: [String] = []) -> String {
        let imageTags = images.map { #"<img src="\#($0)" alt="">"# }.joined()
        return """
        <html><body><table class="ipbtable"><tr>
        <td><div id="profilename">\(name)</div>\(imageTags)</td>
        </tr></table></body></html>
        """
    }

    @Test func nameAndPicture() throws {
        let doc = try html(Self.page(
            name: "  Example Reader\n", images: ["https://forums.e-hentai.org/uploads/av-00000.png"]
        ))
        let profile = try Parser.parseForumProfile(doc: doc)
        #expect(profile.displayName == "Example Reader")
        #expect(profile.avatarURL == URL(string: "https://forums.e-hentai.org/uploads/av-00000.png"))
    }

    @Test func nameWithoutPicture() throws {
        let doc = try html(Self.page(images: ["https://forums.e-hentai.org/style_images/ambience/folder.gif"]))
        let profile = try Parser.parseForumProfile(doc: doc)
        #expect(profile.displayName == "Example Reader")
        #expect(profile.avatarURL == nil)
    }

    @Test func pictureFromElsewhereIsNotTaken() throws {
        let doc = try html(Self.page(images: [
            "https://example.com/uploads/av-1.png", "http://forums.e-hentai.org/uploads/av-2.png"
        ]))
        #expect(try Parser.parseForumProfile(doc: doc).avatarURL == nil)
    }

    @Test func relativePictureResolvesOnTheForum() throws {
        let doc = try html(Self.page(images: ["uploads/av-3.jpg"]))
        #expect(
            try Parser.parseForumProfile(doc: doc).avatarURL
                == URL(string: "https://forums.e-hentai.org/uploads/av-3.jpg")
        )
    }

    @Test func lastUploadedPictureWins() throws {
        // Legacy kept the last matching image.
        let doc = try html(Self.page(images: [
            "https://forums.e-hentai.org/uploads/av-4.png", "https://forums.e-hentai.org/uploads/av-5.png"
        ]))
        #expect(
            try Parser.parseForumProfile(doc: doc).avatarURL
                == URL(string: "https://forums.e-hentai.org/uploads/av-5.png")
        )
    }

    @Test func pageWithoutNameFails() throws {
        let challenge = try html(
            #"<html><head><title>Just a moment...</title></head><body><div class="main-wrapper"></div></body></html>"#
        )
        #expect(throws: AppError.parseFailed) { try Parser.parseForumProfile(doc: challenge) }
        #expect(throws: AppError.parseFailed) { try Parser.parseForumProfile(doc: html(Self.page(name: "  "))) }
    }
}
