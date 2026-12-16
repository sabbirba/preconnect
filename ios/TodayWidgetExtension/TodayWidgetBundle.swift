import WidgetKit
import SwiftUI
import AppIntents

@main
struct TodayWidgetBundle: WidgetBundle {
  var body: some Widget {
    TodayWidget()
    AlarmCountdownWidget()
    WifiControl()
    IdCardControl()
    ClassesControl()
  }
}

struct WifiControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "WifiControl") {
      ControlWidgetButton(action: OpenPageIntent(.wifi)) {
        Label("Campus Wi-Fi", systemImage: "wifi")
      }
    }
    .displayName("Campus Wi-Fi")
  }
}

struct IdCardControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "IdCardControl") {
      ControlWidgetButton(action: OpenPageIntent(.idCard)) {
        Label("ID Card", systemImage: "person.text.rectangle")
      }
    }
    .displayName("ID Card")
  }
}

struct ClassesControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "ClassesControl") {
      ControlWidgetButton(action: OpenPageIntent(.classes)) {
        Label("Classes", systemImage: "clock")
      }
    }
    .displayName("Classes")
  }
}
