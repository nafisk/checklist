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
        var event: CalendarEvent?
        var effectiveDay: String?
        var token: String?
        var actionID: UUID?
        var completionURL: URL? {
            actionID.flatMap {URL(string:"nafis-standup://check/"+$0.uuidString)}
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

    var layoutID: UUID?
    func layoutURL(_ choice: ChecklistLayout) -> URL? {
        guard let layoutID, choice != .auto else { return nil }
        return URL(string: "nafis-standup://layout/\(choice.rawValue)/\(layoutID.uuidString)")
    }

    var appearance: Appearance?
    var selectionID: UUID?
    let date: String
    var groups: [[Item]]
    var total: Int {groups.joined().count}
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
    }

    static func filtered(_ list: SharedList) throws -> Snapshot {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let groups = try list.groups.enumerated().map { section, rows in
            try rows.map { row in
                var item = Item(row.title, row.done, row.day, row.time)
                item.event = list.events?[row.id]
                if item.event != nil {
                    item.effectiveDay = SharedList.resolvedDay(row.day, group: section, base: list.date)
                }
                let key = Identity(date: list.date, section: section, task: row, event: item.event)
                item.token = Data(SHA256.hash(data: try encoder.encode(key))).base64EncodedString()
                return item
            }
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
