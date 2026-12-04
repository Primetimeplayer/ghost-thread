import SwiftUI
import WidgetKit

private struct Thought: Decodable, Identifiable {
  let id: String
  let text: String

  var open: URL {
    var url = URLComponents()
    url.scheme = "ghostthread"
    url.host = "action"
    url.path = "/continue/\(id)"
    url.queryItems = [URLQueryItem(name: "homeWidget", value: "1")]
    return url.url!
  }
}

private struct GhostEntry: TimelineEntry {
  let date: Date
  let thoughts: [Thought]
}

private struct GhostProvider: TimelineProvider {
  func placeholder(in context: Context) -> GhostEntry {
    GhostEntry(date: .now, thoughts: [])
  }

  func getSnapshot(in context: Context, completion: @escaping (GhostEntry) -> Void) {
    completion(current())
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<GhostEntry>) -> Void) {
    completion(Timeline(entries: [current()], policy: .never))
  }

  private func current() -> GhostEntry {
    let preferences = UserDefaults(suiteName: "group.com.ghostthread.ghostThread")
    let saved = preferences?.string(forKey: "ghost_thread_cards") ?? "[]"
    let thoughts = (try? JSONDecoder().decode([Thought].self, from: Data(saved.utf8))) ?? []
    return GhostEntry(date: .now, thoughts: thoughts)
  }
}

private struct GhostWidgetView: View {
  @Environment(\.widgetFamily) private var family
  let entry: GhostEntry
  let capture = URL(string: "ghostthread://capture?homeWidget=1")!
  let voice = URL(string: "ghostthread://capture/voice?homeWidget=1")!

  var body: some View {
    if #available(iOS 17, *) {
      content.containerBackground(for: .widget) { Color(uiColor: .secondarySystemBackground) }
    } else {
      content.padding(12).background(Color(uiColor: .secondarySystemBackground))
    }
  }

  private var content: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Link(destination: capture) { Label("Capture", systemImage: "plus") }
        Spacer()
        Link(destination: voice) { Image(systemName: "mic").accessibilityLabel("Record thought") }
      }
      if family != .systemSmall {
        if entry.thoughts.isEmpty {
          Text("No unfinished thoughts").font(.subheadline)
        }
        ForEach(entry.thoughts.prefix(family == .systemLarge ? 3 : 1)) { thought in
          HStack {
            Link(destination: thought.open) {
              VStack(alignment: .leading) {
                Text(thought.text).lineLimit(2)
                Text("Continue").font(.caption).foregroundStyle(.secondary)
              }
            }
            Spacer()
            if #available(iOS 17, *) {
              Button(intent: GhostWidgetKillIntent(thoughtID: thought.id)) {
                Image(systemName: "xmark").accessibilityLabel("Kill thought")
              }
              .buttonStyle(.borderless)
            }
          }
        }
      }
    }
    .font(.subheadline)
    .widgetURL(capture)
  }
}

@main
struct GhostThreadWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "GhostThreadWidget", provider: GhostProvider()) { entry in
      GhostWidgetView(entry: entry)
    }
    .configurationDisplayName("GhostThread")
    .description("Capture a thought or continue an unfinished one.")
    .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
  }
}
