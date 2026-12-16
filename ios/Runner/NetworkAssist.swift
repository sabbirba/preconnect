import Flutter
import Foundation
import NetworkExtension
import UIKit
import dnssd

enum CampusHotspotHelper {
  private static let ssid = "Student-WiFi"
  private static let probeURL = URL(string: "http://connectivitycheck.gstatic.com/generate_204")!
  private static let keychainService = "flutter_secure_storage_service"
  private static let portalFields = [
    "pushPageId", "userPass", "esn", "apmac", "armac", "authType", "ssid", "uaddress", "umac",
    "accessMac", "businessType", "acip", "agreed", "registerCode", "questions", "dynamicValidCode",
    "dynamicRSAToken", "validCode", "userName",
  ]
  private static let portalDefaults = [
    "authType": "1", "agreed": "1", "ssid": Data(ssid.utf8).base64EncodedString(),
  ]
  private static let formAllowed = CharacterSet(
    charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")

  static func register() {
    let items: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: keychainService]
    let update: [CFString: Any] = [kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlock]
    SecItemUpdate(items as CFDictionary, update as CFDictionary)
    _ = NEHotspotHelper.register(
      options: [kNEHotspotHelperOptionDisplayName: "PreConnect" as NSString],
      queue: DispatchQueue(label: "preconnect.hotspot_helper")
    ) { command in
      handle(command)
    }
  }

  private static func handle(_ command: NEHotspotHelperCommand) {
    switch command.commandType {
    case .evaluate:
      let response = command.createResponse(.success)
      if let network = command.network {
        network.setConfidence(network.ssid == ssid ? .high : NEHotspotHelperConfidence.none)
        response.setNetwork(network)
      }
      response.deliver()
    case .authenticate:
      Task { command.createResponse(await authenticate(command)).deliver() }
    case .maintain:
      Task {
        let online = await PortalClient(command: command).isOnline(probeURL)
        command.createResponse(online ? .success : .authenticationRequired).deliver()
      }
    case .logoff:
      command.createResponse(.success).deliver()
    default:
      command.createResponse(.commandNotRecognized).deliver()
    }
  }

