import Foundation

@main enum SharedTests {
    static func main() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("standup.json")
        let store = MobileStore(folder: dir)
        let local = try store.read()
        let added = try store.edit(token: local.token) { try $0.add("Buy apples") }
        let id = try added.list.groups[1][0].id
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
