import Foundation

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

    func connect(_ directory: URL, replacing token: UUID) throws -> MobileState {
        guard directory.startAccessingSecurityScopedResource() else { throw ListIssue.unavailable }
        defer { directory.stopAccessingSecurityScopedResource() }
        let bookmark = try directory.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        let data = try CoordinatedList.read(directory.appendingPathComponent("standup.json"))
        _ = try SharedList.read(data)
        return try locked {
            let old = try cached()
            guard old.token == token else { throw ListIssue.changed }
            if old.bookmark == nil {
                try old.bytes.write(to: folder.appendingPathComponent("local.json"), options: .atomic)
            }
            return try persist(MobileState(bytes: data, bookmark: bookmark))
        }
    }

    func disconnect() throws -> MobileState {
        try locked {
            guard try cached().bookmark != nil else { throw ListIssue.changed }
            return try persist(MobileState(bytes: Data(contentsOf: folder.appendingPathComponent("local.json"))))
        }
    }

    func read() throws -> MobileState {
        var state = try locked { try cached() }
        guard let bookmark = state.bookmark else { return state }
        let (data, updated) = try access(bookmark) { (try CoordinatedList.read($0), $1) }
        return try locked {
            guard try cached().token == state.token else { throw ListIssue.changed }
            if state.bytes == data && updated == bookmark { return state }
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
            let next = try JSONEncoder().encode(list)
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
