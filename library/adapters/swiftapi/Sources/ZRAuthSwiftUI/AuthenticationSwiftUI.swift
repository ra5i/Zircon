// _AuthenticationServices_SwiftUI (iOS 16.4 / 17.4) for iOS 16.1:
// WebAuthenticationSession and AuthorizationController, implemented with the
// iOS 16 ASWebAuthenticationSession and ASAuthorizationController. These are
// the system sign-in UIs; nothing about the sign-in itself is changed.
import SwiftUI
import UIKit
import AuthenticationServices

final class ZRPresentationAnchor: NSObject, ASWebAuthenticationPresentationContextProviding,
                                  ASAuthorizationControllerPresentationContextProviding {
    static let shared = ZRPresentationAnchor()
    @MainActor static func window() -> UIWindow {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let active = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        return active?.windows.first { $0.isKeyWindow } ?? active?.windows.first ?? UIWindow()
    }
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated { Self.window() }
    }
    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        MainActor.assumeIsolated { Self.window() }
    }
}

public struct WebAuthenticationSession {
    public struct BrowserSession: Hashable, Sendable {
        let isEphemeral: Bool
        public static var ephemeral: BrowserSession { BrowserSession(isEphemeral: true) }
        public static var shared: BrowserSession { BrowserSession(isEphemeral: false) }
    }

    public init() {}

    // `callback` is ZirconSystemCompat's ASWebAuthenticationSessionCallback
    // (iOS 17.4 class); its custom scheme is read by key. iOS 16 sessions
    // finish only on a custom-scheme redirect; extra header fields (17.4) are
    // not sent.
    @available(iOS 17.4, *)
    @MainActor
    public func authenticate(using url: URL, callback: ASWebAuthenticationSession.Callback,
                             preferredBrowserSession: BrowserSession? = nil,
                             additionalHeaderFields: [String: String] = [:]) async throws -> URL {
        let cb = unsafeBitCast(callback, to: NSObject.self)
        let scheme = (cb.value(forKey: "customScheme") as? String) ?? "https"
        let ephemeral = preferredBrowserSession?.isEphemeral ?? false
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<URL, Error>) in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { result, error in
                if let result { cont.resume(returning: result) }
                else { cont.resume(throwing: error ?? ASWebAuthenticationSessionError(.canceledLogin)) }
            }
            session.presentationContextProvider = ZRPresentationAnchor.shared
            session.prefersEphemeralWebBrowserSession = ephemeral
            if !session.start() { cont.resume(throwing: ASWebAuthenticationSessionError(.presentationContextInvalid)) }
        }
    }
}

public enum ASAuthorizationResult {
    case appleID(ASAuthorizationAppleIDCredential)
    case password(ASPasswordCredential)
    case passkeyAssertion(ASAuthorizationPlatformPublicKeyCredentialAssertion)
    case passkeyRegistration(ASAuthorizationPlatformPublicKeyCredentialRegistration)
    case securityKeyAssertion(ASAuthorizationSecurityKeyPublicKeyCredentialAssertion)
    case securityKeyRegistration(ASAuthorizationSecurityKeyPublicKeyCredentialRegistration)
}

struct ZRAuthorizationError: Error {}

final class ZRAuthorizationDelegate: NSObject, ASAuthorizationControllerDelegate {
    var continuation: CheckedContinuation<ASAuthorizationResult, Error>?
    var keepAlive: ZRAuthorizationDelegate?
    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization auth: ASAuthorization) {
        let c = auth.credential
        let r: ASAuthorizationResult?
        switch c {
        case let x as ASAuthorizationAppleIDCredential: r = .appleID(x)
        case let x as ASPasswordCredential: r = .password(x)
        case let x as ASAuthorizationPlatformPublicKeyCredentialAssertion: r = .passkeyAssertion(x)
        case let x as ASAuthorizationPlatformPublicKeyCredentialRegistration: r = .passkeyRegistration(x)
        case let x as ASAuthorizationSecurityKeyPublicKeyCredentialAssertion: r = .securityKeyAssertion(x)
        case let x as ASAuthorizationSecurityKeyPublicKeyCredentialRegistration: r = .securityKeyRegistration(x)
        default: r = nil
        }
        if let r { continuation?.resume(returning: r) } else { continuation?.resume(throwing: ZRAuthorizationError()) }
        continuation = nil; keepAlive = nil
    }
    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        continuation?.resume(throwing: error); continuation = nil; keepAlive = nil
    }
}

public struct AuthorizationController {
    public init() {}
    @MainActor
    public func performRequest(_ request: ASAuthorizationRequest) async throws -> ASAuthorizationResult {
        try await withCheckedThrowingContinuation { cont in
            let d = ZRAuthorizationDelegate()
            d.continuation = cont; d.keepAlive = d
            let c = ASAuthorizationController(authorizationRequests: [request])
            c.delegate = d
            c.presentationContextProvider = ZRPresentationAnchor.shared
            c.performRequests()
        }
    }
}

extension EnvironmentValues {
    public var webAuthenticationSession: WebAuthenticationSession { WebAuthenticationSession() }
    public var authorizationController: AuthorizationController { AuthorizationController() }
}
