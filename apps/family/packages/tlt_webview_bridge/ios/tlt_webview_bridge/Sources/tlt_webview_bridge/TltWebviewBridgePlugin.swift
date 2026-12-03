import Flutter
import UIKit

public class TltWebviewBridgePlugin: NSObject, FlutterPlugin, TltWebviewBridgePluginApi {
  public static func register(with registrar: FlutterPluginRegistrar) {
    let instance = TltWebviewBridgePlugin()
    TltWebviewBridgePluginApiSetup.setUp(binaryMessenger: registrar.messenger(), api: instance)
  }

  public func getPlatformVersion() throws -> String {
    return "iOS " + UIDevice.current.systemVersion
  }
}
