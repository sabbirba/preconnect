import AlarmKit
import SwiftUI
import WidgetKit

struct AlarmInfo: AlarmMetadata {}

struct AlarmCountdownWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: AlarmAttributes<AlarmInfo>.self) { context in
      HStack(spacing: 12) {
        Image(systemName: "alarm.fill")
          .font(.title2)
          .foregroundStyle(context.attributes.tintColor)
        Text(context.attributes.presentation.alert.title)
          .font(.headline)
          .lineLimit(1)
        Spacer()
        AlarmCountdownText(state: context.state)
          .font(.title2.weight(.semibold))
      }
      .padding()
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Image(systemName: "alarm.fill")
            .font(.title2)
            .foregroundStyle(context.attributes.tintColor)
        }
        DynamicIslandExpandedRegion(.trailing) {
          AlarmCountdownText(state: context.state)
            .font(.title2.weight(.semibold))
        }
        DynamicIslandExpandedRegion(.bottom) {
          Text(context.attributes.presentation.alert.title)
            .font(.headline)
            .lineLimit(1)
        }
      } compactLeading: {
        Image(systemName: "alarm.fill")
          .foregroundStyle(context.attributes.tintColor)
      } compactTrailing: {
        AlarmCountdownText(state: context.state)
          .frame(maxWidth: 52)
      } minimal: {
        Image(systemName: "alarm.fill")
          .foregroundStyle(context.attributes.tintColor)
      }
    }
  }
}

private struct AlarmCountdownText: View {
  let state: AlarmPresentationState

  var body: some View {
    if case .countdown(let countdown) = state.mode {
      Text(timerInterval: countdown.startDate...countdown.fireDate, countsDown: true)
        .monospacedDigit()
        .multilineTextAlignment(.trailing)
    } else {
      Image(systemName: "bell.fill")
    }
  }
}
