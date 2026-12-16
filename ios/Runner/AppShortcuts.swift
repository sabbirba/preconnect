import AppIntents

struct PreConnectShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: NextClassIntent(),
      phrases: [
        "What's my next class in \(.applicationName)",
        "What is my next \(.applicationName) class",
        "Next class in \(.applicationName)",
      ],
      shortTitle: "Next Class",
      systemImageName: "clock")
    AppShortcut(
      intent: OpenPageIntent(),
      phrases: [
        "Open \(\.$page) in \(.applicationName)",
        "Show my \(\.$page) in \(.applicationName)",
      ],
      shortTitle: "Open Page",
      systemImageName: "square.grid.2x2")
  }
}
