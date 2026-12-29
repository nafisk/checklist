import Foundation

enum SuggestionError: LocalizedError {
    case rollover, overlap, expired
    var errorDescription: String? {
        switch self {
        case .rollover: "Start today in Checklist before preparing suggestions."
        case .overlap: "These times overlap. Choose another time or No time."
        case .expired: "That time is no longer available. Review the time options."
        }
    }
}

// Only display fields cross the bridge. Source references stay out of task text and HTML.
struct Suggestion: Codable {
    let title, day, why: String
    var slots: [String]  // ET, HH:mm-HH:mm. A slot is advice, never a calendar write.

    var kind: String? = nil
    var isBreak: Bool { kind == "break" }

    var normalized: String {
        Self.normalize(title)
    }

    static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                     locale: Locale(identifier: "en_US_POSIX"))
            .split(whereSeparator: { $0.isWhitespace || $0.isPunctuation }).joined(separator: " ")
    }

    static func clock() -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }

    func interval(_ slot: String) throws -> DateInterval {
        let halves = slot.components(separatedBy: "-")
        let f = Self.clock()
        func instant(_ time: String) throws -> Date {
            let text = day + " " + time
            guard let value = f.date(from: text), f.string(from: value) == text else { throw ProposalError.invalid }
            return value
        }
        guard halves.count == 2 else { throw ProposalError.invalid }
        let start = try instant(halves[0]), end = try instant(halves[1])
        guard start < end else { throw ProposalError.invalid }
        return DateInterval(start: start, end: end)
    }

    static func label(_ interval: DateInterval) -> String {
        let f = clock()
        f.dateFormat = "h:mm a"
        func display(_ date: Date) -> String { f.string(from: date).replacingOccurrences(of: ":00 ", with: " ") }
        return display(interval.start) + "–" + display(interval.end)
    }
}

struct SuggestionRequest: Decodable {
    struct Input: Decodable {
        let key, evidence, title, day, why: String
        let slots: [String]
        var kind: String? = nil
    }
    let base: String
    let items: [Input]
}

struct SuggestionChoice: Codable {
    let index: Int
    let slot: String
}

struct SuggestionDecision: Codable {
    let token, action: String
    let choices: [SuggestionChoice]
}

struct SuggestionQueue: Codable {
    struct Entry: Codable {
        let id, evidence: String
        var item: Suggestion
    }
    struct Seen: Codable {
        let first, intended: String
        var dismissed = false
    }
    var lastDismissed: String?
    var generation = "empty"
    var date = ""
    var stagedAt = Date.distantPast
    var entries: [Entry] = []
    var seen: [String: Seen] = [:]

    func token(_ selection: Selection, _ data: Data, _ now: Date) -> String {
        let parts = [selection.id.uuidString, generation, SharedList.today(now), Proposal.digest(data)]
        return Proposal.digest(Data(parts.joined(separator: "|").utf8))
    }

    private func exclusions(_ list: SharedList) -> (Set<String>, Set<String>) {
        let tasks = list.groups.joined().filter { !$0.isBreak }
        let titles = tasks.flatMap { [$0.title] + $0.checkpoints.map(\.title) }
        return (Set(list.deleted + list.activeIDs), Set(titles.map(Suggestion.normalize)))
    }

