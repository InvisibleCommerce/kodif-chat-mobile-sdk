import SafariServices
import UIKit
import WebKit

/// The Kodif chat. Call ``configure(integrationId:environment:)`` once (e.g. at launch), then present
/// ``KodifChatViewController`` (or ``KodifChatView`` in SwiftUI).
@MainActor
public enum KodifChat {
    /// Fetches the signed-in shopper's JWT from your backend: call the completion with it (from any thread), or with
    /// nil for an anonymous shopper. When the token can't be fetched (offline, a backend error), call
    /// ``TokenCompletion/fail()`` instead. Never mint tokens in the app.
    public typealias TokenProvider = (TokenCompletion) -> Void

    /// The answer to a ``TokenProvider``. Call it once, from any thread.
    public struct TokenCompletion: Sendable {
        let answer: @Sendable (String?) -> Void
        let failure: @Sendable () -> Void

        /// The shopper's JWT, or nil for an anonymous shopper.
        public nonisolated func callAsFunction(_ jwt: String?) { answer(jwt) }

        /// The token couldn't be fetched. The chat keeps its current shopper: ``KodifChat/shopperChanged()`` changes
        /// nothing, and a chat asking for a token carries on anonymous.
        public nonisolated func fail() { failure() }
    }

    private(set) static var configuration: Configuration?
    static var session: KodifChatSession?

    /// Sets up the chat for `integrationId`, your web chat channel's integration id. Calling it again with a different
    /// id or environment discards the running chat.
    public static func configure(integrationId: String, environment: Environment = .production) {
        let newConfiguration = Configuration(integrationId: integrationId, environment: environment)
        guard newConfiguration != configuration else { return }
        session?.invalidate()
        session = nil
        configuration = newConfiguration
    }

    /// Supplies the shopper's JWT whenever the chat asks for one (when it starts and when a token expires). Nil (the
    /// default): the shopper is anonymous. See the README's "Shopper tokens".
    public static var tokenProvider: TokenProvider?

    /// Offers voice mode. Your Info.plist must have `NSMicrophoneUsageDescription` (iOS terminates the app without
    /// it). Set it before ``preload()`` / presenting the chat.
    public static var voiceEnabled = false

    /// The chat's locale (e.g. `fr`). Nil: the widget detects it. Set it before ``preload()`` / presenting the chat.
    public static var language: String?

    /// Key/values attached to the conversation (screen, product, app version), as JSON values. Setting it replaces
    /// the conversation's context (nil clears it). Keys whose values aren't JSON are dropped.
    public static var customContext: [String: Any]? {
        didSet { session?.sendCustomContext() }
    }

    private static let delegateBox = WeakDelegateBox()

    /// Receives the chat's events. Held weakly.
    public static var delegate: KodifChatDelegate? {
        get { delegateBox.value }
        set { delegateBox.value = newValue }
    }

    /// Replies that arrived while the shopper wasn't looking (the chat off screen, or the app in the background).
    /// Showing the chat resets it to 0.
    public internal(set) static var unreadCount = 0 {
        didSet {
            if unreadCount != oldValue { delegate?.kodifChat(unreadCountDidChange: unreadCount) }
        }
    }

    /// Call when the shopper signs in or out. Asks ``tokenProvider``: nil means they signed out, so the chat forgets
    /// the previous shopper (its data on this device is cleared). Either way the chat restarts with the new shopper.
    /// A failed fetch (``TokenCompletion/fail()``) leaves the chat as it is.
    public static func shopperChanged() {
        guard let tokenProvider else {
            Task { await restart(signedOut: true) }
            return
        }
        tokenProvider(TokenCompletion(
            answer: { jwt in Task { @MainActor in await restart(signedOut: jwt == nil) } },
            failure: {}
        ))
    }

    private static func restart(signedOut: Bool) async {
        if signedOut {
            let store = WKWebsiteDataStore.default()
            let types = WKWebsiteDataStore.allWebsiteDataTypes()
            let records = await store.dataRecords(ofTypes: types)
            await store.removeData(ofTypes: types, for: records.filter { Bridge.baseHost.hasSuffix($0.displayName) })
        }
        session?.reload()
    }

    /// Starts the chat in the background, so presenting it later is instant. Call it from your first screen: the web
    /// view is created on the next turn of the main run loop, so it doesn't hold up that screen.
    public static func preload() {
        DispatchQueue.main.async {
            sharedSession()?.reloadIfNeeded()
        }
    }

    /// Presents the chat full screen from `presenter`. Does nothing if it's already on screen.
    public static func present(from presenter: UIViewController, animated: Bool = true) {
        guard configuration != nil else {
            print("[KodifChat] Call KodifChat.configure(integrationId:) before presenting the chat.")
            return
        }
        if session?.hostController?.viewIfLoaded?.window != nil { return }
        presenter.present(KodifChatViewController(), animated: animated)
    }

    /// Presents the chat full screen from the key window's topmost view controller.
    public static func present(animated: Bool = true) {
        guard let presenter = topViewController() else {
            print("[KodifChat] There's no key window to present the chat from.")
            return
        }
        present(from: presenter, animated: animated)
    }

    /// Closes the chat, as its close button does: a presented ``KodifChatViewController`` or a ``KodifChatView``.
    public static func dismiss() {
        session?.hostController?.dismissChat()
    }

    /// Opens a link the way the chat does when ``KodifChatDelegate/kodifChat(openURL:)`` doesn't handle it: http and
    /// https in an in-app Safari view, mailto, tel, sms and FaceTime with the system. Other schemes are ignored.
    public static func openLink(_ url: URL) {
        switch url.scheme?.lowercased() {
        case "http", "https":
            if let presenter = topViewController() {
                presenter.present(SFSafariViewController(url: url), animated: true)
            } else {
                UIApplication.shared.open(url)
            }
        case "mailto", "tel", "sms", "facetime", "facetime-audio":
            UIApplication.shared.open(url)
        default:
            break
        }
    }

    /// The chat when it's on screen, else the key window's root; then whatever either is presenting.
    private static func topViewController() -> UIViewController? {
        let host = session?.hostController
        var top: UIViewController? = host?.viewIfLoaded?.window != nil ? host : onScreenRootViewController()
        while let presented = top?.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        return top
    }

    /// The key window's root, or a visible normal window's when UIKit hasn't marked one key yet (the XCTest host,
    /// and the moment before an app becomes active).
    private static func onScreenRootViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let listed = scenes.flatMap(\.windows)
        let key = scenes.compactMap(\.keyWindow).first
            ?? listed.first(where: \.isKeyWindow)
            ?? visibleWindow(in: listed)
            ?? visibleWindow(in: everyApplicationWindow())
        return key?.rootViewController
    }

    private static func visibleWindow(in windows: [UIWindow]) -> UIWindow? {
        windows.first { !$0.isHidden && $0.windowLevel == .normal && $0.rootViewController != nil }
    }

    /// `UIWindowScene.windows` misses a window created without a scene. `UIApplication.windows` still lists it.
    private static func everyApplicationWindow() -> [UIWindow] {
        UIApplication.shared.windows
    }

    static func sharedSession() -> KodifChatSession? {
        if let session { return session }
        guard let configuration else { return nil }
        session = KodifChatSession(configuration: configuration)
        return session
    }
}

private final class WeakDelegateBox {
    weak var value: KodifChatDelegate?
}
