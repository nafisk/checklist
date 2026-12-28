import Foundation

enum StoreTests {
    static func run() throws {
        umask(0o077)
        let entitlement = try Data(contentsOf: URL(fileURLWithPath: "widget/Widget.entitlements"))
        let plist = try PropertyListSerialization.propertyList(from: entitlement, format: nil) as? [String: Any]
        let paths = plist?["com.apple.security.temporary-exception.files.home-relative-path.read-only"] as? [String]
        precondition(paths == ["/" + Snapshot.supportPath + "/widget.json"])
        precondition(Snapshot.kind == "local.nafis.organizer.standup.widget")
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: home) }

        let fresh = ChecklistStore(home: home)
        let instant = ISO8601DateFormatter().date(from: "2026-12-20T02:00:00Z")!
        try testDayHistory(home.appendingPathComponent("archive"), instant: instant)
        func rejects(_ operation: () throws -> Void) {
            do { try operation(); fatalError("Unsafe operation succeeded") }
            catch { }
        }
        rejects { _ = try fresh.active() }
        precondition(!fm.fileExists(atPath: fresh.support.path))
        let initial = try fresh.select(fresh.local, action: .create(instant), expected: nil)
        let original = try Data(contentsOf: fresh.local)
        var state = try checked(original)
        precondition(state["date"] as? String == "2026-12-19")
        let attributes = try fm.attributesOfItem(atPath: fresh.local.path)
        precondition(attributes[.posixPermissions] as? Int == 0o600)

        for (key, value) in [("extra", 1 as Any), ("date", "2026-02-31" as Any), ("deleted", ["x","x"] as Any)] {
            var bad = state
            bad[key] = value
            for withEvents in [false,true] {
                if withEvents { bad["events"] = [String:Any]() }
                let data = try JSONSerialization.data(withJSONObject: bad)
                rejects { _ = try checked(data) }
                rejects { _ = try SharedList.read(data) }
            }
        }
        let started = DispatchSemaphore(value: 0)
        let succeeded = DispatchSemaphore(value: 0)
        try fresh.locked {
            DispatchQueue.global().async {
                started.signal()
                try! fresh.locked { _ = succeeded.signal() }
            }
            precondition(started.wait(timeout: .now() + 3) == .success)
            do { try fresh.locked {}; fatalError("Main thread entered twice") }
            catch StorageError.busy {}
            precondition(succeeded.wait(timeout: .now() + 0.05) == .timedOut)
        }
        precondition(succeeded.wait(timeout: .now() + 3) == .success)
        state["revision"] = 1
        let updated = try JSONSerialization.data(withJSONObject: state)
        let oversized = updated + Data(repeating: 32, count: SharedList.byteLimit - updated.count)
        do { try fresh.save(oversized, replacing: original, selection: initial); fatalError("Oversized write") }
        catch ListIssue.invalid {}
        guard try fresh.read(initial) == original, try fresh.versions(initial).isEmpty else { throw InvalidState() }
        try fresh.save(updated, replacing: original, selection: initial)
        rejects { try fresh.save(updated, replacing: original, selection: initial) }
        rejects { try fresh.save(updated, replacing: updated, selection: initial) }
        let target = home.appendingPathComponent("folder/standup.json")
        rejects { try fresh.select(target, action: .copy(initial, original), expected: initial) }
        precondition(!fm.fileExists(atPath: target.path))
        let copy = try fresh.select(target, action: .copy(initial, updated), expected: initial)
        let retained = try fresh.read(copy)
        precondition(retained == updated && copy.id != initial.id)
        rejects { _ = try fresh.read(initial) }
        rejects { try fresh.select(fresh.local, action: .copy(copy, updated), expected: copy) }
        rejects { try fresh.select(fresh.local, action: .open, expected: initial) }
        try fm.removeItem(at: target)
        rejects { _ = try fresh.read(fresh.active()) }
        precondition(!fm.fileExists(atPath: target.path))
        let backups = try fm.contentsOfDirectory(at: fresh.recovery, includingPropertiesForKeys: nil)
        let restored = try fresh.select(target, action: .restore(backups[0]), expected: copy)
        let recovered = try fresh.read(restored)
        precondition(recovered == updated)
        try fm.removeItem(at: fresh.pointer)
        try fresh.createFolder(fresh.legacy.deletingLastPathComponent())
        try fm.moveItem(at: fresh.local, to: fresh.legacy)
        let upgraded = ChecklistStore(home: home)
        let existing = try upgraded.read(upgraded.active())
        precondition(existing == updated && !fm.fileExists(atPath: fresh.local.path))
        try updated.write(to: fresh.local)
        rejects { _ = try fresh.discover() }
        try Data("bad".utf8).write(to: fresh.pointer)
        rejects { _ = try fresh.active() }
        print("PASS: lock, move, no overwrite, selection changes, unavailable storage and restore")
        let saved = #"{"date":"2026-12-19","revision":5,"deleted":["hidden-deletion"],"groups":[[],[["Read <notes>",true,"","11 AM","hidden-id"]],[]]}"#
        let display = try Brief.displayData(from: Data(saved.utf8))
        let expected = #"{"date":"2026-12-19","groups":[[],[["Read <notes>",true,"","11 AM"]],[]]}"#
        precondition(String(decoding: display, as: UTF8.self) == expected)
        let repeated = try Brief.displayData(fromInput: display)
        precondition(display == repeated)
        for invalid in [saved, expected.replacingOccurrences(of: "true", with: "1"),
                        expected.replacingOccurrences(of: "12-19", with: "02-31")] {
            do {
                _ = try Brief.displayData(fromInput: Data(invalid.utf8))
                fatalError("Invalid brief accepted")
            } catch is InvalidState {}
        }
        print("PASS: display fields only, JSON round trip and invalid input rejection")
        print("PASS: first launch, ET date, private mode, stale saves and existing checklist reuse")
    }

    static func testDayHistory(_ home: URL, instant: Date) throws {
        let store = ChecklistStore(home: home)
        let selection = try store.select(store.local, action: .create(instant), expected: nil)
        let day = "2026-12-19"
        func page(_ date: String) throws -> DayHistory {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(DayHistory.self, from: store.dayHistory(selection, day: date))
        }
        func assertCount(_ count: Int) throws {
            let history = try page(day)
            precondition(history.entries.count == count)
        }
        try assertCount(0)
        do { _ = try page("../invalid"); fatalError("Unsafe date") } catch is InvalidState {}
        var original = SharedList(date: day)
        original.groups[0] = [TaskRow(title: "Read notes", day: "2026-12-16", id: "late")]
        original.groups[1] = [TaskRow(title: "Book a room", day: day, id: "move")]
        var next = original
        try next.toggle("late")
        next.groups[1][0].day = "2026-12-22"
        func change(_ before: SharedList, _ after: SharedList, fail: Bool = false) throws {
            try store.locked {
                try store.withDayHistory(selection, previous: before, next: after, at: instant) {
                    if fail { throw StorageError.changed }
                }
            }
        }
        do { try change(original, next, fail: true); fatalError("Failed save") } catch StorageError.changed {}
        try assertCount(0)
        try change(original, next)
        let recorded = try page(day).entries
        precondition(recorded.count == 2 && recorded[0].timestamp == instant && recorded[0].task.id == "late")
        precondition(recorded[1].movedTo == "2026-12-22")
        let prior = try page("2026-12-16")
        precondition(prior.entries.isEmpty)
        do { try change(next, original, fail: true); fatalError("Failed undo") } catch StorageError.changed {}
        try assertCount(2)
        try change(next, original)
        try assertCount(0)
        var saved = try store.read(selection)
        for _ in 0..<33 {
            var list = try SharedList.read(saved)
            if list.revision == 0 { list.groups[1] = [TaskRow(title: "Archive example", day: day, done: true)] }
            else { list.groups[1] = [] }
            list.revision += 1
            let bytes = try list.encoded()
            try store.save(bytes, replacing: saved, selection: selection, source: .edit("Widget"))
            saved = bytes
        }
        let retained = try page(SharedList.today())
        let versions = try store.versions(selection)
        precondition(retained.entries.first?.task.title == "Archive example" && versions.count == 30)
        var current = try SharedList.read(saved)
        current.groups[1] = [TaskRow(title: "Restore example", day: day, done: true)]
        current.revision += 1
        let completed = try current.encoded()
        try store.save(completed, replacing: saved, selection: selection)
        let reopenedID = current.groups[1][0].id
        try current.toggle(reopenedID)
        current.revision += 1
        try store.save(current.encoded(), replacing: completed, selection: selection, source: .restore(0))
        let live = try SharedList.read(store.read(selection))
        let archive = try page(SharedList.today())
        precondition(!live.groups[1][0].done && archive.entries.contains { $0.task.id == reopenedID && $0.task.done })
        print("PASS: daily history, Eastern completion date, moves, undo, failed writes and retention beyond 30 saves")
    }
}
