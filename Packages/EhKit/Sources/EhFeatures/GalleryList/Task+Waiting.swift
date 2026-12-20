extension Task where Success == Void, Failure == Never {
    /// Waits until this task finishes or the calling task is cancelled, whichever comes first.
    ///
    /// Unlike `value`, cancelling the caller ends the wait at once and leaves this task running.
    /// A view's task that waits for a load its model owns must not stay suspended, holding the
    /// model, after the view went away: the model could not be released, so its loads could not
    /// be cancelled with it.
    nonisolated func waitUnlessCancelled() async {
        // A stream's `next()` returns when the stream ends and when its caller is cancelled.
        let (end, continuation) = AsyncStream<Never>.makeStream()
        Task<Void, Never> {
            await self.value
            continuation.finish()
        }
        for await _ in end {}
    }
}
