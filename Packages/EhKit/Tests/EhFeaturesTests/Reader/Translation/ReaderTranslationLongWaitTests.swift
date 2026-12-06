import Dependencies
import EhCore
@testable import EhFeatures
import Foundation
import Testing

/// `ReaderTranslationModel.isGettingReadyLong`: the tip under "Getting translation ready…"
/// comes when the models have been loading for 5 s on the reader's clock, and goes when they
/// are ready, when they fail, when Translate is turned off and when the reader closes.
///
/// Only the test clock moves the 5 s. The wait's deadline is taken when loading starts, so a
/// test that advances the clock before the model's task has run still sees the same moment.
@Suite struct ReaderTranslationLongWaitTests {
    private static let justBefore = ReaderTranslationLongWait.delay - .milliseconds(1)

    @Test func theTipComesOnlyOnceGettingReadyHasLastedFiveSeconds() async throws {
        let (harness, model) = try await gettingReady()
        let clock = harness.reader.clock

        #expect(!model.translation.isGettingReadyLong)
        await clock.advance(by: Self.justBefore)
        await readerSettle()
        #expect(!model.translation.isGettingReadyLong)
        #expect(model.translation.status == .gettingReady)

        await clock.advance(by: .milliseconds(1))
        await clockEventually(clock) { model.translation.isGettingReadyLong }
        #expect(model.translation.status == .gettingReady)
        #expect(model.translation.longWait.task == nil)
    }

    @Test func theTipGoesWhenTheModelsAreReady() async throws {
        let (harness, model) = try await longWait()

        harness.service.yield(1, .translating)
        await readerEventually { model.translation.status == .translating(page: 1) }
        #expect(!model.translation.isGettingReadyLong)

        // Loading again later is a new wait of its own.
        harness.service.yield(1, .loadingModels)
        await readerEventually { model.translation.status == .gettingReady }
        #expect(!model.translation.isGettingReadyLong)
    }

    @Test func theTipGoesWhenTheModelsFail() async throws {
        let (harness, model) = try await longWait()

        harness.service.yield(1, .failed(.pipelineFailed))
        await readerEventually { model.translation.status == .failed(page: 1) }
        #expect(!model.translation.isGettingReadyLong)
    }

    @Test func theTipGoesWhenTranslateIsTurnedOff() async throws {
        let (harness, model) = try await longWait()

        model.toggleTranslation()
        await readerEventually { !model.translation.isOn }
        #expect(!model.translation.isGettingReadyLong)
        #expect(model.translation.longWait.task == nil)

        // On again, the wait starts from nothing.
        model.toggleTranslation()
        await readerEventually { model.translation.isOn }
        harness.service.yield(1, .loadingModels)
        await readerEventually { model.translation.status == .gettingReady }
        await harness.reader.clock.advance(by: Self.justBefore)
        await readerSettle()
        #expect(!model.translation.isGettingReadyLong)
    }

    @Test func theWaitIsCancelledWithTheReader() async throws {
        let (harness, model) = try await gettingReady()
        #expect(model.translation.longWait.task != nil)

        model.close()
        #expect(model.translation.longWait.task == nil)
        await harness.reader.clock.advance(by: .seconds(60))
        await readerSettle()
        #expect(!model.translation.isGettingReadyLong)
    }

    @Test func aPageTurnDoesNotCountTheFiveSecondsAgain() async throws {
        let (harness, model) = try await gettingReady()
        // Page 1 was translated in an earlier reader; page 2 waits for the models.
        harness.service.yield(2, .loadingModels)
        harness.service.yield(1, .translated(ReaderTranslationHarness.overlay(1)))
        await readerEventually { model.translation.status == .translated }

        await harness.reader.clock.advance(by: ReaderTranslationLongWait.delay)
        await clockEventually(harness.reader.clock) { model.translation.longWait.hasLasted }
        // The models have loaded for 5 s, but the page on screen does not say "Getting ready".
        #expect(!model.translation.isGettingReadyLong)

        model.currentPageDidChange(2)
        #expect(model.translation.status == .gettingReady)
        #expect(model.translation.isGettingReadyLong)
    }

    // MARK: Helpers

    /// A reader on page 1 with Translate on, whose page waits for the models.
    private func gettingReady() async throws -> (ReaderTranslationHarness, ReaderModel) {
        let harness = try ReaderTranslationHarness()
        try await harness.models.installDefaultSet()
        try await harness.storeImageURLs()
        let model = await harness.openedModel()
        model.toggleTranslation()
        await readerEventually { harness.service.lastWindow != nil }
        harness.service.yield(1, .loadingModels)
        await readerEventually { model.translation.status == .gettingReady }
        return (harness, model)
    }

    /// The same, once getting ready has lasted 5 s.
    private func longWait() async throws -> (ReaderTranslationHarness, ReaderModel) {
        let (harness, model) = try await gettingReady()
        await harness.reader.clock.advance(by: ReaderTranslationLongWait.delay)
        await clockEventually(harness.reader.clock) { model.translation.isGettingReadyLong }
        return (harness, model)
    }
}

/// Waits for `condition`, letting the test clock wake sleeps that are due without moving it:
/// a sleep that starts after the clock reached its deadline waits for the clock's next turn.
@MainActor
private func clockEventually(
    _ clock: TestClock<Duration>,
    sourceLocation: SourceLocation = #_sourceLocation,
    _ condition: () -> Bool
) async {
    let deadline = ContinuousClock.now + .seconds(120)
    while !condition() {
        guard ContinuousClock.now < deadline else {
            Issue.record("Condition not met within 120 s", sourceLocation: sourceLocation)
            return
        }
        await clock.advance()
        try? await Task.sleep(for: .milliseconds(2))
    }
}
