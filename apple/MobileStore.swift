import Foundation

// An intent may finish while a foreground read is still in progress.
struct RefreshGate {
    private(set) var busy = false
    private var pending = false

    mutating func begin() -> Bool {
        guard !busy else { return false }
        busy = true
        return true
    }
    mutating func requestRefresh() -> Bool {
        if busy { pending = true }
        return !busy
    }
    mutating func finish() -> Bool {
        busy = false
        defer { pending = false }
        return pending
    }
}

struct MobileState: Codable, Sendable {
    var token = UUID()
    var bytes: Data
    var bookmark: Data?
    var list: SharedList { get throws { try SharedList.read(bytes) } }
}

struct MobileStore: Sendable {
    let folder: URL
    var cache: URL { folder.appendingPathComponent("list.cache") }

    static func shared() throws -> Self {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "ChecklistGroup") as? String,
              let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        else { throw ListIssue.unavailable }
        return Self(folder: url)
    }

    private func locked<T>(_ body: () throws -> T) throws -> T {
        let fd = open(folder.appendingPathComponent("list.lock").path, O_RDWR | O_CREAT | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw ListIssue.unavailable }
        defer { close(fd) }
        for attempt in 0...40 {
            if flock(fd, LOCK_EX | LOCK_NB) == 0 { break }
            guard errno == EWOULDBLOCK, attempt < 40 else { throw ListIssue.unavailable }
            usleep(25_000)
        }
        return try body()
    }

    private func persist(_ state: MobileState) throws -> MobileState {
        _ = try state.list
        try JSONEncoder().encode(state).write(to: cache, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return state
    }

    func lastKnown() throws -> MobileState {
        let state = try JSONDecoder().decode(MobileState.self, from: Data(contentsOf: cache))
        _ = try state.list
        return state
    }

    private func cached() throws -> MobileState {
        if !FileManager.default.fileExists(atPath: cache.path) {
            return try persist(MobileState(bytes: JSONEncoder().encode(SharedList(date: SharedList.today()))))
        }
        return try lastKnown()
    }

    private func access<T>(_ bookmark: Data, _ body: (URL, Data) throws -> T) throws -> T {
        var stale = false
        let dir = try URL(resolvingBookmarkData: bookmark, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale)
        guard dir.startAccessingSecurityScopedResource() else { throw ListIssue.unavailable }
        defer { dir.stopAccessingSecurityScopedResource() }
        let refreshed = stale ? try dir.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) : bookmark
        return try body(dir.appendingPathComponent("standup.json"), refreshed)
    }

    // Recovery is explicit. Never overwrite a readable cache or discard damaged bytes.
    private func preserveDamagedCache() throws {
        guard FileManager.default.fileExists(atPath: cache.path) else { return }
        let data = try Data(contentsOf: cache)
        if let current = try? JSONDecoder().decode(MobileState.self, from: data),
           (try? current.list) != nil { throw ListIssue.changed }
        let backup = folder.appendingPathComponent("damaged-" + UUID().uuidString + ".cache")
        try data.write(to: backup, options: [.withoutOverwriting, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func connect(_ directory: URL, replacing token: UUID?) throws -> MobileState {
        guard directory.startAccessingSecurityScopedResource() else { throw ListIssue.unavailable }
        defer { directory.stopAccessingSecurityScopedResource() }
        let bookmark = try directory.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        let data = try CoordinatedList.read(directory.appendingPathComponent("standup.json"))
        _ = try SharedList.read(data)
        return try locked {
            if let token {
                let old = try cached()
                guard old.token == token else { throw ListIssue.changed }
                if old.bookmark == nil {
                    try old.bytes.write(to: folder.appendingPathComponent("local.json"),
                                        options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                }
            } else {
                try preserveDamagedCache()
            }
            return try persist(MobileState(bytes: data, bookmark: bookmark))
        }
    }

    func disconnect() throws -> MobileState {
        try locked {
            let local = try Data(contentsOf: folder.appendingPathComponent("local.json"))
            _ = try SharedList.read(local)
            if let current = try? lastKnown() {
                guard current.bookmark != nil else { throw ListIssue.changed }
            } else {
                try preserveDamagedCache()
            }
            return try persist(MobileState(bytes: local))
        }
    }

    func read() throws -> MobileState {
        // An atomic cache read doesn't need to queue behind a coordinated iCloud write.
        var state = try FileManager.default.fileExists(atPath: cache.path) ? lastKnown() : locked { try cached() }
        guard let bookmark = state.bookmark else { return state }
        let (data, updated) = try access(bookmark) { (try CoordinatedList.read($0), $1) }
        if state.bytes == data && updated == bookmark {
            guard try lastKnown().token == state.token else { throw ListIssue.changed }
            return state
        }
        return try locked {
            let latest = try cached()
            if latest.bytes == data && latest.bookmark == updated { return latest }
            guard latest.token == state.token else { throw ListIssue.changed }
            state.bytes = data
            state.bookmark = updated
            state.token = UUID()
            return try persist(state)
        }
    }

    func edit(token: UUID, _ change: (inout SharedList) throws -> Void) throws -> MobileState {
        try locked {
            var state = try cached()
            guard token == state.token else { throw ListIssue.changed }
            var list = try state.list
            try change(&list)
            list.revision += 1
            let next = try list.encoded()
            _ = try SharedList.read(next)
            if let bookmark = state.bookmark {
                try access(bookmark) { file, refreshed in
                    try CoordinatedList.replace(file, expected: state.bytes, with: next)
                    state.bookmark = refreshed
                }
            }
            state.bytes = next
            state.token = UUID()
            return try persist(state)
        }
    }
}