    // The full shortlist is replaced on each successful review. Never carry a stale time across midnight.
    @discardableResult
    mutating func stage(_ request: SuggestionRequest, for selection: Selection, list: Data, now: Date) throws -> Int {
        let saved = try SharedList.read(list)
        let today = SharedList.today(now)
        guard saved.date == today else { throw SuggestionError.rollover }
        guard request.base == token(selection, list, now) else { throw StorageError.changed }
        guard request.items.count <= 12 else { throw ProposalError.invalid }
        func valid(_ text: String, _ limit: Int) -> Bool {
            text.count <= limit && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !text.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) ||
                CharacterSet.newlines.contains($0) || $0.properties.isBidiControl }
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        func plus(_ days: Int) -> String { SharedList.today(calendar.date(byAdding: .day, value: days, to: now)!) }
        let horizon = plus(7), cutoff = plus(-90), yesterday = plus(-1)
        seen = seen.filter { $0.value.first >= cutoff }
        date = today
        stagedAt = now
        generation = UUID().uuidString
        entries = []
        lastDismissed = nil
        var (keys, titles) = exclusions(saved)
        for input in request.items {
            let item = Suggestion(title: input.title, day: input.day, why: input.why, slots: input.slots, kind: input.kind)
            let f = Suggestion.clock()
            f.dateFormat = "yyyy-MM-dd"
            guard input.kind == nil || (item.isBreak && !item.slots.isEmpty),
                  valid(input.key, 512), valid(input.evidence, 512), valid(input.title, 200),
                  valid(input.why, 240), !item.normalized.isEmpty, input.day.count == 10,
                  let day = f.date(from: input.day), f.string(from: day) == input.day,
                  (today...horizon).contains(input.day), input.slots.count <= 3 else { throw ProposalError.invalid }
            for slot in input.slots { _ = try item.interval(slot) }
            let id = "suggested-" + Proposal.digest(Data(input.key.utf8))
            let evidence = Proposal.digest(Data((id + "|" + input.evidence).utf8))
            let history = seen[evidence] ?? Seen(first: today, intended: input.day)
            // An unchanged flexible suggestion gets at most one extra morning. A future action can resurface on its date.
            guard entries.count < 3, !history.dismissed, history.first >= yesterday || history.intended == today,
                  !keys.contains(id), item.isBreak || !titles.contains(item.normalized) else { continue }
            keys.insert(id)
            if !item.isBreak { titles.insert(item.normalized) }
            seen[evidence] = history
            entries.append(Entry(id: id, evidence: evidence, item: item))
        }
        return try visible(saved, now: now).count
    }

    static func adding(_ choices: [SuggestionChoice], from items: [Entry], to list: SharedList) throws -> ListDocument {
        guard !choices.isEmpty, choices.count <= items.count,
              Set(choices.map(\.index)).count == choices.count,
              choices.allSatisfy({ items.indices.contains($0.index) }) else { throw ProposalError.invalid }
        var updated = list
        var chosen = [DateInterval]()
        for choice in choices {
            let entry = items[choice.index]
            if entry.item.isBreak && choice.slot.isEmpty { throw SuggestionError.expired }
            var time = ""
            if !choice.slot.isEmpty {
                guard entry.item.slots.contains(choice.slot) else { throw SuggestionError.expired }
                let interval = try entry.item.interval(choice.slot)
                guard !chosen.contains(where: { $0.start < interval.end && interval.start < $0.end }) else { throw SuggestionError.overlap }
                chosen.append(interval)
                time = Suggestion.label(interval)
            }
            updated.groups[entry.item.day == list.date ? 1 : 2].append(
                TaskRow(title: entry.item.title, day: entry.item.day, time: time, id: entry.id, isBreak: entry.item.isBreak))
        }
        updated.revision += 1
        return try ListDocument(updated.encoded())
    }

    func projection(_ selection: Selection, _ bytes: Data, now: Date = Date()) throws -> [String: Any] {
        let items = try visible(SharedList.read(bytes), now: now).map(\.item)
        return ["token": token(selection, bytes, now),
                "items": try JSONSerialization.jsonObject(with: JSONEncoder().encode(items))]
    }

    func visible(_ list: SharedList, now: Date) throws -> [Entry] {
        guard date == SharedList.today(now), list.date == date else { return [] }
        let (ids, titles) = exclusions(list)
        var booked = (list.events ?? [:]).values.compactMap { event -> DateInterval? in
            guard !event.cancelled, let start = event.start, let end = event.end else { return nil }
            return DateInterval(start: Date(timeIntervalSince1970: Double(start)), end: Date(timeIntervalSince1970: Double(end)))
        }
        // A scheduled range reserves the slot even without a linked calendar event.
        let clock = Suggestion.clock()
        for (group, tasks) in list.groups.enumerated() {
            for row in tasks {
                let day = SharedList.resolvedDay(row.day, group: group, base: list.date)
                func instant(_ minute: Int) -> Date? {
                    clock.date(from: day + String(format: " %02d:%02d", minute / 60, minute % 60))
                }
                for item in [row] + row.checkpoints.map(\.displayRow) {
                    if let event = list.events?[item.id], event.cancelled || (event.start != nil && event.end != nil) { continue }
                    guard let minutes = TaskClock.minutes(item.time), let first = minutes.first,
                          let start = instant(first) else { continue }
                    // A start-only task blocks a slot containing that instant, without guessing its duration.
                    let end = minutes.count == 2 ? instant(minutes[1]) : start.addingTimeInterval(1)
                    if let end, start < end { booked.append(DateInterval(start: start, end: end)) }
                }
            }
        }
        var result = [Entry]()
        for var entry in entries {
            guard !ids.contains(entry.id), entry.item.isBreak || !titles.contains(entry.item.normalized),
                  seen[entry.evidence]?.dismissed == false else { continue }
            entry.item.slots = try entry.item.slots.filter {
                let slot = try entry.item.interval($0)
                return slot.start > now && now.timeIntervalSince(stagedAt) < 7200 &&
                    !booked.contains { $0.start < slot.end && slot.start < $0.end }
            }
            result.append(entry)
            if result.count == 3 { break }
        }
        return result
    }
}

