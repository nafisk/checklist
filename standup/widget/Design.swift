import SwiftUI
import AppKit
import WidgetKit

private func label(_ date: Date, _ format: String) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = format
    return formatter.string(from: date)
}

// Keep both meridiems across noon or midnight. Only adjacent matching ones are redundant.
func compactRange(_ value: String) -> String {
    value.replacingOccurrences(of: #" (AM|PM)–(?=\d\d:\d\d \1\b)"#, with: "–", options: .regularExpression)
}

private extension Snapshot.Item {
    func timeLabel(local: Bool) -> String {
        let label = event?.label(for: time, day: effectiveDay ?? day, local: local) ?? TaskClock.label(time)
        return event == nil ? label : (label.isEmpty ? "Calendar" : label) + " ↗"
    }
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
    static let extraLine: CGFloat = 15
    let wrapping: Set<[Int]>
    let remainingToday: Int
    var pageLabel: String { remainingToday > 0 ? "+\(remainingToday) more" : "Back to start" }
    let page: Int
    let pageCount: Int
    let pageURL: URL?
    let next: [Int]?
    let nextDate: Date?
    let stale: Bool
    let base: Date
    let days: [[String]]
    struct Family {
        let title: String
        let done: Int
        let total: Int
        var partial: Bool { done > 0 && done < total }
    }
    let families: [[Int: Family]]
    var showSuggestions: Bool { !stale && suggestionCount > 0 }
    let suggestionCount: Int

    // There is room to shift a page break only if that won't add another page.
    static func pageOffsets(_ rows: [Snapshot.Item], size: Int) -> [Int] {
        var offsets = [0]
        while let first = offsets.last, first + size < rows.count {
            var end = first + size
            if let index = rows[end].checkpointIndex {
                let parent = end - index - 1
                let pagesLeft = (rows.count - end + size - 1) / size
                let fits = parent > first && (parent + size >= rows.count ||
                    rows[parent + size].checkpointIndex != size - 1)
                if fits && rows.count - parent <= pagesLeft * size { end = parent }
            }
            offsets.append(end)
        }
        return offsets
    }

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
    private static func fit(_ sections: [Section], capacity: Int, twoColumns: Bool, forceSplit: Bool, model: Snapshot) -> [[Section]] {
        var remaining = sections
        let first = take(&remaining, capacity: capacity)
        guard twoColumns, !remaining.isEmpty || forceSplit else { return [first] }
        var best = [[Section]]()
        var bestScore = (-1, -1, -1, Int.min, -1)
        for limit in 1...capacity {
            var rest = sections
            let left = take(&rest, capacity: limit)
            guard let end = left.last else { continue }
            let right = take(&rest, capacity: capacity)
            guard !right.isEmpty else { continue }
            let split = end.group == right.first?.group && end.day == right.first?.day
            let count = height(left) + height(right) - left.count - right.count
            let childFirst = right[0].indices.first.map { model.groups[right[0].group][$0].checkpointIndex != nil } ?? false
            let score = (count, childFirst ? 0 : 1, split ? 0 : 1, -abs(height(left) - height(right)), height(left))
            if score > bestScore {
                bestScore = score
                best = [left, right]
            }
        }
        return best.isEmpty ? [first] : best
    }

    init(_ model: Snapshot, height: CGFloat, now: Date, wide: Bool = false, width: CGFloat? = nil) {
        let formatter = ISO8601DateFormatter()
        let base = formatter.date(from: model.date + "T12:00:00Z") ?? now
        self.base = base
        stale = !Self.eastern.isDate(base, inSameDayAs: now)
        let today = model.groups[1]
        suggestionCount = model.appearance?.hideSuggestions == true ? 0 : model.suggestionCount ?? 0
        families = model.groups.map { rows in
            var families = [Int: Family]()
            for (index, row) in rows.enumerated() where row.checkpointIndex == nil {
                if let total = row.foldedTotal {
                    families[index] = Family(title: row.title, done: row.foldedDone ?? 0, total: total)
                    continue
                }
                let children = rows.dropFirst(index + 1).prefix { $0.checkpointIndex != nil }
                guard !children.isEmpty else { continue }
                families[index] = Family(title: row.title, done: children.filter(\.done).count, total: children.count)
            }
            return families
        }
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
        let offsets = Self.pageOffsets(today, size: pageSize)
        let index = today.indices.contains(offset) ? offsets.lastIndex(where: { $0 <= offset }) ?? 0 : 0
        page = index + 1
        pageCount = offsets.count
        let end = page == pageCount ? today.count : offsets[page]
        pageURL = model.pageURL(wide: wide, start: page == pageCount ? 0 : end)
        let slice = Array(offsets[index]..<end)
        remainingToday = today.count - end
        var sections = [Section(group: 1, day: model.date, indices: slice)]
        // A family moved to the next page can leave a gap. Don't fill it with later dates.
        if remainingToday == 0 {
            let future = Dictionary(grouping: days[2].indices) { days[2][$0] }
            let dated = future.keys.filter { !$0.isEmpty }.sorted()
            for day in dated + [""] {
                if let rows = future[day] { sections.append(Section(group: 2, day: day, indices: rows)) }
            }
            if !days[0].isEmpty {
                let day = days[0].allSatisfy { $0 == yesterday } ? yesterday : ""
                sections.append(Section(group: 0, day: day, indices: Array(days[0].indices)))
            }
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

        var result = Self.fit(sections, capacity: capacity, twoColumns: twoColumns, forceSplit: preference == .double, model: model)
        // Prefer open work and upcoming appointments only when the final day is cut off.
        if let last = result.last?.last, let full = sections.first(where: { $0.group == last.group && $0.day == last.day }) {
            let group = last.group
            let count = result.flatMap { $0 }.filter { $0.group == group && $0.day == last.day }.reduce(0) { $0 + $1.indices.count }
            // Keep nested rows attached to their parent when a date is clipped.
            if count < full.indices.count && !full.indices.contains(where: { model.groups[group][$0].checkpointIndex != nil }) {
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
        // Allocate spare height only after fitting the agenda. Long titles never displace a task.
        let fullWidth = wide && result.count == 1
        let columnWidth = ((width ?? (wide ? 668 : 308)) - (result.count == 2 ? 22 : 0)) / CGFloat(result.count)
        var wrapping = Set<[Int]>()
        var spacing: CGFloat = 30
        for column in result {
            let units = CGFloat(Self.height(column))
            var spare = room - units * 23
            var extra: CGFloat = 0
            for section in column {
                for index in section.indices where spare >= Self.extraLine {
                    let item = model.groups[section.group][index]
                    let nested = item.checkpointIndex != nil
                    let font = NSFont.systemFont(ofSize: nested ? 14 : fullWidth ? Palette.body : 15)
                    let titleWidth = (item.title as NSString).size(withAttributes: [.font: font]).width
                    var available = columnWidth - 27 - (nested ? 27 : 0)
                    if families[section.group][index] != nil { available -= item.foldedTotal == nil ? 27 : 50 }
                    let label = item.timeLabel(local: model.appearance?.localEvents == true)
                    if !label.isEmpty {
                        let chip = fullWidth ? label : compactRange(label)
                        let detail = NSFont.monospacedDigitSystemFont(ofSize: fullWidth ? Palette.detail : 12, weight: .regular)
                        available -= (chip as NSString).size(withAttributes: [.font: detail]).width + 16
                        if fullWidth && next == [section.group, index] { available -= 44 }
                    }
                    if titleWidth > available {
                        wrapping.insert([section.group, index])
                        spare -= Self.extraLine
                        extra += Self.extraLine
                    }
                }
            }
            spacing = min(spacing, (room - extra) / units)
        }
        self.wrapping = wrapping
        step = spacing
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
                let layout = RowLayout(model, height: bounds.size.height, now: now, wide: wide, width: bounds.size.width)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 0) {
                        Text(label(layout.base, "EEEE") + ", ").fontWeight(.semibold)
                        Text(label(layout.base, wide ? "MMMM d" : "MMM d")).foregroundStyle(accent)
                        Spacer(minLength: 4)
                        if layout.stale {
                            Text("Review day").font(.system(size: 12)).foregroundStyle(palette.muted)
                        }
                        if layout.pageCount > 1 {
                            let pager = HStack(spacing: 3) {
                                Text(layout.pageLabel)
                                Image(systemName: layout.remainingToday > 0 ? "chevron.right" : "arrow.uturn.backward")
                            }.font(.system(size: 13, weight: .medium)).foregroundStyle(accent)
                             .padding(.horizontal, 7).frame(height: 24).contentShape(Rectangle())
                            #if ORGANIZER_WIDGET
                            if let url = layout.pageURL {
                                Link(destination: url) { pager }
                                    .accessibilityLabel("Today page \(layout.page) of \(layout.pageCount), " +
                                                         (layout.remainingToday > 0 ? "show next page" : "Back to start"))
                            }
                            #else
                            pager
                            #endif
                        }
                    }.font(.system(size: wide ? 23 : 18)).lineLimit(1).minimumScaleFactor(0.72).frame(height: RowLayout.header)
                    .overlay(alignment: .bottom) { divider }
                    if layout.spansToday {
                        heading(layout.columns[0][0], layout).frame(height: layout.step)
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

    private var divider: some View {
        Rectangle().fill(palette.line).frame(height: 0.5)
    }

    private func dayColumn(_ sections: [RowLayout.Section], _ layout: RowLayout, _ model: Snapshot, wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(sections.indices, id: \.self) { index in
                let section = sections[index]
                let group = section.group
                if group != 1 || !layout.spansToday {
                    heading(section, layout).frame(height: layout.step)
                        .overlay(alignment: .top) {
                            if index > 0 { divider }
                        }
                }
                ForEach(section.indices, id: \.self) { row in
                    let item = model.groups[group][row]
                    let day = layout.days[group][row]
                    let note = day == section.day ? "" : shortDay(day, base: layout.base)
                    let root = row - ((item.checkpointIndex ?? -1) + 1)
                    let family = layout.families[group][root]
                    let continuing = root != row && section.indices.first == row
                    let wraps = layout.wrapping.contains([group, row])
                    task(item, note: note, wide: wide, isNext: layout.next == [group, row],
                         family: family, continuing: continuing, wraps: wraps)
                        .frame(height: layout.step + (wraps ? RowLayout.extraLine : 0))
                }
            }
        }
    }

    private func shortDay(_ day: String, base: Date) -> String {
        guard let date = ISO8601DateFormatter().date(from: day + "T12:00:00Z") else { return "" }
        return label(date, abs(date.timeIntervalSince(base)) <= 604800 ? "EEE" : "MMM d")
    }

    private func heading(_ section: RowLayout.Section, _ layout: RowLayout) -> some View {
        let date = ISO8601DateFormatter().date(from: section.day + "T12:00:00Z")
        let weekday = date.map { label($0, "EEEE") } ?? "No date"
        let today = section.group == 1
        let title = today ? (layout.stale ? "Saved day" : "Today") + " · " + weekday
            : section.group == 0 ? (date == nil || layout.stale ? "Earlier" : "Yesterday") : weekday
        return HStack(spacing: 6) {
            if today {
                Circle().fill(accent).frame(width: 6, height: 6)
                    .background(Circle().fill(accent.opacity(0.16)).padding(-3))
            }
            Text(title).fontWeight(.semibold).foregroundStyle(today ? palette.ink : palette.muted).layoutPriority(1)
            if today && layout.showSuggestions {
                Link(destination: Snapshot.suggestionsURL) {
                    Text("Suggested · \(layout.suggestionCount)")
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(accent)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 5))
                        .frame(height: 22).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Review \(layout.suggestionCount) suggestions")
            } else if section.indices.isEmpty { Text("No tasks").foregroundStyle(palette.muted) }
            Spacer(minLength: 2)
            if let date {
                Text(label(date, "MMM d")).font(.system(size: 12)).foregroundStyle(palette.muted).fixedSize()
            }
            let plus = Image(systemName: "plus").font(.system(size: 11, weight: .semibold))
                .foregroundStyle(today ? accent : palette.muted)
                .frame(width: 22, height: 22)
                .background(Circle().fill(accent.opacity(today ? 0.1 : 0))).contentShape(Rectangle())
            #if ORGANIZER_WIDGET
            Link(destination: CaptureTarget(group: section.group, day: section.day).url) { plus }
                .buttonStyle(.plain).accessibilityLabel("Add task to " + title + " " + section.day)
            #else
            plus
            #endif
        }.font(.system(size: 13)).lineLimit(1).minimumScaleFactor(0.85).offset(y: 1)
    }

    private func checkbox(done: Bool, partial: Bool, nested: Bool) -> some View {
        let size: CGFloat = nested ? 14 : 16
        let shape = RoundedRectangle(cornerRadius: 4)
        return ZStack {
            if done || partial {
                shape.fill(accent)
                Image(systemName: partial ? "minus" : "checkmark")
                    .font(.system(size: nested ? 9 : 11, weight: .bold)).foregroundStyle(palette.background)
            } else {
                shape.strokeBorder(palette.muted.opacity(0.8), lineWidth: 1.2)
            }
        }.frame(width: size, height: size).frame(width: 22, height: 22).contentShape(Rectangle())
    }

    private func task(_ item: Snapshot.Item, note: String, wide: Bool, isNext: Bool,
                      family: RowLayout.Family?, continuing: Bool, wraps: Bool) -> some View {
        let nested = item.checkpointIndex != nil
        let context = nested ? family.map { $0.title + ", checkpoint: " } ?? "" : ""
        let progress = nested ? "" : family.map { ", \($0.done) of \($0.total) checkpoints complete. Toggle all." } ?? ""
        return HStack(spacing: 5) {
            let check = checkbox(done: item.done, partial: !nested && family?.partial == true, nested: nested)
            if let destination = item.completionURL {
                Link(destination: destination) { check }
                    .buttonStyle(.plain)
                    .accessibilityLabel((item.done ? "Reopen " : "Complete ") + context + item.title + progress)
            } else { check }
            if !note.isEmpty {
                Text(note).font(.system(size: 12, weight: .medium)).foregroundStyle(palette.muted).fixedSize()
            }
            let title = HStack(spacing: 3) {
                if continuing, let family {
                    Text(verbatim: family.title + " ›").foregroundStyle(palette.muted)
                        .font(.system(size: 12)).truncationMode(.middle)
                        .frame(width: wide ? 135 : 70, alignment: .leading).layoutPriority(2)
                }
                Text(verbatim: item.title).font(.system(size: nested ? 14 : wide ? Palette.body : 15))
                    .foregroundStyle(item.done ? accent : palette.ink).minimumScaleFactor(wraps ? 0.92 : 1).layoutPriority(1)
            }.lineLimit(wraps ? 2 : 1).frame(maxWidth: .infinity, minHeight: 22, alignment: .leading).contentShape(Rectangle())
            if let url = item.editorURL {
                Link(destination: url) { title }.buttonStyle(.plain).accessibilityLabel("Edit " + context + item.title)
            } else { title }
            if !nested, let family, let url = item.disclosureURL {
                let folded = item.foldedTotal != nil
                Link(destination: url) {
                    HStack(spacing: 4) {
                        if folded { Text("\(family.done)/\(family.total)").font(.system(size: 11)).monospacedDigit() }
                        Image(systemName: folded ? "chevron.right" : "chevron.down").font(.system(size: 10, weight: .semibold))
                    }.foregroundStyle(palette.muted).padding(.horizontal, 4)
                        .frame(minWidth: 22, minHeight: 22).contentShape(Rectangle())
                }.buttonStyle(.plain).fixedSize()
                    .accessibilityLabel((folded ? "Expand " : "Collapse ") + item.title + ", \(family.done) of \(family.total) complete")
            }
            if !item.time.isEmpty || item.event != nil {
                timeChip(item, wide: wide, isNext: isNext)
            }
        }.padding(.leading, nested && !continuing ? 27 : 0)
    }

    @ViewBuilder
    private func timeChip(_ item: Snapshot.Item, wide: Bool, isNext: Bool) -> some View {
        let time = item.timeLabel(local: snapshot?.appearance?.localEvents == true)
        let shown = wide ? (isNext ? "Next · " : "") + time : compactRange(time)
        let chip = Text(verbatim: shown)
            .font(.system(size: wide ? Palette.detail : 12, weight: isNext ? .semibold : .regular))
            .monospacedDigit().foregroundStyle(isNext || item.event != nil ? accent : palette.muted)
            .lineLimit(1).minimumScaleFactor(0.85)
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(isNext ? accent.opacity(0.12) : palette.panel, in: RoundedRectangle(cornerRadius: 4))
            .frame(maxWidth: wide ? 260 : 148, alignment: .trailing)
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel((isNext ? "Next appointment, " : "") + time)
        if let url = item.event?.destination {
            Link(destination: url) { chip.frame(height: 22).contentShape(Rectangle()) }.buttonStyle(.plain)
        } else { chip }
    }
}
