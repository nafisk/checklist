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

struct WidgetSchedule {
    let days: [[String]]
    let appointments: [[Int: Date]]
    let next: (group: Int, index: Int, time: Date)?

    init(_ model: Snapshot, now: Date) {
        let formatter = ISO8601DateFormatter()
        let calendar = SharedList.eastern
        let days = model.groups.enumerated().map { group, rows in
            var resolved = [String: String]()
            return rows.map { row -> String in
                if let day = resolved[row.day] { return day }
                let day = SharedList.resolvedDay(row.day, group: group, base: model.date)
                resolved[row.day] = day
                return day
            }
        }
        var upcoming: (group: Int, index: Int, time: Date)?
        var appointments = [[Int: Date]](repeating: [:], count: model.groups.count)
        for group in model.groups.indices {
            for (index, item) in model.groups[group].enumerated() {
                let day = days[group][index]
                guard item.isBreak != true, !item.done, item.event?.cancelled != true,
                      item.event?.differs(from: item.time, day: day) != true,
                      let minutes = TaskClock.minutes(item.time)?.first,
                      let date = formatter.date(from: day + "T12:00:00Z"),
                      let time = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: date),
                      time >= now else { continue }
                appointments[group][index] = time
                if time < (upcoming?.time ?? .distantFuture) { upcoming = (group, index, time) }
            }
        }
        self.days = days
        self.appointments = appointments
        next = upcoming
    }

    static func refreshDate(_ model: Snapshot?, now: Date) -> Date {
        let midnight = SharedList.eastern.dateInterval(of: .day, for: now)!.end
        let refresh = min(midnight, now.addingTimeInterval(1800))
        guard let model, model.groups.count == 3, let next = WidgetSchedule(model, now: now).next else { return refresh }
        return min(refresh, next.time.addingTimeInterval(60))
    }
}

struct RowLayout {
    struct Section {
        let group: Int
        let day: String
        var indices: [Int]
        var title: String? = nil
    }

    static let header: CGFloat = 36
    let sections: [Section]
    let step: CGFloat
    static let extraLine: CGFloat = 15
    let wrapping: Set<[Int]>
    let remainingToday: Int
    var pageLabel: String { remainingToday > 0 ? "+\(remainingToday) more" : "Back to start" }
    let page: Int
    let pageCount: Int
    let pageURL: URL?
    let next: [Int]?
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

    // Group a parent and its visible checkpoints before sorting. Indices always refer
    // to the original snapshot, including on a continuation page.
    private static func agenda(_ rows: [Snapshot.Item], grouped: Bool, day: String, capacity: Int) -> [[Section]] {
        let parents = rows.indices.filter { rows[$0].checkpointIndex == nil }
        let families = parents.enumerated().map { position, index in
            let end = position + 1 < parents.count ? parents[position + 1] : rows.count
            return (minutes: TaskClock.minutes(rows[index].time)?.first ?? 1440, range: index..<end)
        }.sorted { $0.minutes < $1.minutes }
        var pages = [[Section]]()
        var page = [Section]()
        var room = capacity
        for family in families {
            let title: String? = switch family.minutes {
            case 1440: "Flexible"
            case _ where !grouped: nil
            case ..<720: "Morning"
            case ..<1020: "Afternoon"
            default: "Evening"
            }
            let heading = title == nil ? 0 : 1
            let cost = family.range.count + (page.last?.title == title ? 0 : heading)
            if cost > room && family.range.count + heading <= capacity && !page.isEmpty {
                pages.append(page)
                page = []
                room = capacity
            }
            for index in family.range {
                if room < 1 + (page.last?.title == title ? 0 : heading) {
                    pages.append(page)
                    page = []
                    room = capacity
                }
                if page.isEmpty || page.last?.title != title {
                    page.append(Section(group: 1, day: day, indices: [], title: title))
                    room -= heading
                }
                page[page.count - 1].indices.append(index)
                room -= 1
            }
        }
        if page.isEmpty { page = [Section(group: 1, day: day, indices: [], title: "No tasks")] }
        pages.append(page)
        return pages
    }

    private static func height(_ sections: [Section]) -> Int {
        sections.reduce(0) { $0 + ($1.title == nil && $1.group == 1 ? 0 : 1) + $1.indices.count }
    }

