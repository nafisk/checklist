import Foundation
import CryptoKit

// Keep internal IDs and deleted rows out of the widget. A token binds a tap to one rendered task.
struct Snapshot: Codable {
    static let supportPath = "Library/Application Support/Stand-up Checklist"
    static let kind = "local.nafis.organizer.standup.widget"
    struct Item: Codable {
        let title: String
        let done: Bool
        let day: String
        let time: String
        var event: CalendarEvent?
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

    static func filtered(_ state:[String:Any]) throws -> Snapshot {
        guard let date=state["date"] as? String,let groups=state["groups"] as? [[[Any]]],groups.count==3 else {throw CocoaError(.fileReadCorruptFile)}
        let events = try (state["events"] as? [String:Any]).map {
            try JSONDecoder().decode([String:CalendarEvent].self, from: JSONSerialization.data(withJSONObject: $0))
        }
        return Snapshot(date:date,groups:try groups.map { rows in
            try rows.map { values in
                guard values.count==5,let title=values[0] as? String,let done=values[1] as? Bool,
                      let day=values[2] as? String,let time=values[3] as? String else {throw CocoaError(.fileReadCorruptFile)}
                guard let id=values[4] as? String else {throw CocoaError(.fileReadCorruptFile)}
                var item=Item(title,done,day,time)
                item.event = events?[id]
                let identity=try JSONEncoder().encode([date,id,title,day,time,done ? "1":"0"])
                item.token=Data(SHA256.hash(data:identity)).base64EncodedString()
                return item
            }
        })
    }
}
