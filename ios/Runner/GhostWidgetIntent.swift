import AppIntents
import Foundation
#if !GHOST_WIDGET
import home_widget
#endif

@available(iOS 17, *)
struct GhostWidgetKillIntent: AppIntent {
  static let title: LocalizedStringResource = "Kill thought"
  static let openAppWhenRun = false

  @Parameter(title: "Thought ID")
  var thoughtID: String

  init() {}
  init(thoughtID: String) { self.thoughtID = thoughtID }

  func perform() async throws -> some IntentResult {
    #if !GHOST_WIDGET
    if thoughtID.range(of: "^[A-Za-z0-9_-]{1,128}$", options: .regularExpression) != nil,
       let url = URL(string: "ghostthread://action/kill/\(thoughtID)") {
      await HomeWidgetBackgroundWorker.run(url: url, appGroup: "group.com.ghostthread.ghostThread")
    }
    #endif
    return .result()
  }
}

@available(iOS 17, *)
@available(iOSApplicationExtension, unavailable)
extension GhostWidgetKillIntent: ForegroundContinuableIntent {}
