import AlarmKit
import CryptoKit
import Flutter
import SwiftUI

enum AlarmBridge {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "preconnect/ios_alarm", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, result in
      let args = call.arguments as? [String: Any] ?? [:]
      Task { @MainActor in
        if call.method == "cancelAll" {
          for alarm in (try? AlarmManager.shared.alarms) ?? [] {
            try? AlarmManager.shared.cancel(id: alarm.id)
          }
          return result(true)
        }
        if call.method == "scheduled", let keys = args["keys"] as? [String] {
          guard let alarms = try? AlarmManager.shared.alarms else { return result(nil) }
          let ids = Set(alarms.map(\.id))
          return result(keys.filter { ids.contains(AlarmScheduler.id(for: $0)) })
        }
        guard let key = args["key"] as? String else { return result(false) }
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

private enum AlarmScheduler {
  static let weekdays: [Locale.Weekday] = [
    .monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday,
  ]

  static let preAlert: TimeInterval = 900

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

  static func schedule(_ args: [String: Any]) -> (Alarm.Schedule, TimeInterval)? {
    if let at = args["at"] as? NSNumber {
      let fire = Date(timeIntervalSince1970: at.doubleValue / 1000)
      let lead = min(preAlert, max(fire.timeIntervalSinceNow - 5, 1))
      return (.fixed(fire.addingTimeInterval(-lead)), lead)
    }
    guard let hour = args["hour"] as? Int, let minute = args["minute"] as? Int,
      let days = args["weekdays"] as? [Int], !days.isEmpty
    else { return nil }
    let lead = Int(preAlert / 60)
    let start = hour * 60 + minute - lead
    let wraps = start < 0
    let time = (start + 1440) % 1440
    let starts = days.filter { (1...7).contains($0) }.map { wraps ? ($0 + 5) % 7 + 1 : $0 }
    return (
      .relative(
        .init(
          time: .init(hour: time / 60, minute: time % 60),
          repeats: .weekly(starts.map { weekdays[$0 - 1] }))),
      preAlert
    )
  }

  static func set(key: String, args: [String: Any]) async -> Bool {
    guard let title = args["title"] as? String, let (schedule, lead) = schedule(args),
      await authorized()
    else { return false }
    let resource = LocalizedStringResource(stringLiteral: title)
    let attributes = AlarmAttributes<AlarmInfo>(
      presentation: AlarmPresentation(
        alert: .init(title: resource), countdown: .init(title: resource)),
      tintColor: .blue)
    let id = id(for: key)
    try? AlarmManager.shared.cancel(id: id)
    return
      (try? await AlarmManager.shared.schedule(
        id: id,
        configuration: .init(
          countdownDuration: .init(preAlert: lead, postAlert: nil), schedule: schedule,
          attributes: attributes))) != nil
  }
}
