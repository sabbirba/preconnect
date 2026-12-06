import BackgroundTasks
import EventKit
import Flutter
import StoreKit
import UIKit
import UserNotifications
import home_widget

let preConnectPendingShortcutActionKey = "flutter.pending_shortcut_action"
let todayWidgetRefreshTaskId = "com.sabbirba.preconnect.todayWidgetRefresh"

@main
@objc
class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate,
  UIDocumentInteractionControllerDelegate
{
  private var documentController: UIDocumentInteractionController?
  private var advisingBackgroundTask: UIBackgroundTaskIdentifier = .invalid
  private var todayWidgetRefreshEngine: FlutterEngine?

  private func cacheShortcutAction(_ type: String) {
    UserDefaults.standard.set(type, forKey: preConnectPendingShortcutActionKey)
  }

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    purgeLargeUserDefaultsEntries()
    UNUserNotificationCenter.current().delegate = self
    registerTodayWidgetRefresh()
    CampusHotspotHelper.register()
    if #available(iOS 17, *) {
      HomeWidgetBackgroundWorker.setPluginRegistrantCallback { registry in
        GeneratedPluginRegistrant.register(with: registry)
      }
    }
    if let shortcutItem = launchOptions?[.shortcutItem] as? UIApplicationShortcutItem {
      cacheShortcutAction(shortcutItem.type)
    }
    if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
      let controller = scene.windows.first?.rootViewController as? FlutterViewController
    {
      registerQuietModeChannel(binaryMessenger: controller.binaryMessenger)
      registerNativePrintChannel(binaryMessenger: controller.binaryMessenger)
      registerBackgroundPermissionChannel(binaryMessenger: controller.binaryMessenger)
      registerStoreChannel(binaryMessenger: controller.binaryMessenger)
      registerFileChannel(binaryMessenger: controller.binaryMessenger)
      registerCalendarChannel(binaryMessenger: controller.binaryMessenger)
      registerAdvisingBackgroundChannel(binaryMessenger: controller.binaryMessenger)
      IosNetworkAssist.register(binaryMessenger: controller.binaryMessenger)
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func applicationWillEnterForeground(_ application: UIApplication) {
    super.applicationWillEnterForeground(application)
    _ = QuietModeScheduleriOS.shared.syncFromStoredPlan()
  }

  override func application(
    _ application: UIApplication,
    performActionFor shortcutItem: UIApplicationShortcutItem,
    completionHandler: @escaping (Bool) -> Void
  ) {
    cacheShortcutAction(shortcutItem.type)
    completionHandler(true)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PreConnectQuietMode") {
      registerQuietModeChannel(binaryMessenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PreConnectNativePrint") {
      registerNativePrintChannel(binaryMessenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "PreConnectBackgroundPermission")
    {
      registerBackgroundPermissionChannel(binaryMessenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "PreConnectIosNetworkAssist")
    {
      IosNetworkAssist.register(binaryMessenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PreConnectStore") {
      registerStoreChannel(binaryMessenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PreConnectFile") {
      registerFileChannel(binaryMessenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PreConnectCalendar") {
      registerCalendarChannel(binaryMessenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "PreConnectAdvisingBackground")
    {
      registerAdvisingBackgroundChannel(binaryMessenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PreConnectPush") {
      PushBridge.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PreConnectAttest") {
      AttestBridge.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PreConnectItemScan") {
      ItemScanBridge.register(with: registrar)
    }

    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }

  private func registerTodayWidgetRefresh() {
    BGTaskScheduler.shared.register(forTaskWithIdentifier: todayWidgetRefreshTaskId, using: nil) {
      [weak self] task in
      DispatchQueue.main.async {
        guard let self, let task = task as? BGAppRefreshTask else {
          task.setTaskCompleted(success: false)
          return
        }
        self.refreshTodayWidget(task: task)
      }
    }
    scheduleTodayWidgetRefresh()
  }

  private func scheduleTodayWidgetRefresh() {
    let request = BGAppRefreshTaskRequest(identifier: todayWidgetRefreshTaskId)
    request.earliestBeginDate = Date(timeIntervalSinceNow: 6 * 60 * 60)
    do {
      try BGTaskScheduler.shared.submit(request)
    } catch {
      NSLog("Today widget refresh was not scheduled: \(error)")
    }
  }

  private func refreshTodayWidget(task: BGAppRefreshTask) {
    scheduleTodayWidgetRefresh()
    guard todayWidgetRefreshEngine == nil else {
      task.setTaskCompleted(success: false)
      return
    }
    let engine = FlutterEngine(
      name: "today_widget_refresh", project: nil, allowHeadlessExecution: true)
    todayWidgetRefreshEngine = engine
    let channel = FlutterMethodChannel(
      name: "preconnect/today_widget", binaryMessenger: engine.binaryMessenger)
    let finish = { [weak self] (success: Bool) in
      DispatchQueue.main.async {
        guard let self, self.todayWidgetRefreshEngine === engine else { return }
        channel.setMethodCallHandler(nil)
        engine.destroyContext()
        self.todayWidgetRefreshEngine = nil
        task.setTaskCompleted(success: success)
      }
    }
    task.expirationHandler = { finish(false) }
    channel.setMethodCallHandler { _, result in
      result(nil)
      finish(true)
    }
    engine.run(withEntrypoint: "todayWidgetRefresh")
    GeneratedPluginRegistrant.register(with: engine)
  }

  private func registerFileChannel(binaryMessenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "preconnect/file",
      binaryMessenger: binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "open" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let self,
        let arguments = call.arguments as? [String: Any],
        let path = arguments["path"] as? String,
        FileManager.default.fileExists(atPath: path)
      else {
        result(false)
        return
      }
      let controller = UIDocumentInteractionController(
        url: URL(fileURLWithPath: path)
      )
      controller.delegate = self
      self.documentController = controller
      result(controller.presentPreview(animated: true))
    }
  }

  func documentInteractionControllerViewControllerForPreview(
    _ controller: UIDocumentInteractionController
  ) -> UIViewController {
    return UIApplication.preConnectTopViewController() ?? window?.rootViewController ?? UIViewController()
  }

  private func registerCalendarChannel(binaryMessenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "preconnect/calendar",
      binaryMessenger: binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "add" else {
        result(FlutterMethodNotImplemented)
        return
      }
      self?.saveReminder(call: call, result: result)
    }
  }

  private func saveReminder(
    call: FlutterMethodCall,
    result: @escaping FlutterResult
  ) {
    guard let arguments = call.arguments as? [String: Any],
      let title = arguments["title"] as? String,
      let start = arguments["start"] as? NSNumber
    else {
      result(false)
      return
    }

    let saveReminderBlock = {
      let store = EKEventStore()
      var targetCalendar = store.defaultCalendarForNewReminders()
        ?? store.calendars(for: .reminder).first(where: { $0.allowsContentModifications })

      if targetCalendar == nil {
        let sources = store.sources
        var selectedSource: EKSource? = nil
        for src in sources {
          if src.sourceType == .local {
            selectedSource = src
            break
          }
        }
        if selectedSource == nil {
          for src in sources {
            if src.sourceType == .calDAV {
              selectedSource = src
              break
            }
          }
        }
        if selectedSource == nil {
          selectedSource = sources.first
        }

        if let source = selectedSource {
          let newCalendar = EKCalendar(for: .reminder, eventStore: store)
          newCalendar.title = "PreConnect"
          newCalendar.source = source
          try? store.saveCalendar(newCalendar, commit: true)
          targetCalendar = newCalendar
        }
      }

      guard let calendar = targetCalendar else {
        result(false)
        return
      }

      let reminder = EKReminder(eventStore: store)
      reminder.title = title
      if let notes = arguments["description"] as? String, !notes.isEmpty {
        reminder.notes = notes
      }
      if let location = arguments["location"] as? String, !location.isEmpty {
        reminder.location = location
      }
      reminder.calendar = calendar
      let alarmDate = Date(timeIntervalSince1970: start.doubleValue / 1000)
      reminder.dueDateComponents = Calendar.current.dateComponents(
        [.year, .month, .day, .hour, .minute],
        from: alarmDate
      )
      reminder.addAlarm(EKAlarm(absoluteDate: alarmDate))

      if let frequencyValue = arguments["frequency"] as? NSNumber,
        let frequency = EKRecurrenceFrequency(rawValue: frequencyValue.intValue)
      {
        let interval = (arguments["interval"] as? NSNumber)?.intValue ?? 1
        reminder.recurrenceRules = [
          EKRecurrenceRule(
            recurrenceWith: frequency,
            interval: interval,
            end: nil
          )
        ]
      }

      do {
        try store.save(reminder, commit: true)
        let calendarId = calendar.calendarIdentifier
        let reminderId = reminder.calendarItemIdentifier
        DispatchQueue.main.async {
          let urlsToTry = [
            "x-apple-reminderkit://REMCDReminder/\(reminderId)",
            "x-apple-reminderkit://REMCDList/\(calendarId)",
            "x-apple-reminderkit://"
          ]
          for urlStr in urlsToTry {
            if let url = URL(string: urlStr) {
              if UIApplication.shared.canOpenURL(url) {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
                break
              } else if urlStr == "x-apple-reminderkit://" {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
              }
            }
          }
        }
        result(true)
      } catch {
        result(false)
      }
    }

    let initialStore = EKEventStore()
    if #available(iOS 17.0, *) {
      let status = EKEventStore.authorizationStatus(for: .reminder)
      if status == .fullAccess || status == .authorized {
        saveReminderBlock()
      } else {
        initialStore.requestFullAccessToReminders { granted, _ in
          DispatchQueue.main.async {
            if granted {
              saveReminderBlock()
            } else {
              result(false)
            }
          }
        }
      }
    } else {
      switch EKEventStore.authorizationStatus(for: .reminder) {
      case .authorized:
        saveReminderBlock()
      case .notDetermined:
        initialStore.requestAccess(to: .reminder) { granted, _ in
          DispatchQueue.main.async {
            if granted {
              saveReminderBlock()
            } else {
              result(false)
            }
          }
        }
      default:
        result(false)
      }
    }
  }

  private func registerStoreChannel(binaryMessenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "preconnect/store",
      binaryMessenger: binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "openProductPage" {
        guard let self else { return result(false) }
        return self.openProductPage(call.arguments, result: result)
      }
      guard
        let scene = UIApplication.shared.connectedScenes
          .compactMap({ $0 as? UIWindowScene })
          .first(where: { $0.activationState == .foregroundActive })
      else {
        result(
          FlutterError(
            code: "REVIEW_UNAVAILABLE",
            message: "No active window scene",
            details: nil
          )
        )
        return
      }
      switch call.method {
      case "isReviewAvailable":
        result(true)
      case "requestReview":
        if #available(iOS 18.0, *) {
          Task { @MainActor in
            AppStore.requestReview(in: scene)
            result(true)
          }
        } else {
          SKStoreReviewController.requestReview(in: scene)
          result(true)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func openProductPage(_ arguments: Any?, result: @escaping FlutterResult) {
    guard let id = (arguments as? [String: Any])?["id"] as? String, let number = Int(id) else {
      return result(false)
    }
    let store = SKStoreProductViewController()
    store.delegate = self
    store.loadProduct(withParameters: [
      SKStoreProductParameterITunesItemIdentifier: NSNumber(value: number)
    ]) { loaded, _ in
      DispatchQueue.main.async {
        guard loaded, let top = UIApplication.preConnectTopViewController() else {
          return result(false)
        }
        top.present(store, animated: true)
        result(true)
      }
    }
  }

  private func registerQuietModeChannel(binaryMessenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "preconnect/quiet_mode",
      binaryMessenger: binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(
          FlutterError(
            code: "QUIET_MODE_CONTEXT",
            message: "App context unavailable",
            details: nil
          )
        )
        return
      }
      switch call.method {
      case "setQuietMode":
        self.setQuietMode(call: call, result: result)
      case "openQuietModeSettings":
        self.openQuietModeSettings(result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func setQuietMode(call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    let enabled = args["enabled"] as? Bool ?? false
    let rawWindows = args["windows"] as? [[String: Any]] ?? []

    QuietModeScheduleriOS.shared.handleSetQuietMode(
      enabled: enabled,
      windows: rawWindows
    ) { response in
      result(response)
    }
  }

  private func openQuietModeSettings(result: @escaping FlutterResult) {
    DispatchQueue.main.async {
      var candidateURLs: [URL] = []

      if #available(iOS 15.0, *) {
        if let focusURL = URL(string: "App-Prefs:DO_NOT_DISTURB") {
          candidateURLs.append(focusURL)
        }
      }
      if #available(iOS 16.0, *) {
        if let notifURL = URL(string: UIApplication.openNotificationSettingsURLString) {
          candidateURLs.append(notifURL)
        }
      }
      if let appSettingsURL = URL(string: UIApplication.openSettingsURLString) {
        candidateURLs.append(appSettingsURL)
      }

      guard let targetURL = candidateURLs.first(where: { UIApplication.shared.canOpenURL($0) })
      else {
        result(
          FlutterError(
            code: "QUIET_MODE_UNAVAILABLE",
            message: "Unable to open settings",
            details: nil
          ))
        return
      }

      UIApplication.shared.open(targetURL, options: [:]) { success in
        result([
          "status": "opened_settings",
          "applied": false,
          "enabled": true,
          "message": success
            ? "Opened Focus/Notification settings. Enable scheduled Focus or allow PreConnect notifications."
            : "Could not open settings.",
        ])
      }
    }
  }

  private func registerNativePrintChannel(binaryMessenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "preconnect/native_print",
      binaryMessenger: binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(
          FlutterError(
            code: "NATIVE_PRINT_CONTEXT",
            message: "App context unavailable",
            details: nil
          )
        )
        return
      }
      switch call.method {
      case "printPdf":
        self.printPdf(call: call, result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func printPdf(call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    let rawPath =
      (args["filePath"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let rawJobName =
      (args["jobName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let jobName = rawJobName.isEmpty ? "PreConnect PDF" : rawJobName
    guard !rawPath.isEmpty else {
      result(
        FlutterError(
          code: "INVALID_PATH",
          message: "Missing file path",
          details: nil
        )
      )
      return
    }

    let fileURL = URL(fileURLWithPath: rawPath)
    guard FileManager.default.fileExists(atPath: fileURL.path) else {
      result(
        FlutterError(
          code: "FILE_NOT_FOUND",
          message: "Selected PDF file was not found",
          details: nil
        )
      )
      return
    }
    guard UIPrintInteractionController.isPrintingAvailable else {
      result(
        FlutterError(
          code: "PRINT_UNAVAILABLE",
          message: "Print service unavailable",
          details: nil
        )
      )
      return
    }

    DispatchQueue.main.async {
      let controller = UIPrintInteractionController.shared
      let printInfo = UIPrintInfo.printInfo()
      printInfo.jobName = jobName
      printInfo.outputType = .general
      controller.printInfo = printInfo
      controller.printingItem = fileURL
      controller.showsNumberOfCopies = true

      controller.present(animated: true) { _, completed, error in
        if let error {
          result(
            FlutterError(
              code: "PRINT_ERROR",
              message: error.localizedDescription,
              details: nil
            )
          )
          return
        }
        result(completed)
      }
    }
  }

  private func registerBackgroundPermissionChannel(binaryMessenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "preconnect/background_permission",
      binaryMessenger: binaryMessenger
    )
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "getBackgroundRefreshStatus":
        let status = UIApplication.shared.backgroundRefreshStatus
        switch status {
        case .available:
          result("allowed")
        case .denied:
          result("denied")
        case .restricted:
          result("restricted")
        @unknown default:
          result("unknown")
        }
      case "openBackgroundSettings":
        DispatchQueue.main.async {
          if let url = URL(string: UIApplication.openSettingsURLString) {
            if UIApplication.shared.canOpenURL(url) {
              UIApplication.shared.open(url, options: [:]) { success in
                result(success)
              }
              return
            }
          }
          result(false)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func registerAdvisingBackgroundChannel(binaryMessenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "preconnect/advising_background",
      binaryMessenger: binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(FlutterError(code: "UNAVAILABLE", message: "AppDelegate unavailable", details: nil))
        return
      }
      switch call.method {
      case "start":
        DispatchQueue.main.async {
          UIApplication.shared.isIdleTimerDisabled = true
          if self.advisingBackgroundTask == .invalid {
            self.advisingBackgroundTask = UIApplication.shared.beginBackgroundTask(
              withName: "PreConnectAdvisingTask"
            ) {
              UIApplication.shared.endBackgroundTask(self.advisingBackgroundTask)
              self.advisingBackgroundTask = .invalid
            }
          }
          result(true)
        }
      case "update":
        result(true)
      case "stop":
        DispatchQueue.main.async {
          UIApplication.shared.isIdleTimerDisabled = false
          if self.advisingBackgroundTask != .invalid {
            UIApplication.shared.endBackgroundTask(self.advisingBackgroundTask)
            self.advisingBackgroundTask = .invalid
          }
          result(true)
        }
      case "setKeepAwake":
        let enable = (call.arguments as? [String: Any])?["enable"] as? Bool ?? false
        DispatchQueue.main.async {
          UIApplication.shared.isIdleTimerDisabled = enable
          result(true)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}

extension AppDelegate: SKStoreProductViewControllerDelegate {
  func productViewControllerDidFinish(_ viewController: SKStoreProductViewController) {
    viewController.dismiss(animated: true)
  }
}

private func resolvedEnvValue(forKey key: String) -> String? {
  let plistValue = (Bundle.main.object(forInfoDictionaryKey: key) as? String)?
    .trimmingCharacters(in: .whitespacesAndNewlines)
  if let plistValue,
    !plistValue.isEmpty,
    !(plistValue.hasPrefix("$(") && plistValue.hasSuffix(")"))
  {
    return plistValue
  }

  let envValue = ProcessInfo.processInfo.environment[key]?
    .trimmingCharacters(in: .whitespacesAndNewlines)
  if let envValue,
    !envValue.isEmpty,
    !(envValue.hasPrefix("$(") && envValue.hasSuffix(")"))
  {
    return envValue
  }
  return nil
}

extension UIApplication {
  fileprivate static func preConnectTopViewController(
    base: UIViewController? = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
      .first(where: \.isKeyWindow)?
      .rootViewController
  ) -> UIViewController? {
    if let navigation = base as? UINavigationController {
      return preConnectTopViewController(base: navigation.visibleViewController)
    }
    if let tab = base as? UITabBarController, let selected = tab.selectedViewController {
      return preConnectTopViewController(base: selected)
    }
    if let presented = base?.presentedViewController {
      return preConnectTopViewController(base: presented)
    }
    return base
  }
}

private func purgeLargeUserDefaultsEntries() {
  let defaults = UserDefaults.standard
  let maxBytes = 256 * 1024
  let whitelist: Set<String> = [
    "preconnect.quiet_mode_plan_v1",
    preConnectPendingShortcutActionKey,
  ]
  var removed = false
  for key in defaults.dictionaryRepresentation().keys {
    if whitelist.contains(key) { continue }
    if let str = defaults.string(forKey: key) {
      if str.utf8.count > maxBytes {
        defaults.removeObject(forKey: key)
        removed = true
      }
    } else if let data = defaults.data(forKey: key) {
      if data.count > maxBytes {
        defaults.removeObject(forKey: key)
        removed = true
      }
    }
  }
  if removed {
    defaults.synchronize()
  }
}
