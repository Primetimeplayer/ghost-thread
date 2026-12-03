import SwiftUI
import WidgetKit

private struct CaptureEntry: TimelineEntry { let date: Date }

private struct CaptureProvider: TimelineProvider {
  func placeholder(in context: Context) -> CaptureEntry { CaptureEntry(date: .now) }
  func getSnapshot(in context: Context, completion: @escaping (CaptureEntry) -> Void) {
    completion(placeholder(in: context))
  }
  func getTimeline(in context: Context, completion: @escaping (Timeline<CaptureEntry>) -> Void) {
    completion(Timeline(entries: [placeholder(in: context)], policy: .never))
  }
}

@main
struct GhostThreadWatchWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "GhostThreadWatchCapture", provider: CaptureProvider()) { _ in
      Image(systemName: "square.and.pencil")
        .accessibilityLabel("Capture a thought")
        .widgetURL(URL(string: "ghostthread-watch://capture"))
    }
    .configurationDisplayName("Capture thought")
    .description("Open GhostThread on this watch.")
    .supportedFamilies([.accessoryCircular, .accessoryRectangular])
  }
}
