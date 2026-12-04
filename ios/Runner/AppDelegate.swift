import AppIntents
import Flutter
import UIKit
import Speech
import UniformTypeIdentifiers
import UserNotifications
import Vision
import WatchConnectivity
import flutter_local_notifications
import home_widget
import workmanager_apple

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIDocumentPickerDelegate, WCSessionDelegate {
  private var watchEngines: [String: FlutterEngine] = [:]
  private var fileReply: FlutterResult?
  private var fileLimit = 0
  private var recognition: SFSpeechRecognitionTask?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if WCSession.isSupported() {
      WCSession.default.delegate = self
      WCSession.default.activate()
    }
    UNUserNotificationCenter.current().delegate = self
    FlutterLocalNotificationsPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    WorkmanagerPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    WorkmanagerPlugin.registerPeriodicTask(withIdentifier: "com.ghostthread.resurface", earliestBeginInSeconds: 1800)
    if #available(iOS 17, *) {
      HomeWidgetBackgroundWorker.setPluginRegistrantCallback { registry in
        GeneratedPluginRegistrant.register(with: registry)
      }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "ghostthread/privacy", binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      guard call.method == "excludePrivateData" else {
        result(FlutterMethodNotImplemented)
        return
      }
      do {
        let manager = FileManager.default
        for directory in [FileManager.SearchPathDirectory.documentDirectory, .applicationSupportDirectory] {
          var url = try manager.url(for: directory, in: .userDomainMask, appropriateFor: nil, create: true)
          var values = URLResourceValues()
          values.isExcludedFromBackup = true
          try url.setResourceValues(values)
        }
        result(nil)
      } catch {
        result(FlutterError(code: "privacy", message: "Could not exclude local data from backups", details: nil))
      }
    }
    let speech = FlutterMethodChannel(
      name: "ghostthread/offline_speech", binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    speech.setMethodCallHandler { [weak self] call, result in
      guard call.method == "transcribe", let path = call.arguments as? String else {
        result(FlutterMethodNotImplemented)
        return
      }
      self?.transcribe(path: path, result: result)
    }

    GhostAutomationBridge.install(engineBridge.applicationRegistrar.messenger())
    LanBonjour().attach(engineBridge.applicationRegistrar.messenger())
    let qr = FlutterMethodChannel(
      name: "ghostthread/qr", binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    qr.setMethodCallHandler { call, result in
      guard call.method == "scan", let bytes = call.arguments as? FlutterStandardTypedData,
            bytes.data.count <= 8_000_000 else {
        result(FlutterMethodNotImplemented)
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        let handler = VNImageRequestHandler(data: bytes.data, options: [:])
        try? handler.perform([request])
        let payload = request.results?.first?.payloadStringValue
        DispatchQueue.main.async { result(payload) }
      }
    }
    let files = FlutterMethodChannel(
      name: "ghostthread/files", binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    files.setMethodCallHandler { [weak self] call, result in
      guard call.method == "open", let limit = call.arguments as? Int else {
        result(FlutterMethodNotImplemented)
        return
      }
      self?.openDocument(limit: limit, result: result)
    }

  }

  func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}
  func sessionDidBecomeInactive(_ session: WCSession) {}
  func sessionDidDeactivate(_ session: WCSession) { session.activate() }

  func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
    guard let id = userInfo["id"] as? String, UUID(uuidString: id) != nil,
          let thought = userInfo["text"] as? String, thought.utf16.count <= 4_000 else { return }
    DispatchQueue.main.async { self.deliverWatch(id: id, content: ["id": id, "text": thought]) }
  }

  func session(_ session: WCSession, didReceive file: WCSessionFile) {
    guard let id = file.metadata?["id"] as? String, UUID(uuidString: id) != nil,
          let handle = try? FileHandle(forReadingFrom: file.fileURL) else { return }
    defer { try? handle.close() }
    guard let bytes = try? handle.read(upToCount: 5_000_000), !bytes.isEmpty,
          bytes.count < 5_000_000 else { return }
    DispatchQueue.main.async {
      self.deliverWatch(id: id, content: ["id": id, "audio": FlutterStandardTypedData(bytes: bytes)], audio: bytes)
    }
  }

  private func deliverWatch(id: String, content: [String: Any], audio: Data? = nil) {
    guard watchEngines[id] == nil else { return }
    let engine = FlutterEngine(name: "ghostwatch-\(id)", project: nil, allowHeadlessExecution: true)
    var background: UIBackgroundTaskIdentifier = .invalid
    func finish() {
      if self.watchEngines.removeValue(forKey: id) != nil { engine.destroyContext() }
      if background != .invalid {
        UIApplication.shared.endBackgroundTask(background)
        background = .invalid
      }
    }
    watchEngines[id] = engine
    background = UIApplication.shared.beginBackgroundTask(expirationHandler: finish)
    guard engine.run(withEntrypoint: "watchInbox") else { finish(); return }
    GeneratedPluginRegistrant.register(with: engine)
    let inbox = FlutterMethodChannel(name: "ghostthread/watch_inbox", binaryMessenger: engine.binaryMessenger)
    inbox.setMethodCallHandler { call, result in
      switch call.method {
      case "delivery":
        result(content)
      case "offlineTranscript":
        guard let audio,
              let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
          result(nil)
          return
        }
        let source = cache.appendingPathComponent("ghost_voice_\(id).m4a")
        do {
          try audio.write(to: source, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
          if SFSpeechRecognizer.authorizationStatus() != .authorized {
            try? FileManager.default.removeItem(at: source)
            result(nil)
            return
          }
          self.transcribe(path: source.path) { value in
            try? FileManager.default.removeItem(at: source)
            result(value)
          }
        } catch { result(nil) }
      case "finished":
        result(nil)
        DispatchQueue.main.async { finish() }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 24) { finish() }
  }

  private func openDocument(limit: Int, result: @escaping FlutterResult) {
    guard fileReply == nil, let window = UIApplication.shared.connectedScenes
      .compactMap({ $0 as? UIWindowScene }).flatMap({ $0.windows })
      .first(where: { $0.isKeyWindow }), var presenter = window.rootViewController else {
      result(FlutterError(code: "picker", message: "The document picker is unavailable.", details: nil))
      return
    }
    while let next = presenter.presentedViewController { presenter = next }
    fileReply = result
    fileLimit = max(1, min(96 * 1024 * 1024, limit))
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.data], asCopy: false)
    picker.delegate = self
    presenter.present(picker, animated: true)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    let reply = fileReply
    fileReply = nil
    reply?(nil)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let reply = fileReply else { return }
    fileReply = nil
    guard let url = urls.first else { reply(nil); return }
    let limit = fileLimit
    DispatchQueue.global(qos: .userInitiated).async {
      let started = url.startAccessingSecurityScopedResource()
      defer { if started { url.stopAccessingSecurityScopedResource() } }
      do {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let bytes = try handle.read(upToCount: limit + 1) ?? Data()
        guard bytes.count <= limit else { throw CocoaError(.fileReadTooLarge) }
        DispatchQueue.main.async { reply(FlutterStandardTypedData(bytes: bytes)) }
      } catch {
        DispatchQueue.main.async {
          reply(FlutterError(code: "read", message: "Could not read the selected file.", details: nil))
        }
      }
    }
  }

  private func transcribe(path: String, result: @escaping FlutterResult) {
    let source = URL(fileURLWithPath: path).resolvingSymlinksInPath()
    let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.resolvingSymlinksInPath()
    guard recognition == nil, source.deletingLastPathComponent().path == cache?.path,
          source.lastPathComponent.hasPrefix("ghost_voice_"), source.pathExtension == "m4a",
          let recognizer = SFSpeechRecognizer(), recognizer.supportsOnDeviceRecognition,
          recognizer.isAvailable else {
      result(nil)
      return
    }
    SFSpeechRecognizer.requestAuthorization { [weak self] status in
      DispatchQueue.main.async {
        guard let self, status == .authorized, self.recognition == nil else {
          result(nil)
          return
        }
        let request = SFSpeechURLRecognitionRequest(url: source)
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false
        var finished = false
        func finish(_ transcript: String?) {
          guard !finished else { return }
          finished = true
          self.recognition?.cancel()
          self.recognition = nil
          result(transcript)
        }
        self.recognition = recognizer.recognitionTask(with: request) { response, error in
          DispatchQueue.main.async {
            if let response, response.isFinal {
              finish(response.bestTranscription.formattedString)
            } else if error != nil {
              finish(nil)
            }
          }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 14) { finish(nil) }
      }
    }
  }
}

