package ai.kodif.chat.flutter

import ai.kodif.chat.KodifChat
import ai.kodif.chat.KodifChatListener
import ai.kodif.chat.TokenProvider
import android.app.Activity
import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/** Connects the Dart API to the Kodif Chat Android SDK ([KodifChat]). */
public class KodifChatPlugin : FlutterPlugin, ActivityAware, KodifChatHostApi {
    private var applicationContext: Context? = null
    private var flutterApi: KodifChatFlutterApi? = null
    private var scope: CoroutineScope? = null
    private var activity: Activity? = null

    private var handlesLinks = false

    private val mainHandler = Handler(Looper.getMainLooper())

    private val listener = object : KodifChatListener {
        override fun onOpenUrl(url: String): Boolean {
            if (!handlesLinks) return false
            // The SDK needs an answer now and Dart answers later: take the link, then do what Dart says. Without an
            // engine to ask, the SDK opens it.
            return launch {
                val handled = runCatching { it.openUrl(url) }.getOrDefault(false)
                if (handled) KodifChat.dismiss() else KodifChat.openLink(url)
            }
        }

        override fun onClose() {
            launch { it.onClose() }
        }

        override fun onUnreadCountChanged(count: Int) {
            launch { it.onUnreadCountChanged(count.toLong()) }
        }

        override fun onUnavailable() {
            launch { it.onUnavailable() }
        }
    }

    // The SDK may call it from any thread: post to the main thread, where the engine's state is set and cleared, before
    // reading it. A provider that threw, or an engine that went away mid-request, is a failure, which keeps the
    // current shopper: a null would sign them out.
    private val tokenProvider = TokenProvider { callback ->
        mainHandler.post {
            val asked = launch { api ->
                runCatching { api.fetchToken() }.fold(onSuccess = { callback(it) }, onFailure = { callback.fail() })
            }
            if (!asked) callback.fail()
        }
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        applicationContext = binding.applicationContext
        flutterApi = KodifChatFlutterApi(binding.binaryMessenger)
        // Immediate: the SDK already calls on the main thread, so don't queue another hop.
        scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
        KodifChatHostApi.setUp(binding.binaryMessenger, this)
        KodifChat.listener = listener
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        KodifChatHostApi.setUp(binding.binaryMessenger, null)
        if (KodifChat.listener === listener) KodifChat.listener = null
        if (KodifChat.tokenProvider === tokenProvider) KodifChat.tokenProvider = null
        applicationContext = null
        scope?.cancel()
        scope = null
        flutterApi = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivity() {
        activity = null
    }

    // KodifChatHostApi

    override fun configure(integrationId: String, environment: EnvironmentKind, bundleUrl: String?) {
        val sdkEnvironment = when (environment) {
            EnvironmentKind.PRODUCTION -> KodifChat.Environment.Production
            EnvironmentKind.STAGING -> KodifChat.Environment.Staging
            EnvironmentKind.DEVELOPMENT -> KodifChat.Environment.Development
            EnvironmentKind.CUSTOM ->
                KodifChat.Environment.Custom(requireNotNull(bundleUrl) { "A custom environment needs a bundle URL" })
        }
        KodifChat.configure(context(), integrationId, sdkEnvironment)
    }

    override fun setHasTokenProvider(hasTokenProvider: Boolean) {
        KodifChat.tokenProvider = if (hasTokenProvider) tokenProvider else null
    }

    override fun setHandlesLinks(handlesLinks: Boolean) {
        this.handlesLinks = handlesLinks
    }

    override fun setVoiceEnabled(voiceEnabled: Boolean) {
        KodifChat.voiceEnabled = voiceEnabled
    }

    override fun setLanguage(language: String?) {
        KodifChat.language = language
    }

    override fun setCustomContext(customContext: Map<String, Any?>?) {
        KodifChat.customContext = customContext
    }

    override fun preload() {
        KodifChat.preload()
    }

    override fun open() {
        KodifChat.open(activity ?: context())
    }

    override fun shopperChanged() {
        KodifChat.shopperChanged()
    }

    // Helpers

    private fun context(): Context = checkNotNull(applicationContext) { "The Kodif Chat plugin isn't attached to an engine" }

    /** Runs [block] with the Dart side on the main thread; false when the engine is gone. A failed call is dropped. */
    private fun launch(block: suspend (KodifChatFlutterApi) -> Unit): Boolean {
        val api = flutterApi ?: return false
        val scope = scope ?: return false
        scope.launch { runCatching { block(api) } }
        return true
    }
}
