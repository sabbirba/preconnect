import AlarmKit
import CryptoKit
import Flutter
import SwiftUI

enum AlarmBridge {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "preconnect/ios_alarm", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, result in
      guard let args = call.arguments as? [String: Any],
        let key = args["key"] as? String
      else { return result(false) }
      Task { @MainActor in
        switch call.method {
        case "set": result(await AlarmScheduler.set(key: key, args: args))
        case "cancel":
          try? AlarmManager.shared.cancel(id: AlarmScheduler.id(for: key))
          result(true)
        default: result(FlutterMethodNotImplemented)
        }
      }
    }
  }
}

private struct AlarmInfo: AlarmMetadata {}

private enum AlarmScheduler {
  static let weekdays: [Locale.Weekday] = [
    .monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday,
  ]

  static func id(for key: String) -> UUID {
    let bytes = Array(SHA256.hash(data: Data(key.utf8)).prefix(16))
    return bytes.withUnsafeBufferPointer { NSUUID(uuidBytes: $0.baseAddress) as UUID }
  }

  static func authorized() async -> Bool {
    let manager = AlarmManager.shared
    if manager.authorizationState == .notDetermined {
      return (try? await manager.requestAuthorization()) == .authorized
    }
    return manager.authorizationState == .authorized
  }

  static func schedule(_ args: [String: Any]) -> Alarm.Schedule? {
    if let at = args["at"] as? NSNumber {
      return .fixed(Date(timeIntervalSince1970: at.doubleValue / 1000))
    }
    guard let hour = args["hour"] as? Int, let minute = args["minute"] as? Int,
      let days = args["weekdays"] as? [Int], !days.isEmpty
    else { return nil }
    return .relative(
      .init(
        time: .init(hour: hour, minute: minute),
        repeats: .weekly(days.filter { (1...7).contains($0) }.map { weekdays[$0 - 1] })))
  }

  static func set(key: String, args: [String: Any]) async -> Bool {
    guard let title = args["title"] as? String, let schedule = schedule(args),
      await authorized()
    else { return false }
    let attributes = AlarmAttributes<AlarmInfo>(
      presentation: AlarmPresentation(alert: .init(title: LocalizedStringResource(stringLiteral: title))),
      tintColor: .blue)
    let id = id(for: key)
    try? AlarmManager.shared.cancel(id: id)
    return (try? await AlarmManager.shared.schedule(
      id: id, configuration: .alarm(schedule: schedule, attributes: attributes))) != nil
  }
}
