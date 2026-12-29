import AppKit

@MainActor
struct ReviewUI {
    let store: ChecklistStore
    let selection: Selection
    let snapshot: Data
    var answer: ((NSAlert) -> NSApplication.ModalResponse)?

    private func ask(_ alert: NSAlert) -> NSApplication.ModalResponse {
        if let answer { return answer(alert) }
        return alert.runModal()
    }

    private func show(_ alert: NSAlert, lines: [String]) {
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 460, height: 250))
        scroll.hasVerticalScroller = true
        let text = NSTextView(frame: scroll.bounds)
        text.isEditable = false
        text.isRichText = false
        text.isVerticallyResizable = true
        text.textContainer?.widthTracksTextView = true
        text.textContainerInset = NSSize(width: 8, height: 8)
        text.font = .systemFont(ofSize: 14)
        text.string = lines.joined(separator: "\n\n")
        scroll.documentView = text
        alert.accessoryView = scroll
    }

    func confirmInline(_ lines: [String]) -> Bool {
        let alert = NSAlert()
        alert.messageText = "Confirm changes from chat"
        alert.informativeText = "Only Checklist will change. Times are Eastern. No messages or calendar updates will be sent."
        show(alert, lines: lines)
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Confirm")
        return ask(alert) == .alertSecondButtonReturn
    }

    func review() async throws -> Bool {
        let url = store.inbox(selection)
        guard FileManager.default.fileExists(atPath: url.path) else { throw ProposalError.missing }
        guard try store.read(selection) == snapshot else { throw StorageError.changed }
        let bytes = try Data(contentsOf: url)
        let alert = NSAlert()
        let proposal: Proposal
        do {
            proposal = try Proposal(bytes, selection: selection, before: snapshot)
        } catch {
            alert.messageText = "This proposal can’t be applied"
            alert.informativeText = error.localizedDescription
            alert.addButton(withTitle: "Close")
            alert.addButton(withTitle: "Discard proposal")
            if ask(alert) == .alertSecondButtonReturn { try store.discard(bytes, selection: selection) }
            return false
        }
        alert.messageText = "Review proposed changes"
        alert.informativeText = "Submitted as “" + proposal.agent + "”. Review all changes before applying them to this list."
        show(alert, lines: proposal.changes)
        alert.addButton(withTitle: "Later")
        alert.addButton(withTitle: "Apply changes")
        alert.addButton(withTitle: "Discard")
        switch ask(alert) {
        case .alertSecondButtonReturn:
            try await Task.detached { [store, selection, snapshot] in
                try store.save(proposal.result, replacing: snapshot, selection: selection,
                               source: .approval(proposal))
            }.value
            return true
        case .alertThirdButtonReturn:
            try store.discard(bytes, selection: selection)
            return false
        default: return false
        }
    }

    func history() async throws -> Bool {
        guard try store.read(selection) == snapshot else { throw StorageError.changed }
        let files = try store.versions(selection)
        let alert = NSAlert()
        alert.messageText = "Change history"
        guard !files.isEmpty else {
            alert.informativeText = "Changes made here will appear after your next save."
            _ = ask(alert)
            return false
        }
        alert.informativeText = "Choose a change to see what happened or restore the list from just before it. Up to 30 changes are kept on this Mac."
        let menu = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 440, height: 30))
        let decoder = JSONDecoder()
        var readable = [Version]()
        for file in files {
            guard let data = try? Data(contentsOf: file),
                  let version = try? decoder.decode(Version.self, from: data),
                  (try? SharedList.read(version.before)) != nil else { continue }
            readable.append(version)
            menu.addItem(withTitle: "\(readable.count).  #\(version.revision + 1) · " +
                version.timestamp.formatted(date: .abbreviated, time: .standard) + " · " + version.actor)
        }
        guard !readable.isEmpty else { throw InvalidState() }
        if readable.count < files.count { alert.informativeText += " Some damaged entries were skipped." }
        alert.accessoryView = menu
        alert.addButton(withTitle: "View change")
        alert.addButton(withTitle: "Cancel")
        guard ask(alert) == .alertFirstButtonReturn, readable.indices.contains(menu.indexOfSelectedItem) else { return false }
        let version = readable[menu.indexOfSelectedItem]
        let restored = try version.restored(over: snapshot)
        let preview = NSAlert()
        preview.messageText = "Restore the list before this change?"
        preview.informativeText = "This restores the entire list, including its date and order. Your current version will be kept in history."
        let diff = try differences(SharedList.read(snapshot), SharedList.read(restored))
        show(preview, lines: ["Recorded change"] + version.changes + ["Restoring now would make these changes"] + diff)
        preview.addButton(withTitle: "Cancel")
        preview.addButton(withTitle: "Restore list")
        guard ask(preview) == .alertSecondButtonReturn else { return false }
        try await Task.detached { [store, selection, snapshot] in
            try store.save(restored, replacing: snapshot, selection: selection,
                           source: .restore(version.revision))
        }.value
        return true
    }
}
