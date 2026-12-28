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

// The original bytes are authoritative for conflict checks, even after normalization.
struct ListDocument {
    let bytes: Data
    let list: SharedList

    init(_ bytes: Data) throws {
        self.bytes = bytes
        list = try SharedList.read(bytes)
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
        support = home.appendingPathComponent(SharedList.macSupportPath, isDirectory: true)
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
        // Background writers can wait briefly. Never sleep on the UI thread.
        let retries = Thread.isMainThread ? 0 : 40
        for attempt in 0...retries {
            if flock(fd, LOCK_EX | LOCK_NB) == 0 { break }
            guard errno == EWOULDBLOCK, attempt < retries else { throw StorageError.busy }
            usleep(25_000)
        }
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
        return try CoordinatedList.read(file)
    }

    func requireFile(_ selection: Selection) throws {
        guard try active() == selection else { throw StorageError.changed }
        try validatePath(selection.file)
        guard fm.fileExists(atPath: selection.file.path) else { throw StorageError.missing }
    }

    func read(_ selection: Selection) throws -> Data {
        try requireFile(selection)
        return try contents(selection.file)
    }

    static func empty(now: Date = Date()) throws -> Data {
        try SharedList(date: SharedList.today(now)).encoded()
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
            _ = try SharedList.read(bytes)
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

    func save(_ bytes: Data, replacing previous: Data, selection: Selection, source: SaveSource = .edit("Editor")) throws {
        let old = try ListDocument(previous)
        let new = try ListDocument(bytes)
        try locked {
            try Repository.verify(selection.file)
            guard new.list.revision == old.list.revision + 1, try read(selection) == previous
            else { throw StorageError.changed }
            if case .approval(let proposal) = source {
                guard proposal.result == bytes, try Data(contentsOf: inbox(selection)) == proposal.raw
                else { throw StorageError.changed }
                _ = try Proposal(proposal.raw, selection: selection, before: previous)
            }
            try commit(new, replacing: old, selection: selection, source: source)
            if case .approval = source { try? fm.removeItem(at: inbox(selection)) }
        }
    }
}

// WebKit consumes a normalized JSON object.
func checked(_ bytes: Data) throws -> [String: Any] {
    let list = try SharedList.read(bytes)
    guard let object = try JSONSerialization.jsonObject(with: list.encoded()) as? [String: Any]
    else { throw InvalidState() }
    return object
}
