import Foundation

// Separate from undo versions. Keep only task details needed by the date picker,
// without calendar URLs, proposals or the rest of the checklist.
struct DayHistory: Codable, Sendable {
    struct Entry: Codable, Sendable {
        let task: TaskRow
        let timestamp: Date
        var movedTo: String?
    }

    var entries: [Entry] = []

    private mutating func record(_ task: TaskRow, at instant: Date, movedTo: String? = nil) {
        entries.removeAll { $0.task.id == task.id }
        if task.done || movedTo != nil {
            entries.append(Entry(task: task, timestamp: instant, movedTo: movedTo))
        }
    }

    // Date keys are always Eastern calendar days. A check made on Wednesday
    // belongs to Wednesday even if the task was originally due on Monday.
    static func changes(from old: SharedList, to new: SharedList, at instant: Date,
                        load: (String) throws -> DayHistory) rethrows -> [String: DayHistory] {
        let today = SharedList.today(instant)
        var updated = [String: DayHistory]()
        var previous = [String: (task: TaskRow, group: Int)]()
        for (group, rows) in old.groups.enumerated() {
            for row in rows {
                previous[row.id] = (row, group)
                for step in row.checkpoints { previous[step.id] = (step.displayRow, group) }
            }
        }
        func amend(_ day: String, _ task: TaskRow, movedTo: String? = nil) throws {
            if updated[day] == nil { updated[day] = try load(day) }
            updated[day]?.record(task, at: instant, movedTo: movedTo)
        }
        for (group, rows) in new.groups.enumerated() {
            for row in rows {
                let before = previous[row.id]
                if row.done != (before?.task.done ?? false) {
                    try amend(today, row)
                }
                for step in row.checkpoints where step.done != (previous[step.id]?.task.done ?? false) {
                    try amend(today, step.displayRow)
                }
                guard let before, !row.done, !before.task.done,
                      row.day != before.task.day || group != before.group || old.date != new.date else { continue }
                let from = SharedList.resolvedDay(before.task.day, group: before.group, base: old.date)
                let to = SharedList.resolvedDay(row.day, group: group, base: new.date)
                if !from.isEmpty, from <= today, to > from {
                    try amend(from, before.task, movedTo: to)
                } else if !to.isEmpty, to <= today, to < from {
                    // Moving back to the original day cancels its carry-forward.
                    try amend(to, row)
                }
            }
        }
        return updated
    }
}

extension ChecklistStore {
    private func archiveFolder(_ selection: Selection, _ day: String) -> URL {
        support.appendingPathComponent("Days").appendingPathComponent(selection.id.uuidString)
            .appendingPathComponent(String(day.prefix(7)), isDirectory: true)
    }

    private func archiveFile(_ selection: Selection, _ day: String) -> URL {
        archiveFolder(selection, day).appendingPathComponent(day + ".json")
    }

    private func archiveBytes(_ selection: Selection, _ day: String) throws -> Data? {
        let url = archiveFile(selection, day)
        do { return try Data(contentsOf: url) }
        catch CocoaError.fileReadNoSuchFile { return nil }
    }

    // Called under the same writer lock as the active list. Restore any daily
    // records changed by this write if coordinated replacement rejects it.
    func withDayHistory(_ selection: Selection, previous: Data, next: Data, at instant: Date,
                        write: () throws -> Void) throws {
        var originals = [String: Data]()
        let changes = try DayHistory.changes(from: SharedList.read(previous), to: SharedList.read(next), at: instant) { day in
            guard let data = try archiveBytes(selection, day) else { return DayHistory() }
            originals[day] = data
            return try JSONDecoder().decode(DayHistory.self, from: data)
        }
        var written = [String]()
        do {
            for (day, history) in changes {
                let url = archiveFile(selection, day)
                if history.entries.isEmpty {
                    guard originals[day] != nil else { continue }
                    try FileManager.default.removeItem(at: url)
                } else {
                    try createFolder(url.deletingLastPathComponent())
                    try JSONEncoder().encode(history).write(to: url, options: .atomic)
                }
                written.append(day)
            }
            try write()
        } catch {
            for day in written {
                let url = archiveFile(selection, day)
                if let data = originals[day] { try data.write(to: url, options: .atomic) }
                else { try FileManager.default.removeItem(at: url) }
            }
            throw error
        }
    }

    func dayHistory(_ selection: Selection, day: String) throws -> Data {
        guard day.count == 10, let date = ISO8601DateFormatter().date(from: day + "T12:00:00Z"),
              SharedList.today(date) == day else { throw InvalidState() }
        return try locked {
            guard try active() == selection else { throw StorageError.changed }
            let folder = archiveFolder(selection, day)
            let files: [String]
            do { files = try FileManager.default.contentsOfDirectory(atPath: folder.path) }
            catch CocoaError.fileReadNoSuchFile { files = [] }
            var history = DayHistory()
            if let bytes = try archiveBytes(selection, day) {
                history = try JSONDecoder().decode(DayHistory.self, from: bytes)
            }
            struct Page: Encodable {
                let days: [String]
                let entries: [DayHistory.Entry]
            }
            let days = files.filter { $0.hasSuffix(".json") }.map { String($0.dropLast(5)) }
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            return try encoder.encode(Page(days: days, entries: history.entries))
        }
    }
}
