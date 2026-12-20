@testable import EhDatabase
import EhTestSupport
import Foundation
import Testing

@Suite struct ListPageTests {
    @Test func aListKeepsOnePageForTheRequestItAnswered() async throws {
        let database = try await TestDatabase.inMemory()
        try await database.saveListPage(["a", "b"], list: "frontpage", request: "one")

        #expect(try await database.listPage([String].self, list: "frontpage", request: "one") == ["a", "b"])
        #expect(try await database.listPage([String].self, list: "frontpage", request: "two") == nil)
        #expect(try await database.listPage([String].self, list: "popular", request: "one") == nil)
        // A page that no longer decodes is none.
        #expect(try await database.listPage(Int.self, list: "frontpage", request: "one") == nil)

        try await database.saveListPage(["c"], list: "frontpage", request: "two")

        #expect(try await database.listPage([String].self, list: "frontpage", request: "one") == nil)
        #expect(try await database.listPage([String].self, list: "frontpage", request: "two") == ["c"])
    }

    @Test(arguments: ["pages", "history", "lists"])
    func clearingRemovesIt(what: String) async throws {
        let database = try await TestDatabase.inMemory()
        try await database.saveListPage(["a"], list: "frontpage", request: "one")

        switch what {
        case "pages": try await database.deleteAllPages()
        case "history": try await database.clearHistory()
        default: try await database.deleteListPages()
        }

        #expect(try await database.listPage([String].self, list: "frontpage", request: "one") == nil)
    }
}
