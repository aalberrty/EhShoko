import Testing

/// Waits until `condition` holds, failing the test after two minutes. Generous because every
/// test of the package starts at once: on a slow machine a test's own tasks can wait most of
/// a minute for their turn, and the limit is only there for a test that hangs.
func eventually(
    _ comment: Comment? = nil, sourceLocation: SourceLocation = #_sourceLocation,
    _ condition: () async -> Bool
) async {
    let deadline = ContinuousClock.now + .seconds(120)
    while await !condition() {
        guard ContinuousClock.now < deadline else {
            Issue.record(comment ?? "Condition never became true", sourceLocation: sourceLocation)
            return
        }
        try? await Task.sleep(for: .milliseconds(2))
    }
}
