import AVFoundation
import SwiftUI
import WatchConnectivity

@main
struct GhostThreadWatch: App {
  @StateObject private var capture = WatchCapture()

  var body: some Scene {
    WindowGroup {
      ScrollView {
        TextField("Quick thought", text: $capture.text)
        Button("Send thought") { capture.sendText() }
          .disabled(capture.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        Button(capture.recording ? "Stop and send" : "Record voice") {
          capture.toggleRecording()
        }
        if !capture.message.isEmpty {
          Text(capture.message).font(.footnote)
        }
      }
      .navigationTitle("GhostThread")
    }
  }
}

final class WatchCapture: NSObject, ObservableObject, WCSessionDelegate {
  @Published var text = ""
  @Published var message = ""
  @Published var recording = false
  private var recorder: AVAudioRecorder?
  private var recordingURL: URL?

  override init() {
    super.init()
    if WCSession.isSupported() {
      WCSession.default.delegate = self
      WCSession.default.activate()
    }
  }

  func sendText() {
    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty, value.utf16.count <= 4_000,
          WCSession.default.activationState == .activated else {
      message = "The paired iPhone is unavailable."
      return
    }
    WCSession.default.transferUserInfo(["id": UUID().uuidString, "text": value])
    text = ""
    message = "Queued for your iPhone."
  }

  func toggleRecording() {
    if let recorder, let source = recordingURL {
      recorder.stop()
      self.recorder = nil
      recordingURL = nil
      recording = false
      guard WCSession.default.activationState == .activated else {
        try? FileManager.default.removeItem(at: source)
        message = "The paired iPhone is unavailable."
        return
      }
      WCSession.default.transferFile(source, metadata: ["id": UUID().uuidString])
      message = "Voice thought queued."
      return
    }
    let source = FileManager.default.temporaryDirectory.appendingPathComponent("ghost_voice_\(UUID().uuidString).m4a")
    do {
      try AVAudioSession.sharedInstance().setCategory(.record)
      try AVAudioSession.sharedInstance().setActive(true)
      let next = try AVAudioRecorder(url: source, settings: [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVSampleRateKey: 16_000,
        AVNumberOfChannelsKey: 1,
        AVEncoderBitRateKey: 32_000,
      ])
      guard next.record(forDuration: 60) else {
        message = "Could not start recording."
        return
      }
      recordingURL = source
      recorder = next
      recording = true
    } catch {
      message = "The microphone is unavailable."
    }
  }

  func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}
  func session(_ session: WCSession, didFinish transfer: WCSessionFileTransfer, error: Error?) {
    try? FileManager.default.removeItem(at: transfer.file.fileURL)
    if error != nil {
      DispatchQueue.main.async { self.message = "Voice delivery failed." }
    }
  }
}
