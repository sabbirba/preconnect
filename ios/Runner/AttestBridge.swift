import CryptoKit
import DeviceCheck
import Flutter

final class AttestBridge: NSObject, FlutterPlugin {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "preconnect/attest", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(AttestBridge(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let service = DCAppAttestService.shared
    let arguments = call.arguments as? [String: String] ?? [:]
    switch call.method {
    case "supported":
      result(service.isSupported)
    case "generateKey":
      service.generateKey { keyId, error in Self.reply(result, keyId, error) }
    case "attest":
      guard let keyId = arguments["keyId"], let challenge = arguments["challenge"] else {
        return result(FlutterError(code: "bad_arguments", message: nil, details: nil))
      }
      service.attestKey(keyId, clientDataHash: Self.hash(challenge)) { data, error in
        Self.reply(result, data?.base64EncodedString(), error)
      }
    case "assertion":
      guard let keyId = arguments["keyId"], let clientData = arguments["clientData"] else {
        return result(FlutterError(code: "bad_arguments", message: nil, details: nil))
      }
      service.generateAssertion(keyId, clientDataHash: Self.hash(clientData)) { data, error in
        Self.reply(result, data?.base64EncodedString(), error)
      }
    case "deviceToken":
      guard DCDevice.current.isSupported else { return result(nil) }
      DCDevice.current.generateToken { data, error in
        Self.reply(result, data?.base64EncodedString(), error)
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private static func hash(_ text: String) -> Data {
    Data(SHA256.hash(data: Data(text.utf8)))
  }

  private static func reply(_ result: @escaping FlutterResult, _ value: String?, _ error: Error?) {
    let code = (error as? DCError)?.code
    DispatchQueue.main.async {
      if let value { return result(value) }
      result(
        FlutterError(
          code: code == .invalidKey || code == .invalidInput ? "invalid_key" : "failed",
          message: error?.localizedDescription, details: nil))
    }
  }
}
