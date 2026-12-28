import Foundation
import CryptoKit

// Keep internal IDs and deleted rows out of the widget. A token binds a tap to one rendered task.
struct Snapshot: Codable {
    static let supportPath = SharedList.macSupportPath
    static let kind = "local.nafis.organizer.standup.widget"
    struct Item: Codable {
        let title: String
        let done: Bool
        let day: String
        let time: String
        var isBreak: Bool?
        var event: CalendarEvent?
        var effectiveDay: String?
        // Positions are used only on a freshly generated snapshot after matching a tap token.
        var taskIndex: Int?
        var checkpointIndex: Int?
        var token: String?
        var actionID: UUID?
        // Folded rows retain the aggregate, but the hidden steps consume no page space.
        var foldedTotal: Int?
        var foldedDone: Int?
        var disclosureURL: URL? {
            let action = foldedTotal == nil ? "collapse" : "expand"
            return actionID.flatMap { URL(string: "nafis-standup://" + action + "/" + $0.uuidString) }
        }
        var scheduleURL: URL? {
            guard checkpointIndex == nil, time.isEmpty, isBreak != true else { return nil }
            return actionID.flatMap { URL(string: "nafis-standup://schedule/" + $0.uuidString) }
        }
        var editorURL: URL? {
            actionID.flatMap { URL(string: "nafis-standup://edit/" + $0.uuidString) }
        }
        var completionURL: URL? {
            guard isBreak != true else { return nil }
            return actionID.flatMap {URL(string:"nafis-standup://check/"+$0.uuidString)}
        }
        init(_ title: String, _ done: Bool=false, _ day: String="", _ time: String="") {
            self.title=title;self.done=done;self.day=day;self.time=time
        }
    }
    // Only the disposable widget cache remembers a page, separately for each size.
    var pageStarts: [String: Int]?
    func pageURL(wide: Bool, start: Int) -> URL? {
        guard groups.count == 3, groups[1].indices.contains(start),
              let id = groups[1][start].actionID else { return nil }
        return URL(string: "nafis-standup://page/" + (wide ? "wide/" : "large/") + id.uuidString)
    }

    mutating func turnPage(_ url: URL) -> Bool {
        guard groups.count == 3 else { return false }
        let wide = url.pathComponents.dropFirst().first == "wide"
        guard let start = groups[1].indices.first(where: { pageURL(wide: wide, start: $0) == url }) else {
            return false
        }
        if pageStarts == nil { pageStarts = [:] }
        pageStarts?[wide ? "wide" : "large"] = start
        return true
    }

    static let suggestionsURL = URL(string: "nafis-standup://suggestions")!
    var suggestionCount: Int?
    var appearance: Appearance?
    var selectionID: UUID?
    let date: String
    var groups: [[Item]]
    var total: Int {groups.joined().filter { $0.isBreak != true }.count}
    var done: Int {groups.joined().filter(\.done).count}
    static let sample = Snapshot(date: "2026-12-19", groups: [
        [
            Item("Shared the weekly notes", true),
            Item("Returned library books", true)
        ],
        [
            Item("Planned meals for the week", true),
            Item("Review the project timeline", false, "", "11 AM"),
            Item("Pick up groceries"),
            Item("Book a bike tune-up")
        ],
        [
            Item("Walk by the lake", false, "Sun", "9 AM"),
            Item("Team check-in", false, "Mon", "10 AM"),
            Item("Dentist appointment", false, "Tue", "3:15 PM"),
            Item("Water the plants", false, "Wed"),
            Item("Renew the parking permit", false, "Thu")
        ]
    ])

    // A tap is valid across unrelated edits, but not a change to this row or its event.
    private struct Identity: Encodable {
        let date: String
        let section: Int
        let task: TaskRow
        let event: CalendarEvent?
        let checkpoint: Checkpoint?
        let checkpointEvents: [String: CalendarEvent]?
    }

    static func filtered(_ list: SharedList, collapsed: Set<String> = []) throws -> Snapshot {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let groups = try list.groups.enumerated().map { section, rows in
            var items = [Item]()
            for (index, row) in rows.enumerated() {
                // Parent taps affect every checkpoint, so validate the whole row.
                // Child taps must survive a sibling changing the aggregate status.
                var parent = row
                parent.checkpoints = []
                parent.setDone(false)
                var linked = [String: CalendarEvent]()
                for step in row.checkpoints { linked[step.id] = list.events?[step.id] }
                func token(_ step: Checkpoint?) throws -> String {
                    let key = Identity(date: list.date, section: section, task: step == nil ? row : parent,
                                       event: list.events?[step?.id ?? row.id], checkpoint: step,
                                       checkpointEvents: step == nil && !linked.isEmpty ? linked : nil)
                    return Data(SHA256.hash(data: try encoder.encode(key))).base64EncodedString()
                }
                var item = Item(row.title, row.done, row.day, row.time)
                if row.isBreak { item.isBreak = true }
                item.taskIndex = index
                item.event = list.events?[row.id]
                if item.event != nil {
                    item.effectiveDay = SharedList.resolvedDay(row.day, group: section, base: list.date)
                }
                item.token = try token(nil)
                if !row.checkpoints.isEmpty && collapsed.contains(row.id) {
                    item.foldedTotal = row.checkpoints.count
                    item.foldedDone = row.checkpoints.filter(\.done).count
                    items.append(item)
                    continue
                }
                items.append(item)
                for (offset, step) in row.checkpoints.enumerated() {
                    var child = Item(step.title, step.done, row.day, step.time ?? "")
                    child.event = linked[step.id]
                    if child.event != nil {
                        child.effectiveDay = SharedList.resolvedDay(row.day, group: section, base: list.date)
                    }
                    child.taskIndex = index
                    child.checkpointIndex = offset
                    child.token = try token(step)
                    items.append(child)
                }
            }
            return items
        }
        return Snapshot(date: list.date, groups: groups)
    }
}

// A dated widget link only preselects a day. Saving still requires the editor form.
struct CaptureTarget {
    let group: Int
    let day: String

    init(group: Int, day: String = "") {
        self.group = group
        self.day = day
    }

    var url: URL {
        let suffix = group == 2 && !day.isEmpty ? "/" + day : ""
        return URL(string: "nafis-standup://capture/\(group)" + suffix)!
    }

    init?(url: URL) {
        let parts = url.pathComponents
        guard (2...3).contains(parts.count), let group = Int(parts[1]), (0...2).contains(group) else { return nil }
        let day = parts.count == 3 ? parts[2] : ""
        if !day.isEmpty {
            guard group == 2, day.count == 10,
                  let date = ISO8601DateFormatter().date(from: day + "T12:00:00Z"),
                  SharedList.today(date) == day else { return nil }
        }
        self.init(group: group, day: day)
        guard self.url.absoluteString == url.absoluteString else { return nil }
    }
}
