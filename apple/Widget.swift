import SwiftUI
import WidgetKit

struct Entry: TimelineEntry {
    let date: Date
    var state: MobileState?
    var cached = false
    var appearance = Appearance()
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry {
        var list = SharedList(date: SharedList.today())
        try? list.add("Plan the day")
        return Entry(date: Date(), state: try? MobileState(bytes: JSONEncoder().encode(list)))
    }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        if context.isPreview { completion(placeholder(in: context)); return }
        let store = try? MobileStore.shared()
        let snapshot = try? store?.lastKnown()
        completion(Entry(date: Date(), state: snapshot, cached: snapshot?.bookmark != nil,
                         appearance: store.map { Appearance.load(in: $0.folder) } ?? Appearance()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        getSnapshot(in: context) { entry in
            let midnight = SharedList.eastern.dateInterval(of: .day, for: entry.date)?.end ?? .distantFuture
            completion(Timeline(entries: [entry], policy: .after(min(midnight, entry.date.addingTimeInterval(900)))))
        }
    }
}

struct ChecklistCard: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var textSize
    let entry: Entry
    private var palette: Palette { entry.appearance.theme.palette(scheme) }
    var body: some View {
        VStack(alignment: .leading, spacing: family == .systemSmall ? 3 : 6) {
            if let state = entry.state, let list = try? state.list {
                let tasks = list.agenda(in: 1)
                let rows = tasks.flatMap { [$0] + $0.checkpoints.map(\.displayRow) }
                let parents = Set(tasks.map(\.id))
                let limit = max(1,(family == .systemSmall ? 2 : family == .systemMedium ? 3 : 8) / (textSize >= .xxLarge ? 2 : 1))
                HStack {
                    Text(entry.cached ? (list.date == SharedList.today() ? "Cached" : "Cached · " + list.date) : (list.date == SharedList.today() ? "Today" : list.date)).bold()
                    Spacer()
                    if rows.count > limit {
                        Text("+\(rows.count - limit)").font(.caption).foregroundStyle(palette.accent)
                            .accessibilityLabel("\(rows.count - limit) more")
                    }
                }
                Rectangle().fill(palette.line).frame(height: 1)
                let line = family == .systemSmall
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
                    : AnyLayout(HStackLayout(spacing: 7))
                ForEach(rows.prefix(limit)) { row in
                    line {
                        let child = !parents.contains(row.id)
                        let event = list.events?[row.id]
                        let time = event?.label(for: row.time, day: list.date, local: entry.appearance.localEvents) ?? TaskClock.label(row.time)
                        let wide = family == .systemExtraLarge
                        let chip = AgendaTime(text: time, palette: palette, habit: row.title.marksHabit, linked: event != nil, wide: wide)
                        if !time.isEmpty { chip }
                        else if !child {
                            Button(intent: ScheduleItem(row.id, token: state.token)) { chip }
                                .buttonStyle(.plain).accessibilityLabel("Set time for " + row.title.taskTitle)
                        } else if family != .systemSmall {
                            Image(systemName: "arrow.turn.down.right").font(.caption).foregroundStyle(palette.muted)
                                .frame(width: wide ? 132 : 102, alignment: .trailing).offset(x: 14)
                        }
                        HStack(spacing: 7) {
                            if row.isBreak {
                                Image(systemName: "cup.and.saucer").foregroundStyle(palette.muted).accessibilityLabel("Break")
                            } else {
                                let icon = Image(systemName: row.done ? "checkmark.square.fill" : "square")
                                    .foregroundStyle(row.done ? palette.accent : palette.muted)
                                Group {
                                    if entry.cached {
                                        Button(intent: SharedCompletion(row.id, token: state.token)) { icon }
                                    } else {
                                        Button(intent: CompleteItem(row.id, token: state.token)) { icon }
                                    }
                                }.buttonStyle(.plain).accessibilityLabel(row.done ? "Reopen " + row.title : "Complete " + row.title)
                            }
                            Text(row.title.taskTitle).lineLimit(1).foregroundStyle(row.isBreak || row.done ? palette.muted : palette.ink)
                            if family != .systemSmall && row.title.marksHabit { Image(systemName: "repeat").font(.caption).foregroundStyle(.purple) }
                            Spacer(minLength: 0)
                            if family != .systemSmall, let url = event?.destination {
                                Link(destination: url) { Image(systemName: "calendar").foregroundStyle(palette.accent) }
                                    .accessibilityLabel("Open calendar event for " + row.title.taskTitle)
                            }
                        }.padding(.leading, child ? 14 : 0)
                    }.font(.subheadline)
                }
                if rows.isEmpty { Text("No tasks").foregroundStyle(.secondary) }
            } else { Text("Open Checklist to refresh").font(.callout) }
            Spacer(minLength: 0)
        }.foregroundStyle(palette.ink)
        .environment(\.colorScheme, palette.scheme)
        .containerBackground(palette.background, for: .widget)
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
