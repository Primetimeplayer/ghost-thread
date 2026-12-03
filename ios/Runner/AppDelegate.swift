import Flutter
import UIKit
import Speech
import UserNotifications
import flutter_local_notifications
import home_widget
import workmanager_apple

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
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
