import Dependencies
import EhDatabase
@testable import EhFeatures
import EhModels
import EhTestSupport
import Foundation
import Testing

@Suite struct SearchResultsModelTests {
    private func makeModel(
        _ env: ListTestEnvironment, keyword: String, recordsHistory: Bool
    ) -> SearchResultsModel {
        env.make { SearchResultsModel(keyword: keyword, recordsHistory: recordsHistory) }
    }

    @Test func aTypedSearchRecordsItsKeyword() async throws {
        let env = try ListTestEnvironment()
        let model = makeModel(env, keyword: "language:english", recordsHistory: true)

        await model.start()
        await model.start()

        #expect(try await storedHistory(env.database) == ["language:english"])
    }

    @Test func aDetailSearchNeverRecords() async throws {
        let env = try ListTestEnvironment()
        let model = makeModel(env, keyword: "uploader:\"someone\"", recordsHistory: false)

        await model.start()

        #expect(try await storedHistory(env.database).isEmpty)
    }

    @Test func searchesTheKeywordWithTheSearchFilter() async throws {
        let env = try ListTestEnvironment()
        env.transport.on(.any, reply: .fixture(ListFixture.frontpage))
        env.filterStore.searchFilter.misc = true
        let model = makeModel(env, keyword: "language:english", recordsHistory: true)

        await model.list.loadIfNeeded()

        #expect(model.list.source == .search(keyword: "language:english"))
        #expect(env.query("f_search", ofRequest: 0) == "language:english")
        #expect(model.list.phase == .content)
        await model.list.loadMore()?.value
        #expect(env.query("next", ofRequest: 1) == ListFixture.frontpageLastID)
        #expect(env.query("f_search", ofRequest: 1) == "language:english")
    }
}
