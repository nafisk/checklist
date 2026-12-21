import SwiftUI
import WidgetKit

private func label(_ date: Date, _ format: String) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = format
    return formatter.string(from: date)
}

struct RowLayout {
    struct Section {
        let group: Int
        let day: String
        var indices: [Int]
    }

    static let header: CGFloat = 36
    static var eastern: Calendar { SharedList.eastern }
    let columns: [[Section]]
    var spansToday: Bool { columns.count == 2 && columns[1].first?.group == 1 }
    let step: CGFloat
    let hidden: Int
    let page: Int
    let pageCount: Int
    let pageURL: URL?
    let next: [Int]?
    let nextDate: Date?
    let stale: Bool
    let progress: String
    let base: Date
    let days: [[String]]

    // Each heading costs one row. Never strand a heading at the bottom of a column.
    private static func take(_ sections: inout [Section], capacity: Int) -> [Section] {
        var column = [Section]()
        var room = capacity
        while var section = sections.first, room >= (section.indices.isEmpty ? 1 : 2) {
            let count = min(section.indices.count, room - 1)
            if count == section.indices.count {
                sections.removeFirst()
            } else {
                sections[0].indices.removeFirst(count)
                section.indices = Array(section.indices.prefix(count))
            }
            column.append(section)
            room -= count + 1
        }
        return column
    }

    private static func height(_ column: [Section]) -> Int {
        column.reduce(0) { $0 + 1 + $1.indices.count }
    }

    // Maximize visible tasks, then avoid splitting a day, then balance the columns.
    private static func fit(_ sections: [Section], capacity: Int, twoColumns: Bool, forceSplit: Bool) -> [[Section]] {
        var remaining = sections
        let first = take(&remaining, capacity: capacity)
        guard twoColumns, !remaining.isEmpty || forceSplit else { return [first] }
        var best = [[Section]]()
        var bestScore = (-1, -1, Int.min)
        for limit in 1...capacity {
            var rest = sections
            let left = take(&rest, capacity: limit)
            guard let end = left.last else { continue }
            let right = take(&rest, capacity: capacity)
            guard !right.isEmpty else { continue }
            let split = end.group == right.first?.group && end.day == right.first?.day
            let count = height(left) + height(right) - left.count - right.count
            let score = (count, split ? 0 : 1, -abs(height(left) - height(right)))
            if score > bestScore {
                bestScore = score
                best = [left, right]
            }
        }
        return best.isEmpty ? [first] : best
    }

    init(_ model: Snapshot, height: CGFloat, now: Date, wide: Bool = false) {
        let formatter = ISO8601DateFormatter()
        let base = formatter.date(from: model.date + "T12:00:00Z") ?? now
        self.base = base
        stale = !Self.eastern.isDate(base, inSameDayAs: now)
        let today = model.groups[1]
        progress = stale ? "Review day" : "Today · \(today.filter(\.done).count) of \(today.count)"
        let days = model.groups.enumerated().map { group, rows in
            var resolved = [String: String]()
            return rows.map { row -> String in
                if let day = resolved[row.day] { return day }
                let day = SharedList.resolvedDay(row.day, group: group, base: model.date)
                resolved[row.day] = day
                return day
            }
        }
        self.days = days
        let yesterday = SharedList.today(base.addingTimeInterval(-86400))
        let room = height - Self.header
        let capacity = max(2, Int(room / 23))
        let preference = model.appearance?.layout ?? .auto
        let twoColumns = wide && preference != .single
        let pageSize = (capacity - 1) * (twoColumns ? 2 : 1)
        let offset = model.pageStarts?[wide ? "wide" : "large"] ?? 0
        let start = today.indices.contains(offset) ? offset / pageSize * pageSize : 0
        page = start / pageSize + 1
        pageCount = max(1, (today.count + pageSize - 1) / pageSize)
        pageURL = model.pageURL(wide: wide, start: page == pageCount ? 0 : start + pageSize)
        let slice = Array(today.indices.dropFirst(start).prefix(pageSize))
        var sections = [Section(group: 1, day: model.date, indices: slice)]
        let future = Dictionary(grouping: days[2].indices) { days[2][$0] }
        let dated = future.keys.filter { !$0.isEmpty }.sorted()
        for day in dated + [""] {
            if let rows = future[day] { sections.append(Section(group: 2, day: day, indices: rows)) }
        }
        if !days[0].isEmpty {
            let day = days[0].allSatisfy { $0 == yesterday } ? yesterday : ""
            sections.append(Section(group: 0, day: day, indices: Array(days[0].indices)))
        }
        var upcoming: (group: Int, index: Int, time: Date)?
        var appointments = [[Int: Date]](repeating: [:], count: 3)
        for group in model.groups.indices {
            for (index, item) in model.groups[group].enumerated() {
                let day = days[group][index]
                guard !item.done, item.event?.cancelled != true,
                      item.event?.differs(from: item.time, day: day) != true,
                      let minutes = TaskClock.minutes(item.time)?.first,
                      let date = formatter.date(from: day + "T12:00:00Z"),
                      let time = Self.eastern.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: date),
                      time >= now else { continue }
                appointments[group][index] = time
                if time < (upcoming?.time ?? .distantFuture) { upcoming = (group, index, time) }
            }
        }
        next = upcoming.map { [$0.group, $0.index] }
        nextDate = upcoming?.time