extension ChecklistStore {
    private func queueURL(_ selection: Selection) -> URL {
        support.appendingPathComponent("Suggestions").appendingPathComponent(selection.id.uuidString + ".json")
    }

    func suggestionQueue(_ selection: Selection) throws -> SuggestionQueue {
        let url = queueURL(selection)
        guard url.standardizedFileURL.path == url.resolvingSymlinksInPath().standardizedFileURL.path
        else { throw StorageError.unsafe }
        guard FileManager.default.fileExists(atPath: url.path) else { return SuggestionQueue() }
        guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
        else { throw StorageError.unsafe }
        let bytes = try Data(contentsOf: url)
        do {
            return try JSONDecoder().decode(SuggestionQueue.self, from: bytes)
        } catch is DecodingError {
            // Readers can still show saved tasks. Bind recovery to the damaged bytes.
            return SuggestionQueue(generation: "recover-" + Proposal.digest(bytes))
        }
    }

    private func writeQueue(_ queue: SuggestionQueue, _ selection: Selection) throws {
        let url = queueURL(selection)
        try createFolder(url.deletingLastPathComponent())
        guard url.standardizedFileURL.path == url.resolvingSymlinksInPath().standardizedFileURL.path else { throw StorageError.unsafe }
        try JSONEncoder().encode(queue).write(to: url, options: .atomic)
    }

    func stageSuggestions(_ request: SuggestionRequest, selection: Selection, preview: Bool, now: Date = Date()) throws -> Int {
        try locked {
            let data = try read(selection)
            var queue = try suggestionQueue(selection)
            let recovering = queue.generation.hasPrefix("recover-")
            let count = try queue.stage(request, for: selection, list: data, now: now)
            guard try read(selection) == data else { throw StorageError.changed }
            if !preview {
                if recovering {
                    let url = queueURL(selection)
                    try FileManager.default.copyItem(at: url, to: url.appendingPathExtension(UUID().uuidString + ".bak"))
                }
                try writeQueue(queue, selection)
            }
            return count
        }
    }

    func decide(_ request: SuggestionDecision, selection: Selection, before: Data, now: Date = Date()) throws -> Data {
        try locked {
            guard try read(selection) == before else { throw StorageError.changed }
            var queue = try suggestionQueue(selection)
            guard queue.token(selection, before, now) == request.token else { throw StorageError.changed }
            let previous = try ListDocument(before)
            let list = previous.list
            let items = try queue.visible(list, now: now)
            let choices = request.choices
            if request.action == "undoDismiss", choices.isEmpty, let key = queue.lastDismissed,
               queue.seen[key]?.dismissed == true {
                queue.seen[key]?.dismissed = false
                queue.lastDismissed = nil
                queue.generation = UUID().uuidString
                try writeQueue(queue, selection)
                return before
            }
            if request.action == "dismiss" {
                guard choices.count == 1, items.indices.contains(choices[0].index) else { throw ProposalError.invalid }
                let key = items[choices[0].index].evidence
                queue.seen[key]?.dismissed = true
                queue.lastDismissed = key
                queue.generation = UUID().uuidString
                try writeQueue(queue, selection)
                return before
            }
            guard request.action == "add" else { throw ProposalError.invalid }
            guard !FileManager.default.fileExists(atPath: inbox(selection).path) else { throw ProposalError.pending }
            let next = try SuggestionQueue.adding(choices, from: items, to: list)
            try Repository.verify(selection.file)
            try commit(next, replacing: previous, selection: selection, source: .edit("Approved suggestions"))
            return next.bytes
        }
    }
}
