import Foundation

func testSuggestions(_ store: ChecklistStore) throws {
    let now = Suggestion.clock().date(from: "2026-12-19 08:00")!
    let selection = try store.select(store.local, action: .create(now), expected: nil)
    let before = try store.read(selection)
    let row = SuggestionRequest.Input(key: "outcome", evidence: "first", title: "Buy supplies",
                                      day: "2026-12-19", why: "Running low", slots: ["12:00-12:30"])
    let future = SuggestionRequest.Input(key: "reserve", evidence: "first", title: "Reserve seats",
                                         day: "2026-12-22", why: "On sale Tuesday", slots: [])
    let overlap = SuggestionRequest.Input(key: "other", evidence: "first", title: "Review notes",
                                          day: row.day, why: "Review before meeting", slots: ["12:10-12:40"])
    func token() throws -> String { try store.suggestionQueue(selection).token(selection, before, now) }
    func rejected<E: Error & Equatable>(_ expected: E, _ body: () throws -> Void) {
        do { try body(); fatalError("Invalid decision succeeded") }
        catch { precondition(error as? E == expected, "Expected \(expected), got \(error)") }
    }
    let spare = SuggestionRequest.Input(key: "fourth", evidence: "first", title: "Return samples",
                                        day: row.day, why: "Due soon", slots: ["08:30-09:00"])
    let request = SuggestionRequest(base: try token(), items: [row, row, future, overlap, spare])
    let count = try store.stageSuggestions(request, selection: selection, preview: false, now: now)
    precondition(count == 3)
    rejected(StorageError.changed) { _ = try store.stageSuggestions(request, selection: selection, preview: false, now: now) }
    let staged = try store.suggestionQueue(selection)
    precondition(staged.seen.count == 3 && staged.entries.count == 3)
    let list = try SharedList.read(before)
    var alternate = staged
    try alternate.stage(.init(base: token(), items: [spare]), for: selection, list: before, now: now)
    let started = try alternate.visible(list, now: now.addingTimeInterval(1800))
    precondition(started.count == 1 && started[0].item.slots.isEmpty)
    rejected(ProposalError.invalid) { try alternate.stage(.init(base: alternate.token(selection, before, now), items: Array(repeating: row, count: 13)),
                                   for: selection, list: before, now: now) }
    let invalid = SuggestionRequest.Input(key: "bad", evidence: "v", title: "Buy\nbooks", day: row.day, why: "Due", slots: [])
    rejected(ProposalError.invalid) { try alternate.stage(.init(base: alternate.token(selection, before, now), items: [invalid]),
                                   for: selection, list: before, now: now) }
    var scheduled = list
    let meeting = TaskRow(title:"Event",day:row.day)
    scheduled.groups[1].append(meeting)
    let start = Int(now.timeIntervalSince1970)+4*3600
    scheduled.events = [meeting.id:CalendarEvent(url:"https://calendar.google.com/calendar/event?eid=example",
                                                day:row.day,time:"12 PM",start:start,end:start+900)]
    let blocked = try staged.visible(scheduled, now:now)
    precondition(blocked[0].item.slots.isEmpty)
    scheduled.events?[meeting.id]?.cancelled = true
    let released = try staged.visible(scheduled, now:now)
    precondition(released[0].item.slots == row.slots)
    scheduled.groups[1].append(TaskRow(title: "Walk", day: row.day, time: "11:45-12:00", isBreak: true))
    let adjacent = try staged.visible(scheduled, now: now)
    precondition(adjacent[0].item.slots == row.slots)
    scheduled.groups[1][1].time = "11:45-12:15"
    let duringBreak = try staged.visible(scheduled, now: now)
    precondition(duringBreak[0].item.slots.isEmpty)
    var nested = list
    var parent = TaskRow(title: "Prepare", day: row.day)
    parent.checkpoints = [Checkpoint(id: "step", title: "Read", done: false, time: "11:45-12:05")]
    nested.groups[1].append(parent)
    let occupied = try staged.visible(nested, now: now)
    precondition(occupied[0].item.slots.isEmpty)
    nested.groups[1][0].checkpoints[0].time = "12:15"
    let startsInside = try staged.visible(nested, now: now)
    precondition(startsInside[0].item.slots.isEmpty)
    let stale = try staged.visible(list, now: now.addingTimeInterval(7200))
    precondition(stale[0].item.slots.isEmpty)
    let nextDay = try staged.visible(list, now: now.addingTimeInterval(86400))
    precondition(nextDay.isEmpty)
    let batch = try token()
    func decide(_ action: String, _ choices: [SuggestionChoice], _ at: Date) throws -> Data {
        try store.decide(.init(token: batch, action: action, choices: choices), selection: selection, before: before, now: at)
    }
    let selected = SuggestionChoice(index: 0, slot: "12:00-12:30")
    rejected(ProposalError.invalid) { _ = try decide("add", [selected, selected], now) }
    rejected(SuggestionError.expired) { _ = try decide("add", [selected], now.addingTimeInterval(7210)) }
    rejected(SuggestionError.overlap) { _ = try decide("add", [selected, .init(index: 2, slot: "12:10-12:40")], now) }
    rejected(SuggestionError.expired) { _ = try decide("add", [.init(index: 0, slot: "10:00-11:00")], now) }
    try store.createFolder(store.inbox(selection).deletingLastPathComponent())
    try Data().write(to: store.inbox(selection))
    rejected(ProposalError.pending) { _ = try decide("add", [selected], now) }
    try FileManager.default.removeItem(at: store.inbox(selection))
    let dismissed = try decide("dismiss", [selected], now)
    precondition(dismissed == before)
    rejected(StorageError.changed) { _ = try decide("add", [selected], now) }
    func undoDismiss() throws -> Data {
        try store.decide(.init(token: token(), action: "undoDismiss", choices: []),
                         selection: selection, before: before, now: now)
    }
    rejected(StorageError.changed) { _ = try decide("undoDismiss", [], now) }
    let undone = try undoDismiss()
    let visibleAgain = try store.suggestionQueue(selection).visible(list, now: now)
    let unchanged = try store.read(selection)
    precondition(undone == before && unchanged == before && visibleAgain.first?.item.title == row.title)
    _ = try store.decide(.init(token: token(), action: "dismiss", choices: [selected]),
                         selection: selection, before: before, now: now)
    let repeatCount = try store.stageSuggestions(.init(base: token(), items: [row]), selection: selection, preview: false, now: now)
    precondition(repeatCount == 0)
    rejected(ProposalError.invalid) { _ = try undoDismiss() }
    let revised = SuggestionRequest.Input(key: row.key, evidence: "changed deadline", title: row.title,
                                          day: row.day, why: "Due today", slots: [])
    let newCount = try store.stageSuggestions(.init(base: token(), items: [revised]), selection: selection, preview: false, now: now)
    precondition(newCount == 1)
    let decision = SuggestionDecision(token: try token(), action: "add", choices: [.init(index: 0, slot: "")])
    var edited = list
    edited.revision += 1
    edited.groups[1].append(TaskRow(title: "BUY   supplies!", day: row.day))
    let manual = try JSONEncoder().encode(edited)
    try store.save(manual, replacing: before, selection: selection)
    rejected(StorageError.changed) { _ = try store.decide(decision, selection: selection, before: before, now: now) }
    let matches = try store.suggestionQueue(selection).visible(edited, now: now)
    let preserved = try store.read(selection)
    precondition(matches.isEmpty && preserved == manual)
    for n in 1...3 {
        let day = now.addingTimeInterval(86400 * Double(n))
        var queue = staged
        let bytes = try ChecklistStore.empty(now: day)
        let moved = SuggestionRequest.Input(key: row.key, evidence: row.evidence, title: row.title,
                                            day: SharedList.today(day), why: row.why, slots: [])
        try queue.stage(.init(base: queue.token(selection, bytes, day), items: [moved, future]),
                        for: selection, list: bytes, now: day)
        precondition(queue.entries.count == [2, 0, 1][n - 1])
    }
    let queue = try store.suggestionQueue(selection)
    var renamed = edited
    renamed.groups[1][0].title = "Hand edit"
    renamed.revision += 1
    renamed.deleted.append("previous")
    let first = try JSONEncoder().encode(renamed)
    try store.save(first, replacing: manual, selection: selection)
    let review = SuggestionRequest(base: queue.token(selection, first, now), items: [revised, future])
    _ = try store.stageSuggestions(review, selection: selection, preview: false, now: now)
    let ready = try store.suggestionQueue(selection)
    let yes = SuggestionDecision(token: ready.token(selection, first, now), action: "add",
                                 choices: [.init(index: 0, slot: ""), .init(index: 1, slot: "")])
    let approved = try store.decide(yes, selection: selection, before: first, now: now)
    var updated = try SharedList.read(approved)
    precondition(updated.groups[1].count == 2 && updated.groups[2][0].day == future.day && updated.deleted == ["previous"])
    updated.groups[1][1].title = "Renamed"
    updated.deleted.append(updated.groups[2].removeFirst().id)
    let suppressed = try ready.visible(updated, now: now)
    precondition(suppressed.isEmpty)
    let pause = SuggestionRequest.Input(key: "walk", evidence: "gap", title: "Walk", day: row.day,
                                        why: "Between meetings", slots: ["14:00-14:15"], kind: "break")
    let pending = SuggestionRequest(base: ready.token(selection, approved, now), items: [pause])
    _ = try store.stageSuggestions(pending, selection: selection, preview: false, now: now)
    let breakToken = try store.suggestionQueue(selection).token(selection, approved, now)
    func acceptPause(_ slot: String) throws -> Data {
        try store.decide(.init(token: breakToken, action: "add", choices: [.init(index: 0, slot: slot)]),
                         selection: selection, before: approved, now: now)
    }
    rejected(SuggestionError.expired) { _ = try acceptPause("") }
    let accepted = try SharedList.read(acceptPause("14:00-14:15"))
    precondition(accepted.groups[1].last?.isBreak == true)
    print("PASS: suggestions, expiry, carry, duplicate suppression, overlapping slots, dismissal and manual edits")
}
