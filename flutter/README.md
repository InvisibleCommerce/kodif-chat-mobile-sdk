# Kodif Chat for Flutter

Kodif Chat puts your store's Kodif chat in your Flutter app. It calls the Kodif Chat iOS and Android SDKs, which run
the same chat widget as your website full screen in a web view, and connects it to your app for sign-in, links, voice
mode, attachments and an unread-reply count.

- iOS 15+ (Swift Package Manager), Android 7.0+ (API 24)
- Flutter 3.50 or later

You need the **integration id** of your web chat channel: in your Kodif dashboard, go to **AI Agent > Channels &
Integrations**, select **Settings** on the **Web Chat** card, and open the **Installation** tab.

## Install

```sh
flutter pub add kodif_chat
```

**iOS:** the plugin is built with Swift Package Manager, which Flutter uses by default. If you turned it off, turn it
back on: `flutter config --enable-swift-package-manager`.

**Android:** nothing to add. The plugin adds JitPack, where the Android SDK is published, to your app's repositories.

## Configure and show the chat

```dart
import 'package:kodif_chat/kodif_chat.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  KodifChat.configure('YOUR_INTEGRATION_ID');
  runApp(const MyApp());
}

// Optional, from your first screen (e.g. its initState), not at launch: starts the chat in the background so it
// opens instantly.
KodifChat.preload();

// From a button:
KodifChat.open();
```

The chat opens full screen, over your app, and handles the safe area and the keyboard itself. When the shopper closes
it, it dismisses itself.

## Signed-in shoppers

Without a token the chat is anonymous. To connect it to a signed-in shopper's account, give the chat a JWT for them,
issued by **your backend** and verified with the public key you set on the **Custom Authentication** tab of your web
chat settings. The [SDK guide](https://github.com/InvisibleCommerce/kodif-chat-mobile-sdk#shopper-tokens) covers how
to sign it.

```dart
KodifChat.tokenProvider = () => myBackend.fetchChatToken(); // a Future<String?>: null for an anonymous shopper

// After the shopper signs in or out:
KodifChat.shopperChanged();
```

The chat asks the token provider when it starts and again when a token expires. When the shopper signs out (the
provider returns null), `shopperChanged()` first clears the chat's data on the device, so their conversations aren't
shown to whoever uses the app next.

When the token can't be fetched (offline, a backend error), let the provider throw rather than return null. A failure
isn't a sign-out: `shopperChanged()` then leaves the chat as it is, and a chat asking for a token carries on
anonymous until it asks again.

## Voice mode

Voice mode is off by default. To offer it:

```dart
KodifChat.voiceEnabled = true; // before preload() / open()
```

- **iOS:** add `NSMicrophoneUsageDescription` to `ios/Runner/Info.plist`. **This is required**: iOS terminates the app
  when the chat asks for the microphone without it.
- **Android:** add to `android/app/src/main/AndroidManifest.xml`:

  ```xml
  <uses-permission android:name="android.permission.RECORD_AUDIO" />
  <uses-permission android:name="android.permission.MODIFY_AUDIO_SETTINGS" />
  ```

If the shopper has denied microphone access, the chat offers to open your app's settings.

## Attachments

Shoppers can attach photos and files. On iOS, add `NSCameraUsageDescription` and `NSPhotoLibraryUsageDescription` to
your Info.plist. Android needs nothing.

## Events

```dart
KodifChat.listener = KodifChatListener(
  // A link leaving the chat was tapped. Return true if you handled it (e.g. a deep link to a product screen): the
  // chat is then dismissed so your screen shows. Return false to open it in an in-app browser.
  onOpenUrl: (url) async => url.host == 'mystore.example' && await openProductFor(url),
  // The shopper closed the chat.
  onClose: () {},
  // KodifChat.unreadCount changed: replies that arrived while the shopper wasn't looking. For a badge.
  onUnreadCountChanged: (count) {},
  // The chat is switched off for your store, or failed to start (e.g. offline). It has been dismissed; the next
  // preload() or open() tries again.
  onUnavailable: () {},
);
```

Every callback is optional. Without `onOpenUrl`, links open in an in-app browser.

## Other options

```dart
KodifChat.language = 'fr'; // otherwise the chat detects it
KodifChat.customContext = {'screen': 'product', 'sku': '123'}; // attached to the conversation; replaces it (null clears)
KodifChat.configure('…', environment: KodifChatEnvironment.staging); // .production (default), .staging, .development
```

## Developing the plugin

The Dart API (`lib/kodif_chat.dart`) talks to the native side through [Pigeon](https://pub.dev/packages/pigeon):
`pigeon/messages.dart` defines the messages. After changing it, regenerate the Dart, Kotlin and Swift code with
`dart run pigeon --input pigeon/messages.dart`.

The plugin uses the **released** native SDKs: the Android SDK from JitPack (`android/build.gradle.kts`) and the iOS SDK
from this repository's tags (`ios/kodif_chat/Package.swift`). A change that needs a native change releases the SDKs
first, then raises those versions here.

Try it with the example app: `cd example && flutter run --dart-define=KODIF_INTEGRATION_ID=… --dart-define=KODIF_ENVIRONMENT=staging`.
