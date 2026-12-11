import AppIntents
import WidgetKit

let todayWidgetAppGroupId = "group.com.sabbirba.preconnect.TodayWidgetExtension"
let todayWidgetKind = "TodayWidget"
let todayWidgetSelectedDayKey = "today_selected_day"
let todayWidgetSelectedAtKey = "today_selected_at"
let todayWidgetSelectionLifetime: TimeInterval = 600
let todayWidgetMinDayOffset = -1
let todayWidgetMaxDayOffset = 7

func todayWidgetDayKey(_ date: Date) -> Int {
  let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
  return (parts.year ?? 0) * 10000 + (parts.month ?? 0) * 100 + (parts.day ?? 0)
}

func todayWidgetSelectionExpiry() -> Date? {
  let selectedAt = UserDefaults(suiteName: todayWidgetAppGroupId)?.double(
    forKey: todayWidgetSelectedAtKey) ?? 0
  guard selectedAt > 0 else { return nil }
  return Date(timeIntervalSince1970: selectedAt + todayWidgetSelectionLifetime)
}

func todayWidgetSelectedOffset(from date: Date) -> Int {
  guard let expiry = todayWidgetSelectionExpiry(), date < expiry else { return 0 }
  let today = Calendar.current.startOfDay(for: date)
  let stored = UserDefaults(suiteName: todayWidgetAppGroupId)?.integer(
    forKey: todayWidgetSelectedDayKey) ?? 0
  return (todayWidgetMinDayOffset...todayWidgetMaxDayOffset).first { offset in
    guard let day = Calendar.current.date(byAdding: .day, value: offset, to: today) else {
      return false
    }
    return todayWidgetDayKey(day) == stored
  } ?? 0
}

struct ShiftTodayWidgetDayIntent: AppIntent {
  static let title: LocalizedStringResource = "Change Day"
  static let isDiscoverable = false

  @Parameter(title: "Days")
  var delta: Int

  init() {}

  init(delta: Int) {
    self.delta = delta
  }

  func perform() async throws -> some IntentResult {
    let now = Date()
    let offset = min(
      max(todayWidgetSelectedOffset(from: now) + delta, todayWidgetMinDayOffset),
      todayWidgetMaxDayOffset)
    let today = Calendar.current.startOfDay(for: now)
    if let day = Calendar.current.date(byAdding: .day, value: offset, to: today) {
      let defaults = UserDefaults(suiteName: todayWidgetAppGroupId)
      defaults?.set(offset == 0 ? 0 : todayWidgetDayKey(day), forKey: todayWidgetSelectedDayKey)
      defaults?.set(offset == 0 ? 0 : now.timeIntervalSince1970, forKey: todayWidgetSelectedAtKey)
    }
    return .result()
  }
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
}

struct TodayWidgetEntry: TimelineEntry {
  let date: Date
  let title: String
  let dateText: String
  let items: [TodayWidgetItem]
  var offset = 0

  var canGoBack: Bool { offset > todayWidgetMinDayOffset }
  var canGoForward: Bool { offset < todayWidgetMaxDayOffset }

  func isHighlighted(_ item: TodayWidgetItem) -> Bool {
    guard offset == 0, item.hasTime else { return false }
    let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
    let nowMinutes = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    let isRunning = { (slot: TodayWidgetItem) in
      slot.hasTime && (slot.startMinutes..<slot.endMinutes).contains(nowMinutes)
    }
    if items.contains(where: isRunning) { return isRunning(item) }
    let nextStart = items.filter { $0.hasTime && $0.startMinutes > nowMinutes }
      .map(\.startMinutes).min()
    return item.startMinutes == nextStart
  }
}

struct TodayWidgetProvider: TimelineProvider {
  func placeholder(in context: Context) -> TodayWidgetEntry {
    TodayWidgetEntry(
      date: Date(),
      title: "Today is Monday",
      dateText: "17 August",
      items: [
        TodayWidgetItem(
          badge: "05", title: "CSE230",
          subtitle: "11:00 AM - 12:20 PM", trailing: "08H-22C", trailingSub: "TSM"),
        TodayWidgetItem(
          badge: "03", title: "CSE111",
          subtitle: "12:30 PM - 1:50 PM", trailing: "10A-05C", trailingSub: "TAW"),
      ]
    )
  }

  func getSnapshot(in context: Context, completion: @escaping (TodayWidgetEntry) -> Void) {
    completion(entry(at: Date(), in: readDays(), today: context.isPreview))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<TodayWidgetEntry>) -> Void)
  {
    let now = Date()
    let calendar = Calendar.current
    let days = readDays()
    let redrawTimes = days.flatMap { day -> [Date] in
      guard let start = startOfDay(day.day) else { return [] }
      return ([0] + day.items.flatMap { [$0.startMinutes, $0.endMinutes] })
        .filter { $0 >= 0 }
        .compactMap { calendar.date(byAdding: .minute, value: $0, to: start) }
    }
    .filter { $0 > now }
    let expiry = todayWidgetSelectionExpiry().map { [$0] } ?? []
    let entries = ([now] + Set(redrawTimes + expiry.filter { $0 > now }).sorted()).map {
      entry(at: $0, in: days)
    }
    let nextReload = calendar.date(byAdding: .minute, value: 15, to: now) ?? now
    completion(Timeline(entries: entries, policy: .after(nextReload)))
  }

  private static func heading(offset: Int, weekday: String) -> String {
    switch offset {
    case -1: return "Yesterday was \(weekday)"
    case 0: return "Today is \(weekday)"
    case 1: return "Tomorrow is \(weekday)"
    default: return weekday
    }
  }

  private func entry(at date: Date, in days: [TodayWidgetDay], today: Bool = false)
    -> TodayWidgetEntry
  {
    let offset = today ? 0 : todayWidgetSelectedOffset(from: date)
    let shown =
      Calendar.current.date(
        byAdding: .day, value: offset, to: Calendar.current.startOfDay(for: date)) ?? date
    let day = days.first { $0.day == todayWidgetDayKey(shown) }
    let weekday = Self.weekdayFormatter.string(from: shown)
    return TodayWidgetEntry(
      date: date,
      title: Self.heading(offset: offset, weekday: weekday),
      dateText: day?.date ?? "",
      items: day?.items ?? [],
      offset: offset)
  }

  private static let weekdayFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "EEEE"
    return formatter
  }()

  private func startOfDay(_ key: Int) -> Date? {
    Calendar.current.date(
      from: DateComponents(year: key / 10000, month: key / 100 % 100, day: key % 100))
  }

  private func readDays() -> [TodayWidgetDay] {
    guard
      let raw = UserDefaults(suiteName: todayWidgetAppGroupId)?.string(forKey: "today_days"),
      let data = raw.data(using: .utf8)
    else { return [] }
    return (try? JSONDecoder().decode([TodayWidgetDay].self, from: data)) ?? []
  }
}
