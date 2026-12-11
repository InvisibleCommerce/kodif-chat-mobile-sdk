/// Kodif Chat for Flutter: your store's Kodif chat, full screen in your app.
///
/// The plugin calls the Kodif Chat iOS and Android SDKs, which run the chat widget in a web view, so the chat behaves
/// as it does in a native app.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'src/messages.g.dart';

/// Fetches the signed-in shopper's JWT from your backend, or returns null for an anonymous shopper. Throw when the
/// token can't be fetched (offline, a backend error): the chat then keeps its current shopper. Never mint tokens in
/// the app.
typedef KodifChatTokenProvider = Future<String?> Function();

/// Where the chat widget is loaded from.
class KodifChatEnvironment {
  const KodifChatEnvironment._(this._kind, [this.bundleUrl]);

  /// Any bundle URL, for tests.
  KodifChatEnvironment.custom(Uri bundleUrl) : this._(EnvironmentKind.custom, bundleUrl);

  /// The live chat, for your app's releases. The default.
  static const production = KodifChatEnvironment._(EnvironmentKind.production);

  /// Kodif's staging chat, for an integration set up on staging.
  static const staging = KodifChatEnvironment._(EnvironmentKind.staging);

  /// Kodif's own development servers. Only Kodif's developers can use it.
  static const development = KodifChatEnvironment._(EnvironmentKind.development);

  final EnvironmentKind _kind;

  /// The bundle URL of a [KodifChatEnvironment.custom] environment; null for the others.
  final Uri? bundleUrl;
}

/// Events from the chat. Every callback is optional.
class KodifChatListener {
  /// Pass only the callbacks you need.
  const KodifChatListener({this.onOpenUrl, this.onClose, this.onUnreadCountChanged, this.onUnavailable});

  /// A link leaving the chat was tapped. Return true if the app handled it (e.g. a deep link to a product screen): the
  /// chat is then dismissed, so your screen shows. Return false to open it in an in-app browser. Without this
  /// callback, links open in an in-app browser.
  final FutureOr<bool> Function(Uri url)? onOpenUrl;

  /// The shopper closed the chat; it has been dismissed.
  final VoidCallback? onClose;

  /// [KodifChat.unreadCount] changed, for an in-app badge.
  final ValueChanged<int>? onUnreadCountChanged;

  /// The chat is switched off for this store, or failed to start (e.g. offline). It has been dismissed; the next
  /// [KodifChat.preload] or [KodifChat.open] tries again.
  final VoidCallback? onUnavailable;
}

/// The Kodif chat. Call [configure] once (e.g. in `main`), then [open] the chat.
abstract final class KodifChat {
  static KodifChatHostApi _api = KodifChatHostApi();
  static final _events = _Events();

  static KodifChatTokenProvider? _tokenProvider;
  static KodifChatListener? _listener;
  static bool _voiceEnabled = false;
  static String? _language;
  static Map<String, Object?>? _customContext;
  static int _unreadCount = 0;

  /// Sets up the chat for [integrationId], your web chat channel's integration id. Calling it again with a different
  /// id or environment discards the running chat.
  static Future<void> configure(
    String integrationId, {
    KodifChatEnvironment environment = KodifChatEnvironment.production,
  }) {
    // The native side calls Dart only once the chat is configured.
    KodifChatFlutterApi.setUp(_events);
    return _api.configure(integrationId, environment._kind, environment.bundleUrl?.toString());
  }

  /// Supplies the shopper's JWT whenever the chat asks for one (when it starts and when a token expires). Null (the
  /// default): the shopper is anonymous.
  static KodifChatTokenProvider? get tokenProvider => _tokenProvider;

  static set tokenProvider(KodifChatTokenProvider? provider) {
    _tokenProvider = provider;
    _send(_api.setHasTokenProvider(provider != null));
  }

  /// Receives the chat's events.
  static KodifChatListener? get listener => _listener;

