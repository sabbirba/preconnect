import Cocoa
import FlutterMacOS
import UserNotifications

final class PushBridge: NSObject, UNUserNotificationCenterDelegate {
  static let shared = PushBridge()

  private var channel: FlutterMethodChannel?
  private var fallback: UNUserNotificationCenterDelegate?
  private var token: String?
  private var waiting: [FlutterResult] = []
  private var launchMessage: [String: Any]?
  private var listening = false

  func attach(binaryMessenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "preconnect/push", binaryMessenger: binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
    self.channel = channel
    let center = UNUserNotificationCenter.current()
    if center.delegate !== self {
      fallback = center.delegate
      center.delegate = self
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "token":
      if let token {
        result(token)
        return
      }
      waiting.append(result)
      NSApplication.shared.registerForRemoteNotifications()
    case "launchMessage":
      listening = true
      result(launchMessage)
      launchMessage = nil
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private static var environment: String {
    #if DEBUG
      return "apns-sandbox"
    #else
      return "apns"
    #endif
  }

  private static func data(_ info: [AnyHashable: Any]) -> [String: Any] {
    var data: [String: Any] = [:]
    for case (let key as String, let value) in info where key != "aps" {
      data[key] = value
    }
    return data
  }

  private func finishWaiting(_ value: String?) {
    let results = waiting
    waiting = []
    for result in results { result(value) }
  }

  func registered(deviceToken: Data) {
    let next = "\(Self.environment):\(deviceToken.map { String(format: "%02x", $0) }.joined())"
    let changed = token != nil && token != next
    token = next
    finishWaiting(next)
    if changed { channel?.invokeMethod("onToken", arguments: next) }
  }

  func failedToRegister() {
    finishWaiting(nil)
  }

  func received(_ userInfo: [String: Any]) {
    guard (userInfo["aps"] as? [String: Any])?["alert"] == nil else { return }
    channel?.invokeMethod("onMessage", arguments: Self.data(userInfo))
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    guard notification.request.trigger is UNPushNotificationTrigger else {
      fallback?.userNotificationCenter?(
        center, willPresent: notification, withCompletionHandler: completionHandler)
      return
    }
    channel?.invokeMethod("onMessage", arguments: Self.data(notification.request.content.userInfo))
    completionHandler([])
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    guard response.notification.request.trigger is UNPushNotificationTrigger else {
      fallback?.userNotificationCenter?(
        center, didReceive: response, withCompletionHandler: completionHandler)
      return
    }
    let data = Self.data(response.notification.request.content.userInfo)
    if listening {
      channel?.invokeMethod("onOpened", arguments: data)
    } else {
      launchMessage = data
    }
    completionHandler()
  }
}
