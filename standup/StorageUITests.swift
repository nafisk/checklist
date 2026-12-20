import AppKit

@main
enum StorageUITests {
    @MainActor static func main() async throws {
        umask(0o077)
        _ = NSApplication.shared
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: home) }
        let store = ChecklistStore(home: home)
        let folder = home.appendingPathComponent("list")
        var ui = StorageUI(store: store, answer: { alert in
            precondition(alert.buttons.map(\.title) == ["Start on this Mac", "Choose a folder…", "Cancel"])
            return 2
        })
        let canceled = try await ui.start()
        precondition(canceled == nil && !fm.fileExists(atPath: store.support.path))
        ui.answer = { _ in 1 }
        ui.pickFolder = { nil }
        let pickerCanceled = try await ui.start()
        precondition(pickerCanceled == nil && !fm.fileExists(atPath: store.support.path))
        ui.answer = { _ in 0 }
        let started = try await ui.start()!
        precondition(started.created && started.selection.file == store.local)
        ui.answer = { _ in fatalError("Returning users should skip setup") }
        let reopened = try await ui.start()!
        precondition(!reopened.created && reopened.selection == started.selection)
        let original = try store.read(started.selection)
        try store.createFolder(folder)
        ui.pickFolder = { folder }
        ui.answer = { alert in alert.messageText == "Storage" ? 1 : 0 }
        let moved = try await ui.settings(started.selection, snapshot: original)!
        let copy = try store.read(moved.selection)
        precondition(copy == original && moved.selection.id != started.selection.id)
        try fm.removeItem(at: moved.selection.file)
        ui.answer = { alert in
            precondition(alert.buttons.map(\.title) == ["Locate…", "Restore…", "Cancel"])
            return 2
        }
        let missing = try await ui.start()
        precondition(missing == nil && !fm.fileExists(atPath: moved.selection.file.path))
        ui.pickFolder = { store.support }
        ui.answer = { _ in 0 }
        let located = try await ui.start()!
        precondition(located.selection.file == store.local && !located.created)
        try Data("broken".utf8).write(to: store.pointer)
        let repaired = try await ui.start()!
        precondition(repaired.selection.file == store.local && !repaired.created)
        print("PASS: native setup choices, both cancel paths, first launch, existing list, move and locate")
    }
}
