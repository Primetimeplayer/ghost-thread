import Darwin
import Foundation
#if os(macOS)
import FlutterMacOS
#else
import Flutter
#endif

final class LanBonjour: NSObject, NetServiceDelegate, NetServiceBrowserDelegate {
  private static let serviceType = "_ghostthread._tcp."
  private var published: NetService?
  private var browser: NetServiceBrowser?
  private var resolving: [NetService] = []
  private var discovered: [[String: Any]] = []
  private var reply: FlutterResult?
  private var scanID = UUID()

  func attach(_ messenger: FlutterBinaryMessenger) {
    let discovery = FlutterMethodChannel(name: "ghostthread/lan_discovery", binaryMessenger: messenger)
    discovery.setMethodCallHandler { [self] call, result in
      switch call.method {
      case "publish":
        guard let args = call.arguments as? [String: Any], let id = args["id"] as? String,
              id.range(of: "^[A-Za-z0-9_-]{22}$", options: .regularExpression) != nil,
              let port = args["port"] as? Int, (1...65535).contains(port) else {
          result(FlutterError(code: "input", message: "Invalid local discovery record.", details: nil))
          return
        }
        stop()
        let service = NetService(domain: "local.", type: Self.serviceType, name: "gt-\(id)", port: Int32(port))
        published = service
        service.publish(options: .noAutoRename)
        result(nil)
      case "discover":
        finish()
        scanID = UUID()
        let currentID = scanID
        reply = result
        let browser = NetServiceBrowser()
        self.browser = browser
        browser.delegate = self
        browser.searchForServices(ofType: Self.serviceType, inDomain: "local.")
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { [weak self] in
          if self?.scanID == currentID { self?.finish() }
        }
      case "stop":
        stop()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
    guard browser === self.browser, service.name.hasPrefix("gt-"), resolving.count < 24 else { return }
    resolving.append(service)
    service.delegate = self
    service.resolve(withTimeout: 3)
  }

  func netServiceDidResolveAddress(_ service: NetService) {
    guard resolving.contains(where: { $0 === service }), service.port > 0 else { return }
    let id = String(service.name.dropFirst(3))
    for address in service.addresses ?? [] {
      if let numeric = Self.ipv4(address) {
        discovered.append(["id": id, "address": numeric, "port": service.port])
      }
    }
  }

  private static func ipv4(_ data: Data) -> String? {
    guard data.count >= MemoryLayout<sockaddr_in>.size else { return nil }
    var socket = data.withUnsafeBytes { $0.loadUnaligned(as: sockaddr_in.self) }
    guard socket.sin_family == sa_family_t(AF_INET) else { return nil }
    var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
    let capacity = socklen_t(buffer.count)
    guard inet_ntop(AF_INET, &socket.sin_addr, &buffer, capacity) != nil else { return nil }
    return String(cString: buffer)
  }

  private func finish() {
    browser?.stop()
    browser = nil
    resolving.forEach { $0.stop() }
    resolving.removeAll()
    reply?(discovered)
    reply = nil
    discovered.removeAll()
  }

  private func stop() {
    finish()
    published?.stop()
    published = nil
  }
}
