import Flutter
import UIKit
import Speech
import UniformTypeIdentifiers
import UserNotifications
import flutter_local_notifications
import home_widget
import workmanager_apple

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIDocumentPickerDelegate {
  private var fileReply: FlutterResult?
  private var fileLimit = 0
  private var recognition: SFSpeechRecognitionTask?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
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
