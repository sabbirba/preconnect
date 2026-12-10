import CoreText
import Flutter
import UIKit

final class GlassShell: NSObject, UINavigationBarDelegate {
  static let shared = GlassShell()

  private var channel: FlutterMethodChannel?
  private weak var host: UIViewController?
  private let navBar = UINavigationBar()
  private let backItem = UINavigationItem(title: "")
  private let topItem = UINavigationItem(title: "")
  private var hasBack = false
  private var fonts: [String: UIFont] = [:]
  private var glyphs: [String: UIImage] = [:]
  private var lastMetrics: [String: Double] = [:]

  static var isAvailable: Bool {
    if #available(iOS 26, *) { return true }
    return false
  }

  static func register(registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "preconnect/shell", binaryMessenger: registrar.messenger())
    shared.channel = channel
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "available":
        result(isAvailable)
      case "update":
        if isAvailable {
          shared.update(call.arguments as? [String: Any], registrar: registrar)
        }
        result(nil)
      case "dim":
        if isAvailable {
          shared.dim(call.arguments as? [String: Any])
        }
        result(nil)
      case "alert", "select", "time":
        guard isAvailable, let presenter = shared.presenter(registrar: registrar) else {
          result(nil)
          return
        }
        let args = call.arguments as? [String: Any] ?? [:]
        switch call.method {
        case "alert": shared.alert(args, from: presenter, result: result)
        case "select": shared.select(args, from: presenter, result: result)
        default: shared.time(args, from: presenter, result: result)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func install(registrar: FlutterPluginRegistrar) -> UIView? {
    if let view = host?.view { return view }
    guard
      let controller = registrar.viewController
        ?? UIApplication.shared.connectedScenes
        .compactMap({ $0 as? UIWindowScene })
        .flatMap(\.windows)
        .first(where: \.isKeyWindow)?.rootViewController,
      let view = controller.view
    else { return nil }
    host = controller
    navBar.delegate = self
    navBar.isHidden = true
    navBar.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(navBar)
    NSLayoutConstraint.activate([
      navBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
      navBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      navBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
    ])
    return view
  }

  private func dim(_ args: [String: Any]?) {
    let argb = (args?["color"] as? NSNumber)?.uint32Value ?? 0
    let alpha = CGFloat((argb >> 24) & 0xFF) / 255
    navBar.isUserInteractionEnabled = alpha == 0
    navBar.tintAdjustmentMode = alpha == 0 ? .automatic : .dimmed
    UIView.animate(withDuration: 0.25) {
      self.navBar.alpha = 1 - alpha
    }
  }


  private func update(_ spec: [String: Any]?, registrar: FlutterPluginRegistrar) {
    guard let view = install(registrar: registrar) else { return }
    let spec = spec ?? [:]
    if let dark = spec["dark"] as? Bool {
      view.window?.overrideUserInterfaceStyle = dark ? .dark : .light
    }
    applyHeader(spec["header"] as? [String: Any])
    view.layoutIfNeeded()
    reportMetrics(in: view)
  }

  private func applyHeader(_ header: [String: Any]?) {
    guard let header else {
      navBar.isHidden = true
      return
    }
    topItem.title = header["title"] as? String ?? ""
    if #available(iOS 26, *) {
      applySubtitle(
        header["subtitle"] as? String ?? "",
        color: (header["subtitleColor"] as? NSNumber)?.uint32Value
      )
    }
    topItem.backButtonDisplayMode = .minimal
    backItem.backButtonDisplayMode = .minimal
    let actions = header["actions"] as? [[String: Any]] ?? []
    topItem.rightBarButtonItems = barItems(actions)
    let back = header["back"] as? Bool ?? false
    if back != hasBack || navBar.items?.isEmpty ?? true {
      hasBack = back
      navBar.setItems(back ? [backItem, topItem] : [topItem], animated: false)
    }
    navBar.isHidden = false
  }

  @available(iOS 26, *)
  private func applySubtitle(_ subtitle: String, color argb: UInt32?) {
    guard let argb, !subtitle.isEmpty else {
      topItem.attributedSubtitle = nil
      topItem.subtitle = subtitle.isEmpty ? nil : subtitle
      return
    }
    var text = AttributedString(subtitle)
    text.uiKit.foregroundColor = UIColor(
      red: CGFloat((argb >> 16) & 0xFF) / 255,
      green: CGFloat((argb >> 8) & 0xFF) / 255,
      blue: CGFloat(argb & 0xFF) / 255,
      alpha: CGFloat((argb >> 24) & 0xFF) / 255
    )
    topItem.subtitle = nil
    topItem.attributedSubtitle = text
  }

