package ai.kodif.chat

/** Events from the chat. Every method has a default. */
public interface KodifChatListener {
    /** A link leaving the chat was tapped. Return true if the app handled it; false (the default) opens a Custom Tab. */
    public fun onOpenUrl(url: String): Boolean = false

    /** The shopper closed the chat. [KodifChatActivity] has finished; a [KodifChatFragment]'s host removes it. */
    public fun onClose() {}

    /** [KodifChat.unreadCount] changed, for an in-app badge. */
    public fun onUnreadCountChanged(count: Int) {}

    /** The chat is switched off for this store, or failed to start (e.g. offline). It has been dismissed; the next
     * [KodifChat.preload] or [KodifChat.open] tries again. */
    public fun onUnavailable() {}
}

/** Fetches the signed-in shopper's JWT from your backend. Never mint tokens in the app. */
public fun interface TokenProvider {
    /**
     * Call [callback] (from any thread) with the shopper's JWT, or null for an anonymous shopper. When the token can't
     * be fetched (offline, a backend error), call [TokenCallback.fail] instead.
     */
    public fun fetchToken(callback: TokenCallback)
}

/** The answer to [TokenProvider.fetchToken]. Call it once. */
public class TokenCallback internal constructor(
    private val answer: (String?) -> Unit,
    private val failure: () -> Unit,
) : (String?) -> Unit {
    /** The shopper's JWT, or null for an anonymous shopper. */
    override fun invoke(jwt: String?): Unit = answer(jwt)

    /**
     * The token couldn't be fetched. The chat keeps its current shopper: [KodifChat.shopperChanged] changes nothing,
     * and a chat asking for a token carries on anonymous.
     */
    public fun fail(): Unit = failure()
}
