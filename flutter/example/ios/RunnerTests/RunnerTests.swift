import Flutter
import Testing

@testable import kodif_chat

// The plugin's Swift side. The integration test (integration_test/) exercises it with the real SDK.
@MainActor
struct RunnerTests {
    @Test func customEnvironmentNeedsABundleURL() {
        let engine = FlutterEngine(name: "RunnerTests")
        let plugin = KodifChatPlugin(flutterApi: KodifChatFlutterApi(binaryMessenger: engine.binaryMessenger))

        #expect(throws: PigeonError.self) {
            try plugin.configure(integrationId: "abc", environment: .custom, bundleUrl: nil)
        }
    }
}
