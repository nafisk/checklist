import AppKit

enum ProposalTests {
    @MainActor static func run() async throws {
        umask(0o077)
        _ = NSApplication.shared
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: home) }
        let store = ChecklistStore(home: home)
        try testSuggestions(ChecklistStore(home: home.appendingPathComponent("suggestion-test")))
        let now = Date()
        let date = SharedList.today(now)
        let yesterday = SharedList.eastern.date(byAdding: .day, value: -1, to: now)!
        let list = try store.select(store.local, action: .create(yesterday), expected: nil)
        let original = try store.read(list)
        func payload(_ bytes: Data, _ changes: [[String: Any]]) throws -> Data {
            var base = try JSONSerialization.jsonObject(with: Proposal.base(bytes, selection: list)) as! [String: Any]
            base.removeValue(forKey: "groups")
            base.removeValue(forKey: "savedDate")
            base["agent"] = "Example assistant"
            base["changes"] = changes
            return try JSONSerialization.data(withJSONObject: base)
        }
        var sample = SharedList(date: date)
        let task = TaskRow(title:"Legacy\ntitle",day:"2026-12-22",time:"2 PM")
        sample.groups[1] = [task]
        sample.events = [task.id: CalendarEvent(url:"https://calendar.google.com/calendar/event?eid=id",day:task.day,time:task.time)]
        let input = try sample.encoded()
        let completion: [String:Any] = ["op":"complete","id":task.id,"done":true]
        let checkedTask = try Proposal(payload(input,[completion]),selection:list,before:input)
        let completed = try SharedList.read(checkedTask.result)
        var expected = task
        expected.setDone(true)
        precondition(completed.groups[1] == [expected] && completed.events == sample.events)
        func rejects(_ run: () throws -> Void) {
            do { try run(); fatalError("Invalid proposal accepted") } catch {}
        }
        let lunch = TaskRow(title: "Lunch", day: date, time: "12:00-12:40")
        let convert: [String: Any] = ["op":"set", "id":lunch.id, "title":lunch.title, "day":date,
                                      "time":lunch.time, "done":false, "kind":"break"]
        var day = SharedList(date: date)
        day.groups[1] = [TaskRow(title:"Notes", day:date), lunch, TaskRow(title:"Review", day:date)]
        func conversion(_ listData: SharedList, _ edits: [[String: Any]]) throws -> Proposal {
            let bytes = try listData.encoded()
            return try Proposal(payload(bytes, edits), selection:list, before:bytes)
        }
        let converted = try conversion(day, [convert])
        var result = try SharedList.read(converted.result)
        var expectedGroups = day.groups
        expectedGroups[1][1] = TaskRow(title:lunch.title, day:date, time:lunch.time, id:lunch.id, isBreak:true)
        precondition(result.groups == expectedGroups && converted.changes.count == 1)
        precondition(converted.changes[0].contains("Today · Open") && converted.changes[0].contains("Today · Break"))
        let snapshot = try Snapshot.filtered(result)
        precondition(snapshot.total == 2 && snapshot.groups[1][1].isBreak == true)
        rejects { try result.toggle(lunch.id) }
        var reverse = convert
        reverse.removeValue(forKey: "kind")
        rejects { _ = try conversion(result, [reverse]) }
        try result.startLocalDay(now: SharedList.eastern.date(byAdding:.day, value:1, to:now)!)
        precondition(result.groups[0].map(\.id) == [lunch.id] && result.groups[1].count == 2)
        for (key,value) in ["title":"Rename", "day":"2099-01-01", "time":"12:00-12:45"] {
            var altered = convert
            altered[key] = value
            rejects { _ = try conversion(day, [altered]) }
        }
        var unsafe = day
        unsafe.groups[1][1].setDone(true)
        rejects { _ = try conversion(unsafe, [convert]) }
        unsafe = day
        unsafe.events = [lunch.id:CalendarEvent(url:"https://calendar.google.com/calendar/event?eid=example", day:date, time:lunch.time)]
        rejects { _ = try conversion(unsafe, [convert]) }
        unsafe = day
        unsafe.groups[1][1].checkpoints = [Checkpoint(id:"part",title:"Prep",done:false)]
        rejects { _ = try conversion(unsafe, [convert]) }
        unsafe = day
        unsafe.groups[1][1].time = "12:40-12:00"
        var invalid = convert
        invalid["time"] = unsafe.groups[1][1].time
        rejects { _ = try conversion(unsafe, [invalid]) }
        let add: [String: Any] = ["op":"add", "title":"Plan <notes>", "done":false, "day":date, "time":"9 AM"]
        let raw = try payload(original, [add,add])
        try store.stage(raw, selection: list)
        rejects { try store.stage(raw, selection: list) }
        func capture(_ alert: NSAlert, as name: String) {
            guard CommandLine.arguments.count == 3 else { return }
            let url = URL(fileURLWithPath: CommandLine.arguments[2]).appendingPathComponent(name)
            alert.layout()
            guard let view = alert.window.contentView else { fatalError("Missing alert content") }
            view.layoutSubtreeIfNeeded()
            guard let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
                fatalError("Cannot capture the alert frame")
            }
            view.cacheDisplay(in: view.bounds, to: image)
            // The alert's translucent backdrop normally comes from the desktop.
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
            view.effectiveAppearance.performAsCurrentDrawingAppearance {
                NSColor.windowBackgroundColor.setFill()
                view.bounds.fill(using: .destinationOver)
            }
            NSGraphicsContext.restoreGraphicsState()
            guard let png = image.representation(using: .png, properties: [:]) else {
                fatalError("Could not encode alert PNG")
            }
            do { try png.write(to: url, options: .atomic) }
            catch { fatalError("Cannot save alert snapshot: \(error)") }
        }
        func display(_ snapshot: Data, _ button: NSApplication.ModalResponse) -> ReviewUI {
            ReviewUI(store: store, selection: list, snapshot: snapshot, answer: { alert in
                guard let scroll = alert.accessoryView as? NSScrollView, scroll.hasVerticalScroller,
                      let text = scroll.documentView as? NSTextView else { fatalError("Missing review") }
                if button == .alertThirdButtonReturn {
                    precondition(text.string.contains("Updated"))
                } else {
                    precondition(text.string.components(separatedBy: "Plan <notes>").count == 3)
                }
                if button == .alertSecondButtonReturn { capture(alert, as: "review.png") }
                return button
            })
        }
        let later = try await display(original, .alertFirstButtonReturn).review()
        let unchanged = try store.read(list)
        precondition(!later && original == unchanged)
        let approved = try await display(original, .alertSecondButtonReturn).review()
        let after = try store.read(list)
        let state = try checked(after)
        let rows = (state["groups"] as! [[[Any]]])[1]
        precondition(approved && rows.count == 2 && state["date"] as? String == date)
        precondition(rows[0][4] as! String != rows[1][4] as! String)
        precondition(!fm.fileExists(atPath: store.inbox(list).path))
        rejects { try store.stage(raw, selection: list) }
        var edit = add
        edit["op"] = "set"
        edit["id"] = rows[1][4]
        edit["title"] = "Updated"
        edit["done"] = true
        edit["day"] = "2099-12-31"
        edit["time"] = "3 PM"
        var withSteps = try SharedList.read(after)
        let step = Checkpoint(id: "step-one", title: "Retain this step", done: true)
        let pendingStep = Checkpoint(id: "step-two", title: "Pending", done: false)
        withSteps.groups[1][1].checkpoints = [step, pendingStep]
        let source = try withSteps.encoded()
        let moved = try Proposal(payload(source, [edit]), selection: list, before: source)
        let movedList = try SharedList.read(moved.result)
        precondition(movedList.groups[2][0].checkpoints.map(\.done) == [true, true])
        var rename = edit
        rename["done"] = false
        let renamed = try Proposal(payload(source, [rename]), selection: list, before: source)
        let partial = try SharedList.read(renamed.result)
        precondition(partial.groups[2][0].checkpoints == [step, pendingStep])
        withSteps.groups[1][0].checkpoints = [step]
        rejects { _ = try SharedList.read(withSteps.encoded()) }
        let changes = try payload(after, [edit])
        let preview = try Proposal(changes, selection: list, before: after)
        let candidate = try checked(preview.result)["groups"] as! [[[Any]]]
        precondition(candidate[1].count == 1 && candidate[2][0][1] as! Bool)
        precondition(candidate[2][0][4] as! String == rows[1][4] as! String)
        for key in ["id", "op", "done", "day", "unexpected"] {
            var bad = edit
            bad[key] = "invalid"
            rejects { try store.stage(payload(after, [bad]), selection: list) }
        }
        rejects { try store.stage(payload(after, [edit, edit]), selection: list) }
        rejects { _ = try Proposal(changes, selection: Selection(list.file), before: after) }
        rejects { _ = try Proposal(changes, selection: list, before: after, now: SharedList.eastern.date(byAdding: .day, value: 1, to: now)!) }
        var stale = state
        stale["date"] = SharedList.today(yesterday)
        let older = try JSONSerialization.data(withJSONObject: stale)
        rejects { _ = try Proposal(payload(older, [add]), selection: list, before: older) }
        try store.stage(changes, selection: list)
        let replacement = try payload(after, [add])
        let inbox = store.inbox(list)
        let versionsBefore = try store.versions(list)
        try replacement.write(to: inbox, options: .atomic)
        do {
            try store.save(preview.result, replacing: after, selection: list, source: .approval(preview))
            fatalError("Accepted a replaced proposal")
        } catch StorageError.changed {}
        guard try store.read(list) == after, try Data(contentsOf: inbox) == replacement,
              try store.versions(list) == versionsBefore else { throw InvalidState() }
        try changes.write(to: inbox, options: .atomic)
        let rejected = try await display(after, .alertThirdButtonReturn).review()
        let retained = try store.read(list)
        precondition(!rejected && retained == after)
        try store.stage(changes, selection: list)
        var second = edit
        second["id"] = rows[0][4]
        _ = try Proposal(payload(older, [edit, second]), selection: list, before: older)
        let staleUI = ReviewUI(store: store, selection: list, snapshot: original, answer: { _ in
            fatalError("Stale editor offered to discard valid proposal")
        })
        do { _ = try await staleUI.review(); fatalError("Outdated review") } catch StorageError.changed {}
        do { _ = try await staleUI.history(); fatalError("Outdated restore") } catch StorageError.changed {}
        let badFile = store.historyFolder(list).appendingPathComponent("broken.json")
        try Data("broken".utf8).write(to: badFile)
        let restore = ReviewUI(store: store, selection: list, snapshot: after, answer: { alert in
            if alert.accessoryView is NSPopUpButton { return .alertFirstButtonReturn }
            capture(alert, as: "restore.png")
            return .alertSecondButtonReturn
        })
        let restored = try await restore.history()
        let prior = try store.read(list)
        let priorState = try checked(prior)
        precondition(restored && priorState["revision"] as? Int == 2 && priorState["date"] as? String == SharedList.today(yesterday))
        rejects { try store.save(preview.result, replacing: after, selection: list, source: .approval(preview)) }
        try store.discard(changes, selection: list)
        try fm.removeItem(at: badFile)
        let history = try store.versions(list)
        let version = try JSONDecoder().decode(Version.self, from: Data(contentsOf: history.last!))
        precondition(history.count == 2 && version.actor == "Approved proposal · Example assistant" && version.before == original)
        let restoreRecord = try JSONDecoder().decode(Version.self, from: Data(contentsOf: history[0]))
        precondition(restoreRecord.actor == "Restored revision 0" && restoreRecord.before == after)
        var previous = prior
        for revision in 3...33 {
            var next = priorState
            next["revision"] = revision
            let data = try JSONSerialization.data(withJSONObject: next)
            try store.save(data, replacing: previous, selection: list)
            previous = data
        }
        let retainedCount = try store.versions(list).count
        precondition(retainedCount == 30)
        try original.write(to: list.file, options: .atomic)
        try store.save(after, replacing: original, selection: list)
        let latest = try store.versions(list)
        let newest = try JSONDecoder().decode(Version.self, from: Data(contentsOf: latest[0]))
        precondition(newest.before == original && history.allSatisfy(latest.contains) && latest.count == 30)
        print("PASS: private staging, native review, explicit approval, stale and invalid changes, rollover, history and restore")
    }
}
