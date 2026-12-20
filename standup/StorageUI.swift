import AppKit
import UniformTypeIdentifiers

@MainActor
struct StorageUI {
    let store: ChecklistStore
    var answer: ((NSAlert) -> Int)?
    var pickFolder: (() -> URL?)?
    private(set) var damagedPointer: Data?

    private func ask(_ title: String, _ detail: String, _ choices: [String]) -> Int {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        for choice in choices {
            let button = alert.addButton(withTitle: choice)
            if choice == "Cancel" { button.keyEquivalent = "\u{1b}" }
        }
        if let answer { return answer(alert) }
        return alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
    }

    func retrySetup(_ error: Error) -> Bool {
        ask("Couldn’t open the list", error.localizedDescription, ["Try again", "Cancel"]) == 0
    }

    func explain(_ error: Error) {
        let detail = error is InvalidState ? "Choose a valid Checklist file named standup.json." : error.localizedDescription
        _ = ask("Couldn’t use this list", detail, ["OK"])
    }

    private func folder() -> URL? {
        if let pickFolder { return pickFolder() }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.message = "Choose a folder containing standup.json or the repository that holds your list."
        return panel.runModal() == .OK ? panel.url : nil
    }

    struct Opened {
        let selection: Selection
        var created = false
    }

    func start() async throws -> Opened? {
        let configured: Selection?
        do {
            configured = try store.configured()
        } catch StorageError.unavailable {
            var recoveryUI = self
            recoveryUI.damagedPointer = try Data(contentsOf: store.pointer)
            return try await recoveryUI.recover(StorageError.unavailable, nil)
        }
        do {
            if let found = try store.discover() {
                let selected = try await Task.detached { [store] in
                    if configured == nil {
                        return try store.select(found.file, action: .open, expected: nil)
                    }
                    try Repository.verify(found.file)
                    _ = try Brief.displayData(from: store.read(found))
                    return found
                }.value
                return Opened(selection: selected)
            }
        } catch StorageError.ambiguous {
            let which = ask("Which list should Checklist open?",
                            "Both folders contain tasks. The other file will stay in place.",
                            ["Stand-up Checklist", "Nafis Organizer", "Cancel"])
            guard which == 0 || which == 1 else { return nil }
            let file = which == 0 ? store.local : store.legacy
            return try await confirm(file, .open, nil)
        } catch {
            return try await recover(error, configured)
        }
        switch ask("Where should Checklist save your tasks?",
                   "Start with a private folder on this Mac. You can change it anytime in Settings.",
                   ["Start on this Mac", "Choose a folder…", "Cancel"]) {
        case 0: return try await confirm(store.local, .create(Date()), nil)
        case 1: return try await choose(.create(Date()), expected: nil)
        default: return nil
        }
    }

    private func recover(_ error: Error, _ expected: Selection?) async throws -> Opened? {
        var choices = ["Locate…"]
        if hasRecovery { choices.append("Restore…") }
        choices.append("Cancel")
        let choice = ask("Can’t open the saved checklist", error.localizedDescription +
                         "\nReconnect the drive or locate a list. No tasks were replaced.", choices)
        if choice == 0 { return try await choose(.open, expected: expected) }
        if choice == 1 && hasRecovery { return try await restore(expected) }
        return nil
    }

    private var hasRecovery: Bool {
        let files = try? FileManager.default.contentsOfDirectory(atPath: store.recovery.path)
        return files?.contains { $0.hasSuffix(".json") } == true
    }

    private func restore(_ expected: Selection?) async throws -> Opened? {
        let panel = NSOpenPanel()
        panel.directoryURL = store.recovery
        panel.message = "Choose a recovery copy, then choose an empty destination folder."
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return try await choose(.restore(url), expected: expected)
    }

    func settings(_ selection: Selection, snapshot: Data) async throws -> Opened? {
        var options = ["Reveal in Finder", "Move list…", "Open list…"]
        if hasRecovery { options += ["Restore…", "Manage recovery copies…"] }
        options.append("Cancel")
        switch ask("Storage", "Your current checklist\n" + selection.file.path, options) {
        case 0: NSWorkspace.shared.activateFileViewerSelecting([selection.file])
        case 1: return try await choose(.copy(selection, snapshot), expected: selection)
        case 2: return try await choose(.open, expected: selection)
        case 3 where hasRecovery: return try await restore(selection)
        case 4 where hasRecovery: NSWorkspace.shared.open(store.recovery)
        default: break
        }
        return nil
    }

    private func choose(_ requested: ChecklistStore.Action, expected: Selection?) async throws -> Opened? {
        guard let folder = folder() else { return nil }
        let destination = try await Task.detached { try Destination(folder: folder) }.value
        let file = destination.file
        let exists = FileManager.default.fileExists(atPath: file.path)
        var action = requested
        if case .create = action, exists { action = .open }
        var detail = file.path
        let button: String
        switch action {
        case .open:
            guard exists else { throw StorageError.missing }
            _ = try Brief.displayData(from: store.contents(file))
            button = "Open list"
        case .create: button = "Create list"
        case .restore: button = "Restore copy"
        case .copy:
            button = "Move list"
            detail += "\n\nThe original stays in place. A recovery copy will be saved in " + store.recovery.path
        }
        if exists && action.writesFile { throw StorageError.exists }
        if destination.repository != nil {
            if destination.needsRule {
                detail += "\n\nAdd /.checklist/ to Git’s local info/exclude? This affects linked worktrees too."
            }
            detail += "\n\nNormal commits will skip your tasks. Git won’t back them up. Cleaning ignored files can delete them."
        }
        detail += "\n\nFor iPhone or iPad, choose this same folder in iCloud Drive. Anyone with access may read your tasks. Let changes sync before editing on another device."
        let accept = destination.needsRule ? "Add rule and " + button.lowercased() : button
        guard ask(button + "?", detail, [accept, "Cancel"]) == 0 else { return nil }
        guard FileManager.default.fileExists(atPath: folder.path) else { throw StorageError.missing }
        if destination.needsRule {
            try await Task.detached { try destination.repository?.addRule() }.value
        }
        return try await confirm(file, action, expected)
    }

    private func confirm(_ file: URL, _ action: ChecklistStore.Action, _ expected: Selection?) async throws -> Opened {
        let selected = try await Task.detached { [store, damagedPointer] in
            try store.select(file, action: action, expected: expected, damagedPointer: damagedPointer)
        }.value
        if case .create = action { return Opened(selection: selected, created: true) }
        return Opened(selection: selected)
    }
}
