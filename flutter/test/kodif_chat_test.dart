import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kodif_chat/kodif_chat.dart';
import 'package:kodif_chat/src/messages.g.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeHostApi host;

  setUp(() {
    host = FakeHostApi();
    KodifChat.debugReset(hostApi: host);
  });

  group('configure', () {
    test('passes the integration id and production by default', () async {
      await KodifChat.configure('abc');

      expect(host.calls, [
        ['configure', 'abc', EnvironmentKind.production, null],
      ]);
    });

    test('passes a custom environment with its bundle URL', () async {
      await KodifChat.configure(
        'abc',
        environment: KodifChatEnvironment.custom(Uri.parse('https://example.com/chat-widget.js')),
      );

      expect(host.calls, [
        ['configure', 'abc', EnvironmentKind.custom, 'https://example.com/chat-widget.js'],
      ]);
    });
  });

  group('settings', () {
    test('sends each setting to the native side and keeps it', () async {
      KodifChat.voiceEnabled = true;
      KodifChat.language = 'fr';
      KodifChat.customContext = {'screen': 'product', 'sku': 123};
      await pumpEventQueue();

      expect(KodifChat.voiceEnabled, isTrue);
      expect(KodifChat.language, 'fr');
      expect(KodifChat.customContext, {'screen': 'product', 'sku': 123});
      expect(host.calls, [
        ['setVoiceEnabled', true],
        ['setLanguage', 'fr'],
        [
          'setCustomContext',
          {'screen': 'product', 'sku': 123},
        ],
      ]);
    });

    test('a token provider tells the native side there is one', () async {
      KodifChat.tokenProvider = () async => 'jwt';
      KodifChat.tokenProvider = null;
      await pumpEventQueue();

      expect(host.calls, [
        ['setHasTokenProvider', true],
        ['setHasTokenProvider', false],
      ]);
    });

    test('the native side opens links itself unless the listener has onOpenUrl', () async {
      KodifChat.listener = KodifChatListener(onClose: () {});
      KodifChat.listener = KodifChatListener(onOpenUrl: (_) => true);
      await pumpEventQueue();

      expect(host.calls, [
        ['setHandlesLinks', false],
        ['setHandlesLinks', true],
      ]);
    });

    test('a failed setter is reported, not left unhandled', () async {
      host.error = Exception('no engine');
      final reported = captureFlutterErrors();

      KodifChat.voiceEnabled = true;
      await pumpEventQueue();

      expect(reported.single.library, 'kodif_chat');
    });
  });

  group('native events', () {
    final events = KodifChat.debugFlutterApi;

    test('fetchToken asks the token provider', () async {
      KodifChat.tokenProvider = () async => 'jwt';

      expect(await events.fetchToken(), 'jwt');
    });

    test('fetchToken is anonymous without a provider', () async {
      expect(await events.fetchToken(), isNull);
    });

    // The native side reads the error as a failed fetch, which keeps the shopper; a null would sign them out.
    test('fetchToken reports and rethrows a provider failure', () async {
      final errors = captureFlutterErrors();
      KodifChat.tokenProvider = () async => throw Exception('offline');

      await expectLater(events.fetchToken(), throwsException);
      expect(errors, hasLength(1));
    });

    test('openUrl asks onOpenUrl', () async {
      Uri? opened;
      KodifChat.listener = KodifChatListener(
        onOpenUrl: (url) async {
          opened = url;
          return url.host == 'mystore.example';
        },
      );

      expect(await events.openUrl('https://mystore.example/products/1'), isTrue);
      expect(opened, Uri.parse('https://mystore.example/products/1'));
      expect(await events.openUrl('https://elsewhere.example/'), isFalse);
    });

    test('openUrl is unhandled without onOpenUrl, or when it fails', () async {
      expect(await events.openUrl('https://mystore.example/'), isFalse);

      captureFlutterErrors();
      KodifChat.listener = KodifChatListener(onOpenUrl: (_) => throw Exception('boom'));

      expect(await events.openUrl('https://mystore.example/'), isFalse);
    });

    test('forwards close, unread count and unavailable to the listener', () {
      final received = <Object>[];
      KodifChat.listener = KodifChatListener(
        onClose: () => received.add('close'),
        onUnreadCountChanged: received.add,
        onUnavailable: () => received.add('unavailable'),
      );

      events.onClose();
      events.onUnreadCountChanged(2);
      events.onUnavailable();

      expect(received, ['close', 2, 'unavailable']);
      expect(KodifChat.unreadCount, 2);
    });

    test('keeps the unread count without a listener', () {
      events.onUnreadCountChanged(3);

      expect(KodifChat.unreadCount, 3);
    });
  });

  test('preload, open and shopperChanged call the native side', () async {
    await KodifChat.preload();
    await KodifChat.open();
    await KodifChat.shopperChanged();

    expect(host.calls, [
      ['preload'],
      ['open'],
      ['shopperChanged'],
    ]);
  });
}

/// Collects the errors reported through [FlutterError] until the test ends.
List<FlutterErrorDetails> captureFlutterErrors() {
  final reported = <FlutterErrorDetails>[];
  final previous = FlutterError.onError;
  FlutterError.onError = reported.add;
  addTearDown(() => FlutterError.onError = previous);
  return reported;
}

class FakeHostApi extends KodifChatHostApi {
  final calls = <List<Object?>>[];
  Object? error;

  Future<void> _record(List<Object?> call) async {
    if (error != null) throw error!;
    calls.add(call);
  }

  @override
  Future<void> configure(String integrationId, EnvironmentKind environment, String? bundleUrl) =>
      _record(['configure', integrationId, environment, bundleUrl]);

  @override
  Future<void> setHasTokenProvider(bool hasTokenProvider) => _record(['setHasTokenProvider', hasTokenProvider]);

  @override
  Future<void> setHandlesLinks(bool handlesLinks) => _record(['setHandlesLinks', handlesLinks]);

  @override
  Future<void> setVoiceEnabled(bool voiceEnabled) => _record(['setVoiceEnabled', voiceEnabled]);

  @override
  Future<void> setLanguage(String? language) => _record(['setLanguage', language]);

  @override
  Future<void> setCustomContext(Map<String, Object?>? customContext) => _record(['setCustomContext', customContext]);

  @override
  Future<void> preload() => _record(['preload']);

  @override
  Future<void> open() => _record(['open']);

  @override
  Future<void> shopperChanged() => _record(['shopperChanged']);
}
