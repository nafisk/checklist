import Foundation

// Local sample only. No caller-provided path, clock, task title or file selection.
@main enum Demo {
    struct Request: Decodable {
        let revision: Int
        let choices: [SuggestionChoice]
    }
    static func main() {
        umask(0o077)
        do { try run() }
        catch { print("Sample changed or choice unavailable. Reload before trying again."); exit(1) }
    }
    static func run() throws {
        let dir = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
        let home = dir.appendingPathComponent("SampleData", isDirectory: true)
        guard home.resolvingSymlinksInPath().path == home.path else { throw StorageError.unsafe }
        let store = ChecklistStore(home: home)
        let now = Suggestion.clock().date(from: "2026-12-25 08:00")!
        let action = CommandLine.arguments.last
        if action == "seed", try store.configured() == nil {
            let target = try store.select(store.local, action: .create(now), expected: nil)
            let bytes = try store.read(target)
            let base = try store.suggestionQueue(target).token(target, bytes, now)
            let day = SharedList.today(now)
            let examples: [SuggestionRequest.Input] = [
                .init(key:"outline", evidence:"a", title:"Share the project outline", day:day,
                      why:"The team needs a day to review the outline.", slots:["09:45-10:00","11:30-11:45"]),
                .init(key:"books", evidence:"b", title:"Renew the library books", day:day,
                      why:"The loans expire tomorrow.", slots:["10:05-10:10"])
            ]
            _ = try store.stageSuggestions(.init(base:base, items:examples), selection:target, preview:false, now:now)
        }
        let target = try store.active()
        guard target.file.path == store.local.path, target.file.resolvingSymlinksInPath().path == store.local.path
        else { throw StorageError.unsafe }
        let before = try store.read(target)
        var list = try SharedList.read(before)
        let queue = try store.suggestionQueue(target)
        let undoURL = home.appendingPathComponent("undo.json")
        struct Backup: Codable { let after: Data; let prior: Data }
        if action == "add" || action == "undo" {
            let args = try JSONDecoder().decode(Request.self, from:FileHandle.standardInput.readDataToEndOfFile())
            guard args.revision == list.revision else { throw StorageError.changed }
            let after: Data
            if action == "add" {
                let decision = SuggestionDecision(token:queue.token(target,before,now), action:"add", choices:args.choices)
                after = try store.decide(decision,selection:target,before:before,now:now)
                try JSONEncoder().encode(Backup(after:after,prior:before)).write(to:undoURL, options:.atomic)
            } else {
                let backup = try JSONDecoder().decode(Backup.self,from:Data(contentsOf:undoURL))
                guard args.choices.isEmpty, backup.after == before else { throw StorageError.changed }
                var restored = try SharedList.read(backup.prior)
                restored.revision = list.revision+1
                after = try restored.encoded()
                try store.save(after, replacing:before, selection:target, source: .edit("Undo sample add"))
            }
            guard try store.read(target) == after else { throw StorageError.changed }
            list = try SharedList.read(after)
        }
        let backup = try? JSONDecoder().decode(Backup.self,from:Data(contentsOf:undoURL))
        let bytes = try store.read(target)
        guard try SharedList.read(bytes).revision == list.revision else { throw StorageError.changed }
        let items = try queue.visible(list,now:now).map(\.item)
        let result: [String:Any] = ["revision":list.revision, "canUndo":backup?.after == bytes,
            "tasks":list.groups[1].map { ["title":$0.title,"time":$0.time] },
            "suggestions":try JSONSerialization.jsonObject(with:JSONEncoder().encode(items))]
        print(String(decoding:try JSONSerialization.data(withJSONObject:result),as:UTF8.self))
    }
}
