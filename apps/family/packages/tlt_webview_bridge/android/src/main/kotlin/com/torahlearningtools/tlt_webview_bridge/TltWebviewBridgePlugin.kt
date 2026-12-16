package com.torahlearningtools.tlt_webview_bridge

import android.app.Activity
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.view.WindowManager
import android.webkit.WebView
import androidx.webkit.JavaScriptReplyProxy
import androidx.webkit.ScriptHandler
import androidx.webkit.WebMessageCompat
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.webviewflutter.WebViewFlutterAndroidExternalApi

/**
 * Adds to a webview_flutter WebView (docs/family-app/02-technical.md §1, §3.1):
 * - a document-start script restricted to the tool's origin (WebViewCompat.addDocumentStartJavaScript);
 * - the `tltFamilyNative` WebMessageListener, forwarding main-frame messages from allowed origins only;
 * - FLAG_KEEP_SCREEN_ON.
 *
 * Channel protocol: see lib/src/bridge_channel.dart.
 */
class TltWebviewBridgePlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler {
    private var binding: FlutterPlugin.FlutterPluginBinding? = null
    private var channel: MethodChannel? = null
    private var activity: Activity? = null
    private val installed = mutableMapOf<Long, Installed>()
    private val mainHandler = Handler(Looper.getMainLooper())

    private class Installed(val webView: WebView, val script: ScriptHandler?, val listener: Boolean)

    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        binding = flutterPluginBinding
        channel = MethodChannel(flutterPluginBinding.binaryMessenger, CHANNEL).also { it.setMethodCallHandler(this) }
    }

    override fun onDetachedFromEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        for (viewId in installed.keys.toList()) remove(viewId)
        channel?.setMethodCallHandler(null)
        channel = null
        binding = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "install" -> result.success(install(call))
                "uninstall" -> {
                    viewIdArg(call)?.let { remove(it) }
                    result.success(null)
                }
                // The app has allowBackup="false" and data extraction rules that exclude everything.
                "excludeFromBackup" -> result.success(null)
                "setKeepScreenOn" -> {
                    setKeepScreenOn(call.argument<Boolean>("on") == true)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (e: BridgeException) {
            result.error(e.code, e.message, null)
        }
    }

    private class BridgeException(val code: String, message: String) : Exception(message)

    private fun viewIdArg(call: MethodCall): Long? = (call.argument<Any>("viewId") as? Number)?.toLong()

    /** Returns "documentStart" or "fallback". */
    private fun install(call: MethodCall): String {
        val viewId = viewIdArg(call) ?: throw BridgeException("bad_args", "viewId missing")
        val script = call.argument<String>("script") ?: throw BridgeException("bad_args", "script missing")
        val origins = call.argument<List<String>>("allowedOrigins")?.toSet()
            ?: throw BridgeException("bad_args", "allowedOrigins missing")
        if (origins.isEmpty()) throw BridgeException("bad_args", "allowedOrigins empty")
        val flutterBinding = binding ?: throw BridgeException("detached", "plugin not attached")
        val webView = WebViewFlutterAndroidExternalApi.getWebView(flutterBinding, viewId)
            ?: throw BridgeException("no_webview", "no WebView for id $viewId")

        remove(viewId)

        var listener = false
        if (WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER)) {
            // The JS object is injected only into frames whose origin matches `origins`; the listener checks the
            // origin and the main frame again.
            WebViewCompat.addWebMessageListener(webView, JS_OBJECT, origins) { _: WebView, message: WebMessageCompat,
                sourceOrigin: Uri, isMainFrame: Boolean, _: JavaScriptReplyProxy ->
                val origin = sourceOrigin.toString().trimEnd('/')
                val data = message.data
                if (isMainFrame && origin in origins && data != null) {
                    deliver(viewId, origin, data)
                }
            }
            listener = true
        }

        var handler: ScriptHandler? = null
        if (WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)) {
            // Runs in every frame whose origin matches; the script itself returns early outside the main frame.
            handler = WebViewCompat.addDocumentStartJavaScript(webView, script, origins)
        }
        installed[viewId] = Installed(webView, handler, listener)
        return if (handler != null) "documentStart" else "fallback"
    }

    private fun remove(viewId: Long) {
        val entry = installed.remove(viewId) ?: return
        entry.script?.remove()
        if (entry.listener) {
            WebViewCompat.removeWebMessageListener(entry.webView, JS_OBJECT)
        }
    }

    private fun deliver(viewId: Long, origin: String, data: String) {
        val args = mapOf("viewId" to viewId, "origin" to origin, "isMainFrame" to true, "data" to data)
        mainHandler.post { channel?.invokeMethod("onMessage", args) }
    }

    private fun setKeepScreenOn(on: Boolean) {
        val window = activity?.window ?: return
        if (on) {
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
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

    companion object {
        const val CHANNEL = "tlt_webview_bridge"

        /** `window.tltFamilyNative.postMessage(string)` in the page (see injected_script.dart). */
        const val JS_OBJECT = "tltFamilyNative"
    }
}
