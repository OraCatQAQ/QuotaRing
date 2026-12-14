import SwiftUI
import WidgetKit

struct QuotaEntry: TimelineEntry {
  let date: Date
  let data: Snapshot
  let offline: Bool
}
struct Source: TimelineProvider {
  typealias Entry = QuotaEntry
  func placeholder(in context: Context) -> Entry { sample }
  func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
    if context.isPreview { completion(sample) } else { Task { completion(await read()) } }
  }
  func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
    Task {
      let entry = await read()
      completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(900))))
    }
  }
  var sample: Entry {
    let examples = zip(Snapshot.empty.providers, [86, 62, 34, 75]).map { item, n in
      Provider(
        id: item.id, name: item.name, status: "ready", detail: "预览",
        windows: [Allowance(label: "预览", left: n, reset: 0)], checked: 0)
    }
    return Entry(date: Date(), data: Snapshot(updated: 0, providers: examples), offline: false)
  }
  func read() async -> Entry {
    #if os(macOS)
      let store = UserDefaults.standard
      var request = URLRequest(
        url: URL(string: "http://127.0.0.1:47972/widget")!,
        cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 3)
      request.setValue("widget-v1", forHTTPHeaderField: "X-QuotaRing")
      if let (bytes, _) = try? await URLSession.shared.data(for: request),
        let snap = try? JSONDecoder().decode(Snapshot.self, from: bytes), snap.providers.count == 4
      {
        if snap.updated > 0 { store.set(bytes, forKey: "snapshot") }
        return Entry(date: Date(), data: snap, offline: snap.old)
      }
      let offline = true
    #else
      let store = UserDefaults(suiteName: Snapshot.group) ?? .standard
      let offline = store.bool(forKey: "offline")
    #endif
    let snap =
      store.data(forKey: "snapshot").flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) }
      ?? .empty
    return Entry(date: Date(), data: snap, offline: offline || snap.old || snap.updated == 0)
  }
}

struct WidgetFace: View {
  let entry: QuotaEntry
  @Environment(\.widgetFamily) var family
  var body: some View {
    WidgetGrid(entry: entry, small: family == .systemSmall)
      .containerBackground(for: .widget) { Palette.background }
      .widgetURL(URL(string: "quotaring://dashboard"))
  }
}

struct WidgetGrid: View {
  let entry: QuotaEntry
  let small: Bool
  var body: some View {
    GeometryReader { box in
      let columns = small ? 2 : 4
      let size = min(
        box.size.width / CGFloat(columns) - 13,
        small ? box.size.height / 2 - 23 : box.size.height - 77)
      VStack(spacing: small ? 3 : 12) {
        if !small {
          HStack {
            Text("订阅剩余").bold()
            Spacer()
            Text(entry.offline ? "离线 · " + entry.data.timeLabel : entry.data.timeLabel)
              .foregroundStyle(Palette.muted)
          }.font(.system(size: 12)).padding(.horizontal, 5)
        }
        LazyVGrid(
          columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: columns),
          spacing: small ? 5 : 0
        ) {
          ForEach(entry.data.providers) { item in
            VStack(spacing: small ? 2 : 6) {
              QuotaRing(item: item, diameter: max(28, size))
              Text(item.name).font(.system(size: small ? 10 : 12, weight: .medium)).lineLimit(1)
                .minimumScaleFactor(0.68)
            }.opacity(entry.offline ? 0.56 : 1)
          }
        }
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .center) {
          if small && entry.offline {
            Text("离线").font(.system(size: 9, weight: .semibold)).padding(.horizontal, 4).padding(
              .vertical, 2
            )
            .background(Palette.ink, in: Capsule()).offset(y: -3)
          }
        }
    }
    .padding(small ? 5 : 12).foregroundStyle(.white)
  }
}

#if !WIDGET_CHECK
  @main struct Rings: Widget {
    var body: some WidgetConfiguration {
      StaticConfiguration(kind: "QuotaRings", provider: Source()) { WidgetFace(entry: $0) }
        .configurationDisplayName("余量环")
        .description("查看四个 AI 订阅的剩余额度。")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
  }
#endif
