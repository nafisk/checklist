import Foundation
import CryptoKit

enum ListIssue: LocalizedError {
    case invalid, changed, conflict, unavailable, rollover
    var errorDescription: String? {
        switch self {
        case .invalid: "Choose a valid Checklist file."
        case .changed: "The list changed. Refresh before trying again."
        case .conflict: "There are conflicting versions. Keep both copies and resolve the conflict before editing."
        case .unavailable: "Couldn’t open the shared list. Check iCloud Drive and folder access."
        case .rollover: "Review the saved day on your Mac before adding tasks."
        }
    }
}

struct TaskRow: Codable, Identifiable, Equatable, Sendable {
    let id: String
    var title: String
    var done: Bool
    var day: String
    var time: String

    init(title: String, day: String) {
        id = UUID().uuidString
        self.title = title
        self.day = day
        done = false
        time = ""
    }

    init(from decoder: Decoder) throws {
        var row = try decoder.unkeyedContainer()
        title = try row.decode(String.self)
        done = try row.decode(Bool.self)
        day = try row.decode(String.self)
        time = try row.decode(String.self)
        id = try row.decode(String.self)
        guard row.isAtEnd, !title.isEmpty, !id.isEmpty else { throw ListIssue.invalid }
    }

    func encode(to encoder: Encoder) throws {
        var row = encoder.unkeyedContainer()
        try row.encode(title)
        try row.encode(done)
        try row.encode(day)
        try row.encode(time)
        try row.encode(id)
    }
}

struct SharedList: Codable, Sendable {
    var date: String
    var revision = 0
    var groups: [[TaskRow]] = [[], [], []]
    var deleted = [String]()

    static func today(_ now: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: now)
    }

    static func read(_ data: Data) throws -> Self {
        guard data.count < 2_000_000,
              let fields = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(fields.keys) == ["date", "revision", "groups", "deleted"] else { throw ListIssue.invalid }
        let list = try JSONDecoder().decode(Self.self, from: data)
        let ids = list.groups.joined().map(\.id) + list.deleted
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        guard let day = f.date(from: list.date), f.string(from: day) == list.date,
              list.groups.count == 3, list.revision >= 0, list.revision < Int.max,
              Set(ids).count == ids.count else { throw ListIssue.invalid }
        return list
    }

    mutating func add(_ title: String) throws {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 500 else { throw ListIssue.invalid }
        if date != Self.today() {
            guard groups.joined().isEmpty else { throw ListIssue.rollover }
            date = Self.today()
        }
        groups[1].append(TaskRow(title: trimmed, day: date))
    }

    mutating func startLocalDay() throws {
        let today = Self.today()
        guard date < today else { throw ListIssue.changed }
        var updated: [[TaskRow]] = [[], [], []]
        for row in groups.joined() {
            if row.day > today { updated[2].append(row) }
            else if row.day == today || !row.done {
                var carried = row
                carried.day = today
                updated[1].append(carried)
            } else { updated[0].append(row) }
        }
        date = today
        groups = updated
    }

    mutating func toggle(_ id: String) throws {
        for i in groups.indices {
            if let j = groups[i].firstIndex(where: { $0.id == id }) {
                groups[i][j].done.toggle()
                return
            }
        }
        throw ListIssue.changed
    }
}

enum CoordinatedList {
    static func load(_ url: URL) throws -> Data {
        guard (try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])).isRegularFile == true,
              (try url.resourceValues(forKeys: [.fileSizeKey])).fileSize ?? Int.max < 2_000_000,
              (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) == nil else { throw ListIssue.invalid }
        if NSFileVersion.unresolvedConflictVersionsOfItem(at: url)?.isEmpty == false { throw ListIssue.conflict }
        return try Data(contentsOf: url)
    }

    static func read(_ url: URL) throws -> Data {
        var error: NSError?
        var result: Result<Data, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &error) { coordinated in
            result = Result { try load(coordinated) }
        }
        if let error { throw error }
        guard let result else { throw ListIssue.unavailable }
        return try result.get()
    }

    static func replace(_ url: URL, expected: Data, with next: Data) throws {
        var error: NSError?
        var result: Result<Void, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], writingItemAt: url, options: .forReplacing, error: &error) { input, output in
            result = Result {
                guard try load(input) == expected else { throw ListIssue.changed }
                try next.write(to: output, options: .atomic)
            }
        }
        if let error { throw error }
        guard let result else { throw ListIssue.unavailable }
        try result.get()
    }
}
