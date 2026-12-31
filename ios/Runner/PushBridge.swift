import Flutter
import SafariServices
import UIKit
import UserNotifications

final class PushBridge: NSObject, FlutterPlugin {
  private let channel: FlutterMethodChannel
  private var token: String?
  private var waiting: [FlutterResult] = []
  private var launchMessage: [String: Any]?
  private var listening = false

  init(channel: FlutterMethodChannel) {
    self.channel = channel
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "preconnect/push", binaryMessenger: registrar.messenger())
    let bridge = PushBridge(channel: channel)
    registrar.addMethodCallDelegate(bridge, channel: channel)
    registrar.addApplicationDelegate(bridge)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "token":
      if let token {
        result(token)
        return
      }
      waiting.append(result)
      UIApplication.shared.registerForRemoteNotifications()
    case "launchMessage":
      listening = true
      result(launchMessage)
      launchMessage = nil
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private static var environment: String {
    #if DEBUG || targetEnvironment(simulator)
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

  private static func link(_ data: [String: Any]) -> URL? {
    let action = (data["payload"] ?? data["action"]) as? String
    guard data["type"] as? String != "chat_message",
      action != "captive_wifi", action != "notifications",
      let text = (data["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
      let url = URL(string: text),
      let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
      url.host != nil
    else { return nil }
    return url
  }

  private static func topController() -> UIViewController? {
    let windows = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows)
    var top = (windows.first(where: \.isKeyWindow) ?? windows.first)?.rootViewController
    while let presented = top?.presentedViewController, !presented.isBeingDismissed {
      top = presented
    }
    return top
  }

  private static func show(_ url: URL, attempt: Int = 0) {
    guard let top = topController(), top.view.window != nil else {
      if attempt < 40 {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { show(url, attempt: attempt + 1) }
      } else {
        UIApplication.shared.open(url)
      }
      return
    }
    let safari = SFSafariViewController(url: url)
    safari.modalPresentationStyle = .fullScreen
    top.present(safari, animated: false)
  }

  private func finishWaiting(_ value: String?) {
    let results = waiting
    waiting = []
    for result in results { result(value) }
  }

  func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    let next = "\(Self.environment):\(deviceToken.map { String(format: "%02x", $0) }.joined())"
    let changed = token != nil && token != next
    token = next
    finishWaiting(next)
    if changed { channel.invokeMethod("onToken", arguments: next) }
  }

  func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    finishWaiting(nil)
  }

  func application(
    _ application: UIApplication,
    didReceiveRemoteNotification userInfo: [AnyHashable: Any],
    fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
  ) -> Bool {
    let shown = (userInfo["aps"] as? [String: Any])?["alert"] != nil
    if shown && application.applicationState == .active {
      completionHandler(.noData)
      return true
    }
    var done = false
    let finish = {
      guard !done else { return }
      done = true
      completionHandler(.newData)
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 25, execute: finish)
    channel.invokeMethod(
      shown ? "onBackgroundMessage" : "onMessage", arguments: Self.data(userInfo)
    ) { _ in finish() }
    return true
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    guard notification.request.trigger is UNPushNotificationTrigger else { return }
    channel.invokeMethod("onMessage", arguments: Self.data(notification.request.content.userInfo)) {
      completionHandler($0 as? Bool == true ? [.banner, .list, .sound] : [])
    }
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    guard response.notification.request.trigger is UNPushNotificationTrigger else { return }
    let data = Self.data(response.notification.request.content.userInfo)
    if let url = Self.link(data) {
      Self.show(url)
      return completionHandler()
    }
    if listening {
      channel.invokeMethod("onOpened", arguments: data)
    } else {
      launchMessage = data
    }
    completionHandler()
  }
}