    init(_ model: Snapshot, height: CGFloat, now: Date, wide: Bool = false, width: CGFloat? = nil) {
        let formatter = ISO8601DateFormatter()
        let base = formatter.date(from: model.date + "T12:00:00Z") ?? now
        self.base = base
        stale = !SharedList.eastern.isDate(base, inSameDayAs: now)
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
        let schedule = WidgetSchedule(model, now: now)
        let days = schedule.days
        self.days = days
        next = schedule.next.map { [$0.group, $0.index] }
        let yesterday = SharedList.today(base.addingTimeInterval(-86400))
        let room = height - Self.header
        let capacity = max(2, Int(room / 23))
        let pages = Self.agenda(today, grouped: model.appearance?.layout == .grouped, day: model.date, capacity: capacity)
        let offset = model.pageStarts?[wide ? "wide" : "large"] ?? 0
        var consumed = 0
        var index = 0
        while index + 1 < pages.count && offset < today.count {
            let count = pages[index].reduce(0) { $0 + $1.indices.count }
            if consumed + count > offset { break }
            consumed += count
            index += 1
        }
        page = index + 1
        pageCount = pages.count
        var result = pages[index]
        let end = consumed + result.reduce(0) { $0 + $1.indices.count }
        pageURL = model.pageURL(wide: wide, start: page == pageCount ? 0 : end)
        remainingToday = today.count - end
        var sections = [Section]()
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
        let appointments = schedule.appointments
        var free = capacity - Self.height(result)
        for var section in sections {
            guard free >= 2 else { break }
            let group = section.group
            let rows = model.groups[group]
            if section.indices.count >= free && !section.indices.contains(where: { rows[$0].checkpointIndex != nil }) {
                section.indices.sort { a, b in
                    if rows[a].done != rows[b].done { return !rows[a].done }
                    return (appointments[group][a] ?? .distantFuture) < (appointments[group][b] ?? .distantFuture)
                }
            }
            section.indices = Array(section.indices.prefix(free - 1))
            result.append(section)
            free -= section.indices.count + 1
        }
        let fullWidth = wide
        let columnWidth = width ?? (wide ? 668 : 308)
        var wrapping = Set<[Int]>()
        var units = CGFloat(Self.height(result))
        var spare = room - units * 23
        var extra: CGFloat = 0
        for section in result {
            for index in section.indices {
                if spare < Self.extraLine && (section.group != 1 || result.last?.group != 0) { break }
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
                    // A long title today takes priority over a clipped past section.
                    if spare < Self.extraLine {
                        result.removeLast()
                        units = CGFloat(Self.height(result))
                        spare = room - units * 23 - extra
                    }
                    wrapping.insert([section.group, index])
                    spare -= Self.extraLine
                    extra += Self.extraLine
                }
            }
        }
        self.sections = result
        self.wrapping = wrapping
        step = min(30, (room - extra) / units)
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
                        if layout.showSuggestions {
                            Link(destination: Snapshot.suggestionsURL) {
                                Text("Suggested · \(layout.suggestionCount)")
                                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(accent)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 5))
                                    .frame(height: 22).contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityLabel("Review \(layout.suggestionCount) suggestions")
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
                        capture(group: 1, day: model.date, title: "Today")
                    }.font(.system(size: wide ? 23 : 18)).lineLimit(1).minimumScaleFactor(0.72).frame(height: RowLayout.header)
                    dayColumn(layout.sections, layout, model, wide: wide)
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
                if group != 1 || section.title != nil {
                    heading(section, layout)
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
                        .overlay(alignment: .top) {
                            if section.title == nil && group == 1 && section.indices.first == row { divider }
                        }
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
        let title = section.title ?? (section.group == 0 ? (date == nil || layout.stale ? "Earlier" : "Yesterday") : weekday)
        return HStack(spacing: 6) {
            Text(title).fontWeight(.semibold).foregroundStyle(palette.muted)
            Spacer(minLength: 2)
            if !today {
                if let date { Text(label(date, "MMM d")).font(.system(size: 12)).foregroundStyle(palette.muted) }
                capture(group: section.group, day: section.day, title: title)
            }
        }.font(.system(size: 13)).lineLimit(1).minimumScaleFactor(0.85)
        .frame(height: layout.step)
        .overlay(alignment: .top) { divider }
    }

    private var divider: some View {
        Rectangle().fill(palette.ink.opacity(0.20)).frame(height: 1)
            .allowsHitTesting(false).accessibilityHidden(true)
    }

    private func capture(group: Int, day: String, title: String) -> some View {
        let today = group == 1
        let plus = Image(systemName: "plus").font(.system(size: 11, weight: .semibold))
            .foregroundStyle(today ? accent : palette.muted)
            .frame(width: 22, height: 22)
            .background(Circle().fill(accent.opacity(today ? 0.1 : 0))).contentShape(Rectangle())
        #if ORGANIZER_WIDGET
        return Link(destination: CaptureTarget(group: group, day: day).url) { plus }
            .buttonStyle(.plain).accessibilityLabel("Add task or break to " + title + " " + day)
        #else
        return plus
        #endif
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
            if item.isBreak == true {
                Image(systemName: "cup.and.saucer").foregroundStyle(palette.muted)
                    .frame(width: 22, height: 22).accessibilityLabel("Break")
            } else if let destination = item.completionURL {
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
                    .foregroundStyle(item.isBreak == true ? palette.muted : item.done ? accent : palette.ink).minimumScaleFactor(wraps ? 0.92 : 1).layoutPriority(1)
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