  private func cost(_ action: [String: Any]) -> Int {
    let hasIcon = action["icon"] is [String: Any] || action["symbol"] is String
    return hasIcon ? 1 : 2
  }

  private func barItems(_ actions: [[String: Any]]) -> [UIBarButtonItem] {
    let total = actions.reduce(0) { $0 + cost($1) }
    guard total > 2 else {
      return actions.reversed().map(barItem)
    }
    let pinned = actions.first.flatMap { cost($0) == 1 ? $0 : nil }
    let rest = (pinned == nil ? actions : Array(actions.dropFirst()))
      .filter { $0["enabled"] as? Bool ?? true }
    guard !rest.isEmpty else { return pinned.map { [barItem($0)] } ?? [] }
    let more = UIBarButtonItem(
      image: UIImage(systemName: "ellipsis"),
      menu: UIMenu(children: rest.map(menuElement))
    )
    more.accessibilityLabel = "More"
    return pinned.map { [more, barItem($0)] } ?? [more]
  }

  private func menuElement(_ action: [String: Any]) -> UIMenuElement {
    let id = action["id"] as? String ?? ""
    let label = action["label"] as? String ?? ""
    let title = label.isEmpty ? action["text"] as? String ?? "" : label
    let image = icon(action["icon"] as? [String: Any], symbol: action["symbol"] as? String)
    if let options = action["menu"] as? [[String: Any]] {
      let children = options.map { option -> UIAction in
        let optionId = option["id"] as? String ?? ""
        let child = UIAction(
          title: option["label"] as? String ?? "",
          state: option["checked"] as? Bool ?? false ? .on : .off
        ) { [weak self] _ in
          self?.channel?.invokeMethod("action", arguments: ["id": id, "option": optionId])
        }
        child.subtitle = option["subtitle"] as? String
        return child
      }
      return UIMenu(title: title, image: image, children: children)
    }
    let enabled =
      (action["enabled"] as? Bool ?? true) && !(action["loading"] as? Bool ?? false)
    return UIAction(
      title: title,
      image: image,
      attributes: enabled ? [] : .disabled,
      state: action["selected"] as? Bool ?? false ? .on : .off
    ) { [weak self] _ in
      self?.channel?.invokeMethod("action", arguments: ["id": id])
    }
  }

