import Foundation

@main enum SharedTests {
    static func main() throws {
        for (source, expected) in [("13:00","1 PM"),("11:30–12 PM","11:30 AM–12 PM"),
                                   ("9:00 AM - 10:15 AM","9 AM–10:15 AM"),("2 hours","2 hours"),("","")] {
            precondition(TaskClock.label(source)==expected)
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("standup.json")
        let store = MobileStore(folder: dir)
        let local = try store.read()
        let added = try store.edit(token: local.token) { try $0.add("Buy apples") }
        let id = try added.list.groups[1][0].id
        let event = CalendarEvent(url:"https://calendar.google.com/calendar/event?eid=example",day:SharedList.today(),time:"9 AM")
        var linked = try added.list
        linked.events = [id:event]
        try linked.toggle(id)
        let restored = try SharedList.read(JSONEncoder().encode(linked))
        precondition(restored.events?[id]==event && restored.groups[1][0].done)
        for bad in ["file:///private/test","https://calendar.google.com@invalid.example/calendar/event?eid=example",
                    "https://calendar.google.com/calendar/event?eid=foo#bar", "https://calendar.google.com/calendar/settings"] {
            precondition(CalendarEvent(url:bad,day:SharedList.today(),time:"").destination==nil)
        }
        let source = "https://www.google.com/calendar/event?action=VIEW&eid=example&ctz=America/New_York&authuser=0&tok=dummy"
        precondition(CalendarEvent.canonical(source) == event.url)
        precondition(CalendarEvent.canonical(source + "&eid=two") == nil)
        precondition(CalendarEvent.canonical("https://calendar.google.com/calendar/u/0/r/eventedit/test?tok=dummy") ==
                     "https://calendar.google.com/calendar/r/eventedit/test")
        let timestamp = Int(ISO8601DateFormatter().date(from:"2026-12-19T19:00:00Z")!.timeIntervalSince1970)
        let timed = CalendarEvent(url:source,day:"2026-12-19",time:"2 PM",start:timestamp,end:timestamp+1800)
        precondition(timed.valid && timed.label(for:"2 PM",day:timed.day,local:true).contains("–"))
        precondition(timed.label(for:"2 PM",day:"2026-12-20",local:true)=="Check event")
        let complete = try store.edit(token: added.token) { try $0.toggle(id) }
        let readback = try store.read().list
        precondition(readback.groups[1][0].done && readback.revision == 2)
        do {
            _ = try store.edit(token: added.token) { try $0.toggle(id) }
            fatalError("Repeated activation accepted")
        } catch ListIssue.changed {}
        try local.bytes.write(to: file)
        try CoordinatedList.replace(file, expected: local.bytes, with: added.bytes)
        do {
            try CoordinatedList.replace(file, expected: local.bytes, with: complete.bytes)
            fatalError("Stale file accepted")
        } catch ListIssue.changed {}
        let saved = try CoordinatedList.read(file)
        precondition(saved == added.bytes)
        var old = try added.list
        old.date = "2000-01-01"
        old.groups[1][0].day = old.date
        try old.startLocalDay()
        precondition(old.groups[1][0].day == SharedList.today())
        var invalid = try added.list
        invalid.groups[0] = invalid.groups[1]
        do {
            _ = try SharedList.read(JSONEncoder().encode(invalid))
            fatalError("Duplicate ID accepted")
        } catch ListIssue.invalid {}
        print("PASS: shared JSON, local persistence, stale widget actions, duplicate IDs and coordinated writes")
    }
}
