import WebKit

extension WKWebView {
    /// `callAsyncJavaScript` in the app's own script world, through the Objective-C method.
    ///
    /// WebKit's Swift forms of this method (`async`, and the one with a `Result`) are not in
    /// WebKit.framework before iOS 18.4: an app whose minimum is below that links them from
    /// `/usr/lib/swift/libswiftWebKit.dylib`, which iOS 18.4 and later no longer have, so the
    /// app does not launch there at all. The Objective-C method is in WebKit.framework on every
    /// iOS since 14. `Scripts/check_os_links.py` fails a build that links such a library again.
    func callClientJavaScript(_ body: String, arguments: [String: Any]) async throws -> Any? {
        let answer: ScriptAnswer = try await withCheckedThrowingContinuation { continuation in
            __callAsyncJavaScript(
                body, arguments: arguments, inFrame: nil, in: .defaultClient
            ) { result, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: ScriptAnswer(value: result))
                }
            }
        }
        return answer.value
    }
}

/// A script's answer on its way to the caller that awaits it.
///
/// `@unchecked` because `Any` is not `Sendable`, but the value is safe to hand over: WebKit
/// makes a new Foundation value (a string, number, array or dictionary of these) for each
/// call and keeps no reference to it, so the awaiting caller becomes its only holder.
private struct ScriptAnswer: @unchecked Sendable {
    let value: Any?
}