  private func barItem(_ action: [String: Any]) -> UIBarButtonItem {
    let id = action["id"] as? String ?? ""
    let label = action["label"] as? String ?? ""
    if action["loading"] as? Bool ?? false {
      let spinner = UIActivityIndicatorView(style: .medium)
      spinner.startAnimating()
      let item = UIBarButtonItem(customView: spinner)
      item.accessibilityLabel = label
      return item
    }
    let image = icon(action["icon"] as? [String: Any], symbol: action["symbol"] as? String)
    let item: UIBarButtonItem
    if let options = action["menu"] as? [[String: Any]] {
      let children = options.map { option -> UIAction in
        let optionId = option["id"] as? String ?? ""
        let child = UIAction(
          title: option["label"] as? String ?? "",
          state: option["checked"] as? Bool ?? false ? .on : .off
        ) { [weak self] _ in
          self?.channel?.invokeMethod("action", arguments: ["id": id, "option": optionId])
        }
        child.subtitle = option["subtitle"] as? String
        return child
      }
      let menu = UIMenu(title: action["title"] as? String ?? "", children: children)
      if let image {
        item = UIBarButtonItem(image: image, menu: menu)
      } else {
        item = UIBarButtonItem(title: action["text"] as? String ?? label, menu: menu)
      }
    } else {
      let primary = UIAction(title: label, image: image) { [weak self] _ in
        self?.channel?.invokeMethod("action", arguments: ["id": id])
      }
      item =
        image == nil
        ? UIBarButtonItem(title: action["text"] as? String ?? label, primaryAction: primary)
        : UIBarButtonItem(image: image, primaryAction: primary)
    }
    item.accessibilityLabel = label
    item.isEnabled = action["enabled"] as? Bool ?? true
    if action["selected"] as? Bool ?? false {
      if #available(iOS 26, *) {
        item.style = .prominent
      } else {
        item.isSelected = true
      }
    }
    return item
  }

  private func reportMetrics(in view: UIView) {
    let metrics = ["top": navBar.isHidden ? 0 : Double(navBar.frame.height)]
    guard metrics != lastMetrics else { return }
    lastMetrics = metrics
    channel?.invokeMethod("metrics", arguments: metrics)
  }

  private func icon(_ spec: [String: Any]?, symbol: String?) -> UIImage? {
    if let symbol, let image = UIImage(systemName: symbol) { return image }
    guard let spec, let codePoint = spec["codePoint"] as? Int,
      let scalar = UnicodeScalar(codePoint)
    else { return nil }
    let family = spec["family"] as? String ?? "MaterialIcons"
    let package = spec["package"] as? String
    let key = "\(package ?? "")/\(family)/\(codePoint)"
    if let cached = glyphs[key] { return cached }
    guard let font = iconFont(family: family, package: package) else { return nil }
    let text = String(Character(scalar)) as NSString
    let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.black]
    let size = text.size(withAttributes: attributes)
    let image = UIGraphicsImageRenderer(size: size).image { _ in
      text.draw(at: .zero, withAttributes: attributes)
    }.withRenderingMode(.alwaysTemplate)
    glyphs[key] = image
    return image
  }

  private func iconFont(family: String, package: String?) -> UIFont? {
    let name = package.map { "packages/\($0)/\(family)" } ?? family
    if let font = fonts[name] { return font }
    guard
      let manifestPath = Bundle.main.path(
        forResource: FlutterDartProject.lookupKey(forAsset: "FontManifest.json"), ofType: nil),
      let manifestData = FileManager.default.contents(atPath: manifestPath),
      let manifest = try? JSONSerialization.jsonObject(with: manifestData) as? [[String: Any]],
      let entry = manifest.first(where: { $0["family"] as? String == name }),
      let asset = (entry["fonts"] as? [[String: Any]])?.first?["asset"] as? String,
      let fontPath = Bundle.main.path(
        forResource: FlutterDartProject.lookupKey(forAsset: asset), ofType: nil),
      let provider = CGDataProvider(filename: fontPath),
      let cgFont = CGFont(provider)
    else { return nil }
    let font = CTFontCreateWithGraphicsFont(cgFont, 22, nil, nil) as UIFont
    fonts[name] = font
    return font
  }

  func navigationBar(_ navigationBar: UINavigationBar, shouldPop item: UINavigationItem) -> Bool {
    channel?.invokeMethod("back", arguments: nil)
    return false
  }

  private func presenter(registrar: FlutterPluginRegistrar) -> UIViewController? {
    _ = install(registrar: registrar)
    var top = host
    while let presented = top?.presentedViewController, !presented.isBeingDismissed {
      top = presented
    }
    return top
  }

  private func alert(
    _ args: [String: Any], from presenter: UIViewController, result: @escaping FlutterResult
  ) {
    let alert = UIAlertController(
      title: args["title"] as? String, message: args["message"] as? String,
      preferredStyle: .alert)
    alert.addAction(
      UIAlertAction(title: args["cancel"] as? String ?? "Cancel", style: .cancel) { _ in
        result(false)
      })
    let confirm = UIAlertAction(
      title: args["confirm"] as? String ?? "OK",
      style: args["destructive"] as? Bool ?? false ? .destructive : .default
    ) { _ in
      result(true)
    }
    alert.addAction(confirm)
    alert.preferredAction = confirm
    presenter.present(alert, animated: true)
  }

  private func select(
    _ args: [String: Any], from presenter: UIViewController, result: @escaping FlutterResult
  ) {
    let options = (args["options"] as? [[String: Any]] ?? []).map {
      GlassSelectController.Option(
        label: $0["label"] as? String ?? "",
        subtitle: $0["subtitle"] as? String,
        checked: $0["checked"] as? Bool ?? false)
    }
    let list = GlassSelectController(options: options) { result($0) }
    list.title = args["title"] as? String
    if let rect = args["rect"] as? [String: Double], let view = host?.view {
      list.modalPresentationStyle = .popover
      if let popover = list.popoverPresentationController {
        popover.sourceView = view
        popover.sourceRect = CGRect(
          x: rect["x"] ?? 0, y: rect["y"] ?? 0, width: rect["w"] ?? 0, height: rect["h"] ?? 0)
        popover.permittedArrowDirections = [.up, .down]
        popover.delegate = list
      }
      presenter.present(list, animated: true)
      return
    }
    let navigation = UINavigationController(rootViewController: list)
    navigation.presentationController?.delegate = list
    if let sheet = navigation.sheetPresentationController {
      sheet.detents = [.medium(), .large()]
      sheet.prefersGrabberVisible = true
    }
    presenter.present(navigation, animated: true)
  }

  private func time(
    _ args: [String: Any], from presenter: UIViewController, result: @escaping FlutterResult
  ) {
    let picker = GlassTimeController(
      hour: args["hour"] as? Int ?? 0, minute: args["minute"] as? Int ?? 0
    ) { result($0) }
    picker.title = args["title"] as? String ?? "Select Time"
    let navigation = UINavigationController(rootViewController: picker)
    navigation.presentationController?.delegate = picker
    if let sheet = navigation.sheetPresentationController {
      sheet.detents = [.custom { _ in 300 }]
      sheet.prefersGrabberVisible = true
    }
    presenter.present(navigation, animated: true)
  }
}

