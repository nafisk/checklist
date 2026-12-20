import Foundation
import Darwin

struct InvalidState: Error {}

enum StorageError: LocalizedError {
    case ambiguous, missing, busy, changed, unsafe, exists, unavailable
    var errorDescription: String? {
        switch self {
        case .ambiguous: "Two checklists were found. Choose which one to open."
        case .missing: "Your checklist is unavailable. Reconnect the drive or locate the list."
        case .busy: "Another checklist operation is running. Try again."
        case .changed: "The list or its location changed. Review the saved list and try again."
        case .unsafe: "Use a regular file and folder without symbolic links."
        case .exists: "There is already a list here. Open it or choose another folder."
        case .unavailable: "The saved location could not be read. Locate your checklist."
        }
    }
}

struct Selection: Codable, Equatable, Sendable {
    let file: URL
    let id: UUID
    init(_ file: URL, id: UUID = UUID()) {
        self.file = file
        self.id = id
    }
}

struct ChecklistStore: Sendable {
    let support: URL
    let legacy: URL
    var local: URL { support.appendingPathComponent("standup.json") }
    var pointer: URL { support.appendingPathComponent("location.json") }
    var widget: URL { support.appendingPathComponent("widget.json") }
    var recovery: URL { support.appendingPathComponent("Recovery", isDirectory: true) }

    init(home: URL) {
        let home = home.resolvingSymlinksInPath()
        support = home.appendingPathComponent(Snapshot.supportPath, isDirectory: true)
        legacy = home.appendingPathComponent("Library/Application Support/Nafis Organizer/standup.json")
    }

    private var fm: FileManager { .default }

    func createFolder(_ url: URL) throws {
        try fm.createDirectory(at: url, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
    }

    // Lock a stable sibling, since an atomic replacement changes the data inode.
    func locked<T>(_ body: () throws -> T) throws -> T {
        try createFolder(support)
        let fd = open(support.appendingPathComponent("writer.lock").path,
                      O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw StorageError.unavailable }
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw StorageError.busy }
        return try body()
    }

    func configured() throws -> Selection? {
        var info = stat()
        if lstat(pointer.path, &info) != 0 {
            guard errno == ENOENT else { throw StorageError.unavailable }
            return nil
        }
        guard info.st_mode & S_IFMT == S_IFREG else { throw StorageError.unsafe }
        guard let data = try? Data(contentsOf: pointer),
              let selected = try? JSONDecoder().decode(Selection.self, from: data),
              selected.file.isFileURL, selected.file.lastPathComponent == "standup.json"
        else { throw StorageError.unavailable }
        return selected
    }

    // Discovery is read-only, including for the CLI. Never fall back after a selection.
    func discover() throws -> Selection? {
        if let selected = try configured() { return selected }
        let files = [local, legacy].filter { fm.fileExists(atPath: $0.path) }
        guard files.count <= 1 else { throw StorageError.ambiguous }
        guard let file = files.first else { return nil }
        // Stable until the editor records the first explicit selection.
        return Selection(file, id: UUID(uuidString: "00000000-0000-0000-0000-000000000000")!)
    }

    func active() throws -> Selection {
        guard let selection = try discover() else { throw StorageError.missing }
        return selection
    }

    func validatePath(_ file: URL) throws {
        guard file.isFileURL, file.lastPathComponent == "standup.json",
              file.resolvingSymlinksInPath().standardizedFileURL.path == file.standardizedFileURL.path,
              (try? fm.destinationOfSymbolicLink(atPath: file.path)) == nil
        else { throw StorageError.unsafe }
    }

    func contents(_ file: URL) throws -> Data {
        try validatePath(file)
        let metadata = try fm.attributesOfItem(atPath: file.path)
        guard metadata[.type] as? FileAttributeType == .typeRegular,
              let size = metadata[.size] as? Int, size < 2_000_000 else { throw StorageError.unsafe }
        return try CoordinatedList.read(file)
    }

    func read(_ selection: Selection) throws -> Data {
        guard try active() == selection else { throw StorageError.changed }
        try validatePath(selection.file)
        guard fm.fileExists(atPath: selection.file.path) else { throw StorageError.missing }
        return try contents(selection.file)
    }

