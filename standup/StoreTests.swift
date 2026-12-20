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
        try fresh.createIfMissing(now: instant)
        let original = try Data(contentsOf: fresh.checklist)
        var state = try checked(original)
        precondition(state["date"] as? String == "2026-12-19")
        let attributes = try fm.attributesOfItem(atPath: fresh.checklist.path)
        precondition(attributes[.posixPermissions] as? Int == 0o600)

        state["revision"] = 1
        let updated = try JSONSerialization.data(withJSONObject: state)
        try fresh.save(updated, replacing: original)
        do {
            try fresh.save(updated, replacing: original)
            fatalError("Accepted a stale save")
        } catch is InvalidState {}
        try fresh.createIfMissing()
        let retained = try Data(contentsOf: fresh.checklist)
        precondition(retained == updated)

        let legacy = home.appendingPathComponent("Library/Application Support/Nafis Organizer/standup.json")
        try fm.createDirectory(at: legacy.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.moveItem(at: fresh.checklist, to: legacy)
        let upgraded = ChecklistStore(home: home)
        try upgraded.createIfMissing()
        let existing = try Data(contentsOf: upgraded.checklist)
        precondition(existing == updated && !fm.fileExists(atPath: fresh.checklist.path))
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
