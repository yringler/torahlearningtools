package com.torahlearningtools.tlt_webview_bridge

import io.flutter.embedding.engine.plugins.FlutterPlugin

/** TltWebviewBridgePlugin */
class TltWebviewBridgePlugin :
    FlutterPlugin,
    TltWebviewBridgePluginApi {
    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        TltWebviewBridgePluginApi.setUp(flutterPluginBinding.binaryMessenger, this)
    }

    override fun getPlatformVersion(): String = "Android ${android.os.Build.VERSION.RELEASE}"

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        TltWebviewBridgePluginApi.setUp(binding.binaryMessenger, null)
    }
}
