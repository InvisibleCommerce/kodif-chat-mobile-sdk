# Kodif Chat for iOS and Android

Kodif Chat puts your store's Kodif chat in your mobile app. It's a thin native wrapper around the same chat widget
that runs on your website: the widget runs full screen in a web view, and the SDK connects it to your app for
sign-in, links, voice mode, attachments, and an unread-reply count.

- iOS 15+, Swift Package Manager: `KodifChat`
- Android 7.0+ (API 24): `ai.kodif:chat`
- Flutter: the `kodif_chat` plugin, which calls these two SDKs (see [flutter/README.md](flutter/README.md))

You need the **integration id** of your web chat channel (in your Kodif dashboard's web chat settings).

## Shopper tokens

Without a token the chat is anonymous. To connect it to a signed-in shopper's account, the app gives the chat a JWT
for them, which **your backend** issues:

- Your backend signs the JWT with **your own private key**, using RS256 (an RSA key of 2048 bits or more) or ES256
  (a P-256 key). The private key never leaves your servers, and the app never signs or mints tokens itself.
- On the **Custom Authentication** tab of your web chat settings, give Kodif the matching **public key**: paste it
  as a PEM, or enter an HTTPS **JWKS URL** that Kodif fetches. With a JWKS URL the key is chosen by the token's
  `kid`, so you can rotate keys.
- The token carries the shopper's id in the **identity claim** you set on that tab (`identity` by default; `sub` or
  `email` are common), and an **`exp`**. Keep tokens short-lived (minutes): the app fetches a new one whenever the
  chat asks. An `exp` is always checked when present, and the tab can require every token to have one.
- Optionally, set an **audience** and/or **issuer** on the tab: tokens must then carry a matching `aud` / `iss`.
- A token that's missing, expired or fails verification doesn't sign anyone in: the chat carries on as an anonymous
  shopper.

In the app, the **token provider** fetches the current shopper's token from your backend whenever the chat asks for
one (when it starts, and again when a token expires). When the shopper signs in or out, call
`KodifChat.shopperChanged()`: it asks the token provider, and restarts the chat with the new shopper. If the provider
returns no token (the shopper signed out), the chat first forgets the previous shopper by clearing its data on the
device, so their conversations aren't shown to whoever uses the app next.

When the token can't be fetched (the device is offline, your backend errors), the provider reports a **failure**
instead of returning no token. A failure isn't a sign-out: `shopperChanged()` then leaves the chat as it is, and a
chat asking for a token carries on anonymous until it asks again.

## iOS

### Install

In Xcode, choose **File → Add Package Dependencies…**, enter `https://github.com/InvisibleCommerce/kodif-chat-mobile-sdk`,
and add the `KodifChat` product to your app. In `Package.swift`:

```swift
.package(url: "https://github.com/InvisibleCommerce/kodif-chat-mobile-sdk", from: "0.2.0"),
// ...
.product(name: "KodifChat", package: "kodif-chat-mobile-sdk"),
```

### Configure and show the chat

Configure once at launch, then present the chat:

```swift
import KodifChat

// At launch (application(_:didFinishLaunchingWithOptions:) or your App's init):
KodifChat.configure(integrationId: "YOUR_INTEGRATION_ID")

// Optional, from your first screen (e.g. viewDidAppear / .onAppear), not at launch: starts the chat in the
// background so it opens instantly. It waits for the next turn of the main run loop, so it doesn't hold up the screen.
KodifChat.preload()

// UIKit
KodifChat.present(from: viewController)
// or from the key window's topmost view controller:
KodifChat.present()
// or present it yourself:
viewController.present(KodifChatViewController(), animated: true)
```

SwiftUI:

```swift
struct ContentView: View {
    @State private var showChat = false

    var body: some View {
        Button("Chat with us") { showChat = true }
            .fullScreenCover(isPresented: $showChat) {
                KodifChatView().ignoresSafeArea()
            }
    }
}
```

The chat is shown edge to edge and handles the safe area and the keyboard itself. When the shopper closes it, it
dismisses itself; `KodifChat.dismiss()` closes it from the app.

### Signed-in shoppers

Fetch the shopper's token from your backend (see [Shopper tokens](#shopper-tokens)):

```swift
KodifChat.tokenProvider = { completion in
    // Call completion from any thread: a JWT from your backend for a signed-in shopper, nil for an anonymous one.
    MyBackend.fetchChatToken { result in
        switch result {
        case let .success(jwt): completion(jwt)
        case .failure: completion.fail() // couldn't fetch it: keep the current shopper
        }
    }
}
```

After the shopper signs in or out:

```swift
KodifChat.shopperChanged()
```

### Voice mode

Voice mode is off by default. To offer it:

```swift
KodifChat.voiceEnabled = true // before preload() / presenting the chat
```

and add `NSMicrophoneUsageDescription` to your Info.plist. **This is required**: iOS terminates the app when the chat
asks for the microphone without it. If the shopper has denied microphone access, the chat offers to open your app's
settings.

### Attachments

Shoppers can attach photos and files. Add these to your Info.plist so they can use the camera and photo library:

- `NSCameraUsageDescription`
- `NSPhotoLibraryUsageDescription`

### Events

```swift
final class ChatEvents: KodifChatDelegate {
    // A link was tapped (any link that leaves the chat, including ones that open a new window). Return true if
    // you handled it (e.g. a deep link to a product screen); false opens it in an in-app Safari view.
    func kodifChat(openURL url: URL) -> Bool { false }

    // The shopper closed the chat.
    func kodifChatDidClose() {}

    // KodifChat.unreadCount changed: replies that arrived while the shopper wasn't looking (the chat off
    // screen, or the app in the background). Showing the chat resets it to 0. Use it for a badge.
    func kodifChat(unreadCountDidChange count: Int) {}

    // The chat is switched off for your store, or failed to start (e.g. offline). It has been dismissed;
    // the next preload or presentation tries again.
    func kodifChatUnavailable() {}
}

KodifChat.delegate = chatEvents // held weakly: keep a reference
```

