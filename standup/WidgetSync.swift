import Foundation
import WidgetKit

func publishWidget(_ selection: Selection) throws {
    try store.locked {
        try writeSnapshot(selection)
    }
    if !testing { WidgetCenter.shared.reloadTimelines(ofKind:Snapshot.kind) }
}

private func writeSnapshot(_ selection: Selection) throws {
    let list = try SharedList.read(store.read(selection))
    var summary = try Snapshot.filtered(list)
    summary.selectionID = selection.id
    summary.appearance = Appearance.load(in: store.support)
    // The widget only needs a count. Reasons and suggested tasks stay in the editor.
    if summary.appearance?.hideSuggestions != true {
        summary.suggestionCount = try? store.suggestionQueue(selection).visible(list, now: Date()).count
    }
    // URLs carry only a random, single-use row reference. Keep links stable for
    // unchanged rows across refreshes, but retire them on any change to that row.
    var links=[String:UUID]()
    if let data=try? Data(contentsOf:widgetFile),let old=try? JSONDecoder().decode(Snapshot.self,from:data),
       old.selectionID == selection.id {
        if (old.appearance?.layout ?? .auto) == (summary.appearance?.layout ?? .auto) {
            if old.date == summary.date, old.groups.count == 3, old.groups[1].count == summary.groups[1].count {
                summary.pageStarts = old.pageStarts
            }
        }
        for item in old.groups.joined() {
            if let token=item.token,let id=item.actionID {links[token]=id}
        }
    }
    for i in summary.groups.indices {
        for j in summary.groups[i].indices {
            let token=summary.groups[i][j].token
            summary.groups[i][j].actionID=token.flatMap{links[$0]} ?? UUID()
        }
    }
    try saveSnapshot(summary)
}

// Resolve against the current editor document. A stale link just opens the editor.
func editorRowID(_ url: URL, selection: Selection, document: Data) throws -> String? {
    let rendered = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: widgetFile))
    guard rendered.selectionID == selection.id,
          let token = rendered.groups.joined().first(where: { $0.editorURL == url })?.token else { return nil }
    let list = try SharedList.read(document)
    for (group, rows) in try Snapshot.filtered(list).groups.enumerated() {
        guard let item = rows.first(where: { $0.token == token }), let index = item.taskIndex else { continue }
        let task = list.groups[group][index]
        if let child = item.checkpointIndex { return task.checkpoints[child].id }
        return task.id
    }
    return nil
}

func turnWidgetPage(_ url: URL) throws {
    try store.locked {
        var snapshot = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: widgetFile))
        guard snapshot.selectionID == (try store.active()).id else { throw InvalidState() }
        guard snapshot.turnPage(url) else { throw InvalidState() }
        try saveSnapshot(snapshot)
    }
    if !testing { WidgetCenter.shared.reloadTimelines(ofKind: Snapshot.kind) }
}

private func saveSnapshot(_ summary: Snapshot) throws {
    let encoder=JSONEncoder()
    encoder.outputFormatting=[.sortedKeys]
    let bytes=try encoder.encode(summary)
    if (try? Data(contentsOf:widgetFile)) != bytes {
        try bytes.write(to:widgetFile,options:.atomic)
    }
}

// The store serializes editor and widget writes. An old tap may
// survive edits to other rows but can never target a renamed, removed or changed row.
func setCompletion(from url:URL) throws {
    let rendered=try JSONDecoder().decode(Snapshot.self,from:Data(contentsOf:widgetFile))
    let selection = try store.active()
    guard rendered.selectionID == selection.id,
          let item=rendered.groups.joined().first(where:{$0.completionURL?.absoluteString==url.absoluteString}),
          let token=item.token else {throw InvalidState()}
    let completed = !item.done
    let bytes=try store.read(selection)
    var list = try SharedList.read(bytes)
    let snapshot = try Snapshot.filtered(list)
    for (section, rows) in snapshot.groups.enumerated() {
        if let match = rows.first(where: { $0.token == token && $0.done != completed }),
           let index = match.taskIndex {
            if let child = match.checkpointIndex {
                list.groups[section][index].checkpoints[child].done = completed
            } else {
                list.groups[section][index].setDone(completed)
            }
            list.revision += 1
            try store.save(list.encoded(), replacing: bytes, selection: selection, actor: "Widget")
            try publishWidget(selection)
            return
        }
    }
    try publishWidget(selection)
    throw InvalidState()
}

// reloadTimelines has no completion handler. Keep the CLI connection alive
// for a WidgetCenter round trip, without starting an editor or background job.
func reportWidgetStatus() -> Never {
    WidgetCenter.shared.getCurrentConfigurations { result in
        switch result {
        case .success(let configurations):
            print("Checklist widgets configured:", configurations.filter { $0.kind == Snapshot.kind }.count)
            exit(0)
        case .failure(let error):
            print("WidgetKit configuration unavailable:", error.localizedDescription)
            exit(1)
        }
    }
    DispatchQueue.main.asyncAfter(deadline:.now()+8) { print("WidgetKit timed out"); exit(1) }
    dispatchMain()
}
