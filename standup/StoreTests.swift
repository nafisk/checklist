import Foundation

@main
enum StoreTests {
    static func main() throws {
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
        let acquired = DispatchSemaphore(value: 0)
        let released = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            try! fresh.locked { acquired.signal(); usleep(100_000) }
            released.signal()
        }
        precondition(acquired.wait(timeout: .now() + 3) == .success)
        let succeeded = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            do { try fresh.locked {}; succeeded.signal() } catch { return }
        }
        precondition(succeeded.wait(timeout: .now() + 3) == .success)
        released.wait()
        state["revision"] = 1
        let updated = try JSONSerialization.data(withJSONObject: state)
        try fresh.save(updated, replacing: original, selection: initial)
        rejects { try fresh.save(updated, replacing: original, selection: initial) }
        rejects { try fresh.save(updated, replacing: updated, selection: initial) }
        try fresh.locked { rejects { try fresh.locked {} } }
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
}
