package com.torahlearningtools.tlt_webview_bridge

import kotlin.test.Test
import kotlin.test.assertEquals

internal class TltWebviewBridgePluginTest {
    @Test
    fun namesMatchTheDartSide() {
        // lib/src/bridge_channel.dart, and lib/shell/injected_script.dart in the app, use these names.
        assertEquals("tlt_webview_bridge", TltWebviewBridgePlugin.CHANNEL)
        assertEquals("tltFamilyNative", TltWebviewBridgePlugin.JS_OBJECT)
    }
}
