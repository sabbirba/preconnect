import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    let messenger = flutterViewController.engine.binaryMessenger

    let quietChannel = FlutterMethodChannel(
      name: "preconnect/quiet_mode",
      binaryMessenger: messenger)
    quietChannel.setMethodCallHandler { call, result in
      switch call.method {
      case "setQuietMode":
        let args = call.arguments as? [String: Any] ?? [:]
        let enabled = args["enabled"] as? Bool ?? false
        let rawWindows = args["windows"] as? [[String: Any]] ?? []
        QuietModeSchedulerMacOS.shared.handleSetQuietMode(
          enabled: enabled,
          windows: rawWindows
        ) { response in
          result(response)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    RegisterGeneratedPlugins(registry: flutterViewController)
    PushBridge.shared.attach(binaryMessenger: messenger)

    super.awakeFromNib()
  }
}
