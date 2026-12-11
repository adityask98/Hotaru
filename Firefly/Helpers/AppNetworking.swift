import Foundation

/// Preserves the `Authorization` header across HTTP redirects to the same host.
///
/// `URLSession`'s default redirect handling strips sensitive headers (including
/// `Authorization`) whenever the redirect target's scheme or host differs from the
/// original request — by design, so credentials aren't leaked to an unintended host.
/// Some reverse-proxy setups redirect http -> https for the *same* host (e.g. when a
/// self-hosted Firefly III server's self-reported links don't match the scheme the
/// client actually used), which trips this safeguard and turns a valid token into a
/// 401. Re-attaching the header only when the host is unchanged keeps the safeguard
/// intact for redirects to a genuinely different host.
///
/// `nonisolated`: URLSession calls this on its own delegate queue, and the class holds no
/// state. Uses the completion-handler form rather than the `async` one: under Swift 6 with
/// approachable concurrency, the Objective-C thunk for the async variant crashes the
/// compiler (SILGen, Xcode 27.2).
private nonisolated final class AuthPreservingRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        guard let originalRequest = task.originalRequest,
              originalRequest.url?.host == request.url?.host,
              let authHeader = originalRequest.value(forHTTPHeaderField: "Authorization") else {
            completionHandler(request)
            return
        }

        var redirectedRequest = request
        redirectedRequest.setValue(authHeader, forHTTPHeaderField: "Authorization")
        completionHandler(redirectedRequest)
    }
}

nonisolated enum AppNetworking {
    /// Use this instead of `URLSession.shared` for Firefly API requests so a same-host
    /// scheme redirect (http -> https) doesn't silently drop the bearer token.
    static let session: URLSession = {
        let delegate = AuthPreservingRedirectDelegate()
        return URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
    }()
}
