import Flutter
import KodifChat
import UIKit

/// Connects the Dart API to the Kodif Chat iOS SDK (``KodifChat``).
public final class KodifChatPlugin: NSObject, FlutterPlugin, KodifChatHostApi {
    private let flutterApi: KodifChatFlutterApi
    // KodifChat holds its delegate weakly: the plugin keeps it.
    private let events: ChatEvents
    /// The plugin whose engine installed ``KodifChat/tokenProvider``: only that engine removes it when it goes away.
    @MainActor private static weak var tokenProviderOwner: KodifChatPlugin?

    @MainActor
    init(flutterApi: KodifChatFlutterApi) {
        self.flutterApi = flutterApi
        events = ChatEvents(flutterApi: flutterApi)
    }

    public static func register(with registrar: FlutterPluginRegistrar) {
        // Flutter registers plugins on the main thread.
        MainActor.assumeIsolated {
            let plugin = KodifChatPlugin(flutterApi: KodifChatFlutterApi(binaryMessenger: registrar.messenger()))
            KodifChatHostApiSetup.setUp(binaryMessenger: registrar.messenger(), api: plugin)
            KodifChat.delegate = plugin.events
            // Published, so the engine calls detachFromEngine(for:) when it goes away.
            registrar.publish(plugin)
        }
    }

    /// The chat outlives the engine: stop it asking a Dart side that's gone for tokens.
    public func detachFromEngine(for registrar: FlutterPluginRegistrar) {
        MainActor.assumeIsolated {
            KodifChatHostApiSetup.setUp(binaryMessenger: registrar.messenger(), api: nil)
            if Self.tokenProviderOwner === self {
                KodifChat.tokenProvider = nil
                Self.tokenProviderOwner = nil
            }
        }
    }

    // Flutter calls the host API on the main thread; the SDK is main-actor isolated.
    private func onMain(_ body: @MainActor () throws -> Void) throws {
        try MainActor.assumeIsolated { try body() }
    }

    // MARK: KodifChatHostApi

    func configure(integrationId: String, environment: EnvironmentKind, bundleUrl: String?) throws {
        let sdkEnvironment: KodifChat.Environment
        switch environment {
        case .production: sdkEnvironment = .production
        case .staging: sdkEnvironment = .staging
        case .development: sdkEnvironment = .development
        case .custom:
            guard let bundleUrl, let url = URL(string: bundleUrl) else {
                throw PigeonError(code: "invalid-argument", message: "A custom environment needs a bundle URL", details: nil)
            }
            sdkEnvironment = .custom(bundleURL: url)
        }
        try onMain { KodifChat.configure(integrationId: integrationId, environment: sdkEnvironment) }
    }

    func setHasTokenProvider(hasTokenProvider: Bool) throws {
        try onMain {
            guard hasTokenProvider else {
                KodifChat.tokenProvider = nil
                Self.tokenProviderOwner = nil
                return
            }
            let flutterApi = flutterApi
            // The SDK asks on the main thread; Flutter messages are sent from it. A provider that threw, or an engine
            // that went away mid-request, is a failure, which keeps the current shopper: a nil would sign them out.
            KodifChat.tokenProvider = { completion in
                Task { @MainActor in
                    do {
                        completion(try await flutterApi.fetchToken())
                    } catch {
                        completion.fail()
                    }
                }
            }
            Self.tokenProviderOwner = self
        }
    }

    func setHandlesLinks(handlesLinks: Bool) throws {
        try onMain { events.handlesLinks = handlesLinks }
    }

    func setVoiceEnabled(voiceEnabled: Bool) throws {
        try onMain { KodifChat.voiceEnabled = voiceEnabled }
    }

    func setLanguage(language: String?) throws {
        try onMain { KodifChat.language = language }
    }

    func setCustomContext(customContext: [String: Any?]?) throws {
        try onMain { KodifChat.customContext = customContext?.mapValues { $0 ?? NSNull() } }
    }

    func preload() throws {
        try onMain { KodifChat.preload() }
    }

    func open() throws {
        try onMain { KodifChat.present() }
    }

    func shopperChanged() throws {
        try onMain { KodifChat.shopperChanged() }
    }
}

/// The SDK's delegate: forwards its events to Dart.
@MainActor
final class ChatEvents: KodifChatDelegate {
    private let flutterApi: KodifChatFlutterApi
    var handlesLinks = false

    init(flutterApi: KodifChatFlutterApi) {
        self.flutterApi = flutterApi
    }

    func kodifChat(openURL url: URL) -> Bool {
        guard handlesLinks else { return false }
        // The SDK needs an answer now and Dart answers later: take the link, then do what Dart says.
        Task {
            let handled = (try? await flutterApi.openUrl(url: url.absoluteString)) ?? false
            if handled {
                KodifChat.dismiss()
            } else {
                KodifChat.openLink(url)
            }
        }
        return true
    }

    func kodifChatDidClose() {
        Task { try? await flutterApi.onClose() }
    }

    func kodifChat(unreadCountDidChange count: Int) {
        Task { try? await flutterApi.onUnreadCountChanged(count: Int64(count)) }
    }

    func kodifChatUnavailable() {
        Task { try? await flutterApi.onUnavailable() }
    }
}
