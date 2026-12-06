import Flutter
import UIKit
import Vision

final class ItemScanBridge: NSObject, FlutterPlugin {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "preconnect/item_scan", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(ItemScanBridge(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "scan",
      let arguments = call.arguments as? [String: Any],
      let data = (arguments["bytes"] as? FlutterStandardTypedData)?.data,
      let image = UIImage(data: data)?.cgImage
    else {
      result(FlutterMethodNotImplemented)
      return
    }
    DispatchQueue.global(qos: .userInitiated).async {
      let scanned = Self.scan(image)
      DispatchQueue.main.async { result(scanned) }
    }
  }

  private static func scan(_ image: CGImage) -> [String: Any] {
    let classify = VNClassifyImageRequest()
    let text = VNRecognizeTextRequest()
    text.recognitionLevel = .accurate
    text.usesLanguageCorrection = false
    let handler = VNImageRequestHandler(cgImage: image, options: [:])
    try? handler.perform([classify, text])
    let labels = (classify.results ?? [])
      .filter { $0.confidence >= 0.2 }
      .prefix(12)
      .map { $0.identifier.replacingOccurrences(of: "_", with: " ") }
    let lines = (text.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    return ["labels": Array(labels), "text": lines.joined(separator: "\n")]
  }
}
