import Dependencies

/// Whether getting translation ready has lasted `delay` without a break: the models have been
/// loading that long since they started. After an update of the app the first load compiles
/// the models again and takes up to a minute; the controls then say so under "Getting
/// translation ready…" (`ReaderTranslationModel.isGettingReadyLong`).
///
/// One sleep on the injected clock, started when loading starts and cancelled when it stops.
/// Its deadline is taken when loading starts, so a task that is late to run still ends at
/// the same moment.
final class ReaderTranslationLongWait {
    static let delay: Duration = .seconds(5)

    /// Loading has lasted `delay`.
    private(set) var hasLasted = false
    /// The sleep while one runs; `nil` while nothing loads and once it has lasted.
    private(set) var task: Task<Void, Never>?

    @Dependency(\.continuousClock) private var clock

    /// Cheap: the clock is read when loading first starts.
    init() {}

    /// Starts the sleep when loading starts and forgets it when loading stops. `didLast` is
    /// called once, when loading has lasted `delay`.
    func update(isLoading: Bool, didLast: @escaping @MainActor () -> Void) {
        guard isLoading else {
            stop()
            return
        }
        guard task == nil, !hasLasted else { return }
        let sleep = Self.sleep(on: clock, for: Self.delay)
        task = Task { [weak self] in
            guard (try? await sleep()) != nil, !Task.isCancelled, let self else { return }
            self.task = nil
            self.hasLasted = true
            didLast()
        }
    }

    /// Loading stopped: the models are ready, they failed, Translate was turned off or the
    /// reader closed.
    func stop() {
        task?.cancel()
        task = nil
        hasLasted = false
    }

    /// A sleep until `duration` from now on `clock`, its deadline taken now.
    private nonisolated static func sleep<C: Clock<Duration>>(
        on clock: C, for duration: Duration
    ) -> @Sendable () async throws -> Void {
        let deadline = clock.now.advanced(by: duration)
        return { try await clock.sleep(until: deadline, tolerance: nil) }
    }
}
