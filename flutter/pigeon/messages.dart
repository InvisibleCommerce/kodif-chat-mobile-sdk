import 'package:pigeon/pigeon.dart';

// The channel between the Dart API (lib/kodif_chat.dart) and the plugin's native side, which calls the iOS and Android
// SDKs. After editing, regenerate with:
//   dart run pigeon --input pigeon/messages.dart
@ConfigurePigeon(
  PigeonOptions(
    dartPackageName: 'kodif_chat',
    dartOut: 'lib/src/messages.g.dart',
    kotlinOut: 'android/src/main/kotlin/ai/kodif/chat/flutter/Messages.g.kt',
    kotlinOptions: KotlinOptions(package: 'ai.kodif.chat.flutter'),
    swiftOut: 'ios/kodif_chat/Sources/kodif_chat/Messages.g.swift',
  ),
)
/// Where the chat widget is loaded from (the SDKs' `Environment`).
enum EnvironmentKind { production, staging, development, custom }

/// Dart → native.
@HostApi()
abstract class KodifChatHostApi {
  /// [bundleUrl] is set only for [EnvironmentKind.custom].
  void configure(String integrationId, EnvironmentKind environment, String? bundleUrl);

  /// Whether the app set a token provider: without one, the native SDK treats the shopper as anonymous.
  void setHasTokenProvider(bool hasTokenProvider);

  /// Whether the app handles links (`onOpenUrl`): without it, the native SDK opens them itself.
  void setHandlesLinks(bool handlesLinks);

  void setVoiceEnabled(bool voiceEnabled);

  void setLanguage(String? language);

  void setCustomContext(Map<String, Object?>? customContext);

  void preload();

  void open();

  void shopperChanged();
}

/// Native → Dart.
@FlutterApi()
abstract class KodifChatFlutterApi {
  /// The shopper's JWT from the app's token provider; null for an anonymous shopper.
  @async
  String? fetchToken();

  /// True when the app handled [url]: the chat is then dismissed so the app's screen shows.
  @async
  bool openUrl(String url);

  void onClose();

  void onUnreadCountChanged(int count);

  void onUnavailable();
}
