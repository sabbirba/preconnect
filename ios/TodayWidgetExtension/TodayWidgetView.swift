import SwiftUI
import WidgetKit

struct TodayWidgetCard: View {
  let item: TodayWidgetItem
  var isHighlighted = false

  private static let highlight = Color(red: 0x1E / 255, green: 0x6B / 255, blue: 0xE3 / 255)

  var body: some View {
    HStack(alignment: .center, spacing: 12) {
      Text(item.badge)
        .font(.system(size: 16, weight: .bold))
        .foregroundStyle(isHighlighted ? Self.highlight : Color.primary)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(width: 26, alignment: .leading)

      VStack(alignment: .leading, spacing: 2) {
        Text(item.title)
          .font(.system(size: 14, weight: .bold))
          .foregroundStyle(Color.primary)
          .lineLimit(2)
        Text(item.subtitle)
          .font(.system(size: 11, weight: .medium))
          .foregroundStyle(Color.secondary)
          .lineLimit(2)
      }

      Spacer(minLength: 8)

      if !item.trailing.isEmpty {
        VStack(alignment: .trailing, spacing: 2) {
          Text(item.trailing)
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(Color.primary)
            .lineLimit(1)
          if !item.trailingSub.isEmpty {
            Text(item.trailingSub)
              .font(.system(size: 11, weight: .medium))
              .foregroundStyle(Color.secondary)
              .lineLimit(1)
          }
        }
      }
    }
    .padding(.vertical, 6)
    .contentShape(Rectangle())
  }
}

struct TodayWidgetEntryView: View {
  @Environment(\.widgetFamily) private var family
  var entry: TodayWidgetProvider.Entry

  private var visibleItems: [TodayWidgetItem] {
    let limit = family == .systemMedium ? 2 : 4
    return Array(entry.items.prefix(limit))
  }

  private var hiddenCount: Int { entry.items.count - visibleItems.count }

  private var emptyItem: TodayWidgetItem {
    TodayWidgetItem(
      badge: "--", title: "No Classes Today",
      subtitle: "Enjoy your day off.", trailing: "", trailingSub: "")
  }

  private let openAppURL = URL(string: "preconnect://today")!

  private var titleLink: some View {
    Link(destination: openAppURL) {
      Text(entry.title)
        .font(.system(size: 15, weight: .bold))
        .foregroundStyle(Color.primary)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }

  private var dayPager: some View {
    HStack(alignment: .center, spacing: 2) {
      dayArrow("chevron.left", delta: -1, enabled: entry.canGoBack, alignment: .leading)
      Text(entry.dateText)
        .font(.system(size: 15, weight: .bold))
        .foregroundStyle(Color.primary)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .fixedSize(horizontal: true, vertical: false)
      dayArrow("chevron.right", delta: 1, enabled: entry.canGoForward, alignment: .trailing)
    }
  }

  private func dayArrow(_ symbol: String, delta: Int, enabled: Bool, alignment: Alignment)
    -> some View
  {
    Button(intent: ShiftTodayWidgetDayIntent(delta: delta)) {
      Image(systemName: symbol)
        .font(.system(size: 12, weight: .bold))
        .foregroundStyle(enabled ? Color.primary : Color.secondary.opacity(0.4))
        .frame(width: 18, height: 24, alignment: alignment)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .center, spacing: 8) {
        titleLink
        dayPager
      }

      ForEach(Array(visibleItems.enumerated()), id: \.offset) { index, item in
        if index > 0 {
          Divider()
        }
        Link(destination: openAppURL) {
          TodayWidgetCard(item: item, isHighlighted: entry.isHighlighted(item))
        }
        .buttonStyle(.plain)
      }

      if visibleItems.isEmpty {
        Link(destination: openAppURL) {
          TodayWidgetCard(item: emptyItem)
        }
        .buttonStyle(.plain)
      }

      if hiddenCount > 0 && family != .systemMedium {
        Link(destination: openAppURL) {
          Text("+\(hiddenCount) more")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Color.secondary)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
      }

      Spacer(minLength: 0)
    }
    .padding(14)
    .unredacted()
    .containerBackground(Color(uiColor: .systemGroupedBackground), for: .widget)
  }
}

struct TodayWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: todayWidgetKind, provider: TodayWidgetProvider()) { entry in
      TodayWidgetEntryView(entry: entry)
    }
    .configurationDisplayName("Today's Schedule")
    .description("Shows your classes, exams, and status for today and the next 7 days.")
    .supportedFamilies([.systemMedium, .systemLarge, .systemExtraLarge])
    .contentMarginsDisabled()
  }
}
