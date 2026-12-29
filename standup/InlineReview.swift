import AppKit

// Prompt text lives in the conversation. Store only today's answers and read markers.
private struct ReviewReceipts: Codable {
    var day: String
    var revision = 0
    var answers = [String: String]()
    var read = Set<String>()
}

struct InlineRequest: Decodable {
    enum Action: String, Decodable { case read, add, undo, answer, dismiss, restore }
    let action: Action
    let questions: [String]
    let debrief: String
    let scope, token: String?
    let choices: [SuggestionChoice]?
    let answers: [String: String]?

    func validate() throws {
        guard questions.count <= 6, Set(questions).count == questions.count,
              (questions + (debrief.isEmpty ? [] : [debrief])).allSatisfy({ text in
                  !text.trimmingCharacters(in: .whitespaces).isEmpty && text.count <= 400 &&
                  !text.unicodeScalars.contains { $0.properties.isBidiControl ||
                      CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) }
              }) else { throw ProposalError.invalid }
    }
}

private struct InlineReview {
    let selection: Selection
    let request: InlineRequest
    let before: ListDocument
    let scope, token: String
    let items: [SuggestionQueue.Entry]
    let undo: Version?
    let receiptFile: URL
    let receipts: ReviewReceipts

    static func key(_ text: String) -> String { Proposal.digest(Data(text.utf8)) }

    init(_ request: InlineRequest, selection: Selection, now: Date) throws {
        self.selection = selection
        self.request = request
        before = try ListDocument(store.read(selection))
        let day = SharedList.today(now)
        scope = Self.key(selection.id.uuidString + day)
        guard request.scope == scope || (request.scope == nil && request.action == .read)
        else { throw StorageError.changed }
        receiptFile = store.support.appendingPathComponent("Review-" + selection.id.uuidString + ".json")
        guard receiptFile.standardizedFileURL.path == receiptFile.resolvingSymlinksInPath().path else { throw StorageError.unsafe }
        var state = ReviewReceipts(day: day)
        if FileManager.default.fileExists(atPath: receiptFile.path) {
            let saved = try JSONDecoder().decode(ReviewReceipts.self, from: Data(contentsOf: receiptFile))
            if saved.day == day { state = saved }
        }
        receipts = state
        let queue = try store.suggestionQueue(selection)
        guard !queue.generation.hasPrefix("recover-") else { throw StorageError.unavailable }
        items = try queue.visible(before.list, now: now)
        let base = queue.token(selection, before.bytes, now)
        token = Proposal.digest(try JSONEncoder().encode([base, String(state.revision), request.debrief] + request.questions))
        if let file = try store.versions(selection).first, before.list.date == day,
           let version = try? JSONDecoder().decode(Version.self, from: Data(contentsOf: file)),
           version.inlineResult == Proposal.digest(before.bytes) {
            undo = version
        } else { undo = nil }
    }

    func display() throws -> [String: Any] {
        let saved = try Brief.calendarDisplay(before.bytes, appearance: Appearance.load(in: store.support))
        guard var result = try JSONSerialization.jsonObject(with: saved) as? [String: Any] else { throw InvalidState() }
        result["scope"] = scope
        result["token"] = token
        result["suggestions"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(items.map(\.item)))
        result["canUndo"] = undo != nil
        result["questions"] = request.questions
        result["answers"] = Dictionary(uniqueKeysWithValues: request.questions.enumerated().compactMap { index, question in
            receipts.answers[Self.key(question)].map { (String(index), $0) }
        })
        result["debrief"] = request.debrief
        result["read"] = receipts.read.contains(Self.key(request.debrief))
        return result
    }

    enum Change {
        case tasks(ListDocument)
        case notes(ReviewReceipts, [String])
    }