@MainActor
enum GhostAutomationBridge {
  private static var channel: FlutterMethodChannel?
  private static var queue: [[String: String]] = []
  private static var ready = false

  static func install(_ messenger: FlutterBinaryMessenger) {
    let next = FlutterMethodChannel(name: "ghostthread/automation", binaryMessenger: messenger)
    next.setMethodCallHandler { call, reply in
      guard call.method == "pending" else {
        reply(FlutterMethodNotImplemented)
        return
      }
      ready = true
      reply(queue)
      queue.removeAll()
    }
    channel = next
  }

  static func receive(_ type: String, _ value: String) {
    guard value.utf16.count <= (type == "link" ? 20_000 : 4_000) else { return }
    let item = ["type": type, "value": value]
    if ready { channel?.invokeMethod("receive", arguments: item) }
    else if queue.count < 8 { queue.append(item) }
  }
}

@available(iOS 16, *)
struct CaptureThoughtIntent: AppIntent {
  static let title: LocalizedStringResource = "Capture thought"
  static let openAppWhenRun = true

  @Parameter(title: "Thought")
  var thought: String

  @MainActor
  func perform() async throws -> some IntentResult {
    GhostAutomationBridge.receive("capture", thought)
    return .result()
  }
}

@available(iOS 16, *)
struct ShowRelevantThoughtsIntent: AppIntent {
  static let title: LocalizedStringResource = "Show relevant thoughts"
  static let openAppWhenRun = true

  @MainActor
  func perform() async throws -> some IntentResult {
    GhostAutomationBridge.receive("relevant", "")
    return .result()
  }
}

@available(iOS 16, *)
struct GhostThreadShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: CaptureThoughtIntent(),
      phrases: ["Capture a thought in \(\.applicationName)"],
      shortTitle: "Capture thought", systemImageName: "square.and.pencil"
    )
    AppShortcut(
      intent: ShowRelevantThoughtsIntent(),
      phrases: ["Show relevant thoughts in \(\.applicationName)"],
      shortTitle: "Relevant thoughts", systemImageName: "sparkle.magnifyingglass"
    )
  }
}
