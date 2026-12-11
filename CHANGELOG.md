# Changelog

## 0.2.0 (unreleased)

- A token provider can report that it couldn't fetch a token (`completion.fail()` on iOS, `callback.fail()` on
  Android). `shopperChanged()` then keeps the current shopper instead of signing them out, and a chat asking for a
  token carries on anonymous. The iOS `TokenProvider` now receives a `KodifChat.TokenCompletion`, which is called
  like the old closure (`completion(jwt)`).
- `KodifChat.dismiss()` closes the chat from the app.
- `KodifChat.openLink(url)` opens a link the way the chat does, for apps that handle only some links themselves.
- iOS: `KodifChat.present()` presents the chat from the key window's topmost view controller.

## 0.1.0

First version of Kodif Chat for iOS (`KodifChat`, Swift Package Manager) and Android (`ai.kodif:chat`, JitPack
`com.github.InvisibleCommerce:kodif-chat-mobile-sdk`): the Kodif chat widget full screen in a web view, with shopper
sign-in (a JWT token provider and `shopperChanged()`), links, voice mode, attachments, an unread-reply count and
preloading. Bridge protocol v1 (PROTOCOL.md).