final class GlassSelectController: UITableViewController,
  UIPopoverPresentationControllerDelegate, UIAdaptivePresentationControllerDelegate
{
  struct Option {
    let label: String
    let subtitle: String?
    let checked: Bool
  }

  private let options: [Option]
  private var finish: ((Int?) -> Void)?

  init(options: [Option], finish: @escaping (Int?) -> Void) {
    self.options = options
    self.finish = finish
    super.init(style: .insetGrouped)
  }

  required init?(coder: NSCoder) { nil }

  override func viewDidLoad() {
    super.viewDidLoad()
    tableView.backgroundColor = .clear
    if modalPresentationStyle == .popover {
      tableView.contentInset = .zero
      tableView.sectionFooterHeight = 12
    }
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    guard modalPresentationStyle == .popover else { return }
    let size = CGSize(width: 300, height: min(tableView.contentSize.height, 440))
    if preferredContentSize != size { preferredContentSize = size }
  }

  override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    options.count
  }

  override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int)
    -> String?
  {
    modalPresentationStyle == .popover ? title : nil
  }

  override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath)
    -> UITableViewCell
  {
    let option = options[indexPath.row]
    let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
    var content = UIListContentConfiguration.subtitleCell()
    content.text = option.label
    content.secondaryText = option.subtitle
    content.secondaryTextProperties.color = .secondaryLabel
    cell.contentConfiguration = content
    cell.accessoryType = option.checked ? .checkmark : .none
    return cell
  }

  override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    complete(indexPath.row)
    dismiss(animated: true)
  }

  private func complete(_ value: Int?) {
    finish?(value)
    finish = nil
  }

  func adaptivePresentationStyle(
    for controller: UIPresentationController, traitCollection: UITraitCollection
  ) -> UIModalPresentationStyle {
    .none
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    complete(nil)
  }
}

final class GlassTimeController: UIViewController, UIAdaptivePresentationControllerDelegate {
  private let picker = UIDatePicker()
  private var finish: (([String: Int]?) -> Void)?

  init(hour: Int, minute: Int, finish: @escaping ([String: Int]?) -> Void) {
    self.finish = finish
    super.init(nibName: nil, bundle: nil)
    picker.datePickerMode = .time
    picker.preferredDatePickerStyle = .wheels
    picker.date =
      Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
  }

  required init?(coder: NSCoder) { nil }

  override func viewDidLoad() {
    super.viewDidLoad()
    navigationItem.leftBarButtonItem = UIBarButtonItem(
      systemItem: .cancel,
      primaryAction: UIAction { [weak self] _ in
        self?.complete(nil)
        self?.dismiss(animated: true)
      })
    navigationItem.rightBarButtonItem = UIBarButtonItem(
      systemItem: .done,
      primaryAction: UIAction { [weak self] _ in
        guard let self else { return }
        let parts = Calendar.current.dateComponents([.hour, .minute], from: picker.date)
        complete(["hour": parts.hour ?? 0, "minute": parts.minute ?? 0])
        dismiss(animated: true)
      })
    picker.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(picker)
    NSLayoutConstraint.activate([
      picker.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      picker.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
    ])
  }

  private func complete(_ value: [String: Int]?) {
    finish?(value)
    finish = nil
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    complete(nil)
  }
}
