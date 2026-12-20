import Foundation

struct InvalidState: Error {}

// One writable checklist per user. Keep an existing installation at its original
// path so other local readers continue to see the same revisions.
struct ChecklistStore {
    let checklist: URL
    let widget: URL

    init(home: URL) {
        let folder = home.appendingPathComponent(Snapshot.supportPath, isDirectory: true)
        let current = folder.appendingPathComponent("standup.json")
        let legacy = home.appendingPathComponent("Library/Application Support/Nafis Organizer/standup.json")
        let files = FileManager.default
        checklist = !files.fileExists(atPath: current.path) && files.fileExists(atPath: legacy.path)
            ? legacy : current
        widget = folder.appendingPathComponent("widget.json")
    }

    func prepareFolder() throws {
        try FileManager.default.createDirectory(
            at: widget.deletingLastPathComponent(), withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
    }

    // Only an editor launch may initialize a list. A read-only export must
    // report a missing file instead of passing off an empty list as real data.
    func createIfMissing(now: Date = Date()) throws {
        guard !FileManager.default.fileExists(atPath: checklist.path) else { return }
        try prepareFolder()
        let date = DateFormatter()
        date.locale = Locale(identifier: "en_US_POSIX")
        date.timeZone = TimeZone(identifier: "America/New_York")
        date.dateFormat = "yyyy-MM-dd"
        let initial: [String: Any] = [
            "date": date.string(from: now), "revision": 0,
            "groups": [[], [], []] as [[String]], "deleted": [String]()
        ]
        try JSONSerialization.data(withJSONObject: initial).write(to: checklist, options: .withoutOverwriting)
    }

    @discardableResult
    func save(_ bytes: Data, replacing previous: Data) throws -> [String: Any] {
        let old = try checked(previous)
        let new = try checked(bytes)
        guard let revision = old["revision"] as? Int, revision < Int.max,
              new["revision"] as? Int == revision + 1,
              try Data(contentsOf: checklist) == previous else { throw InvalidState() }
        try bytes.write(to: checklist, options: .atomic)
        return new
    }
}

func checked(_ bytes: Data) throws -> [String: Any] {
    guard bytes.count < 2_000_000,
          let state = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
          let groups = state["groups"] as? [[[Any]]], groups.count == 3,
          state["date"] is String, state["revision"] is Int,
          let deleted = state["deleted"] as? [String] else { throw InvalidState() }
    var ids = Set(deleted)
    for row in groups.joined() {
        guard row.count == 5, let title = row[0] as? String, !title.isEmpty,
              row[1] is Bool, row[2] is String, row[3] is String,
              let id = row[4] as? String, !id.isEmpty, ids.insert(id).inserted
        else { throw InvalidState() }
    }
    return state
}
