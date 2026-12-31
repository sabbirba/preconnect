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
  private var titleTap = false
  private lazy var titleTapGesture: UITapGestureRecognizer = {
    let gesture = UITapGestureRecognizer(target: self, action: #selector(onTitleTap(_:)))
    gesture.cancelsTouchesInView = false
    return gesture
  }()
  private var fonts: [String: UIFont] = [:]
  private var glyphs: [String: UIImage] = [:]
  private var lastMetrics: [String: Double] = [:]

  static func register(registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "preconnect/shell", binaryMessenger: registrar.messenger())
    shared.channel = channel
    NotificationCenter.default.addObserver(
      forName: .preConnectShortcut, object: nil, queue: .main
    ) { _ in
      shared.channel?.invokeMethod("shortcut", arguments: nil)
    }
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "available":
        result(true)
      case "update":
        shared.update(call.arguments as? [String: Any], registrar: registrar)
        result(nil)
      case "slide":
        shared.slide(call.arguments as? [String: Any])
        result(nil)
      case "dim":
        shared.dim(call.arguments as? [String: Any])
        result(nil)
      case "toast":
        if let view = shared.install(registrar: registrar),
          let window = view.window,
          let message = (call.arguments as? [String: Any])?["message"] as? String
        {
          GlassBanner.shared.show(message, in: window)
        }
        result(nil)
      case "menu":
        shared.menu(call.arguments as? [String: Any] ?? [:], registrar: registrar, result: result)
      case "alert", "select", "time", "date":
        guard let presenter = shared.presenter(registrar: registrar) else {
          result(nil)
          return
        }
        let args = call.arguments as? [String: Any] ?? [:]
        switch call.method {
        case "alert": shared.alert(args, from: presenter, result: result)
        case "select": shared.select(args, from: presenter, result: result)
        case "date": shared.date(args, from: presenter, result: result)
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
    navBar.addGestureRecognizer(titleTapGesture)
    navBar.isHidden = true
    navBar.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(navBar)
    let top = navBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor)
    top.priority = .defaultHigh
    NSLayoutConstraint.activate([
      top,
      navBar.topAnchor.constraint(greaterThanOrEqualTo: view.topAnchor, constant: 8),
      navBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      navBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
    ])
    return view
  }

  private func slide(_ args: [String: Any]?) {
    let x = (args?["x"] as? NSNumber)?.doubleValue ?? 0
    navBar.transform = x == 0 ? .identity : CGAffineTransform(translationX: x, y: 0)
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
    slide(spec)
    view.layoutIfNeeded()
    reportMetrics(in: view)
  }

  private func applyHeader(_ header: [String: Any]?) {
    guard let header else {
      navBar.isHidden = true
      return
    }
    topItem.title = header["title"] as? String ?? ""
    titleTap = header["titleTap"] as? Bool ?? false
    applySubtitle(
      header["subtitle"] as? String ?? "",
      color: (header["subtitleColor"] as? NSNumber)?.uint32Value
    )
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

  private func barItems(_ actions: [[String: Any]]) -> [UIBarButtonItem] {
    guard actions.count > 1 else { return actions.map(barItem) }
    let rest = actions.filter { $0["enabled"] as? Bool ?? true }
    guard rest.count > 2 else { return rest.map(barItem) }
    let more = UIBarButtonItem(
      image: UIImage(systemName: "ellipsis"),
      menu: UIMenu(children: rest.map(menuElement))
    )
    more.accessibilityLabel = "More"
    return [more]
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
      item.style = .prominent
    }
    return item
  }

  private func reportMetrics(in view: UIView) {
    let height = navBar.center.y + navBar.bounds.height / 2 - view.safeAreaInsets.top
    let metrics = ["top": navBar.isHidden ? 0 : Double(height)]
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

  @objc private func onTitleTap(_ gesture: UITapGestureRecognizer) {
    let x = gesture.location(in: navBar).x
    guard titleTap, abs(x - navBar.bounds.midX) < navBar.bounds.width * 0.3 else { return }
    channel?.invokeMethod("title", arguments: nil)
  }

  func navigationBar(_ navigationBar: UINavigationBar, shouldPop item: UINavigationItem) -> Bool {
    channel?.invokeMethod("back", arguments: nil)
    return false
  }

  private func menu(
    _ args: [String: Any], registrar: FlutterPluginRegistrar, result: @escaping FlutterResult
  ) {
    guard let view = install(registrar: registrar), let frame = Self.frame(args["rect"]) else {
      result(nil)
      return
    }
    let opensUp = frame.minY > view.bounds.midY
    let edge = CGRect(
      x: frame.minX, y: opensUp ? frame.minY - 4 : frame.maxY + 4, width: frame.width, height: 1)
    let button = GlassMenuButton(frame: edge) { result($0) }
    let items = args["items"] as? [[String: Any]] ?? []
    button.menu = UIMenu(
      children: items.enumerated().map { index, item in
        UIAction(
          title: item["label"] as? String ?? "",
          image: (item["symbol"] as? String).flatMap { UIImage(systemName: $0) },
          attributes: item["destructive"] as? Bool ?? false ? .destructive : []
        ) { [weak button] _ in
          button?.finish(index)
        }
      })
    view.addSubview(button)
    button.performPrimaryAction()
  }

  private static func frame(_ value: Any?) -> CGRect? {
    guard let rect = value as? [String: Double] else { return nil }
    return CGRect(
      x: rect["x"] ?? 0, y: rect["y"] ?? 0, width: rect["w"] ?? 0, height: rect["h"] ?? 0)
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
    if let frame = Self.frame(args["rect"]), let view = host?.view {
      list.modalPresentationStyle = .popover
      if let popover = list.popoverPresentationController {
        popover.sourceView = view
        popover.sourceRect = frame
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
    let hour = args["hour"] as? Int ?? 0
    let minute = args["minute"] as? Int ?? 0
    let initial =
      Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
    let picker = GlassDateController(initial: initial) { date in
      guard let date else { return result(nil) }
      let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
      result(["hour": parts.hour ?? 0, "minute": parts.minute ?? 0])
    }
    picker.title = "Select Time"
    picker.picker.datePickerMode = .time
    picker.picker.preferredDatePickerStyle = .wheels
    present(picker, height: 300, from: presenter)
  }

  private func date(
    _ args: [String: Any], from presenter: UIViewController, result: @escaping FlutterResult
  ) {
    let day = { (key: String) in
      (args[key] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
    }
    let picker = GlassDateController(initial: day("initial") ?? Date()) { date in
      result(date.map { Int($0.timeIntervalSince1970 * 1000) })
    }
    picker.title = "Select Date"
    picker.picker.minimumDate = day("first")
    picker.picker.maximumDate = day("last")
    picker.picker.datePickerMode = .date
    picker.picker.preferredDatePickerStyle = .inline
    present(picker, height: 460, from: presenter)
  }

  private func present(
    _ picker: GlassDateController, height: CGFloat, from presenter: UIViewController
  ) {
    let navigation = UINavigationController(rootViewController: picker)
    navigation.presentationController?.delegate = picker
    if let sheet = navigation.sheetPresentationController {
      sheet.detents = [.custom { _ in height }]
      sheet.prefersGrabberVisible = true
    }
    presenter.present(navigation, animated: true)
  }
}

final class GlassMenuButton: UIButton {
  private var onFinish: ((Int?) -> Void)?

  init(frame: CGRect, onFinish: @escaping (Int?) -> Void) {
    self.onFinish = onFinish
    super.init(frame: frame)
    showsMenuAsPrimaryAction = true
    preferredMenuElementOrder = .fixed
  }

  required init?(coder: NSCoder) { nil }

  func finish(_ index: Int?) {
    onFinish?(index)
    onFinish = nil
  }

  override func contextMenuInteraction(
    _ interaction: UIContextMenuInteraction,
    willEndFor configuration: UIContextMenuConfiguration,
    animator: (any UIContextMenuInteractionAnimating)?
  ) {
    super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
    let close = { [self] in
      finish(nil)
      removeFromSuperview()
    }
    if let animator { animator.addCompletion(close) } else { close() }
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

final class GlassDateController: UIViewController, UIAdaptivePresentationControllerDelegate {
  let picker = UIDatePicker()
  private var finish: ((Date?) -> Void)?

  init(initial: Date, finish: @escaping (Date?) -> Void) {
    self.finish = finish
    super.init(nibName: nil, bundle: nil)
    picker.date = initial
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
        self?.complete(self?.picker.date)
        self?.dismiss(animated: true)
      })
    picker.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(picker)
    NSLayoutConstraint.activate([
      picker.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      picker.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
      picker.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -32),
    ])
  }

  private func complete(_ value: Date?) {
    finish?(value)
    finish = nil
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    complete(nil)
  }
}

final class GlassBanner: NSObject {
  static let shared = GlassBanner()

  private weak var current: UIView?
  private var timer: Timer?

  func show(_ message: String, in window: UIWindow) {
    dismiss(animated: false)

    let container = UIView()
    container.translatesAutoresizingMaskIntoConstraints = false
    container.layer.zPosition = 1000
    container.layer.shadowColor = UIColor.black.cgColor
    container.layer.shadowOpacity = 0.18
    container.layer.shadowRadius = 18
    container.layer.shadowOffset = CGSize(width: 0, height: 6)

    let background = UIVisualEffectView(effect: UIGlassEffect())
    background.translatesAutoresizingMaskIntoConstraints = false
    background.layer.cornerRadius = 26
    background.layer.cornerCurve = .continuous
    background.clipsToBounds = true
    container.addSubview(background)

    let label = UILabel()
    label.text = message
    label.numberOfLines = 3
    label.font = .preferredFont(forTextStyle: .subheadline)
    label.adjustsFontForContentSizeCategory = true
    label.textColor = .label
    label.setContentHuggingPriority(.defaultLow, for: .horizontal)
    label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

    var config = UIButton.Configuration.plain()
    config.title = "Close"
    config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10)
    config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer {
      var attributes = $0
      attributes.font = UIFont.preferredFont(forTextStyle: .subheadline).withWeight(.semibold)
      return attributes
    }
    let close = UIButton(configuration: config)
    close.tintColor = .systemBlue
    close.setContentHuggingPriority(.required, for: .horizontal)
    close.setContentCompressionResistancePriority(.required, for: .horizontal)
    close.addAction(UIAction { [weak self] _ in self?.dismiss(animated: true) }, for: .touchUpInside)

    let row = UIStackView(arrangedSubviews: [label, close])
    row.translatesAutoresizingMaskIntoConstraints = false
    row.axis = .horizontal
    row.alignment = .center
    row.spacing = 8
    background.contentView.addSubview(row)

    window.addSubview(container)
    let width = container.widthAnchor.constraint(equalTo: window.widthAnchor, constant: -24)
    width.priority = .required - 1
    NSLayoutConstraint.activate([
      container.topAnchor.constraint(
        equalTo: window.safeAreaLayoutGuide.topAnchor, constant: 6),
      container.centerXAnchor.constraint(equalTo: window.centerXAnchor),
      container.leadingAnchor.constraint(greaterThanOrEqualTo: window.leadingAnchor, constant: 12),
      width,
      container.widthAnchor.constraint(lessThanOrEqualToConstant: 520),
      background.topAnchor.constraint(equalTo: container.topAnchor),
      background.bottomAnchor.constraint(equalTo: container.bottomAnchor),
      background.leadingAnchor.constraint(equalTo: container.leadingAnchor),
      background.trailingAnchor.constraint(equalTo: container.trailingAnchor),
      row.topAnchor.constraint(equalTo: background.contentView.topAnchor, constant: 12),
      row.bottomAnchor.constraint(equalTo: background.contentView.bottomAnchor, constant: -12),
      row.leadingAnchor.constraint(equalTo: background.contentView.leadingAnchor, constant: 20),
      row.trailingAnchor.constraint(equalTo: background.contentView.trailingAnchor, constant: -8),
      row.heightAnchor.constraint(greaterThanOrEqualToConstant: 32),
    ])

    let pan = UIPanGestureRecognizer(target: self, action: #selector(onPan(_:)))
    container.addGestureRecognizer(pan)

    window.layoutIfNeeded()
    let offset = container.frame.maxY + 12
    container.transform = CGAffineTransform(translationX: 0, y: -offset)
    current = container
    UIView.animate(
      withDuration: 0.5, delay: 0, usingSpringWithDamping: 0.82, initialSpringVelocity: 0.4
    ) {
      container.transform = .identity
    }
    UIAccessibility.post(notification: .announcement, argument: message)
    schedule()
  }

  private func schedule() {
    timer?.invalidate()
    timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in
      self?.dismiss(animated: true)
    }
  }

  func dismiss(animated: Bool) {
    timer?.invalidate()
    timer = nil
    guard let view = current else { return }
    current = nil
    guard animated else {
      view.removeFromSuperview()
      return
    }
    let offset = view.frame.maxY + 12
    UIView.animate(withDuration: 0.25, delay: 0, options: .curveEaseIn) {
      view.transform = CGAffineTransform(translationX: 0, y: -offset)
    } completion: { _ in
      view.removeFromSuperview()
    }
  }

  @objc private func onPan(_ gesture: UIPanGestureRecognizer) {
    guard let view = gesture.view, view === current else { return }
    let dy = gesture.translation(in: view.superview).y
    switch gesture.state {
    case .began:
      timer?.invalidate()
    case .changed:
      view.transform = CGAffineTransform(translationX: 0, y: dy < 0 ? dy : dy * 0.2)
    case .ended, .cancelled:
      if dy < -20 || gesture.velocity(in: view.superview).y < -400 {
        dismiss(animated: true)
      } else {
        UIView.animate(withDuration: 0.25) { view.transform = .identity }
        schedule()
      }
    default:
      break
    }
  }
}

extension UIFont {
  fileprivate func withWeight(_ weight: UIFont.Weight) -> UIFont {
    let descriptor = fontDescriptor.addingAttributes([
      .traits: [UIFontDescriptor.TraitKey.weight: weight]
    ])
    return UIFont(descriptor: descriptor, size: pointSize)
  }
}