    func change() throws -> Change {
        guard request.token == token else { throw StorageError.changed }
        var state = receipts
        state.revision += 1
        switch request.action {
        case .read: throw ProposalError.invalid
        case .answer:
            guard let answers = request.answers, !answers.isEmpty else { throw ProposalError.invalid }
            var lines = [String]()
            for (key, answer) in answers.sorted(by: { $0.key < $1.key }) {
                guard let index = Int(key), String(index) == key, request.questions.indices.contains(index),
                      ["yes", "skip"].contains(answer) else { throw ProposalError.invalid }
                let question = request.questions[index]
                let id = Self.key(question)
                guard state.answers[id] == nil else { throw StorageError.changed }
                state.answers[id] = answer
                lines.append("Record " + answer + " · " + question)
            }
            return .notes(state, lines)
        case .dismiss, .restore:
            let key = Self.key(request.debrief)
            guard !request.debrief.isEmpty, state.read.contains(key) == (request.action == .restore)
            else { throw StorageError.changed }
            if request.action == .dismiss { state.read.insert(key) } else { state.read.remove(key) }
            return .notes(state, [(request.action == .dismiss ? "Dismiss · " : "Restore · ") + request.debrief])
        case .add, .undo:
            guard !FileManager.default.fileExists(atPath: store.inbox(selection).path) else { throw ProposalError.pending }
            if request.action == .add {
                return .tasks(try SuggestionQueue.adding(request.choices ?? [], from: items, to: before.list))
            }
            guard let undo else { throw StorageError.changed }
            return .tasks(try ListDocument(undo.restored(over: before.bytes)))
        }
    }
}

@MainActor
func runInlineReview(_ request: InlineRequest) throws -> [String: Any] {
    try request.validate()
    guard let selection = try store.configured() else { throw ProposalError.unconfigured }
    func snapshot() throws -> InlineReview { try InlineReview(request, selection: selection, now: Date()) }
    let review = try store.locked { try snapshot() }
    if request.action == .read { return try review.display() }
    let lines: [String]
    switch try review.change() {
    case .tasks(let next): lines = differences(review.before.list, next.list)
    case .notes(_, let summary): lines = summary
    }
    // App-only tools are a presentation boundary. A direct CLI call must also require consent.
    #if CLI_FIXTURE
    var prompt = ReviewUI(store: store, selection: selection, snapshot: review.before.bytes)
    guard base.resolvingSymlinksInPath().path.hasPrefix(FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path + "/")
    else { throw StorageError.unsafe }
    _ = NSApplication.shared.setActivationPolicy(.prohibited)
    prompt.answer = { alert in
        let scroll = alert.accessoryView as? NSScrollView
        precondition((scroll?.documentView as? NSTextView)?.string == lines.joined(separator: "\n\n"))
        return ProcessInfo.processInfo.environment["FIXTURE_CONFIRM"] == "yes" ? .alertSecondButtonReturn : .alertFirstButtonReturn
    }
    #else
    let prompt = ReviewUI(store: store, selection: selection, snapshot: review.before.bytes)
    _ = NSApplication.shared.setActivationPolicy(.accessory)
    NSApplication.shared.activate(ignoringOtherApps: true)
    #endif
    guard prompt.confirmInline(lines) else { return ["cancelled": true] }

    // Never hold the writer lock during a prompt. Check the day, queue, slots and list again.
    let changedTasks = try store.locked {
        let current = try snapshot()
        switch try current.change() {
        case .tasks(let next):
            try Repository.verify(selection.file)
            let add = request.action == .add
            try store.commit(next, replacing: current.before, selection: selection,
                             source: .edit(add ? "Added from chat" : "Undo chat addition"), inlineAdd: add)
            guard try store.read(selection) == next.bytes else { throw StorageError.changed }
            return true
        case .notes(let state, _):
            let bytes = try JSONEncoder().encode(state)
            try bytes.write(to: current.receiptFile, options: .atomic)
            guard try Data(contentsOf: current.receiptFile) == bytes else { throw StorageError.changed }
            return false
        }
    }
    let published = changedTasks && (try? publishWidget(selection)) != nil
    var result = try store.locked { try snapshot().display() }
    result["widgetRequested"] = published
    return result
}
