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
    var events: [String: CalendarEvent]?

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
              Set(fields.keys).subtracting(["events"]) == ["date", "revision", "groups", "deleted"] else { throw ListIssue.invalid }
        let list = try JSONDecoder().decode(Self.self, from: data)
        let ids = list.groups.joined().map(\.id) + list.deleted
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        guard let day = f.date(from: list.date), f.string(from: day) == list.date,
              list.groups.count == 3, list.revision >= 0, list.revision < Int.max,
              Set(ids).count == ids.count else { throw ListIssue.invalid }
        if let events = list.events {
            let current = Set(list.groups.joined().map(\.id))
            guard events.allSatisfy({ current.contains($0.key) && $0.value.valid }) else { throw ListIssue.invalid }
        }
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

// Calendar metadata is optional. An event never grants permission to edit a task or calendar.
struct CalendarEvent: Codable, Equatable, Sendable {
    let url, day, time: String
    var start: Int?
    var end: Int?
    var cancelled = false

    var destination: URL? {
        let pattern = #"\Ahttps://(?:www|calendar)\.google\.com/calendar/(?:u/\d+/)?(?:event\?eid=[A-Za-z0-9_=%+.-]+|r/eventedit/[A-Za-z0-9_=%+.-]+)(?:[?&][A-Za-z0-9_=%+&.-]+)?\z"#
        guard url.utf8.count <= 2048, url.range(of: pattern, options: .regularExpression) != nil else { return nil }
        return URL(string: url)
    }

    var valid: Bool {
        guard destination != nil, time.count <= 80, day.count == 10,
              let date = ISO8601DateFormatter().date(from: day+"T12:00:00Z"), SharedList.today(date) == day,
              !time.unicodeScalars.contains(where: { $0.properties.isBidiControl || CharacterSet.controlCharacters.contains($0) })
        else { return false }
        guard let start else { return end == nil }
        guard (0...4102444800).contains(start),
              SharedList.today(Date(timeIntervalSince1970: Double(start))) == day else { return false }
        return end.map { $0 > start && $0 <= start + 86400 } ?? true
    }

    func differs(from raw: String, day taskDay: String) -> Bool {
        (taskDay.count == 10 && taskDay != day) || TaskClock.label(raw) != TaskClock.label(time)
    }

    func label(for raw: String, day taskDay: String, local: Bool) -> String {
        if cancelled { return "Canceled" }
        if differs(from: raw, day: taskDay) { return "Check event" }
        guard local, let start else { return TaskClock.label(raw) }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .autoupdatingCurrent
        let first = Date(timeIntervalSince1970: Double(start))
        f.dateFormat = "yyyy-MM-dd"
        let same = f.string(from: first) == day
        f.dateFormat = "MM-dd "
        let prefix = same ? "" : f.string(from: first)
        f.dateFormat = "h:mm a"
        let clocks = [start, end].compactMap { $0 }.map {
            f.string(from: Date(timeIntervalSince1970: Double($0))).replacingOccurrences(of: ":00 ", with: " ")
        }
        f.dateFormat = "zzz"
        return prefix + clocks.joined(separator: "–") + " " + f.string(from: first)
    }
}

enum TaskClock {
    static func minutes(_ raw: String) -> [Int]? {
        let parts = raw.uppercased().components(separatedBy: CharacterSet(charactersIn: "-–—"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard (1...2).contains(parts.count) else { return nil }
        func suffix(_ part: String) -> String? {
            part.hasSuffix("AM") || part.hasSuffix("PM") ? String(part.suffix(2)) : nil
        }
        var values = [Int]()
        for part in parts {
            let ap = suffix(part)
            let digits = String(part.dropLast(ap == nil ? 0 : 2)).trimmingCharacters(in: .whitespaces)
            let fields = digits.components(separatedBy: ":")
            guard (1...2).contains(fields.count), (1...2).contains(fields[0].count),
                  let h = Int(fields[0]), h >= 0, fields.count == 1 || fields[1].count == 2,
                  let m = fields.count == 1 ? 0 : Int(fields[1]), (0...59).contains(m) else { return nil }
            if let marker = ap ?? suffix(parts.last!) {
                guard (1...12).contains(h) else { return nil }
                values.append((h % 12 + (marker == "PM" ? 12 : 0))*60 + m)
            } else {
                guard fields.count == 2, h < 24 else { return nil }
                values.append(h*60 + m)
            }
        }
        if values.count == 2, suffix(parts[0]) == nil, suffix(parts[1]) != nil, values[0] > values[1] {
            values[0] = (values[0] + 720) % 1440
        }
        return values
    }

    static func label(_ raw: String) -> String {
        guard let values = minutes(raw) else { return raw }
        return values.map { value in
            let hour = value / 60 % 12
            let mins = value % 60 == 0 ? "" : String(format: ":%02d", value % 60)
            return String(hour == 0 ? 12 : hour) + mins + (value < 720 ? " AM" : " PM")
        }.joined(separator: "–")
    }
}
