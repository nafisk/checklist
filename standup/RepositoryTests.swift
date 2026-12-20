import Foundation

@main
enum RepositoryTests {
    static func main() throws {
        umask(0o077)
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: home) }
        let store = ChecklistStore(home: home)
        let repo = home.appendingPathComponent("test repo")
        let nested = repo.appendingPathComponent("other")
        let linked = home.appendingPathComponent("linked")
        func git(_ folder: URL, _ args: String...) throws {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            p.currentDirectoryURL = folder
            p.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin", "GIT_CONFIG_NOSYSTEM": "1"]
            p.arguments = ["-c","user.name=Test","-c","user.email=test@example.invalid"] + args
            try p.run()
            p.waitUntilExit()
            precondition(p.terminationStatus == 0)
        }
        func rejects(_ operation: () throws -> Void) {
            do { try operation(); fatalError("Unsafe Git destination accepted") } catch { }
        }
        try git(home, "init", "-q", repo.path)
        try git(repo, "commit", "-q", "--allow-empty", "-m", "example")
        try git(repo, "worktree", "add", "-q", "--detach", linked.path)
        try git(repo, "init", "-q", nested.path)
        let proposed = try Destination(folder: repo)
        precondition(proposed.needsRule)
        rejects { try store.select(proposed.file, action: .create(Date()), expected: nil) }
        precondition(!fm.fileExists(atPath: proposed.file.path))
        let worktree = try Destination(folder: linked)
        try worktree.repository!.addRule()
        try Repository.verify(worktree.file)
        try Repository.verify(proposed.file)
        let child = try Destination(folder: nested)
        precondition(child.needsRule && child.file != proposed.file)
        try Data("/.checklist/\n".utf8).write(to: nested.appendingPathComponent(".gitignore"))
        try Repository.verify(child.file)
        let selected = try store.select(proposed.file, action: .create(Date()), expected: nil)
        let original = try store.read(selected)
        var edit = try checked(original)
        edit["revision"] = 1
        let update = try JSONSerialization.data(withJSONObject: edit)
        let rules = repo.appendingPathComponent(".gitignore")
        try Data("!/.checklist/\n!/.checklist/standup.json\n".utf8).write(to: rules)
        rejects { try store.save(update, replacing: original, selection: selected) }
        let untouched = try store.read(selected)
        precondition(untouched == original)
        try fm.removeItem(at: rules)
        try store.save(update, replacing: original, selection: selected)
        try Data().write(to: repo.appendingPathComponent(".checklist/other"))
        try git(repo, "add", "-f", ".checklist/other")
        rejects { _ = try Destination(folder: repo) }
        let hidden = nested.appendingPathComponent(".checklist")
        try fm.createSymbolicLink(at: hidden, withDestinationURL: home)
        rejects { _ = try Destination(folder: nested) }
        rejects { try store.select(child.file, action: .copy(selected, update), expected: selected) }
        precondition(!fm.fileExists(atPath: home.appendingPathComponent("standup.json").path))
        print("PASS: Git worktrees, nested repos, local excludes, changed rules, tracked siblings and symlinks")
    }
}
