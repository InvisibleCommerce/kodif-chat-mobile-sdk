import SafariServices
import UIKit
import WebKit
import XCTest
@testable import KodifChat

/// Loads the real page (`loadHTMLString` on the https base URL, a module script) with stub widget bundles and checks
/// the bridge both ways, link interception, unread counting and a bundle that fails to load.
final class WebViewIntegrationTests: XCTestCase {
    @MainActor private var window: UIWindow?

    override func tearDown() async throws {
        await MainActor.run {
            window?.isHidden = true
            window = nil
            resetChat()
        }
        try await super.tearDown()
    }

    /// Plays the widget: takes over KodifChatNative, replays what the page buffered, asks for a token, posts a reply.
    private let stubWidget = """
    window.ShippedAI = { ChatWidget: function (options) {
      window.__options = options;
      window.__received = window.KodifChatNative.pending.slice();
      window.KodifChatNative = { receive: function (m) { window.__received.push(m); } };
      var post = function (m) { window.webkit.messageHandlers.kodifChat.postMessage(JSON.stringify(m)); };
      window.__click = function (href, target) {
        var a = document.createElement('a');
        a.href = href;
        if (target) a.target = target;
        document.body.appendChild(a);
        a.click();
      };
      post({ v: 1, type: 'requestToken', id: '8d5e2c1a' });
      post({ v: 1, type: 'reply' });
    } };
    window.dispatchEvent(new Event('shipped:chat-script-loaded'));
    """

    /// The first web view in a cold CI simulator can take over 30 seconds just to launch WebKit's GPU and WebContent
    /// processes, so a test's first page load gets this long.
    private static let firstLoadTimeout: TimeInterval = 120

    /// KodifChat's settings and unread count are static: start every test from a clean slate.
    @MainActor
    private func resetChat() {
        KodifChat.delegate = nil
        KodifChat.tokenProvider = nil
        KodifChat.customContext = nil
        KodifChat.unreadCount = 0
    }

    @MainActor
    private func makeSession(bundle: String) throws -> KodifChatSession {
        let url = try bundleURL(bundle)
        let session = KodifChatSession(configuration: .init(integrationId: "test-integration", environment: .custom(bundleURL: url)))
        show(session)
        return session
    }

    /// Keep WebKit visible while exercising real module loading; an offscreen web view can be suspended by iOS.
    @MainActor
    private func show(_ session: KodifChatSession) {
        let container = keyWindow().rootViewController!.view!
        session.webView.frame = container.bounds
        session.webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(session.webView)
    }