    static func empty(now: Date = Date()) throws -> Data {
        let date = DateFormatter()
        date.locale = Locale(identifier: "en_US_POSIX")
        date.timeZone = TimeZone(identifier: "America/New_York")
        date.dateFormat = "yyyy-MM-dd"
        let initial: [String: Any] = [
            "date": date.string(from: now), "revision": 0,
            "groups": [[], [], []] as [[String]], "deleted": [String]()
        ]
        return try JSONSerialization.data(withJSONObject: initial)
    }

    enum Action: Sendable {
        case open, create(Date), copy(Selection, Data), restore(URL)

        var writesFile: Bool {
            if case .open = self { return false }
            return true
        }
    }

    // Write the pointer last. If copying or verification fails, the old list stays active.
    @discardableResult
    func select(_ target: URL, action: Action, expected: Selection?, damagedPointer: Data? = nil) throws -> Selection {
        func unchanged() throws -> Bool {
            if let damagedPointer {
                return try Data(contentsOf: pointer) == damagedPointer
            }
            return try configured() == expected
        }
        return try locked {
            guard try unchanged() else { throw StorageError.changed }
            try validatePath(target)
            try Repository.verify(target)
            let bytes: Data
            switch action {
            case .open:
                bytes = try contents(target)
            case .create(let now):
                bytes = try Self.empty(now: now)
            case .copy(let source, let original):
                try Repository.verify(source.file)
                guard try read(source) == original else { throw StorageError.changed }
                bytes = original
            case .restore(let backup):
                guard backup.deletingLastPathComponent().resolvingSymlinksInPath().path == recovery.resolvingSymlinksInPath().path,
                      (try? fm.destinationOfSymbolicLink(atPath: backup.path)) == nil,
                      backup.pathExtension == "json" else { throw StorageError.unsafe }
                bytes = try Data(contentsOf: backup)
            }
            _ = try Brief.displayData(from: bytes)
            if action.writesFile {
                guard !fm.fileExists(atPath: target.path) else { throw StorageError.exists }
                if case .copy = action {
                    try createFolder(recovery)
                    let backup = recovery.appendingPathComponent(UUID().uuidString + ".json")
                    try bytes.write(to: backup, options: .withoutOverwriting)
                    guard try Data(contentsOf: backup) == bytes else { throw StorageError.changed }
                }
                try createFolder(target.deletingLastPathComponent())
                try validatePath(target)
                try Repository.verify(target)
                try bytes.write(to: target, options: .withoutOverwriting)
            }
            if case .copy(let source, _) = action {
                guard try read(source) == bytes else { throw StorageError.changed }
            }
            guard try contents(target) == bytes, try unchanged() else {
                throw StorageError.changed
            }
            let selected = Selection(target)
            try JSONEncoder().encode(selected).write(to: pointer, options: .atomic)
            return selected
        }
    }

    @discardableResult
    func save(_ bytes: Data, replacing previous: Data, selection: Selection, actor: String = "Editor", proposal: Proposal? = nil) throws -> [String: Any] {
        let old = try checked(previous)
        let new = try checked(bytes)
        return try locked {
            try Repository.verify(selection.file)
            guard let revision = old["revision"] as? Int, revision < Int.max,
                  new["revision"] as? Int == revision + 1,
                  try read(selection) == previous else { throw StorageError.changed }
            if let proposal {
                guard proposal.result == bytes, try Data(contentsOf: inbox(selection)) == proposal.raw
                else { throw StorageError.changed }
                _ = try Proposal(proposal.raw, selection: selection, before: previous)
            }
            try commit(bytes, replacing: previous, revision: revision, selection: selection, actor: actor)
            if proposal != nil { try? fm.removeItem(at: inbox(selection)) }
            return new
        }
    }
}

func checked(_ bytes: Data) throws -> [String: Any] {
    guard bytes.count < 2_000_000,
          let state = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
          let groups = state["groups"] as? [[[Any]]], groups.count == 3,
          state["date"] is String, let revision = state["revision"] as? NSNumber,
          CFGetTypeID(revision) != CFBooleanGetTypeID(), let count = revision as? Int, count >= 0,
          let deleted = state["deleted"] as? [String] else { throw InvalidState() }
    var ids = Set(deleted)
    for row in groups.joined() {
        guard row.count == 5, let title = row[0] as? String, !title.isEmpty,
              let done = row[1] as? NSNumber, CFGetTypeID(done) == CFBooleanGetTypeID(),
              row[2] is String, row[3] is String,
              let id = row[4] as? String, !id.isEmpty, ids.insert(id).inserted
        else { throw InvalidState() }
    }
    return state
}
