import WidgetKit
import SwiftUI

@main
struct TodayWidgetBundle: WidgetBundle {
  var body: some Widget {
    TodayWidget()
    AlarmCountdownWidget()
  }
}
