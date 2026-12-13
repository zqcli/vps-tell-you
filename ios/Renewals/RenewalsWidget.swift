import SwiftUI
import WidgetKit

private struct Entry: TimelineEntry {
  let date: Date
  let chinese: Bool
  let day: RenewalSnapshot.Day?

  static var systemChinese: Bool { Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true }

  static var sample: Entry {
    let now = Date()
    let calendar = Calendar(identifier: .gregorian)
    func date(_ offset: Int) -> String {
      let day = calendar.date(byAdding: .day, value: offset, to: now) ?? now
      return String(format: "%02d-%02d", calendar.component(.month, from: day), calendar.component(.day, from: day))
    }
    let currency = systemChinese ? "¥" : "$"
    return Entry(date: now, chinese: systemChinese,
                 day: .init(date: date(0), due: 2, review: 1, amount: "\(currency)53.50", items: [
                   .init(date: date(1), projected: nil, amount: "\(currency)12.00"),
                   .init(date: date(4), projected: nil, amount: "\(currency)35.00"),
                   .init(date: date(15), projected: nil, amount: "\(currency)6.50"),
                 ]))
  }
}

private struct Provider: TimelineProvider {
  func placeholder(in context: Context) -> Entry { .sample }

  func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
    completion(context.isPreview ? .sample : entries()[0])
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
    let entries = entries()
    // A protected file may be unavailable while locked. Retry later; a write
    // from Runner also triggers a reload, including when privacy settings change.
    let policy: TimelineReloadPolicy = entries[0].day == nil ? .after(Date().addingTimeInterval(3600)) : .never
    completion(Timeline(entries: entries, policy: policy))
  }

  private func entries() -> [Entry] {
    let now = Date()
    guard let file = RenewalSnapshot.file, let data = try? Data(contentsOf: file),
      let snapshot = RenewalSnapshot.decode(data)
    else { return [Entry(date: now, chinese: Entry.systemChinese, day: nil)] }
    return snapshot.schedule(from: now).map {
      Entry(date: $0.date, chinese: snapshot.locale == .zh, day: $0.day)
    }
  }
}

private struct RenewalView: View {
  @Environment(\.widgetFamily) private var family
  let entry: Entry
  private var zh: Bool { entry.chinese }
  private var medium: Bool { family == .systemMedium }
  private var background: Color { Color(uiColor: .secondarySystemGroupedBackground) }

  var body: some View {
    Group {
      if #available(iOSApplicationExtension 17.0, *) {
        content.containerBackground(for: .widget) { background }
      } else {
        content.padding(13).background(background)
      }
    }
    .widgetURL(URL(string: RenewalRoute.due.rawValue))
  }

  private var content: some View {
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 4) {
        Label(zh ? "7 天内到期" : "Due in 7 days", systemImage: "calendar")
          .font(.caption.bold()).foregroundColor(.blue)
        Spacer(minLength: 0)
        if let day = entry.day {
          Text(zh ? "\(day.due) 台" : "\(day.due)")
            .font(.system(.largeTitle, design: .rounded).bold()).monospacedDigit()
          Spacer(minLength: 0)
          Text(zh ? "已过期 \(day.review) 台" : "Overdue: \(day.review)")
            .font(.subheadline.weight(.medium))
            .foregroundColor(day.review > 0 ? .red : .primary)
          Text(zh ? "快照 · \(day.date.suffix(5))" : "Snapshot · \(day.date.suffix(5))")
            .font(.caption2).foregroundColor(.secondary)
        } else {
          Text(zh ? "打开应用刷新" : "Open app to refresh")
            .font(.headline).lineLimit(2)
          Spacer(minLength: 0)
        }
      }
      .layoutPriority(1)
      if medium, let day = entry.day {
        Divider()
        Link(destination: URL(string: RenewalRoute.costs.rawValue)!) { costs(day) }
          .buttonStyle(.plain)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    .lineLimit(1).minimumScaleFactor(0.7)
    .privacySensitive()
  }

  private func costs(_ day: RenewalSnapshot.Day) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(zh ? "30 天预计续费" : "30-day renewals").font(.caption.bold()).foregroundColor(.secondary)
      Text(day.amount ?? "—").font(.headline).monospacedDigit()
      Spacer(minLength: 0)
      if day.items.isEmpty {
        Text(zh ? "打开费用页" : "View costs").foregroundColor(.blue)
      } else {
        ForEach(day.items.indices, id: \.self) { index in
          let item = day.items[index]
          HStack(spacing: 4) {
            Text(String(item.date.suffix(5))).monospacedDigit().foregroundColor(.secondary)
            if item.projected == true { Text(zh ? "假设" : "If renewed").foregroundColor(.secondary) }
            Spacer(minLength: 0)
            Text(item.amount ?? "—").layoutPriority(1)
          }
        }
      }
    }
    .font(.caption)
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

@main
struct RenewalsWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: RenewalSnapshot.kind, provider: Provider()) { entry in
      RenewalView(entry: entry)
    }
    .configurationDisplayName(Entry.systemChinese ? "VPS 续费" : "VPS Renewals")
    .description(Entry.systemChinese ? "到期与预计费用快照，打开应用刷新。" : "Due dates and estimated costs. Open the app to refresh.")
    .supportedFamilies([.systemSmall, .systemMedium])
  }
}
