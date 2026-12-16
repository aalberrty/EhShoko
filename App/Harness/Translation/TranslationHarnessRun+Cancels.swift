#if DEBUG || HARNESS
import EhCore
import Foundation

/// The run that cancels pages in the service.
extension TranslationHarnessRun {
    /// One page translated whole first, so the models are loaded (unless
    /// `-TranslationHarnessCancelCold YES`); then each page is asked for and the window
    /// emptied some seconds later (`-TranslationHarnessCancelAfter`, counted
    /// from the page being asked for or, with `-TranslationHarnessCancelStage`, from that
    /// stage's first call). The time kept is from the cancel to the return of the model call
    /// that was under way: a Core ML call cannot be stopped; a language model stops between
    /// two tokens, or between two steps of evaluating its prompt, and its record says which.
    func runCancels() async throws {
        let files = try pageFiles()
        let count = options.pageCount > 0 ? options.pageCount : 10
        let service = try await openService(on: prepareGround())
        defer { service.session.setWindow(.empty) }

        if options.cancelWarmsUp {
            await say("loading the models with one page")
            let warmUp = PageTranslationPage(index: 100_000, imageURL: files[0])
            service.session.setWindow(PageTranslationWindow(onScreen: [warmUp]))
            guard let final = await service.events.waitForFinal(of: warmUp.index, until: deadline) else {
                result.stoppedBecause = "time limit before the models were loaded"
                await close(service)
                return
            }
            await keep(final, page: warmUp, askedAtS: 0, service: service)
        }

        for index in 0..<count {
            guard !isPastDeadline else {
                result.stoppedBecause = "time limit after \(index) cancels"
                break
            }
            await say("cancel \(index + 1) of \(count)")
            let page = PageTranslationPage(index: index, imageURL: files[index % files.count])
            let after = options.cancelAfters[index % options.cancelAfters.count]
            let asked = clock.now
            service.session.setWindow(PageTranslationWindow(onScreen: [page]))
            var msUntilStage: Double?
            if let stage = options.cancelStage, await wait(for: stage, of: index, in: service) {
                msUntilStage = TranslationHarnessCalls.milliseconds(clock.now - asked)
            }
            try? await Task.sleep(for: .seconds(after))
            let cancelled = clock.now
            let underWay = service.calls.stagesUnderWay
            let ended = await service.events.final(of: index)
            service.session.setWindow(.empty)
            let ms = await service.calls.idle(since: cancelled)
            let taken = service.calls.take()
            result.cancels.append(
                TranslationHarnessResult.Cancel(
                    index: index, file: page.imageURL.lastPathComponent, cancelledAfterS: after,
                    stage: options.cancelStage?.rawValue, msUntilStage: msUntilStage, finishedFirst: ended != nil,
                    endedAs: ended?.event.status.harnessName, callsUnderWay: underWay.map(\.rawValue), msUntilIdle: ms,
                    calls: taken.tallies, generations: taken.generations.isEmpty ? nil : taken.generations
                )
            )
            await write()
            // Let the service settle before the next page, so pages do not queue.
            try? await Task.sleep(for: .milliseconds(300))
        }
        await close(service)
    }

    /// Waits until a call of `stage` is under way for the page. False when the page ended
    /// first (a page with no text never reaches the translator) or the run's time is up.
    private func wait(for stage: TranslationHarnessCalls.Stage, of index: Int, in service: Service) async -> Bool {
        var polls = 0
        while !isPastDeadline {
            if service.calls.stagesUnderWay.contains(stage) { return true }
            polls += 1
            // The page's end is asked of an actor, so less often than the calls are looked at.
            if polls.isMultiple(of: 25), await service.events.final(of: index) != nil { return false }
            try? await Task.sleep(for: .milliseconds(2))
        }
        return false
    }
}
#endif
