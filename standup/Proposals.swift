import Foundation
import CryptoKit

enum ProposalError: LocalizedError {
    case invalid, pending, stale, rollover, missing, unconfigured
    var errorDescription: String? {
        switch self {
        case .invalid: "Invalid or empty proposal. Check the version, fields, dates and task IDs."
        case .pending: "A proposal is waiting. Review or discard it in Checklist first."
        case .stale: "The list or day changed. Prepare a new proposal from the latest base."
        case .rollover: "To start a new day, give every existing task an explicit date or review the day in Checklist."
        case .missing: "No proposal is waiting for this list."
        case .unconfigured: "Open Checklist once to confirm the list before submitting a proposal."
        }
    }
}

struct Proposal {
    let raw: Data
    let result: Data
    let agent: String
    let changes: [String]

    static func digest(_ data: Data) -> String {
        Data(SHA256.hash(data: data)).base64EncodedString()
    }

    static func base(_ bytes: Data, selection: Selection, now: Date = Date(), includeEvents: Bool = false) throws -> Data {
        let list = try SharedList.read(bytes)
        let groups = try list.groups.enumerated().map { section, tasks in
            try tasks.map { task -> [String: Any] in
                var row: [String: Any] = ["id": task.id, "title": task.title, "done": task.done,
                                          "day": task.day, "time": task.time]
                if task.isBreak { row["kind"] = "break" }
                if includeEvents, let event = list.events?[task.id] {
                    row["event"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(event))
                    row["effectiveDay"] = SharedList.resolvedDay(task.day, group: section, base: list.date)
                }
                return row
            }
        }
        let base: [String: Any] = ["version": 1, "selectionID": selection.id.uuidString,
            "baseRevision": list.revision, "baseDigest": digest(bytes),
            "savedDate": list.date, "date": SharedList.today(now), "groups": groups]
        return try JSONSerialization.data(withJSONObject: base, options: .sortedKeys)
    }

    private static func text(_ field: Any?, limit: Int, allowEmpty: Bool = false) throws -> String {
        guard let text = field as? String, text.count <= limit,
              allowEmpty || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !text.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) ||
                  $0.properties.isBidiControl
              }) else { throw ProposalError.invalid }
        return text
    }

    init(_ raw: Data, selection: Selection, before: Data, now: Date = Date()) throws {
        guard raw.count <= 512_000,
              let input = try JSONSerialization.jsonObject(with: raw) as? [String: Any],
              Set(input.keys) == ["version","selectionID","baseRevision","baseDigest","date","agent","changes"],
              let version = input["version"] as? NSNumber, CFGetTypeID(version) != CFBooleanGetTypeID(),
              version == 1, let revision = input["baseRevision"] as? NSNumber,
              CFGetTypeID(revision) != CFBooleanGetTypeID(),
              let edits = input["changes"] as? [[String: Any]], (1...250).contains(edits.count)
        else { throw ProposalError.invalid }
        let original = try SharedList.read(before)
        var list = original
        let date = SharedList.today(now)
        guard input["selectionID"] as? String == selection.id.uuidString,
              input["baseDigest"] as? String == Self.digest(before),
              revision as? Int == list.revision, input["date"] as? String == date, list.date <= date
        else { throw ProposalError.stale }
        agent = try Self.text(input["agent"], limit: 60)
        let ids = Set(list.groups.joined().map(\.id))
        let breaks = Set(list.groups.joined().filter(\.isBreak).map(\.id))
        var modified = [String: TaskRow]()
        var completions = [String: Bool]()
        var additions = [TaskRow]()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        for edit in edits {
            // A checkbox never supplies a replacement date, section, title or event.
            if edit["op"] as? String == "complete" {
                guard Set(edit.keys) == ["op", "id", "done"], let id = edit["id"] as? String,
                      ids.contains(id), !breaks.contains(id), completions[id] == nil, modified[id] == nil,
                      let done = edit["done"] as? NSNumber, CFGetTypeID(done) == CFBooleanGetTypeID()
                else { throw ProposalError.invalid }
                completions[id] = done.boolValue
                continue
            }
            let adding = edit["op"] as? String == "add"
            let isBreak = edit["kind"] as? String == "break"
            var fields: Set<String> = ["op","title","done","day","time"]
            if isBreak { fields.insert("kind") }
            guard adding || edit["op"] as? String == "set",
                  Set(edit.keys) == (adding ? fields : fields.union(["id"])),
                  let done = edit["done"] as? NSNumber, CFGetTypeID(done) == CFBooleanGetTypeID(),
                  let day = edit["day"] as? String, day.count == 10,
                  let parsed = formatter.date(from: day), formatter.string(from: parsed) == day
            else { throw ProposalError.invalid }
            let title = try Self.text(edit["title"], limit: 500)
            let time = try Self.text(edit["time"], limit: 80, allowEmpty: true)
            if isBreak {
                guard !done.boolValue, TaskClock.validRange(time) else { throw ProposalError.invalid }
            } else if let ends = TaskClock.minutes(time), ends.count == 2, ends[1] <= ends[0] {
                throw ProposalError.invalid
            }
            if adding {
                additions.append(TaskRow(title: title, day: day, done: done.boolValue, time: time, isBreak: isBreak))
            } else {
                guard let id = edit["id"] as? String, ids.contains(id),
                      modified[id] == nil, completions[id] == nil else { throw ProposalError.invalid }
                modified[id] = TaskRow(title: title, day: day, done: done.boolValue, time: time, id: id, isBreak: isBreak)
            }
        }
        guard list.date == date || modified.count == ids.count else { throw ProposalError.rollover }
        var groups = [[TaskRow]](repeating: [], count: 3)
        func insert(_ row: TaskRow) {
            groups[row.day < date ? 0 : (row.day == date ? 1 : 2)].append(row)
        }
        for (index, group) in list.groups.enumerated() {
            for var row in group {
                if var replacement = modified[row.id] {
                    if row.isBreak != replacement.isBreak {
                        // Conversion only changes the kind. Never move the row or discard work.
                        guard list.date == date, replacement.isBreak, !row.done, row.checkpoints.isEmpty,
                              list.events?[row.id] == nil, row.title == replacement.title,
                              row.day == replacement.day, row.time == replacement.time else { throw ProposalError.invalid }
                        groups[index].append(TaskRow(title: row.title, day: row.day, time: row.time, id: row.id, isBreak: true))
                        continue
                    }
                    let requested = replacement.done
                    replacement.checkpoints = row.checkpoints
                    replacement.setDone(requested)
                    insert(replacement)
                }
                else {
                    if let done = completions[row.id] { row.setDone(done) }
                    groups[index].append(row)
                }
            }
        }
        additions.forEach(insert)
        list.date = date
        list.groups = groups
        list.revision += 1
        let result = try list.encoded()
        changes = try differences(original, SharedList.read(result))
        guard !changes.isEmpty else { throw ProposalError.invalid }
        self.raw = raw
        self.result = result
    }
}

