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

    static func today(_ now: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: now)
    }

    static func digest(_ data: Data) -> String {
        Data(SHA256.hash(data: data)).base64EncodedString()
    }

    static func base(_ bytes: Data, selection: Selection, now: Date = Date(), includeEvents: Bool = false) throws -> Data {
        let state = try checked(bytes)
        let rows = state["groups"] as! [[[Any]]]
        let events = includeEvents ? state["events"] as? [String: Any] : nil
        let groups = rows.map { group in group.map { task -> [String:Any] in
            var row = ["id": task[4], "title": task[0], "done": task[1], "day": task[2], "time": task[3]]
            row["event"] = events?[task[4] as! String]
            return row
        }}
        let base: [String: Any] = ["version": 1, "selectionID": selection.id.uuidString,
            "baseRevision": state["revision"]!, "baseDigest": digest(bytes),
            "savedDate": state["date"]!, "date": today(now), "groups": groups]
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
        var state = try checked(before)
        let date = Self.today(now)
        guard input["selectionID"] as? String == selection.id.uuidString,
              input["baseDigest"] as? String == Self.digest(before),
              let current = state["revision"] as? Int, current < Int.max, revision as? Int == current,
              input["date"] as? String == date, let saved = state["date"] as? String, saved <= date
        else { throw ProposalError.stale }
        agent = try Self.text(input["agent"], limit: 60)
        let original = state["groups"] as! [[[Any]]]
        let ids = Set(original.joined().map { $0[4] as! String })
        var modified = [String: [Any]]()
        var additions = [[Any]]()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        for edit in edits {
            let adding = edit["op"] as? String == "add"
            let fields: Set<String> = ["op","title","done","day","time"]
            guard adding || edit["op"] as? String == "set",
                  Set(edit.keys) == (adding ? fields : fields.union(["id"])),
                  let done = edit["done"] as? NSNumber, CFGetTypeID(done) == CFBooleanGetTypeID(),
                  let day = edit["day"] as? String, day.count == 10,
                  let parsed = formatter.date(from: day), formatter.string(from: parsed) == day
            else { throw ProposalError.invalid }
            let title = try Self.text(edit["title"], limit: 500)
            let time = try Self.text(edit["time"], limit: 80, allowEmpty: true)
            let row: [Any] = [title, done, day, time]
            if adding {
                additions.append(row + [UUID().uuidString])
            } else {
                guard let id = edit["id"] as? String, ids.contains(id), modified[id] == nil
                else { throw ProposalError.invalid }
                modified[id] = row + [id]
            }
        }
        guard saved == date || modified.count == ids.count else { throw ProposalError.rollover }
        var groups = [[[Any]]](repeating: [], count: 3)
        func insert(_ row: [Any]) {
            let day = row[2] as! String
            groups[day < date ? 0 : (day == date ? 1 : 2)].append(row)
        }
        for (index, group) in original.enumerated() {
            for old in group {
                if let replacement = modified[old[4] as! String] { insert(replacement) }
                else { groups[index].append(old) }
            }
        }
        for row in additions { insert(row) }
        state["date"] = date
        state["groups"] = groups
        state["revision"] = current + 1
        let result = try JSONSerialization.data(withJSONObject: state, options: .sortedKeys)
        _ = try Brief.displayData(from: result)
        changes = try differences(before, result)
        guard !changes.isEmpty else { throw ProposalError.invalid }
        self.raw = raw
        self.result = result
    }
}

// Stable IDs let two tasks with identical titles be reviewed independently.
func differences(_ before: Data, _ after: Data) throws -> [String] {
    func lines(_ state: [String: Any]) -> [(String, [String])] {
        let groups = state["groups"] as! [[[Any]]]
        return groups.enumerated().flatMap { index, group in
            group.map { row in
                let status = row[1] as! Bool ? "Done" : "Open"
                let section = ["Earlier", "Today", "Upcoming"][index]
                let fields = [section, status, "“" + (row[0] as! String) + "”", row[2] as! String, row[3] as! String]
                return (row[4] as! String, fields)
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
    let old = try checked(before), new = try checked(after)
    let previous = lines(old), next = lines(new)
    let beforeEvents = old["events"] as? [String: NSDictionary] ?? [:]
    let afterEvents = new["events"] as? [String: NSDictionary] ?? [:]
    let from = Dictionary(uniqueKeysWithValues: previous), to = Dictionary(uniqueKeysWithValues: next)
    var changes = [String]()
    if let a = old["date"] as? String, let b = new["date"] as? String, a != b {
        changes.append("Start day    " + a + " → " + b)
    }
    for (id, line) in previous where to[id] == nil { changes.append("Remove    " + display(line)) }
    for (id, line) in next {
        if beforeEvents[id] != afterEvents[id], from[id] != nil {
            let event = afterEvents[id]
            let status = event == nil ? "Unlinked" : event?["cancelled"] as? Bool == true ? "Canceled" : "Updated"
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
