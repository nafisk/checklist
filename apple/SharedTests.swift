import Foundation

@main enum SharedTests {
    static func main() throws {
        let vectors = try JSONDecoder().decode([String:[[String]]].self,
            from: Data(contentsOf: URL(fileURLWithPath: "../design/contracts.json")))
        for pair in vectors["clocks"]! { precondition(TaskClock.label(pair[0]) == pair[1]) }
        for pair in vectors["links"]! { precondition((CalendarEvent.canonical(pair[0]) ?? "") == pair[1]) }
        precondition(TaskClock.compact("11:30 AM–12:00 PM") == "11:30–12:00 PM")
        precondition(TaskClock.compact("08:00 AM–08:20 AM EDT") == "08:00–08:20 AM EDT")
        precondition(TaskClock.compact("11:30 PM–12:00 AM") == "11:30 PM–12:00 AM")
        precondition(["11:59","12:00","17:00",""].map(TaskClock.band) == ["Morning","Afternoon","Evening","Flexible"])
        var flexible = SharedList(date: "2026-12-19")
        try flexible.add("Read #habit")
        let flexibleID = flexible.groups[1][0].id
        try flexible.add("Call", time: "12:00")
        try flexible.schedule(flexibleID, time: "08:00-08:20")
        precondition(flexible.agenda(in: 1).first?.title.taskTitle == "Read")
        do { try flexible.schedule(flexibleID, time: "08:30"); fatalError("Overwrote scheduled task") } catch ListIssue.changed {}
        var schedule = SharedList(date: "2026-12-19")
        schedule.groups[2] = [
            TaskRow(title: "Undated", day: "", time: "7 AM"),
            TaskRow(title: "Later day", day: "Mon", time: "7 AM"),
            TaskRow(title: "Flexible", day: "Sun"),
            TaskRow(title: "Afternoon", day: "Sun", time: "1 PM"),
            TaskRow(title: "Done", day: "2026-12-20", done: true, time: "9 AM"),
            TaskRow(title: "Break", day: "Sun", time: "09:00-09:30", isBreak: true)
        ]
        let originalIDs = schedule.activeIDs
        precondition(schedule.agenda(in: 2).map(\.title) == ["Done","Break","Afternoon","Flexible","Later day","Undated"])
        precondition(schedule.activeIDs == originalIDs)
        var agenda = SharedList(date: SharedList.today())
        try agenda.add("Break", time: "09:30-09:45", isBreak: true)
        try agenda.add("Break", time: "10:00-10:30")
        agenda = try SharedList.read(agenda.encoded())
        precondition(agenda.groups[1][0].isBreak && !agenda.groups[1][1].isBreak)
        do { try agenda.toggle(agenda.groups[1][0].id); preconditionFailure() } catch ListIssue.invalid {}
        for bad in ["", "09:00", "11:00-10:00", "11:00-11:00", "23:00-00:15"] {
            do { try agenda.add("Invalid break", time: bad, isBreak: true); preconditionFailure() } catch ListIssue.invalid {}
        }
        try agenda.startLocalDay(now: SharedList.eastern.date(byAdding: .day, value: 1, to: Date())!)
        precondition(agenda.groups[0].count == 1 && agenda.groups[0][0].isBreak && agenda.groups[1].count == 1)
        let dst = SharedList(date: "2026-03-08")
        _ = try SharedList.read(dst.encoded())
        precondition(SharedList.resolvedDay("Sun",group:2,base:"2026-03-07") == dst.date)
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
        linked.groups[1][0].checkpoints = [Checkpoint(id: "produce", title: "Pick a variety", done: false)]
        try linked.toggle("produce")
        precondition(linked.groups[1][0].done && linked.groups[1][0].checkpoints[0].done)
        linked.groups[1][0].checkpoints.append(Checkpoint(id: "wash", title: "Wash fruit", done: false))
        precondition(!linked.groups[1][0].done)
        try linked.toggle("wash")
        precondition(linked.groups[1][0].done)
        try linked.toggle("produce")
        precondition(!linked.groups[1][0].done && linked.groups[1][0].checkpoints[1].done)
        try linked.toggle(id)
        precondition(linked.groups[1][0].checkpoints.allSatisfy(\.done))
        try linked.toggle(id)
        precondition(!linked.groups[1][0].checkpoints.contains(where: \.done))
        try linked.toggle(id)
        let legacyCheckpoint = #"["Task",false,"","","old",[{"id":"a","title":"Step","done":true}]]"#
        var decoded = try JSONDecoder().decode(TaskRow.self, from: Data(legacyCheckpoint.utf8))
        precondition(decoded.done)
        decoded.checkpoints.removeAll()
        precondition(decoded.done)
        decoded.setDone(false)
        precondition(!decoded.done)
        let restored = try SharedList.read(JSONEncoder().encode(linked))
        precondition(restored.groups[1][0].checkpoints == linked.groups[1][0].checkpoints)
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
        precondition(timed.label(for:"2 PM",day:"2026-12-20",local:true)=="02:00 PM · Check event")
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
        var legacy = SharedList(date: "2026-12-19")
        legacy.groups[0] = [TaskRow(title:"Past",day:"Fri",done:true),TaskRow(title:"Carry",day:"Sat")]
        legacy.groups[2] = [TaskRow(title:"Tomorrow",day:"Sun"),TaskRow(title:"Later",day:"")]
        try legacy.startLocalDay(now: ISO8601DateFormatter().date(from:"2026-12-20T14:00:00Z")!)
        precondition(legacy.groups[0].first?.day == "2026-12-18")
        precondition(legacy.groups[1].map(\.title) == ["Carry","Tomorrow"] && legacy.groups[2].first?.day == "")
        var gate = RefreshGate()
        precondition(gate.begin())
        precondition(!gate.requestRefresh() && !gate.requestRefresh())
        precondition(gate.finish() && gate.begin() && !gate.finish())
        try added.bytes.write(to: dir.appendingPathComponent("local.json"))
        let damaged = Data("broken".utf8)
        try damaged.write(to: store.cache)
        let recovered = try store.disconnect()
        precondition(recovered.bytes == added.bytes)
        let backups = try FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil)
        let copy = try Data(contentsOf: backups.first { $0.lastPathComponent.hasPrefix("damaged-") }!)
        precondition(copy == damaged)
        var invalid = try added.list
        invalid.groups[0] = invalid.groups[1]
        do {
            _ = try SharedList.read(JSONEncoder().encode(invalid))
            fatalError("Duplicate ID accepted")
        } catch ListIssue.invalid {}
        print("PASS: shared JSON, local persistence, stale widget actions, duplicate IDs and coordinated writes")
    }
}
