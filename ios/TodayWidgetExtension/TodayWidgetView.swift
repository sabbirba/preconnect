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
        .foregroundStyle(Color.primary)
        .frame(width: 36)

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
    .padding(12)
    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    .overlay {
      RoundedRectangle(cornerRadius: 16)
        .stroke(
          isHighlighted ? Self.highlight.opacity(0.9) : Color.primary.opacity(0.08),
          lineWidth: isHighlighted ? 1.6 : 1)
    }
  }
}

struct TodayWidgetEntryView: View {
  @Environment(\.widgetFamily) private var family
  var entry: TodayWidgetProvider.Entry

  private var visibleItems: [TodayWidgetItem] {
    let limit = family == .systemMedium || family == .systemSmall ? 1 : 4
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
      dayArrow("chevron.left", delta: -1, enabled: entry.canGoBack)
      Text(entry.dateText)
        .font(.system(size: 15, weight: .bold))
        .foregroundStyle(Color.primary)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .fixedSize(horizontal: true, vertical: false)
      dayArrow("chevron.right", delta: 1, enabled: entry.canGoForward)
    }
  }

  private func dayArrow(_ symbol: String, delta: Int, enabled: Bool) -> some View {
    Button(intent: ShiftTodayWidgetDayIntent(delta: delta)) {
      Image(systemName: symbol)
        .font(.system(size: 12, weight: .bold))
        .foregroundStyle(enabled ? Color.primary : Color.secondary.opacity(0.4))
        .frame(width: 20, height: 24)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }

  @ViewBuilder
  var body: some View {
    switch family {
    case .accessoryInline:
      if let first = entry.items.first {
        Text("\(first.title) • \(first.trailing.isEmpty ? first.subtitle : first.trailing)")
      } else {
        Text("No Classes Today")
      }
    case .accessoryRectangular:
      if let first = entry.items.first {
        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 4) {
            Text(first.title)
              .font(.headline)
            if !first.badge.isEmpty {
              Text("Sec \(first.badge)")
                .font(.caption2)
            }
            Spacer()
            if !first.trailing.isEmpty {
              Text(first.trailing)
                .font(.caption2)
            }
          }
          Text(first.subtitle)
            .font(.caption)
            .lineLimit(1)
          if !first.trailingSub.isEmpty {
            Text(first.trailingSub)
              .font(.caption2)
              .foregroundStyle(.secondary)
          }
        }
        .containerBackground(for: .widget) {
          Color.clear
        }
      } else {
        VStack(alignment: .leading, spacing: 2) {
          Text("No Classes Today")
            .font(.headline)
          Text("Enjoy your day off.")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .containerBackground(for: .widget) {
          Color.clear
        }
      }
    default:
      VStack(alignment: .leading, spacing: 6) {
        if family == .systemSmall {
          VStack(alignment: .leading, spacing: 2) {
            titleLink
            dayPager
          }
          .padding(.horizontal, 4)
        } else {
          HStack(alignment: .center, spacing: 8) {
            titleLink
            dayPager
          }
          .padding(.horizontal, 4)
        }

        ForEach(Array(visibleItems.enumerated()), id: \.offset) { _, item in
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

        if hiddenCount > 0 {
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
}

struct TodayWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: todayWidgetKind, provider: TodayWidgetProvider()) { entry in
      TodayWidgetEntryView(entry: entry)
    }
    .configurationDisplayName("Today's Schedule")
    .description("Shows your classes, exams, and status for today and the next 7 days.")
    .supportedFamilies([
      .systemSmall, .systemMedium, .systemLarge, .systemExtraLarge,
      .accessoryRectangular, .accessoryInline,
    ])
    .contentMarginsDisabled()
  }
}
