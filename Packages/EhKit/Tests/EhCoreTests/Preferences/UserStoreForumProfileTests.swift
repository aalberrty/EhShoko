@testable import EhCore
import EhModels
import Foundation
import Testing

@MainActor @Suite struct UserStoreForumProfileTests {
    private let avatar = URL(string: "https://forums.e-hentai.org/uploads/av-1.png")

    @Test func forumProfileIsStoredAndPersisted() {
        let storage = PreferenceStorage.ephemeral()
        let store = UserStore(storage: storage)
        store.apply(User(credits: "10"))

        store.updateForumProfile(ForumProfile(displayName: "Example Reader", avatarURL: avatar), pictureFile: "picture-x")

        #expect(store.displayName == "Example Reader")
        #expect(store.avatarURL == avatar)
        #expect(store.pictureFile == "picture-x")
        #expect(store.credits == "10")
        store.waitForPendingWrites()
        let reloaded = UserStore(storage: storage)
        #expect(reloaded.displayName == "Example Reader" && reloaded.pictureFile == "picture-x")
    }

    @Test func aProfileWithoutPictureForgetsTheEarlierOne() {
        let store = UserStore(storage: .ephemeral())
        store.updateForumProfile(ForumProfile(displayName: "Example Reader", avatarURL: avatar), pictureFile: "picture-x")
        store.updateForumProfile(ForumProfile(displayName: "Renamed Reader"), pictureFile: nil)
        #expect(store.displayName == "Renamed Reader")
        #expect(store.avatarURL == nil && store.pictureFile == nil)
    }

    @Test func clearForgetsNameAddressAndPicture() {
        let storage = PreferenceStorage.ephemeral()
        let store = UserStore(storage: storage)
        store.updateForumProfile(ForumProfile(displayName: "Example Reader", avatarURL: avatar), pictureFile: "picture-x")
        store.clear()
        #expect(store.displayName == nil && store.avatarURL == nil && store.pictureFile == nil)
        store.waitForPendingWrites()
        #expect(UserStore(storage: storage).user == User())
    }

    @Test func aStoredUserWithoutPictureFileStillLoads() {
        // Profiles stored before the picture's file existed.
        let storage = PreferenceStorage.ephemeral()
        storage.defaults.set(Data(#"{"displayName":"Example Reader","avatarURL":"https://forums.e-hentai.org/uploads/av-1.png"}"#.utf8), forKey: "user")
        let store = UserStore(storage: storage)
        #expect(store.displayName == "Example Reader")
        #expect(store.pictureFile == nil)
    }
}
