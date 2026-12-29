import Foundation

private func readInput(limit: Int) throws -> Data {
    var data = Data()
    while let chunk = try FileHandle.standardInput.read(upToCount: limit + 1 - data.count), !chunk.isEmpty {
        data.append(chunk)
        guard data.count <= limit else { throw ProposalError.invalid }
    }
    return data
}

// Stable categories for agents. Never forward raw filesystem diagnostics to MCP.
private func exitCode(_ error: Error) -> Int32 {
    switch error {
    case ProposalError.invalid, is DecodingError: 2
    case ProposalError.stale, StorageError.changed: 3
    case ProposalError.pending: 4
    case ProposalError.rollover, ListIssue.rollover: 5
    case ProposalError.unconfigured, StorageError.missing: 6
    case StorageError.busy: 7
    default: 1
    }
}

@MainActor
func runCLI() {
    #if CLI_FIXTURE
    if CommandLine.arguments.dropFirst().first == "--fixture-widget-tap" {
        do {
            guard CommandLine.arguments.count == 3, let url = URL(string: CommandLine.arguments[2]) else { throw InvalidState() }
            try setCompletion(from: url)
            exit(0)
        } catch { exit(1) }
    }
    #endif
    if CommandLine.arguments.dropFirst().first == "--inline-review" {
        do {
            guard CommandLine.arguments.count == 2 else { throw ProposalError.invalid }
            let request = try JSONDecoder().decode(InlineRequest.self, from: readInput(limit: 65_536))
            let result = try runInlineReview(request)
            FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: result))
            exit(0)
        } catch is SuggestionError {
            exit(8)
        } catch { exit(exitCode(error)) }
    }

    // Staging never opens a window or writes to the task file. Approval is native-only.
    if let command = CommandLine.arguments.dropFirst().first,
       ["--suggestion-base", "--check-suggestions", "--stage-suggestions", "--calendar-base", "--proposal-base", "--check-proposal", "--propose", "--proposal-status"].contains(command) {
        do {
            guard CommandLine.arguments.count == 2 else { throw ProposalError.invalid }
            guard let selection = try store.configured() else { throw ProposalError.unconfigured }
            switch command {
            case "--suggestion-base":
                print(try store.suggestionQueue(selection).token(selection, store.read(selection), Date()))
            case "--check-suggestions", "--stage-suggestions":
                // Preserve missing-file errors before parsing stdin. Staging reads under the writer lock.
                try store.requireFile(selection)
                let raw = try readInput(limit: 65_536)
                let request = try JSONDecoder().decode(SuggestionRequest.self, from: raw)
                let preview = command == "--check-suggestions"
                let count = try store.stageSuggestions(request, selection: selection, preview: preview)
                if !preview { try? publishWidget(selection) }
                print(preview ? "Available for review:" : "Staged for review:", count, "· No tasks changed.")
            case "--proposal-base", "--calendar-base":
                FileHandle.standardOutput.write(try Proposal.base(store.read(selection), selection: selection, includeEvents: command == "--calendar-base"))
            case "--proposal-status":
                let before = try store.read(selection)
                let inbox = store.inbox(selection)
                if !FileManager.default.fileExists(atPath: inbox.path) { print("none") }
                else if (try? Proposal(Data(contentsOf: inbox), selection: selection, before: before)) != nil { print("pending") }
                else { print("stale") }
            default:
                try store.requireFile(selection)
                let raw = try readInput(limit: 512_000)
                if command == "--propose" {
                    try store.stage(raw, selection: selection)
                    print("Pending review in Checklist. No tasks changed.")
                } else {
                    let draft = try Proposal(raw, selection: selection, before: store.read(selection))
                    print("Valid proposal. Review lines:", draft.changes.count)
                }
            }
            exit(0)
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? "Cannot read the list or proposal."
            FileHandle.standardError.write(Data((message + "\n").utf8))
            exit(exitCode(error))
        }
    }

    // Finish read-only commands before starting AppKit or creating any data files.
    if let command = CommandLine.arguments.dropFirst().first,
       ["--review-html", "--export-html", "--export-json", "--render-html", "--data-path"].contains(command) {
        do {
            guard CommandLine.arguments.count == 2 else { throw InvalidState() }
            if command == "--data-path" {
                let current = try store.active()
                _ = try SharedList.read(store.read(current))
                print(current.file.path)
                exit(0)
            }
            lazy var appearance = Appearance.load(in: store.support)
            let display: Data
            if command == "--review-html" {
                let input = try Brief.displayData(fromInput: readInput(limit: SharedList.byteLimit - 1))
                let selection = try store.active()
                let saved = try store.read(selection)
                guard try Brief.displayData(from: saved) == input else { throw StorageError.changed }
                let projected = try Brief.calendarDisplay(saved, appearance: appearance)
                guard var view = try JSONSerialization.jsonObject(with: projected) as? [String: Any] else { throw InvalidState() }
                if let queue = try? store.suggestionQueue(selection), !queue.generation.hasPrefix("recover-"),
                   let projection = try? queue.projection(selection, saved) {
                    view["suggestions"] = projection["items"]
                } else {
                    view["reviewUnavailable"] = true
                }
                display = try JSONSerialization.data(withJSONObject: view, options: .sortedKeys)
            } else if command == "--render-html" {
                let input = try readInput(limit: SharedList.byteLimit - 1)
                display = try Brief.displayData(fromInput: input)
            } else {
                let saved = try store.read(store.active())
                display = command == "--export-html"
                    ? try Brief.calendarDisplay(saved, appearance: appearance)
                    : try Brief.displayData(from: saved)
            }
            if command == "--export-json" {
                FileHandle.standardOutput.write(display)
            } else {
                var preview = appearance
                preview.layout = .grouped
                print(try Brief.html(with: display, appearance: preview))
            }
            exit(0)
        } catch {
            let message = command == "--render-html"
                ? "Expected a date and three groups of [title, done, day, time] rows."
                : (error as? LocalizedError)?.errorDescription ?? "Cannot read the saved list. Open Checklist to check storage."
            FileHandle.standardError.write(Data((message + "\n").utf8))
            exit(exitCode(error))
        }
    }

    if CommandLine.arguments.contains("--widget-status") || CommandLine.arguments.contains("--refresh-widget") {
        guard CommandLine.arguments.count == 2 else { exit(2) }
    }
    if CommandLine.arguments.contains("--widget-status") { reportWidgetStatus() }

    // Standalone refresh for the morning brief, without opening the editor.
    if CommandLine.arguments.contains("--refresh-widget") {
        do {
            try publishWidget(store.active())
            print("Widget snapshot refreshed, timeline reload requested")
            reportWidgetStatus()
        } catch { print("Widget refresh failed");exit(1) }
    }
}
