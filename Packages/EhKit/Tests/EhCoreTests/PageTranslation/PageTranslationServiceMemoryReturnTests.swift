import EhModels
import Foundation
import Testing
@testable import EhCore

/// After the last reader closes, the memory the models freed is handed back to the system:
/// at each of the service's times, and no more once a reader has opened.
@Suite struct PageTranslationServiceMemoryReturnTests {
    @Test func freedMemoryIsHandedBackOnceAfterTheLastReaderCloses() async throws {
        let world = try await TranslationWorld()
        let service = world.service()
        let session = await service.open()
        await service.show(session, onScreen: [1])
        try await eventually("page 1 to be translated") { session.events.isTranslated(1) }
        #expect(world.value(\.memoryReturns) == 0)

        await service.perform(.close(session.id))

        try await eventually("the freed memory to be handed back") { world.value(\.memoryReturns) == 1 }
        try await settled(service)
        #expect(world.value(\.memoryReturns) == 1)
    }

    @Test func nothingIsHandedBackWhileAnotherReaderIsOpen() async throws {
        let world = try await TranslationWorld()
        let service = world.service()
        let first = await service.open()
        let second = await service.open(gid: "another")
        await service.show(first, onScreen: [1])
        try await eventually("page 1 to be translated") { first.events.isTranslated(1) }

        await service.perform(.close(first.id))
        try await settled(service)
        try await Task.sleep(for: .milliseconds(50))
        #expect(world.value(\.memoryReturns) == 0)

        await service.perform(.close(second.id))
        try await eventually("the freed memory to be handed back") { world.value(\.memoryReturns) == 1 }
    }

    /// The models are let go over some seconds, so the memory is handed back more than once.
    @Test func itIsHandedBackAtEachOfTheTimes() async throws {
        let world = try await TranslationWorld()
        let service = world.service(memoryReturnTimes: [.zero, .milliseconds(40), .milliseconds(80)])
        let session = await service.open()

        await service.perform(.close(session.id))

        try await eventually("the freed memory to be handed back three times") { world.value(\.memoryReturns) == 3 }
        try await Task.sleep(for: .milliseconds(100))
        #expect(world.value(\.memoryReturns) == 3)
    }

    /// The wait is for a reader that comes straight back: its models are about to load again,
    /// and the allocator's pages are what they load into.
    @Test func aReaderThatOpensBeforeTheWaitIsOverStopsIt() async throws {
        let world = try await TranslationWorld()
        let service = world.service(memoryReturnTimes: [.milliseconds(300)])
        let first = await service.open()
        await service.perform(.close(first.id))

        let second = await service.open()
        try await Task.sleep(for: .milliseconds(600))
        #expect(world.value(\.memoryReturns) == 0)

        // The wait starts again from the close that is the last.
        await service.perform(.close(second.id))
        try await eventually("the freed memory to be handed back") { world.value(\.memoryReturns) == 1 }
    }
}