Every method is optional. To handle some links and leave the rest to the chat, return true and call
`KodifChat.openLink(url)` for the others: it opens them the way the chat does.

### Other options

```swift
KodifChat.language = "fr"                                  // otherwise the chat detects it
KodifChat.customContext = ["screen": "product", "sku": "123"] // attached to the conversation; replaces it (nil clears)
KodifChat.configure(integrationId: "…", environment: .staging) // .production (default), .staging, .development
```

## Android

### Install

From JitPack: add the repository and the dependency.

```kotlin
// settings.gradle.kts
dependencyResolutionManagement {
    repositories {
        google()
        mavenCentral()
        maven("https://jitpack.io")
    }
}

// app/build.gradle.kts
dependencies {
    implementation("com.github.InvisibleCommerce:kodif-chat-mobile-sdk:0.2.0")
}
```

Maven Central (`ai.kodif:chat:<version>`) is coming soon.

### Configure and show the chat

```kotlin
// Application.onCreate
KodifChat.configure(this, "YOUR_INTEGRATION_ID")

// Optional, from your first screen (e.g. its onCreate), not at launch: starts the chat in the background so it
// opens instantly. The WebView is created once the main thread is idle, so it doesn't hold up the screen.
KodifChat.preload()

// From an activity
KodifChat.open(this)
```

`open` shows the chat full screen in `KodifChatActivity`, which is edge to edge, keeps the chat clear of the system
bars, and resizes with the keyboard. `KodifChat.dismiss()` closes it from the app. To embed the chat in your own
screen instead, add a `KodifChatFragment`, and remove it in `KodifChatListener.onClose`.

### Signed-in shoppers

Fetch the shopper's token from your backend (see [Shopper tokens](#shopper-tokens)):

```kotlin
KodifChat.tokenProvider = TokenProvider { callback ->
    // From any thread: a JWT from your backend for a signed-in shopper, null for an anonymous one.
    myBackend.fetchChatToken(
        onSuccess = { jwt -> callback(jwt) },
        onError = { callback.fail() }, // couldn't fetch it: keep the current shopper
    )
}

KodifChat.shopperChanged() // after the shopper signs in or out
```

### Voice mode

```kotlin
KodifChat.voiceEnabled = true // before preload() / open()
```

and declare in your app's manifest:

```xml
<uses-permission android:name="android.permission.RECORD_AUDIO" />
<uses-permission android:name="android.permission.MODIFY_AUDIO_SETTINGS" />
```

The SDK asks for the microphone permission when the shopper starts a call. The library's own manifest only adds
`INTERNET`.

### Attachments

Shoppers pick files with the system picker, and can take a photo with the camera when the request accepts images.
Camera capture needs no permission, unless your app declares `CAMERA` in its manifest: Android then requires it to
be granted, and the SDK asks for it when the picker opens. Photos are shared with the camera app through the SDK's
`FileProvider` (`${applicationId}.kodifchat.fileprovider`), which is merged into your manifest automatically.

### Events

```kotlin
KodifChat.listener = object : KodifChatListener {
    override fun onOpenUrl(url: String): Boolean = false // true if you handled it; false opens a Custom Tab
    override fun onClose() {}
    override fun onUnreadCountChanged(count: Int) {} // KodifChat.unreadCount changed: for a badge
    override fun onUnavailable() {} // switched off for your store, or failed to start (e.g. offline); dismissed
}
```

Every method is optional. To handle some links and leave the rest to the chat, return true from `onOpenUrl` and call
`KodifChat.openLink(url)` for the others: it opens them the way the chat does. `KodifChat.unreadCount` counts the replies that arrived while the shopper wasn't looking (the
chat off screen, or the app in the background); showing the chat resets it to 0. The listener is held strongly, so set it from something that outlives the chat (your
`Application`), or set it back to `null` in the owning activity's `onDestroy`.

### Other options

```kotlin
KodifChat.language = "fr"
KodifChat.customContext = mapOf("screen" to "product", "sku" to "123") // replaces the context (null clears it)
KodifChat.configure(context, "…", KodifChat.Environment.Staging) // Production (default), Staging, Development
```

## How it works

The SDK keeps one web view for the chat, loads a small page that starts the Kodif chat widget in mobile mode, and
reuses it every time the chat opens, so a conversation (and a voice call) survives closing and reopening the chat.
If the chat can't start (e.g. offline), the SDK dismisses it and reports it as unavailable, and the next preload or
open loads it again.
The widget and the native code talk through a small, versioned message protocol: see [PROTOCOL.md](PROTOCOL.md).

## Development

```sh
# iOS (macOS with Xcode 16)
xcodebuild test -scheme KodifChat -destination 'platform=iOS Simulator,name=iPhone 16'
open ios/Example/KodifChatExample.xcodeproj # after editing ios/Example/project.yml, run `xcodegen generate` there

# Android (JDK 17, Android SDK 36)
cd android
./gradlew :kodifchat:testDebugUnitTest :kodifchat:lint :example:assembleDebug
./gradlew :kodifchat:connectedDebugAndroidTest # with an emulator or device attached
```

The Android example reads `kodif.integrationId` and `kodif.environment` (`production`, `staging`, `development`)
from `android/local.properties`; the iOS example reads `KODIF_INTEGRATION_ID` / `KODIF_ENVIRONMENT` from its build
settings (`ios/Example/project.yml`).

## License

MIT. See [LICENSE](LICENSE).