        var result = Self.fit(sections, capacity: capacity, twoColumns: twoColumns, forceSplit: preference == .double)
        let visible = result.flatMap { $0 }.reduce(0) { $0 + $1.indices.count }
        hidden = model.total - (today.count - slice.count) - visible
        // Prefer open work and upcoming appointments only when the final day is cut off.
        if let last = result.last?.last, let full = sections.first(where: { $0.group == last.group && $0.day == last.day }) {
            let group = last.group
            let count = result.flatMap { $0 }.filter { $0.group == group && $0.day == last.day }.reduce(0) { $0 + $1.indices.count }
            if count < full.indices.count {
                let ranked = full.indices.sorted { a, b in
                    let rows = model.groups[group]
                    if rows[a].done != rows[b].done { return !rows[a].done }
                    return (appointments[group][a] ?? .distantFuture) < (appointments[group][b] ?? .distantFuture)
                }
                var offset = 0
                for i in result.indices {
                    guard let j = result[i].indices.last, result[i][j].group == group, result[i][j].day == last.day else { continue }
                    let n = result[i][j].indices.count
                    result[i][j].indices = Array(ranked[offset..<(offset + n)])
                    offset += n
                }
            }
        }
        columns = result
        step = min(30, room / CGFloat(result.map(Self.height).max() ?? 1))
    }
}

struct StandupView: View {
    let snapshot: Snapshot?
    var now = Date()
    @Environment(\.colorScheme) var scheme
    private var palette: Palette { (snapshot?.appearance?.theme ?? .system).palette(scheme) }
    private var accent: Color { palette.accent }

