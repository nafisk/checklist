import Foundation

enum RepositoryError: LocalizedError {
    case unavailable, tracked, exposed, changed
    var errorDescription: String? {
        switch self {
        case .unavailable: "Checklist couldn't verify this Git folder. Choose a local folder or check Git and folder permissions."
        case .tracked: "Git already tracks files under .checklist. Choose another folder. An ignore rule cannot protect tracked files."
        case .exposed: "Git could include these tasks in a commit. Check the ignore rules or choose another folder."
        case .changed: "The repository changed. Choose the folder again."
        }
    }
}

struct Destination: Sendable {
    let file: URL
    let repository: Repository?
    let needsRule: Bool

    init(folder: URL) throws {
        guard (try? FileManager.default.destinationOfSymbolicLink(atPath: folder.path)) == nil
        else { throw StorageError.unsafe }
        let folder = folder.resolvingSymlinksInPath()
        repository = try Repository.find(in: folder)
        file = repository?.file ?? folder.appendingPathComponent("standup.json")
        needsRule = try repository?.isProtected() == false
    }
}

struct Repository: Sendable {
    let root: URL
    var file: URL { root.appendingPathComponent(".checklist/standup.json") }

    static func find(in folder: URL) throws -> Repository? {
        var dir = folder.standardizedFileURL
        guard !dir.pathComponents.contains(where: { $0.lowercased() == ".git" }) else {
            throw StorageError.unsafe
        }
        while dir.path != "/" {
            var info = stat()
            if lstat(dir.appendingPathComponent(".git").path, &info) == 0 {
                guard [S_IFREG, S_IFDIR].contains(info.st_mode & S_IFMT) else { throw StorageError.unsafe }
                return Repository(root: dir)
            }
            guard errno == ENOENT else { throw RepositoryError.unavailable }
            dir.deleteLastPathComponent()
        }
        return nil
    }

    // Never run through a shell or inherit GIT_DIR, index overrides or monitors.
    private func run(_ arguments: [String], executable: String = "/usr/bin/git") throws -> String {
        let process = Process()
        process.currentDirectoryURL = root
        process.executableURL = URL(fileURLWithPath: executable)
        process.environment = ["PATH": "/usr/bin:/bin", "HOME": NSHomeDirectory(),
                               "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null",
                               "GIT_OPTIONAL_LOCKS": "0", "GIT_TERMINAL_PROMPT": "0"]
        process.arguments = executable == "/usr/bin/git"
            ? ["-c", "core.fsmonitor=false", "-c", "core.untrackedCache=false"] + arguments : arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        try process.run()
        let bytes = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 ||
                (arguments.first == "check-ignore" && process.terminationStatus == 1)
        else { throw RepositoryError.unavailable }
        return String(decoding: bytes, as: UTF8.self)
    }

    func isProtected() throws -> Bool {
        let fm = FileManager.default
        let folder = file.deletingLastPathComponent()
        guard (try? fm.destinationOfSymbolicLink(atPath: folder.path)) == nil,
              (try? fm.destinationOfSymbolicLink(atPath: file.path)) == nil,
              !fm.fileExists(atPath: folder.appendingPathComponent(".git").path)
        else { throw StorageError.unsafe }
        _ = try run(["-p"], executable: "/usr/bin/xcode-select")
        let top = try run(["rev-parse", "--show-toplevel"]).dropLast()
        guard URL(fileURLWithPath: String(top)).resolvingSymlinksInPath().path == root.resolvingSymlinksInPath().path
        else { throw RepositoryError.changed }
        guard try run(["ls-files", "-z", "--", ":(icase).checklist"]).isEmpty else {
            throw RepositoryError.tracked
        }
        let paths = [".checklist/", ".checklist/standup.json", ".checklist/.temporary"]
        let ignored = try run(["check-ignore", "--no-index", "--"] + paths)
        return ignored.split(separator: "\n").map(String.init) == paths
    }

    // Called only after the user confirms adding the local rule.
    func addRule() throws {
        if try isProtected() { return }
        let path = try run(["rev-parse", "--path-format=absolute", "--git-path", "info/exclude"])
        let exclude = URL(fileURLWithPath: String(path.dropLast()))
        let info = exclude.deletingLastPathComponent()
        guard exclude.lastPathComponent == "exclude", info.lastPathComponent == "info",
              info.deletingLastPathComponent().lastPathComponent == ".git",
              exclude.resolvingSymlinksInPath().path == exclude.standardizedFileURL.path,
              (try? FileManager.default.destinationOfSymbolicLink(atPath: info.path)) == nil
        else { throw StorageError.unsafe }
        if !FileManager.default.fileExists(atPath: info.path) {
            try FileManager.default.createDirectory(at: info, withIntermediateDirectories: false)
        }
        let fd = open(exclude.path, O_WRONLY | O_APPEND | O_CREAT | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK, 0o600)
        guard fd >= 0 else { throw RepositoryError.unavailable }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var metadata = stat()
        guard fstat(fd, &metadata) == 0, metadata.st_mode & S_IFMT == S_IFREG, metadata.st_nlink == 1
        else { throw StorageError.unsafe }
        try handle.write(contentsOf: Data("\n/.checklist/\n".utf8))
        try handle.close()
        guard try isProtected() else { throw RepositoryError.exposed }
    }

    static func verify(_ file: URL) throws {
        guard let repo = try find(in: file.deletingLastPathComponent()) else {
            if file.deletingLastPathComponent().lastPathComponent == ".checklist" { throw RepositoryError.changed }
            return
        }
        guard repo.file.path == file.path, try repo.isProtected() else { throw RepositoryError.exposed }
    }
}
