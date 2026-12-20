import EhPageTranslation
import Foundation

// The models of a setup: loading them and letting them go.

extension PageTranslationService {
    // MARK: Loading and letting go

    /// Loads the setup's detector, reader and translator, when the first page needs text and
    /// not before.
    func startLoadingPipeline(_ configuration: PipelineConfiguration, priority: TaskPriority) {
        generation += 1
        let loadGeneration = generation
        let interval = PerformanceSignposts.begin(.pageTranslateLoad, configuration.modelSet.key)
        let start = clock.now
        let task = Task(priority: priority) { [environment, clock] in
            let result: Result<PagePipeline, any Error>
            do {
                result = .success(try await environment.loadPipeline(configuration))
            } catch {
                result = .failure(error)
            }
            self.pipelineLoaded(loadGeneration, result, interval: interval, took: clock.now - start)
        }
        pipelineState = .loading(task, generation: loadGeneration)
    }

    private func pipelineLoaded(
        _ loadGeneration: Int, _ result: Result<PagePipeline, any Error>, interval: PerformanceInterval, took: Duration
    ) {
        guard case .loading(_, loadGeneration) = pipelineState else {
            interval.end("cancelled")
            return
        }
        switch result {
        case let .success(pipeline):
            pipelineState = .ready(pipeline)
            interval.end("done")
            // No longer "getting ready": the pages that waited for the models wait for their turn.
            for key in pagesWaitingForText() { emit(key, .translating) }
            let translator = pipeline.loadTimings.translator.formatted(Self.seconds)
            environment.logger.info(
                "Page translation models loaded in \(took.formatted(Self.seconds)), the translator in \(translator).",
                category: Self.logCategory
            )
        case let .failure(error) where error is CancellationError:
            pipelineState = .unloaded
            interval.end("cancelled")
        case let .failure(error):
            pipelineState = .failed
            interval.end("failed")
            environment.logger.error("Page translation models did not load: \(error)", category: Self.logCategory)
        }
        pump()
    }

    /// Lets go of the loaded detector, reader and translator, or of their loading.
    func releasePipeline() {
        if case let .loading(task, _) = pipelineState { task.cancel() }
        pipelineState = .unloaded
    }
}

// MARK: - Ahead of a page, and after the last one

extension PageTranslationService {
    /// Starts loading the repaint model ahead of the block that will ask for it, and does not
    /// wait: called when the detector has found text outside every balloon on a page that is
    /// being read, and when a stored page with such text is about to be drawn. The load then
    /// runs beside the reading and translating of that page.
    ///
    /// A gallery whose text is all in balloons the detector saw loads no repaint model here. The
    /// detector's boxes are a sign and not the answer, which the drawing takes from the page's
    /// pixels: text in a balloon the detector reported and the pixels do not confirm still loads
    /// the model at its first tile. After a memory warning nothing is loaded ahead until the
    /// reader moves.
    func readyRepaintModel(token: Int) {
        guard token == modelToken, setup?.repaintModel != nil, case .unloaded = inpainterState,
              !sessions.values.contains(where: \.isUnderMemoryPressure)
        else { return }
        Task(priority: .utility) { _ = try? await self.repaintModel(token: token) }
    }

    /// The models' memory is freed when they are let go, but the allocator keeps the pages:
    /// they are handed back over the next half minute, off this actor, until a reader opens.
    func returnFreedMemorySoon() {
        memoryReturn?.cancel()
        memoryReturn = Task.detached(priority: .utility) { [environment, memoryReturnTimes] in
            let closed = ContinuousClock.now
            for time in memoryReturnTimes {
                try? await Task.sleep(until: closed + time)
                guard !Task.isCancelled else { return }
                environment.returnFreedMemory()
            }
        }
    }
}