  private static func authenticate(_ command: NEHotspotHelperCommand) async -> NEHotspotHelperResult {
    guard let password = password(),
      let studentId = UserDefaults.standard.string(forKey: "flutter.studentId"), !studentId.isEmpty
    else { return .failure }
    let client = PortalClient(command: command)
    do {
      let (status, portal, page) = try await client.follow(probeURL)
      if status == 204 { return .success }
      guard isTrusted(portal), var endpoint = URLComponents(url: portal, resolvingAgainstBaseURL: true)
      else { return .failure }
      let query = Dictionary(
        (endpoint.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
      let inputs = formInputs(page)
      var values = Dictionary(
        uniqueKeysWithValues: portalFields.map { key in
          (key, [query[key], inputs[key]].compactMap { $0 }.first { !$0.isEmpty } ?? portalDefaults[key] ?? "")
        })
      values["userPass"] = password
      values["userName"] = studentId
      for key in ["apmac", "umac"] {
        values[key] = values[key]?.replacingOccurrences(of: "[:-]", with: "", options: .regularExpression).lowercased()
      }
      endpoint.query = nil
      endpoint.fragment = nil
      endpoint.path = "/portalauth/login"
      let login = try await client.send(
        endpoint.url!, form: portalFields.map { "\(encode($0))=\(encode(values[$0]!))" }.joined(separator: "&"),
        referer: portal)
      guard login.status < 400 else { return .failure }
      let result = (try? JSONSerialization.jsonObject(with: Data(login.body.utf8))) as? [String: Any] ?? [:]
      if result["success"] as? Bool == false {
        if "\(result["errorcode"] ?? "")" == "10105" { return .success }
        return await client.isOnline(probeURL) ? .success : .failure
      }
      if let token = result["token"] as? String, !token.isEmpty { client.cookies["XSRF-TOKEN"] = token }
      if let session = result["psessionid"] as? String, !session.isEmpty { client.cookies["PSESSIONID"] = session }
      let successUrl = result["successUrl"] as? String
      endpoint.path = "/portalauth/syncPortalResult"
      _ = try? await client.send(endpoint.url!, form: "successUrl=\(encode(successUrl ?? "null"))", referer: portal)
      if let successUrl, let target = URL(string: successUrl, relativeTo: endpoint.url) {
        _ = try? await client.follow(target.absoluteURL)
      }
      return await client.isOnline(probeURL) ? .success : .failure
    } catch {
      return .temporaryFailure
    }
  }

  private static func password() -> String? {
    let query: [CFString: Any] = [
      kSecClass: kSecClassGenericPassword, kSecAttrService: keychainService,
      kSecAttrAccount: "wifi_captive_password", kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne,
    ]
    var item: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data,
      let value = String(data: data, encoding: .utf8), !value.isEmpty
    else { return nil }
    return value
  }

  static func isTrusted(_ url: URL) -> Bool {
    guard ["http", "https"].contains(url.scheme?.lowercased()), let host = url.host?.lowercased() else {
      return false
    }
    if host == "bracu.ac.bd" || host.hasSuffix(".bracu.ac.bd") { return true }
    let octets = host.split(separator: ".", omittingEmptySubsequences: false).compactMap { UInt8($0) }
    guard octets.count == 4 else { return false }
    return octets[0] == 10 || (octets[0] == 172 && (16...31).contains(octets[1]))
      || (octets[0] == 192 && octets[1] == 168)
  }

  static func redirectTarget(_ body: String) -> String? {
    let meta = matches(#"<meta\b([^>]*http-equiv\s*=\s*["']refresh["'][^>]*)>"#, body).first.flatMap {
      matches(#"content\s*=\s*["']\s*(?:\d+\s*;\s*)?url\s*=\s*([^"']+)["']"#, $0[1]).first?[1]
    }
    let script = matches(#"(?:window\.)?location(?:\.href|\.replace)?\s*=\s*["']([^"']+)["']"#, body).first?[1]
    let assign = matches(#"(?:window\.)?location\.assign\s*\(\s*["']([^"']+)["']\s*\)"#, body).first?[1]
    return [meta, script, assign].compactMap { $0 }.first { !$0.isEmpty }
  }

  private static func formInputs(_ html: String) -> [String: String] {
    var inputs: [String: String] = [:]
    for tag in matches(#"<input\b[^>]*>"#, html) {
      guard let name = attribute("name", tag[0]), !name.isEmpty else { continue }
      inputs[name] = attribute("value", tag[0]) ?? ""
    }
    let scripts =
      matches(#"\b(?:var|let|const|window\.)\s*([a-zA-Z0-9_]+)\s*=\s*["']([^"']*)["']"#, html)
      + matches(#"["']?([a-zA-Z0-9_]+)["']?\s*:\s*["']([^"']*)["']"#, html, caseInsensitive: false)
    for match in scripts where !match[1].isEmpty && inputs[match[1]] == nil {
      inputs[match[1]] = match[2]
    }
    return inputs
  }

  private static func attribute(_ name: String, _ tag: String) -> String? {
    matches(#"\b"# + name + #"\s*=\s*(?:["']([^"']*)["']|([^\s>]+))"#, tag).first.map {
      $0[1].isEmpty ? $0[2] : $0[1]
    }
  }

  private static func matches(_ pattern: String, _ text: String, caseInsensitive: Bool = true) -> [[String]] {
    let regex = try! NSRegularExpression(pattern: pattern, options: caseInsensitive ? [.caseInsensitive] : [])
    return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { match in
      (0..<match.numberOfRanges).map { index in
        Range(match.range(at: index), in: text).map { text[$0].trimmingCharacters(in: .whitespaces) } ?? ""
      }
    }
  }

  private static func encode(_ value: String) -> String {
    value.addingPercentEncoding(withAllowedCharacters: formAllowed)!
  }
}

final class WifiLookup: NSObject, FlutterPlugin {
  static func register(with registrar: FlutterPluginRegistrar) {
    registrar.addMethodCallDelegate(
      WifiLookup(),
      channel: FlutterMethodChannel(
        name: "preconnect/network_assist", binaryMessenger: registrar.messenger()))
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "lookup", let host = call.arguments as? String else {
      result(FlutterMethodNotImplemented)
      return
    }
    DispatchQueue.global(qos: .userInitiated).async {
      let address = Self.address(of: host)
      DispatchQueue.main.async { result(address) }
    }
  }

  private static func address(of host: String) -> String? {
    let wifi = if_nametoindex("en0")
    guard wifi != 0 else { return nil }
    var address = in_addr()
    return withUnsafeMutablePointer(to: &address) { found in
      var service: DNSServiceRef?
      let error = DNSServiceGetAddrInfo(
        &service, 0, wifi, DNSServiceProtocol(kDNSServiceProtocol_IPv4), host,
        { _, _, _, error, _, reply, _, context in
          guard error == kDNSServiceErr_NoError, let reply, let context else { return }
          context.assumingMemoryBound(to: in_addr.self).pointee = reply.withMemoryRebound(
            to: sockaddr_in.self, capacity: 1
          ) { $0.pointee.sin_addr }
        }, found)
      guard error == kDNSServiceErr_NoError, let service else { return nil }
      defer { DNSServiceRefDeallocate(service) }
      var reply = pollfd(fd: DNSServiceRefSockFD(service), events: Int16(POLLIN), revents: 0)
      guard poll(&reply, 1, 3000) > 0, DNSServiceProcessResult(service) == kDNSServiceErr_NoError,
        found.pointee.s_addr != 0
      else { return nil }
      var text = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
      return inet_ntop(AF_INET, found, &text, socklen_t(INET_ADDRSTRLEN)).map { String(cString: $0) }
    }
  }
}

private final class PortalSessionDelegate: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }

  func urlSession(
    _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
  ) {
    guard let trust = challenge.protectionSpace.serverTrust else {
      completionHandler(.performDefaultHandling, nil)
      return
    }
    completionHandler(.useCredential, URLCredential(trust: trust))
  }
}

private final class PortalClient {
  private static let session: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.httpCookieStorage = nil
    configuration.httpShouldSetCookies = false
    configuration.timeoutIntervalForRequest = 10
    return URLSession(configuration: configuration, delegate: PortalSessionDelegate(), delegateQueue: nil)
  }()
  private let command: NEHotspotHelperCommand
  var cookies: [String: String] = [:]

  init(command: NEHotspotHelperCommand) {
    self.command = command
  }

  func send(_ url: URL, form: String? = nil, referer: URL? = nil) async throws -> (
    status: Int, location: String?, body: String
  ) {
    let request = NSMutableURLRequest(url: url)
    request.bind(to: command)
    request.setValue(
      "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
      forHTTPHeaderField: "User-Agent")
    if let form {
      cookies["countdown"] = cookies["countdown"] ?? "0"
      request.httpMethod = "POST"
      request.httpBody = Data(form.utf8)
      request.setValue("application/json, text/javascript, */*; q=0.01", forHTTPHeaderField: "Accept")
      request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
      request.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
      request.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
      request.setValue(
        cookies.first { $0.key.uppercased() == "XSRF-TOKEN" }?.value ?? "null", forHTTPHeaderField: "X-XSRF-TOKEN")
      if let referer, let scheme = referer.scheme, let host = referer.host {
        request.setValue(referer.absoluteString, forHTTPHeaderField: "Referer")
        let port = referer.port.map { [80, 443].contains($0) ? "" : ":\($0)" } ?? ""
        request.setValue("\(scheme)://\(host)\(port)", forHTTPHeaderField: "Origin")
      }
    }
    if CampusHotspotHelper.isTrusted(url), !cookies.isEmpty {
      request.setValue(cookies.map { "\($0.key)=\($0.value)" }.joined(separator: "; "), forHTTPHeaderField: "Cookie")
    }
    let (data, response) = try await Self.session.data(for: request as URLRequest)
    guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
    let headers = http.allHeaderFields.reduce(into: [String: String]()) { result, field in
      if let key = field.key as? String, let value = field.value as? String { result[key] = value }
    }
    for cookie in HTTPCookie.cookies(withResponseHeaderFields: headers, for: url) {
      cookies[cookie.name] = cookie.value
    }
    return (http.statusCode, http.value(forHTTPHeaderField: "Location"), String(decoding: data, as: UTF8.self))
  }

  func follow(_ start: URL) async throws -> (status: Int, url: URL, body: String) {
    var current = start
    for _ in 0..<8 {
      let response = try await send(current)
      let target =
        (300..<400).contains(response.status)
        ? response.location : response.status == 200 ? CampusHotspotHelper.redirectTarget(response.body) : nil
      guard let target, let next = URL(string: target, relativeTo: current)?.absoluteURL else {
        return (response.status, current, response.body)
      }
      current = next
    }
    return (0, current, "")
  }

  func isOnline(_ probe: URL) async -> Bool {
    for attempt in 0..<4 {
      if attempt > 0 { try? await Task.sleep(nanoseconds: UInt64(attempt) * 500_000_000) }
      if (try? await follow(probe))?.status == 204 { return true }
    }
    return false
  }
}
