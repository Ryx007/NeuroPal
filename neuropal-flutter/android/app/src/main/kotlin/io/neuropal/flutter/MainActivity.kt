package io.neuropal.flutter

import android.content.ActivityNotFoundException
import android.content.Intent
import android.view.KeyEvent
import android.view.WindowManager
import android.view.accessibility.AccessibilityManager
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.webviewflutter.WebViewFlutterAndroidExternalApi

/** The app's one window, and the few things only Android can do (lib/platform/phone.dart). */
class MainActivity : AudioServiceActivity() {
    private var channel: MethodChannel? = null
    private var takesVolumeKeys = false
    private var screenReaderWatch: AccessibilityManager.TouchExplorationStateChangeListener? = null

    /** They reach no view when the web view has the focus, so they are caught here. */
    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val dir = when (event.keyCode) {
            KeyEvent.KEYCODE_VOLUME_DOWN -> 1
            KeyEvent.KEYCODE_VOLUME_UP -> -1
            else -> 0
        }
        if (dir == 0 || !takesVolumeKeys) return super.dispatchKeyEvent(event)
        if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) channel?.invokeMethod("volumeKey", dir)
        return true
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "neuropal/phone")
        this.channel = channel
        // Explore by touch is what a screen reader turns on. Accessibility as such is also
        // on for a password manager or an automation app.
        val accessibility = getSystemService(AccessibilityManager::class.java)
        val watch = AccessibilityManager.TouchExplorationStateChangeListener { channel.invokeMethod("screenReader", it) }
        accessibility.addTouchExplorationStateChangeListener(watch)
        screenReaderWatch = watch
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "brightness" -> {
                    val value = call.argument<Double>("value")
                    window.attributes = window.attributes.apply {
                        screenBrightness = value?.toFloat()?.coerceIn(0.01f, 1f)
                            ?: WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                    }
                    result.success(true)
                }
                "keepAwake" -> {
                    val on = call.argument<Boolean>("on") == true
                    if (on) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    result.success(true)
                }
                "volumeKeys" -> {
                    takesVolumeKeys = call.argument<Boolean>("take") == true
                    result.success(true)
                }
                "screenReader" -> result.success(accessibility.isTouchExplorationEnabled)
                "share" -> result.success(share(call.argument<String>("text"), call.argument<String>("title")))
                "guardPage" -> {
                    val id = call.argument<Number>("id")?.toLong()
                    val page = id?.let { WebViewFlutterAndroidExternalApi.getWebView(flutterEngine, it) }
                    page?.webViewClient = PageClient { channel.invokeMethod("pageGone", id) }
                    result.success(page != null)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        screenReaderWatch?.let { getSystemService(AccessibilityManager::class.java).removeTouchExplorationStateChangeListener(it) }
        screenReaderWatch = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun share(text: String?, title: String?): Boolean {
        val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text.orEmpty())
        if (title != null) send.putExtra(Intent.EXTRA_SUBJECT, title)
        return try {
            startActivity(Intent.createChooser(send, title))
            true
        } catch (e: ActivityNotFoundException) {
            false
        }
    }
}

/** The reading page stays where it is: its links arrive in the app as events. */
private class PageClient(private val onGone: () -> Unit) : WebViewClient() {
    override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest) = true

    override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
        onGone()
        return true
    }
}
