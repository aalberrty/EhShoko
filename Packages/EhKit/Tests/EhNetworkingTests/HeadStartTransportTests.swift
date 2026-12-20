import EhModels
import EhTestSupport
import Foundation
import Testing
@testable import EhNetworking

@Suite struct HeadStartTransportTests {
    private let stub = StubTransport()
    private let transport: HeadStartTransport

    init() {
        transport = HeadStartTransport(stub)
    }

    @Test func theFirstEqualRequestTakesTheAnswerAndTheNextAsksAgain() async throws {
        stub.on(.any, replies: .html("ahead"), .html("again"))
        transport.sendAhead([makeRequest()])

        #expect(try await text(makeRequest()) == "ahead")
        #expect(stub.requests.count == 1)
        #expect(try await text(makeRequest()) == "again")
        #expect(stub.requests.count == 2)
    }

    @Test func anotherRequestIsSentAsUsual() async throws {
        stub.on(.method("GET"), reply: .html("ahead"))
        stub.on(.method("HEAD"), reply: .html("itself"))
        transport.sendAhead([makeRequest()])

        #expect(try await text(makeRequest(method: "HEAD")) == "itself")
        #expect(try await text(makeRequest()) == "ahead")
    }

    @Test func aFailureReachesTheOneWhoAsked() async {
        stub.on(.any, reply: .error(URLError(.notConnectedToInternet)))
        transport.sendAhead([makeRequest()])

        let error = await #expect(throws: URLError.self) { try await transport.send(makeRequest()) }

        #expect(error?.code == .notConnectedToInternet)
        #expect(stub.requests.count == 1)
    }

    @Test func cancellingTheOneWhoWaitsCancelsTheRequest() async {
        stub.on(.any, reply: .suspendUntilCancelled)
        transport.sendAhead([makeRequest()])

        let waiting = Task { [transport] in try await transport.send(makeRequest()) }
        waiting.cancel()

        let error = await #expect(throws: URLError.self) { try await waiting.value }
        #expect(error?.code == .cancelled)
    }

    /// The second call drops what the first asked for, so the request that follows is a new one.
    @Test func onlyTheLastHeadStartCounts() async throws {
        stub.on(.method("GET"), replies: .suspendUntilCancelled, .html("itself"))
        stub.on(.method("HEAD"), reply: .html("ahead"))
        transport.sendAhead([makeRequest()])
        while stub.requests.isEmpty { await Task.yield() }
        transport.sendAhead([makeRequest(method: "HEAD")])

        #expect(try await text(makeRequest()) == "itself")
        #expect(try await text(makeRequest(method: "HEAD")) == "ahead")
    }

    @Test func anOldAnswerIsNotHandedOut() async throws {
        stub.on(.any, replies: .html("ahead"), .html("itself"))
        let transport = HeadStartTransport(stub, lifetime: .zero)
        transport.sendAhead([makeRequest()])
        while stub.requests.isEmpty { await Task.yield() }

        #expect(String(decoding: try await transport.send(makeRequest()).data, as: UTF8.self) == "itself")
    }

    @Test func invalidateDetachesInFlightWithoutBreakingActiveCallers() async throws {
        let (started, markStarted) = AsyncStream<Void>.makeStream()
        let (release, releaseFirst) = AsyncStream<Void>.makeStream()
        let firstReply = HTTPResponse(
            data: Data("first".utf8),
            response: HTTPURLResponse(url: makeRequest().url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        )
        stub.on(.any, replies: .handler { _ in
            markStarted.yield()
            for await _ in release { break }
            return firstReply
        }, .html("fresh"))

        let first = Task { [transport] in try await transport.send(makeRequest()) }
        for await _ in started { break }
        transport.invalidate()

        #expect(try await text(makeRequest()) == "fresh")
        releaseFirst.yield()
        #expect(String(decoding: try await first.value.data, as: UTF8.self) == "first")
        #expect(stub.requests.count == 2)
    }

    // MARK: The client

    /// What is asked for ahead is what the operation itself asks for, or it would be asked twice.
    @Test func theClientsOwnRequestsFindTheirHeadStart() async throws {
        stub.on(.any, reply: .fixture("Parser/List/PopularCompactList.html"))
        stub.on(.path("/g/3103480/0000000000/"), reply: .fixture("Parser/Gallery/GalleryDetail.html"))
        let client = EhClient(
            transport: transport, cookies: CookieStore(storage: InMemoryCookieStorage()), host: { .ehentai }
        )
        var filter = Filter()
        filter.doujinshi = true

        let galleryURL = try #require(URL(string: "https://e-hentai.org/g/3103480/0000000000/"))
        client.sendAhead { [$0.galleryDetail(galleryURL: galleryURL), $0.popularGalleries(filter: filter)] }
        _ = try await client.galleryDetail(gid: "3103480", galleryURL: galleryURL)
        _ = try await client.galleryList { [filter] in $0.popularGalleries(filter: filter) }
        #expect(stub.requests.count == 2)
    }

    private func text(_ request: URLRequest) async throws -> String {
        String(decoding: try await transport.send(request).data, as: UTF8.self)
    }
}
