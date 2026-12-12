import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kodif_chat/kodif_chat.dart';

/// Plays the widget: asks for a token each time the page starts. Mirrors the native bridge (PROTOCOL.md v1), like the
/// SDKs' own test stubs: change them together.
const _stubWidget = r'''
window.ShippedAI = { ChatWidget: function () {
  window.KodifChatNative = { receive: function () {} };
  var message = JSON.stringify({ v: 1, type: 'requestToken', id: String(Date.now()) });
  var ios = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.kodifChat;
  (ios || window.kodifChat).postMessage(message);
} };
window.dispatchEvent(new Event('shipped:chat-script-loaded'));
''';

// Runs against the real native SDK on a device or simulator: flutter test integration_test
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('configures, sets options and preloads through the native SDK', (tester) async {
    await KodifChat.configure('integration-test', environment: KodifChatEnvironment.staging);
    KodifChat.voiceEnabled = true;
    KodifChat.language = 'fr';
    KodifChat.customContext = {
      'screen': 'test',
      'count': 1,
      'nested': {'a': true},
    };
    KodifChat.tokenProvider = () async => null;
    KodifChat.listener = KodifChatListener(onOpenUrl: (_) => false);

    // Not shopperChanged(): signing out restarts the chat after the SDK clears its data, which can land on the next
    // test's chat and count as one of its token asks. That test covers it.
    await expectLater(KodifChat.preload(), completes);
  });

  // A failed fetch keeps the shopper, so the chat doesn't restart; a null token signs them out, and it does.
  testWidgets('shopperChanged restarts the chat on sign-out, not on a failed token fetch', (tester) async {
    final reported = <FlutterErrorDetails>[];
    final onError = FlutterError.onError;
    FlutterError.onError = reported.add; // the throwing provider below is reported
    try {
      final bundle = Uri.parse('data:text/javascript;base64,${base64Encode(utf8.encode(_stubWidget))}');
      await KodifChat.configure('integration-test-restart', environment: KodifChatEnvironment.custom(bundle));
      var asks = 0;
      var answer = () async => null as String?;
      KodifChat.tokenProvider = () {
        asks++;
        return answer();
      };

      await KodifChat.preload();
      await _until(() => asks >= 1, 'the chat to start');
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        // Sign-out clears WKWebsiteDataStore before reloading. On the simulator that enumeration
        // does not finish until the chat's web view has been on screen; the native suite records
        // the same limit and covers this restart on Android. Presenting keeps the assertion.
        await KodifChat.open();
      }
      await _untilQuiet(() => asks); // a token ask still in flight belongs to the start, not the next step
      final started = asks;

      answer = () async => throw Exception('offline');
      await KodifChat.shopperChanged();
      await _until(() => asks == started + 1, 'shopperChanged to ask');
      await Future<void>.delayed(const Duration(seconds: 3));
      expect(asks, started + 1, reason: 'a failed fetch restarted the chat');
      expect(reported, hasLength(1));

      answer = () async => null;
      await KodifChat.shopperChanged();
      // dataRecords(ofTypes:) for every website-data type is slow on the simulator even after the
      // web view is on screen. The ask count is unchanged; this only waits for that clear to finish.
      await _until(() => asks >= started + 3, 'the signed-out chat to restart', timeout: const Duration(minutes: 3));
    } finally {
      FlutterError.onError = onError;
      KodifChat.tokenProvider = null;
    }
  });
}

Future<void> _until(bool Function() done, String what, {Duration timeout = const Duration(seconds: 60)}) async {
  final deadline = DateTime.now().add(timeout);
  while (!done()) {
    if (DateTime.now().isAfter(deadline)) fail('Timed out waiting for $what');
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
}

/// Resolves once [read] has stayed the same for two seconds.
Future<void> _untilQuiet(int Function() read) async {
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  var last = read();
  var since = DateTime.now();
  while (DateTime.now().difference(since) < const Duration(seconds: 2)) {
    if (DateTime.now().isAfter(deadline)) return;
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final now = read();
    if (now != last) {
      last = now;
      since = DateTime.now();
    }
  }
}
