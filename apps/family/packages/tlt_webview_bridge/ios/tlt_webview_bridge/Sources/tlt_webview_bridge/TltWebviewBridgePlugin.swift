import Flutter
import UIKit
import WebKit

/// Adds to a webview_flutter WKWebView (docs/family-app/02-technical.md §1, §3.1):
/// - a document-start, main-frame-only WKUserScript (the script checks `location.origin` itself);
/// - the `tltFamily` WKScriptMessageHandler, forwarding main-frame messages from allowed origins only;
/// - `UIApplication.isIdleTimerDisabled` (keep the screen on).
///
/// Channel protocol: see lib/src/bridge_channel.dart.
///
/// The WKWebView is found through webview_flutter_wkwebview's stable external API,
/// `FWFWebViewFlutterWKWebViewExternalAPI webViewForIdentifier:withPluginRegistrar:`, looked up at runtime so
/// that this plugin has no build dependency on that package.
///
/// Never calls `removeAllUserScripts`: that would also remove webview_flutter's own scripts. Settings changes
/// dispose the whole WebView instead (02 §3.1).
public class TltWebviewBridgePlugin: NSObject, FlutterPlugin {
  static let channelName = "tlt_webview_bridge"
  /// `window.webkit.messageHandlers.tltFamily.postMessage(string)` in the page (injected_script.dart).
  static let handlerName = "tltFamily"

  private let registrar: FlutterPluginRegistrar
  private let channel: FlutterMethodChannel
  private var installed: [Int64: Installed] = [:]

  private struct Installed {
    weak var webView: WKWebView?
  }

  init(registrar: FlutterPluginRegistrar, channel: FlutterMethodChannel) {
    self.registrar = registrar
    self.channel = channel
    super.init()
  }

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: registrar.messenger())
    let instance = TltWebviewBridgePlugin(registrar: registrar, channel: channel)
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  public func detachFromEngine(for registrar: FlutterPluginRegistrar) {
    for viewId in Array(installed.keys) {
      remove(viewId)
    }
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "install":
      install(args, result: result)
    case "uninstall":
      if let viewId = (args["viewId"] as? NSNumber)?.int64Value {
        remove(viewId)
      }
      result(nil)
    case "setKeepScreenOn":
      UIApplication.shared.isIdleTimerDisabled = (args["on"] as? Bool) ?? false
      result(nil)
    case "excludeFromBackup":
      // Downloaded audio can be fetched again: keep it out of iCloud and device backups (App Review 2.23).
      guard let path = args["path"] as? String else {
        result(FlutterError(code: "bad_args", message: "path is required", details: nil))
        return
      }
      var url = URL(fileURLWithPath: path)
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      do {
        try url.setResourceValues(values)
        result(nil)
      } catch {
        result(FlutterError(code: "failed", message: error.localizedDescription, details: nil))
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func install(_ args: [String: Any], result: @escaping FlutterResult) {
    guard let viewId = (args["viewId"] as? NSNumber)?.int64Value,
      let script = args["script"] as? String,
      let originList = args["allowedOrigins"] as? [String], !originList.isEmpty
    else {
      result(FlutterError(code: "bad_args", message: "viewId, script and allowedOrigins are required", details: nil))
      return
    }
    guard let webView = lookUpWebView(viewId) else {
      result(FlutterError(code: "no_webview", message: "no WKWebView for id \(viewId)", details: nil))
      return
    }

    let controller = webView.configuration.userContentController
    // Adding a handler under a name that is already taken raises an exception, so remove first (a no-op when
    // there is none).
    controller.removeScriptMessageHandler(forName: Self.handlerName)
    controller.add(
      MessageHandler(plugin: self, viewId: viewId, allowedOrigins: Set(originList)), name: Self.handlerName)
    controller.addUserScript(
      WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    installed[viewId] = Installed(webView: webView)
    result("documentStart")
  }

  private func remove(_ viewId: Int64) {
    guard let entry = installed.removeValue(forKey: viewId) else { return }
    // The user script stays (see the class comment); the page loses its channel, and the view is about to be
    // disposed.
    entry.webView?.configuration.userContentController.removeScriptMessageHandler(forName: Self.handlerName)
  }

  fileprivate func deliver(viewId: Int64, origin: String, data: String) {
    guard installed[viewId] != nil else { return }
    channel.invokeMethod(
      "onMessage",
      arguments: ["viewId": NSNumber(value: viewId), "origin": origin, "isMainFrame": true, "data": data])
  }

  /// `+[FWFWebViewFlutterWKWebViewExternalAPI webViewForIdentifier:withPluginRegistrar:]`, called through its IMP
  /// because the identifier is a primitive `int64_t`.
  private func lookUpWebView(_ viewId: Int64) -> WKWebView? {
    guard let cls: AnyClass = NSClassFromString("FWFWebViewFlutterWKWebViewExternalAPI") else { return nil }
    let selector = NSSelectorFromString("webViewForIdentifier:withPluginRegistrar:")
    guard let method = class_getClassMethod(cls, selector) else { return nil }
    // (Class self, SEL _cmd, int64_t identifier, id<FlutterPluginRegistrar> registrar) -> WKWebView *
    typealias Lookup = @convention(c) (AnyClass, Selector, Int64, AnyObject) -> AnyObject?
    let lookup = unsafeBitCast(method_getImplementation(method), to: Lookup.self)
    return lookup(cls, selector, viewId, registrar as AnyObject) as? WKWebView
  }

  /// "https://host" (plus ":port" when not the scheme's default), the same form as the Dart allowedOrigins.
  static func originString(_ origin: WKSecurityOrigin) -> String {
    var s = "\(origin.`protocol`)://\(origin.host)"
    let defaultPort: Int
    switch origin.`protocol` {
    case "https": defaultPort = 443
    case "http": defaultPort = 80
    default: defaultPort = 0
    }
    if origin.port != 0 && origin.port != defaultPort {
      s += ":\(origin.port)"
    }
    return s
  }
}

/// Retained by the WKUserContentController; holds the plugin weakly so there is no cycle.
private final class MessageHandler: NSObject, WKScriptMessageHandler {
  weak var plugin: TltWebviewBridgePlugin?
  let viewId: Int64
  let allowedOrigins: Set<String>

  init(plugin: TltWebviewBridgePlugin, viewId: Int64, allowedOrigins: Set<String>) {
    self.plugin = plugin
    self.viewId = viewId
    self.allowedOrigins = allowedOrigins
    super.init()
  }

  func userContentController(
    _ userContentController: WKUserContentController, didReceive message: WKScriptMessage
  ) {
    guard message.frameInfo.isMainFrame else { return }
    let origin = TltWebviewBridgePlugin.originString(message.frameInfo.securityOrigin)
    guard allowedOrigins.contains(origin), let data = message.body as? String else { return }
    plugin?.deliver(viewId: viewId, origin: origin, data: data)
  }
}