    @MainActor
    private func keyWindow() -> UIWindow {
        if let window { return window }
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let host = scene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: UIScreen.main.bounds)
        host.rootViewController = UIViewController()
        host.makeKeyAndVisible()
        window = host
        return host
    }

    @MainActor
    func testTokenRoundTripStateAndUnreadCount() async throws {
        resetChat()
        defer { resetChat() }
        KodifChat.tokenProvider = { completion in DispatchQueue.global().async { completion("test-jwt") } }
        KodifChat.customContext = ["screen": "cart"]
        let recorder = Recorder()
        KodifChat.delegate = recorder

        let requestToken = expectation(description: "requestToken")
        let reply = expectation(description: "reply")
        let session = try makeSession(bundle: stubWidget)
        defer { session.invalidate() }
        session.onIncoming = { message in
            if message == .requestToken(id: "8d5e2c1a") { requestToken.fulfill() }
            if message == .reply { reply.fulfill() }
        }
        await fulfillment(of: [requestToken, reply], timeout: Self.firstLoadTimeout)

        // Not on screen, so the reply counts as unread.
        XCTAssertEqual(KodifChat.unreadCount, 1)
        XCTAssertEqual(recorder.unreadCounts, [1])

        let received = try await poll(session.webView) { messages in
            messages.contains { $0["type"] as? String == "token" } && messages.contains { $0["type"] as? String == "customContext" }
        }
        let token = try XCTUnwrap(received.first { $0["type"] as? String == "token" })
        XCTAssertEqual(token["id"] as? String, "8d5e2c1a")
        XCTAssertEqual(token["jwt"] as? String, "test-jwt")
        XCTAssertTrue(received.contains { $0["type"] as? String == "appState" && $0["state"] as? String == "foreground" })
        let context = try XCTUnwrap(received.first { $0["type"] as? String == "customContext" })
        XCTAssertEqual((context["context"] as? [String: Any])?["screen"] as? String, "cart")

        let isSecureContext = try await evaluate(session.webView, "window.isSecureContext")
        XCTAssertEqual(isSecureContext as? Bool, true, "voice mode needs a secure context")
        let origin = try await evaluate(session.webView, "location.origin")
        XCTAssertEqual(origin as? String, "https://mobile-chat.kodif.ai")
        let host = try await evaluate(session.webView, "window.__options.host")
        XCTAssertEqual(host as? String, "ios")
    }

    /// Links leave the page only through navigation interception: a plain link (decidePolicyFor) and a
    /// target=_blank one (createWebViewWith).
    @MainActor
    func testLinksReachTheOpenURLPath() async throws {
        resetChat()
        defer { resetChat() }
        let recorder = Recorder()
        KodifChat.delegate = recorder
        let started = expectation(description: "widget started")
        let session = try makeSession(bundle: stubWidget)
        defer { session.invalidate() }
        session.onIncoming = { if case .requestToken = $0 { started.fulfill() } }
        await fulfillment(of: [started], timeout: Self.firstLoadTimeout)

        for (script, expected) in [
            ("__click('https://example.com/plain'); true", "https://example.com/plain"),
            ("__click('https://example.com/new-window', '_blank'); true", "https://example.com/new-window"),
        ] {
            let opened = expectation(description: expected)
            recorder.onOpen = { url in
                XCTAssertEqual(url.absoluteString, expected)
                opened.fulfill()
            }
            _ = try await evaluate(session.webView, script)
            await fulfillment(of: [opened], timeout: 10)
        }
        let origin = try await evaluate(session.webView, "location.origin")
        XCTAssertEqual(origin as? String, "https://mobile-chat.kodif.ai")
    }

    @MainActor
    func testATokenThatCantBeFetchedAnswersAnonymous() async throws {
        resetChat()
        defer { resetChat() }
        KodifChat.tokenProvider = { completion in DispatchQueue.global().async { completion.fail() } }
        let session = try makeSession(bundle: stubWidget)
        defer { session.invalidate() }

        let received = try await poll(session.webView) { messages in messages.contains { $0["type"] as? String == "token" } }
        let token = try XCTUnwrap(received.first { $0["type"] as? String == "token" })
        XCTAssertEqual(token["id"] as? String, "8d5e2c1a")
        XCTAssertTrue(token["jwt"] is NSNull)
    }

    /// A failed fetch leaves the shopper as they were; a nil token is a sign-out, which restarts the chat.
    @MainActor
    func testShopperChangedKeepsTheChatWhenTheTokenCantBeFetched() async throws {
        resetChat()
        defer { resetChat() }
        let started = expectation(description: "widget started")
        let session = try makeSession(bundle: stubWidget)
        KodifChat.session = session
        defer {
            session.invalidate()
            KodifChat.session = nil
        }
        session.onIncoming = { if case .requestToken = $0 { started.fulfill() } }
        await fulfillment(of: [started], timeout: Self.firstLoadTimeout)
        _ = try await evaluate(session.webView, "window.__marker = 'page'")

        let kept = expectation(description: "the chat didn't restart")
        kept.isInverted = true
        session.onIncoming = { if case .requestToken = $0 { kept.fulfill() } }
        KodifChat.tokenProvider = { $0.fail() }
        KodifChat.shopperChanged()
        await fulfillment(of: [kept], timeout: 1)

        let restarted = expectation(description: "widget restarted")
        session.onIncoming = { if case .requestToken = $0 { restarted.fulfill() } }
        KodifChat.tokenProvider = { $0(nil) }
        KodifChat.shopperChanged()
        await fulfillment(of: [restarted], timeout: 30)
        let cleared = try await evaluate(session.webView, "window.__marker === undefined")
        XCTAssertEqual(cleared as? Bool, true)
    }

    /// The app can present the chat without a presenter, close it, and open links the way the chat does.
    @MainActor
    func testPresentWithoutAPresenterDismissAndOpenLink() async throws {
        resetChat()
        defer {
            KodifChat.session?.invalidate()
            KodifChat.session = nil
            resetChat()
        }
        KodifChat.configure(integrationId: "test-integration", environment: .custom(bundleURL: try bundleURL(stubWidget)))
        let host = keyWindow()
        let root = try XCTUnwrap(host.rootViewController)
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(true) }

        // `Task.sleep` does not run UIKit's run loop, so a window never becomes key and a presentation never
        // finishes. The waits below pump the run loop.
        if await becomesTrue(within: 2, { host.isKeyWindow }) {
            KodifChat.present(animated: false)
        } else {
            // This host never publishes the harness window as the key window. `present()` is that lookup plus
            // `present(from:)`.
            KodifChat.present(from: root, animated: false)
        }
        try await waitUntil { (root.presentedViewController as? KodifChatViewController)?.isBeingPresented == false }

        // Open the link while the chat is up: its view is in the window, so openLink doesn't need a key window.
        KodifChat.openLink(try XCTUnwrap(URL(string: "https://example.com/help")))
        try await waitUntil {
            let presented = root.presentedViewController
            return presented is SFSafariViewController || presented?.presentedViewController is SFSafariViewController
        }

        KodifChat.dismiss()
        try await waitUntil { root.presentedViewController == nil }
    }

    @MainActor
    func testABundleThatFailsToLoadIsReportedAndReloaded() async throws {
        resetChat()
        defer { resetChat() }
        // Assert that the cold WebKit process can execute a module before testing its error callbacks.
        let ready = expectation(description: "WebKit module execution ready")
        let warmup = try makeSession(bundle: stubWidget)
        warmup.onIncoming = { if case .requestToken = $0 { ready.fulfill() } }
        await fulfillment(of: [ready], timeout: Self.firstLoadTimeout)
        warmup.invalidate()

        // Module scripts reject a non-JavaScript MIME type and report it through onerror. This exercises a real
        // bundle-load failure without depending on a cold simulator's networking or connection timeouts.
        let recorder = Recorder()
        KodifChat.delegate = recorder
        let bundleURL = try XCTUnwrap(URL(string: "data:text/plain,not-javascript"))

        let first = expectation(description: "first load reported unavailable")
        recorder.onUnavailable = { first.fulfill() }
        let session = KodifChatSession(configuration: .init(integrationId: "i", environment: .custom(bundleURL: bundleURL)))
        show(session)
        defer { session.invalidate() }
        await fulfillment(of: [first], timeout: Self.firstLoadTimeout)

        let second = expectation(description: "reload reported unavailable")
        recorder.onUnavailable = { second.fulfill() }
        session.reloadIfNeeded()
        await fulfillment(of: [second], timeout: 30)
    }

    // MARK: Helpers

    @MainActor
    private func evaluate(_ webView: WKWebView, _ script: String) async throws -> Any? {
        try await withCheckedThrowingContinuation { continuation in
            webView.evaluateJavaScript(script) { result, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: result)
                }
            }
        }
    }

    private func bundleURL(_ bundle: String) throws -> URL {
        try XCTUnwrap(URL(string: "data:text/javascript;base64," + Data(bundle.utf8).base64EncodedString()))
    }

    /// True when `condition` holds before `timeout`. Pumps the main run loop; `Task.sleep` does not, and UIKit
    /// presentations and key-window updates never finish without it.
    @MainActor
    private func becomesTrue(within timeout: TimeInterval, _ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.current.run(mode: .common, before: Date().addingTimeInterval(0.05))
        }
        return condition()
    }

    @MainActor
    private func waitUntil(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        if await becomesTrue(within: 10, condition) { return }
        XCTFail("timed out", file: file, line: line)
    }

    @MainActor
    private func poll(_ webView: WKWebView, until done: ([[String: Any]]) -> Bool) async throws -> [[String: Any]] {
        let deadline = Date().addingTimeInterval(15)
        var messages: [[String: Any]] = []
        while Date() < deadline {
            let json = try await evaluate(webView, "JSON.stringify(window.__received || [])") as? String ?? "[]"
            messages = (try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]]) ?? []
            if done(messages) { return messages }
            try await Task.sleep(nanoseconds: 200_000_000)
        }
        return messages
    }
}

@MainActor
private final class Recorder: KodifChatDelegate {
    var onOpen: ((URL) -> Void)?
    var onUnavailable: (() -> Void)?
    var unreadCounts: [Int] = []

    func kodifChat(openURL url: URL) -> Bool {
        onOpen?(url)
        return true
    }

    func kodifChat(unreadCountDidChange count: Int) {
        unreadCounts.append(count)
    }

    func kodifChatUnavailable() {
        onUnavailable?()
    }
}
