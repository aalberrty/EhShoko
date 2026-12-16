import EhModels
import EhPageTranslation
import Foundation
import Testing
@testable import EhCore

/// When the repaint model is loaded: ahead of the block that will ask for it, as soon as a
/// page is known to have text outside a balloon, and never for a page that has none.
///
/// In these tests the stub drawing never asks for the model, so a load that happened was
/// started ahead.
@Suite struct PageTranslationServiceRepaintModelTests {
    private func isReady(_ service: PageTranslationService) async -> Bool {
        if case .ready = await service.inpainterState { return true }
        return false
    }

    @Test func textTheDetectorFindsOutsideABalloonStartsTheLoadWhileThePageIsStillRead() async throws {
        let (world, service, session) = try await TranslationWorld.opened(repaint: .lamaManga) {
            $0.pagesWithNotes = [1]
        }
        // The page stays in its drawing, which has asked for nothing.
        world.drawGates.hold(1)

        await service.show(session, onScreen: [1])
        try await eventually("the repaint model to be loaded") { await isReady(service) }

        #expect(world.value(\.inpainterLoads) == 1)
        #expect(!session.events.isTranslated(1))
        world.drawGates.release(1)
        try await eventually("page 1 to be translated") { session.events.isTranslated(1) }
        // The drawing found the model loaded: there is no second load.
        #expect(world.value(\.inpainterLoads) == 1)
    }

    @Test func aStoredPageWithTextOutsideABalloonStartsTheLoadWhenItsDrawingBegins() async throws {
        let world = try await TranslationWorld(setup: TranslationWorld.setup(repaint: .lamaManga))
        await world.writer.add(TranslationWorld.storedPage(1, note: true))
        let service = world.service()
        let session = await service.open()

        await service.show(session, onScreen: [1])
        try await eventually("page 1 to be drawn again") { session.events.isTranslated(1) }
        try await eventually("the repaint model to be loaded") { await isReady(service) }

        #expect(world.value(\.inpainterLoads) == 1)
        // No detector, reader or translator for a stored page.
        #expect(world.pipelineLoads.isEmpty)
    }

    @Test func aStoredPageWhoseTextIsAllInBalloonsLoadsNothingAhead() async throws {
        let world = try await TranslationWorld(setup: TranslationWorld.setup(repaint: .lamaManga))
        await world.writer.add(TranslationWorld.storedPage(1))
        let service = world.service()
        let session = await service.open()

        await service.show(session, onScreen: [1])
        try await eventually("page 1 to be drawn again") { session.events.isTranslated(1) }
        try await settled(service)

        #expect(world.value(\.inpainterLoads) == 0)
    }

    @Test func nothingIsLoadedAheadWithoutARepaintModel() async throws {
        let (world, service, session) = try await TranslationWorld.opened { $0.pagesWithNotes = [1] }

        try await service.translate(session, page: 1)
        try await settled(service)

        #expect(world.value(\.inpainterLoads) == 0)
    }

    @Test func onlyWhatThePageOnScreenWaitsForRunsAtAHighPriorityAndNoRepaintingDoes() async throws {
        let (world, service, session) = try await TranslationWorld.opened(repaint: .lamaManga) {
            $0.pagesWithNotes = [1]
        }

        await service.show(session, onScreen: [1, 2], ahead: [3])
        try await eventually("page 3 to be translated") { session.events.isTranslated(3) }
        try await settled(service)

        #expect(world.value(\.priorities) == [
            "load": .userInitiated,
            "text 1": .userInitiated, "draw 1": .utility,
            "text 2": .userInitiated, "draw 2": .userInitiated,
            "text 3": .utility, "draw 3": .utility
        ])
    }

    /// What is drawn before the notes are painted over comes while the page is still being
    /// translated, without a file; the page's file follows.
    @Test func theBalloonsOfAPageAreShownWhileItsNotesArePaintedOver() async throws {
        let (world, service, session) = try await TranslationWorld.opened(repaint: .lamaManga) {
            $0.pagesWithNotes = [1]
            $0.drawingAsksForTheRepaintModel = true
        }

        try await service.translate(session, page: 1)

        let events = session.events.all
        let first = try #require(events.firstIndex { $0.drawn != nil })
        #expect(events[first].status == .translating)
        let balloons = try #require(try await events[first].drawn?.patches())
        #expect(balloons.patches.map(\.rect) == [CGRect(x: 2, y: 3, width: 4, height: 5)])
        #expect(balloons.pageSize == CGSize(width: TranslationWorld.width(of: 1), height: TranslationWorld.height))
        #expect(events.last?.status == .translated(PageTranslationOverlay(
            patchFile: world.patchFile(of: 1), variant: events[first].drawn?.variant ?? ""
        )))
    }

    /// The repaint model is the first thing to go on a memory warning; it comes back with the
    /// block that needs it, not ahead of it, until the reader moves.
    @Test func afterAMemoryWarningNothingIsLoadedAheadUntilTheReaderMoves() async throws {
        let (world, service, session) = try await TranslationWorld.opened(repaint: .lamaManga) {
            $0.pagesWithNotes = [5, 6]
        }
        world.textGates.hold(5)

        await service.show(session, onScreen: [5])
        try await eventually("page 5 to be in the detector") { world.log.contains("text 5") }
        await service.perform(.memoryWarning)
        world.textGates.release(5)
        try await eventually("page 5 to be translated") { session.events.isTranslated(5) }
        try await settled(service)

        #expect(world.value(\.inpainterLoads) == 0)

        // The reader moves: the next page with a note loads it ahead again.
        await service.show(session, onScreen: [6])
        try await eventually("the repaint model to be loaded") { await isReady(service) }
        #expect(world.value(\.inpainterLoads) == 1)
    }

    /// A page that was being read when the reader closed must not bring the model back.
    @Test func aLoadAskedForByWorkFromBeforeTheModelsWereLetGoIsDropped() async throws {
        let (world, service, session) = try await TranslationWorld.opened(repaint: .lamaManga)
        try await service.translate(session, page: 1)
        let token = await service.modelToken

        await service.perform(.close(session.id))
        await service.readyRepaintModel(token: token)
        try await settled(service)

        #expect(world.value(\.inpainterLoads) == 0)
        if case .unloaded = await service.inpainterState {} else { Issue.record("the repaint model was loaded") }
    }
}
