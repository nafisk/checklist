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
