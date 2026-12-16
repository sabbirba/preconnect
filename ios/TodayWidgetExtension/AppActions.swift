import AppIntents
import Foundation

let todayWidgetAppGroupId = "group.com.sabbirba.preconnect.TodayWidgetExtension"
let preConnectPendingShortcutActionKey = "flutter.pending_shortcut_action"

extension Notification.Name {
  static let preConnectShortcut = Notification.Name("preconnect.shortcut")
}

func todayWidgetDayKey(_ date: Date) -> Int {
  let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
  return (parts.year ?? 0) * 10000 + (parts.month ?? 0) * 100 + (parts.day ?? 0)
}

func startOfTodayWidgetDay(_ key: Int) -> Date? {
  Calendar.current.date(
    from: DateComponents(year: key / 10000, month: key / 100 % 100, day: key % 100))
}

struct TodayWidgetItem: Decodable {
  let badge: String
  let title: String
  let subtitle: String
  let trailing: String
  let trailingSub: String
  var startMinutes = -1
  var endMinutes = -1

  var hasTime: Bool { startMinutes >= 0 && startMinutes < endMinutes }

  enum CodingKeys: String, CodingKey {
    case badge, title, subtitle, trailing, trailingSub
    case startMinutes = "start"
    case endMinutes = "end"
  }
}

struct TodayWidgetDay: Decodable {
  let day: Int
  let title: String
  let date: String
  let items: [TodayWidgetItem]

  static func stored() -> [TodayWidgetDay] {
    guard
      let raw = UserDefaults(suiteName: todayWidgetAppGroupId)?.string(forKey: "today_days"),
      let data = raw.data(using: .utf8)
    else { return [] }
    return (try? JSONDecoder().decode([TodayWidgetDay].self, from: data)) ?? []
  }
}

enum AppPage: String, AppEnum {
  case wifi = "captive_wifi"
  case idCard = "quick.profile"
  case classes = "quick.classes"
  case exams = "quick.exams"
  case seatStatus = "quick.seatStatus"
  case chat = "chat"

  static let typeDisplayRepresentation: TypeDisplayRepresentation = "Page"
  static let caseDisplayRepresentations: [AppPage: DisplayRepresentation] = [
    .wifi: .init(title: "Wi-Fi", image: .init(systemName: "wifi")),
    .idCard: .init(title: "ID Card", image: .init(systemName: "person.text.rectangle")),
    .classes: .init(title: "Classes", image: .init(systemName: "clock")),
    .exams: .init(title: "Exams", image: .init(systemName: "doc.text")),
    .seatStatus: .init(title: "Seat Status", image: .init(systemName: "chair")),
    .chat: .init(title: "Chat", image: .init(systemName: "bubble.left")),
  ]
}

struct OpenPageIntent: AppIntent {
  static let title: LocalizedStringResource = "Open Page"
  static let openAppWhenRun = true

  @Parameter(title: "Page")
  var page: AppPage

  static var parameterSummary: some ParameterSummary {
    Summary("Open \(\.$page)")
  }

  init() {}

  init(_ page: AppPage) {
    self.page = page
  }

  @MainActor
  func perform() async throws -> some IntentResult {
    UserDefaults.standard.set(page.rawValue, forKey: preConnectPendingShortcutActionKey)
    NotificationCenter.default.post(name: .preConnectShortcut, object: nil)
    return .result()
  }
}

struct NextClassIntent: AppIntent {
  static let title: LocalizedStringResource = "Next Class"
  static let description = IntentDescription("Tells you your next class or exam.")

  func perform() async throws -> some IntentResult & ProvidesDialog {
    .result(dialog: IntentDialog(stringLiteral: Self.answer(at: Date(), in: TodayWidgetDay.stored())))
  }

  static func answer(at now: Date, in days: [TodayWidgetDay]) -> String {
    let slots = days.flatMap { day -> [(item: TodayWidgetItem, start: Date, end: Date)] in
      guard let midnight = startOfTodayWidgetDay(day.day) else { return [] }
      return day.items.filter(\.hasTime).compactMap { item in
        guard
          let start = Calendar.current.date(
            byAdding: .minute, value: item.startMinutes, to: midnight),
          let end = Calendar.current.date(byAdding: .minute, value: item.endMinutes, to: midnight)
        else { return nil }
        return (item, start, end)
      }
    }
    guard let next = slots.filter({ $0.end > now }).min(by: { $0.start < $1.start }) else {
      return "You have no classes in the next 7 days."
    }
    let room = next.item.trailing.isEmpty ? "" : " in \(next.item.trailing)"
    if next.start <= now {
      let end = next.end.formatted(date: .omitted, time: .shortened)
      return "\(next.item.title) is on now\(room) until \(end)."
    }
    let time = next.start.formatted(date: .omitted, time: .shortened)
    let day =
      Calendar.current.isDateInToday(next.start)
      ? "today"
      : Calendar.current.isDateInTomorrow(next.start)
        ? "tomorrow" : "on \(next.start.formatted(.dateTime.weekday(.wide)))"
    return "Next up is \(next.item.title) \(day) at \(time)\(room)."
  }
}