    var body: some View {
        if let model = snapshot, model.groups.count == 3 {
            GeometryReader { bounds in
                let wide = bounds.size.width > 440
                let layout = RowLayout(model, height: bounds.size.height, now: now, wide: wide)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 0) {
                        Text(label(layout.base, "EEEE") + ", ").fontWeight(.semibold)
                        Text(label(layout.base, wide ? "MMMM d" : "MMM d")).foregroundStyle(accent)
                        Spacer(minLength: 4)
                        if layout.pageCount > 1 {
                            let pager = HStack(spacing: 3) {
                                Text("\(layout.page)/\(layout.pageCount)")
                                Image(systemName: "chevron.right")
                            }.font(.system(size: 13, weight: .medium)).foregroundStyle(accent)
                             .padding(.horizontal, 7).frame(height: 24).contentShape(Rectangle())
                            #if ORGANIZER_WIDGET
                            if let url = layout.pageURL {
                                Link(destination: url) { pager }
                                    .accessibilityLabel("Today page \(layout.page) of \(layout.pageCount), show next page")
                            }
                            #else
                            pager
                            #endif
                        } else if layout.hidden > 0 {
                            Text("+\(layout.hidden) more").font(.system(size: wide ? 13 : 12)).foregroundStyle(.secondary).padding(.trailing, 7)
                        }
                        if wide {
                            let single = model.appearance?.layout == .single ||
                                (model.appearance?.layout != .double && layout.columns.count == 1)
                            let icon = Image(systemName: single ? "rectangle.split.2x1" : "rectangle")
                                .font(.system(size: 15)).foregroundStyle(.secondary)
                                .frame(width: 32, height: 26).contentShape(Rectangle())
                            #if ORGANIZER_WIDGET
                            if let url = model.layoutURL(single ? .double : .single) {
                                Link(destination: url) { icon }.buttonStyle(.plain)
                                    .accessibilityLabel(single ? "Switch to two columns" : "Switch to one column")
                            }
                            #else
                            icon
                            #endif
                        }
                        Text(layout.progress).font(.system(size: wide ? Palette.detail : 12, weight: .medium))
                            .foregroundStyle(accent).padding(.horizontal, 7).padding(.vertical, 3)
                            .background(accent.opacity(0.10), in: Capsule()).overlay(Capsule().stroke(accent.opacity(0.24)))
                    }.font(.system(size: wide ? 23 : 18)).lineLimit(1).minimumScaleFactor(0.72).frame(height: RowLayout.header)
                    if layout.spansToday {
                        heading(layout.columns[0][0], stale: layout.stale, wide: true).frame(height: layout.step)
                    }
                    HStack(alignment: .top, spacing: 22) {
                        ForEach(layout.columns.indices, id: \.self) { column in
                            dayColumn(layout.columns[column], layout, model, wide: wide && layout.columns.count == 1)
                                .frame(width: (bounds.size.width - (layout.columns.count == 2 ? 22 : 0)) / CGFloat(layout.columns.count))
                        }
                    }
                }.privacySensitive()
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .foregroundStyle(palette.ink)
            .environment(\.colorScheme, palette.scheme)
        } else { Text("Open Checklist to refresh.").font(.subheadline).foregroundStyle(.secondary).padding() }
    }

    private func dayColumn(_ sections: [RowLayout.Section], _ layout: RowLayout, _ model: Snapshot, wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(sections.indices, id: \.self) { index in
                let section = sections[index]
                let group = section.group
                if group != 1 || !layout.spansToday {
                    heading(section, stale: layout.stale, wide: wide).frame(height: layout.step)
                }
                ForEach(section.indices, id: \.self) { row in
                    let item = model.groups[group][row]
                    let day = layout.days[group][row]
                    let note = day == section.day ? "" : shortDay(day, base: layout.base)
                    task(item, note: note, wide: wide, isNext: layout.next == [group, row]).frame(height: layout.step)
                }
            }
        }
    }

    private func shortDay(_ day: String, base: Date) -> String {
        guard let date = ISO8601DateFormatter().date(from: day + "T12:00:00Z") else { return "" }
        return label(date, abs(date.timeIntervalSince(base)) <= 604800 ? "EEE" : "MMM d")
    }

    private func heading(_ section: RowLayout.Section, stale: Bool, wide: Bool) -> some View {
        let date = ISO8601DateFormatter().date(from: section.day + "T12:00:00Z")
        let weekday = date.map { label($0, "EEEE") } ?? "Unscheduled"
        let today = section.group == 1
        let title = today ? (stale ? "Saved day" : "Today") + " · " + weekday
            : section.group == 0 ? (date == nil || stale ? "Earlier" : "Yesterday") : weekday
        return HStack(spacing: 6) {
            if today { Circle().fill(accent).frame(width: 5, height: 5) }
            Text(title).fontWeight(.semibold).foregroundStyle(today ? Color.primary : .secondary).layoutPriority(1)
            if section.indices.isEmpty { Text("No tasks").foregroundStyle(.secondary) }
            Rectangle().fill(.secondary.opacity(0.22)).frame(height: 0.5)
            if let date { Text(label(date, "MMM d")).foregroundStyle(.secondary).fixedSize() }
            let plus = Image(systemName: "plus.circle").foregroundStyle(today ? accent : .secondary)
                .frame(width: 22, height: 22).contentShape(Rectangle())
            #if ORGANIZER_WIDGET
            Link(destination: CaptureTarget(group: section.group, day: section.day).url) { plus }
                .accessibilityLabel("Add task to " + title + " " + section.day)
            #else
            plus
            #endif
        }.font(.system(size: wide ? 14 : 13)).lineLimit(1).minimumScaleFactor(0.85)
    }
    private func task(_ item:Snapshot.Item,note:String,wide:Bool,isNext:Bool)->some View {
        HStack(spacing:wide ? 7:4){
            let check=Image(systemName:item.done ? "checkmark.square.fill":"square")
                .foregroundStyle(item.done ? accent:.secondary).font(.system(size:wide ? Palette.body:15))
                .frame(width:21,height:22).contentShape(Rectangle())
            #if ORGANIZER_WIDGET
            if let destination=item.completionURL {
                Link(destination:destination) {check}
                    .buttonStyle(.plain)
                    .accessibilityLabel((item.done ? "Mark incomplete: " : "Complete: ")+item.title)
            } else {check}
            #else
            check
            #endif
            if !note.isEmpty{Text(note).font(.system(size:wide ? Palette.detail:12,weight:.medium)).foregroundStyle(.secondary).fixedSize()}
            Text(verbatim:item.title).font(.system(size:wide ? Palette.body:15)).foregroundStyle(item.done ? accent:.primary).lineLimit(1)
            Spacer(minLength:1)
            if !item.time.isEmpty || item.event != nil {
                let time=item.event?.label(for:item.time,day:item.effectiveDay ?? item.day,local:snapshot?.appearance?.localEvents == true) ?? TaskClock.label(item.time)
                let chip=Text(verbatim:(isNext ? "Next · " : "")+(time.isEmpty ? "Calendar" : time)+(item.event == nil ? "" : " ↗"))
                    .font(.system(size:wide ? Palette.detail:12,weight:isNext ? .semibold:.regular))
                    .foregroundStyle(isNext ? accent:.secondary).lineLimit(1).minimumScaleFactor(0.85).layoutPriority(1)
                    .padding(.horizontal,5).padding(.vertical,1)
                    .background((isNext ? accent:Color.secondary).opacity(isNext ? 0.15:0.09),in:RoundedRectangle(cornerRadius:5))
                if let url=item.event?.destination {
                    Link(destination:url){chip}.buttonStyle(.plain)
                } else {chip}
            }
        }
    }
}