// Stable IDs let two tasks with identical titles be reviewed independently.
func differences(_ old: SharedList, _ new: SharedList) -> [String] {
    func lines(_ list: SharedList) -> [(String, [String])] {
        list.groups.enumerated().flatMap { index, group in
            group.flatMap { row -> [(String, [String])] in
                let section = ["Earlier", "Today", "Upcoming"][index]
                let task = (row.id, [section, row.isBreak ? "Break" : row.done ? "Done" : "Open", "“" + row.title + "”", row.day, row.time])
                return [task] + row.checkpoints.map { step in
                    (step.id, ["Checkpoint · " + row.title, step.done ? "Done" : "Open", "“" + step.title + "”", row.day, step.time ?? ""])
                }
            }
        }
    }
    func display(_ fields: [String]) -> String {
        let clean = fields.map { field in
            String(field.unicodeScalars.map { scalar -> Character in
                if scalar.properties.isBidiControl || CharacterSet.controlCharacters.contains(scalar) ||
                    CharacterSet.newlines.contains(scalar) { return "�" }
                return Character(scalar)
            })
        }
        return clean.prefix(3).joined(separator: " · ") +
            (clean[3].isEmpty ? "" : " · Date " + clean[3]) +
            (clean[4].isEmpty ? "" : " · Time " + clean[4])
    }
    let previous = lines(old), next = lines(new)
    let beforeEvents = old.events ?? [:], afterEvents = new.events ?? [:]
    let from = Dictionary(uniqueKeysWithValues: previous), to = Dictionary(uniqueKeysWithValues: next)
    var changes = [String]()
    if old.date != new.date {
        changes.append("Start day    " + old.date + " → " + new.date)
    }
    for (id, line) in previous where to[id] == nil { changes.append("Remove    " + display(line)) }
    for (id, line) in next {
        if beforeEvents[id] != afterEvents[id], from[id] != nil {
            let event = afterEvents[id]
            let status = event == nil ? "Unlinked" : event?.cancelled == true ? "Canceled" : "Updated"
            changes.append("Calendar · " + status + "    " + display(line))
        }
        if let was = from[id] {
            if was != line { changes.append("Before    " + display(was) + "\nAfter       " + display(line)) }
        } else { changes.append("Add    " + display(line)) }
    }
    if previous.map({ $0.0 }).filter({ to[$0] != nil }) != next.map({ $0.0 }).filter({ from[$0] != nil }) {
        changes.append("Task order or section changed.")
    }
    return changes
}

extension ChecklistStore {
    func inbox(_ selection: Selection) -> URL {
        support.appendingPathComponent("Pending").appendingPathComponent(selection.id.uuidString + ".json")
    }

    func stage(_ bytes: Data, selection: Selection, now: Date = Date()) throws {
        try locked {
            guard try configured() == selection else { throw ProposalError.unconfigured }
            _ = try Proposal(bytes, selection: selection, before: read(selection), now: now)
            let url = inbox(selection)
            try createFolder(url.deletingLastPathComponent())
            guard !FileManager.default.fileExists(atPath: url.path) else { throw ProposalError.pending }
            try bytes.write(to: url, options: .atomic)
        }
    }

    func discard(_ bytes: Data, selection: Selection) throws {
        try locked {
            guard try configured() == selection, try Data(contentsOf: inbox(selection)) == bytes
            else { throw StorageError.changed }
            try FileManager.default.removeItem(at: inbox(selection))
        }
    }
}
