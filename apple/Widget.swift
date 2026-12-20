import SwiftUI
import WidgetKit

struct Entry: TimelineEntry {
    let date: Date
    var state: MobileState?
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry {
        var list = SharedList(date: SharedList.today())
        try? list.add("Plan the day")
        return Entry(date: Date(), state: try? MobileState(bytes: JSONEncoder().encode(list)))
    }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : Entry(date: Date(), state: try? MobileStore.shared().read()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        getSnapshot(in: context) { entry in
            completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(900))))
        }
    }
}

struct ChecklistCard: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let state = entry.state, let list = try? state.list {
                let rows = list.groups[1]
                let limit = family == .systemSmall ? 2 : family == .systemMedium ? 3 : 8
                HStack {
                    Text(list.date == SharedList.today() ? "Today" : list.date).bold()
                    Spacer()
                    Text("\(rows.filter(\.done).count)/\(rows.count)").foregroundStyle(.blue)
                }
                ForEach(rows.prefix(limit)) { row in
                    HStack(spacing: 7) {
                        Button(intent: CompleteItem(row.id, token: state.token)) {
                            Image(systemName: row.done ? "checkmark.square.fill" : "square")
                                .foregroundStyle(row.done ? Color.blue : Color.secondary)
                        }.buttonStyle(.plain).accessibilityLabel(row.done ? "Reopen " + row.title : "Complete " + row.title)
                        Text(row.title).lineLimit(1).foregroundStyle(row.done ? Color.blue : Color.primary)
                        Spacer(minLength: 0)
                        if family != .systemSmall { Text(row.time).foregroundStyle(.secondary).font(.caption) }
                    }.font(.subheadline)
                }
                if rows.isEmpty { Text("No tasks").foregroundStyle(.secondary) }
                if rows.count > limit { Text("+\(rows.count - limit) more").font(.caption).foregroundStyle(.blue) }
            } else { Text("Open Checklist to refresh").font(.callout) }
            Spacer(minLength: 0)
        }.containerBackground(.background, for: .widget)
    }
}

@main struct ChecklistWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ChecklistToday", provider: Provider()) { ChecklistCard(entry: $0) }
            .configurationDisplayName("Checklist")
            .description("Check off today’s tasks.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
    }
}
