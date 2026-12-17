import CoreLocation
import Flutter

final class PositionBridge: NSObject, FlutterStreamHandler, CLLocationManagerDelegate {
  private static let shared = PositionBridge()
  private let manager = CLLocationManager()
  private var values: [String: Double] = [:]
  private var sink: FlutterEventSink?

  static func register(with registrar: FlutterPluginRegistrar) {
    FlutterEventChannel(name: "preconnect/position", binaryMessenger: registrar.messenger())
      .setStreamHandler(shared)
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    sink = events
    manager.delegate = self
    manager.desiredAccuracy = kCLLocationAccuracyBest
    manager.headingFilter = 1
    matchScreen()
    manager.requestWhenInUseAuthorization()
    manager.startUpdatingLocation()
    manager.startUpdatingHeading()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    values = [:]
    manager.stopUpdatingLocation()
    manager.stopUpdatingHeading()
    return nil
  }

  private func matchScreen() {
    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    let orientation: CLDeviceOrientation =
      switch scene?.effectiveGeometry.interfaceOrientation {
      case .landscapeLeft: .landscapeRight
      case .landscapeRight: .landscapeLeft
      case .portraitUpsideDown: .portraitUpsideDown
      default: .portrait
      }
    if manager.headingOrientation != orientation {
      manager.headingOrientation = orientation
    }
  }

  func locationManagerShouldDisplayHeadingCalibration(_ manager: CLLocationManager) -> Bool {
    true
  }

  func locationManager(_ manager: CLLocationManager, didUpdateHeading heading: CLHeading) {
    matchScreen()
    guard heading.headingAccuracy >= 0 else { return }
    values["heading"] = heading.trueHeading >= 0 ? heading.trueHeading : heading.magneticHeading
    sink?(values)
  }

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    guard let location = locations.last, location.horizontalAccuracy >= 0 else { return }
    values["latitude"] = location.coordinate.latitude
    values["longitude"] = location.coordinate.longitude
    values["accuracy"] = location.horizontalAccuracy
    sink?(values)
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    NSLog("Position is unavailable: \(error)")
  }
}