  static set listener(KodifChatListener? listener) {
    _listener = listener;
    _send(_api.setHandlesLinks(listener?.onOpenUrl != null));
  }

  /// Offers voice mode. iOS needs `NSMicrophoneUsageDescription` in Info.plist (iOS terminates the app without it);
  /// Android needs `RECORD_AUDIO` and `MODIFY_AUDIO_SETTINGS` in the manifest. Set it before [preload] / [open].
  static bool get voiceEnabled => _voiceEnabled;

  static set voiceEnabled(bool enabled) {
    _voiceEnabled = enabled;
    _send(_api.setVoiceEnabled(enabled));
  }

  /// The chat's locale (e.g. `fr`). Null: the widget detects it. Set it before [preload] / [open].
  static String? get language => _language;

  static set language(String? language) {
    _language = language;
    _send(_api.setLanguage(language));
  }

  /// Key/values attached to the conversation (screen, product, app version), as JSON values. Setting it replaces the
  /// conversation's context (null clears it). Keys whose values aren't JSON are dropped.
  static Map<String, Object?>? get customContext => _customContext;

  static set customContext(Map<String, Object?>? context) {
    _customContext = context == null ? null : Map.unmodifiable(context);
    _send(_api.setCustomContext(_customContext));
  }

  /// Replies that arrived while the shopper wasn't looking (the chat off screen, or the app in the background).
  /// Showing the chat resets it to 0.
  static int get unreadCount => _unreadCount;

  /// Starts the chat in the background, so [open] shows it instantly. Call it from your first screen, not at launch.
  static Future<void> preload() => _api.preload();

  /// Shows the chat full screen, over your app. It dismisses itself when the shopper closes it.
  static Future<void> open() => _api.open();

  /// Call when the shopper signs in or out. Asks [tokenProvider]: null means they signed out, so the chat forgets the
  /// previous shopper (its data on this device is cleared). Either way the chat restarts with the new shopper.
  static Future<void> shopperChanged() => _api.shopperChanged();

  // Setters can't return the call's Future; report a failure instead of leaving it unhandled.
  static void _send(Future<void> call) => call.catchError(_report);

  static void _report(Object error, StackTrace stack) {
    FlutterError.reportError(FlutterErrorDetails(exception: error, stack: stack, library: 'kodif_chat'));
  }

  /// The handler of the native side's calls, for tests.
  @visibleForTesting
  static KodifChatFlutterApi get debugFlutterApi => _events;

  /// Forgets everything set and talks to [hostApi] instead of the native side, for tests.
  @visibleForTesting
  static void debugReset({KodifChatHostApi? hostApi}) {
    _api = hostApi ?? KodifChatHostApi();
    _tokenProvider = null;
    _listener = null;
    _voiceEnabled = false;
    _language = null;
    _customContext = null;
    _unreadCount = 0;
  }
}

class _Events extends KodifChatFlutterApi {
  @override
  Future<String?> fetchToken() async {
    final provider = KodifChat._tokenProvider;
    if (provider == null) return null;
    try {
      return await provider();
    } catch (error, stack) {
      // The native side reads the error as a failed fetch, which keeps the current shopper (a null signs them out).
      KodifChat._report(error, stack);
      rethrow;
    }
  }

  @override
  Future<bool> openUrl(String url) async {
    final onOpenUrl = KodifChat._listener?.onOpenUrl;
    final uri = Uri.tryParse(url);
    if (onOpenUrl == null || uri == null) return false;
    try {
      return await onOpenUrl(uri);
    } catch (error, stack) {
      KodifChat._report(error, stack);
      return false;
    }
  }

  @override
  void onClose() => KodifChat._listener?.onClose?.call();

  @override
  void onUnreadCountChanged(int count) {
    KodifChat._unreadCount = count;
    KodifChat._listener?.onUnreadCountChanged?.call(count);
  }

  @override
  void onUnavailable() => KodifChat._listener?.onUnavailable?.call();
}
