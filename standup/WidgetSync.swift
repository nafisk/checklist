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
    var summary = try Snapshot.filtered(list, collapsed: collapsedParents(selection))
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

// Local presentation only. Neither the synced list nor its revision changes.
private func disclosureFile(_ selection: Selection) -> URL {
    store.support.appendingPathComponent("collapsed-" + selection.id.uuidString + ".json")
}

func collapsedParents(_ selection: Selection) -> Set<String> {
    let file = disclosureFile(selection)
    guard file.standardizedFileURL == file.resolvingSymlinksInPath().standardizedFileURL,
          let data = try? Data(contentsOf: file),
          let parents = try? JSONDecoder().decode(Set<String>.self, from: data) else { return [] }
    return parents
}

private func saveDisclosure(_ selection: Selection, list: SharedList, id: String, collapsed: Bool) throws {
    let parents = Set(list.groups.joined().filter { !$0.checkpoints.isEmpty }.map(\.id))
    guard parents.contains(id) else { throw InvalidState() }
    var ids = collapsedParents(selection).intersection(parents)
    if collapsed { ids.insert(id) } else { ids.remove(id) }
    try JSONEncoder().encode(ids.sorted()).write(to: disclosureFile(selection), options: .atomic)
}

func setDisclosure(_ selection: Selection, id: String, collapsed: Bool) throws {
    try store.locked {
        let list = try SharedList.read(store.read(selection))
        try saveDisclosure(selection, list: list, id: id, collapsed: collapsed)
    }
}

func setWidgetDisclosure(_ url: URL) throws {
    try store.locked {
        let selection = try store.active()
        let rendered = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: widgetFile))
        guard rendered.selectionID == selection.id,
              let token = rendered.groups.joined().first(where: { $0.disclosureURL == url && $0.checkpointIndex == nil })?.token
        else { throw InvalidState() }
        let list = try SharedList.read(store.read(selection))
        for (group, rows) in try Snapshot.filtered(list).groups.enumerated() {
            guard let index = rows.first(where: { $0.token == token })?.taskIndex else { continue }
            let id = list.groups[group][index].id
            let collapse = url.host == "collapse"
            guard collapsedParents(selection).contains(id) != collapse else { throw InvalidState() }
            try saveDisclosure(selection, list: list, id: id, collapsed: collapse)
            try writeSnapshot(selection)
            return
        }
        throw InvalidState()
    }
    if !testing { WidgetCenter.shared.reloadTimelines(ofKind: Snapshot.kind) }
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
        if let match = rows.first(where: { $0.token == token && $0.isBreak != true && $0.done != completed }),
           let index = match.taskIndex {
            if let child = match.checkpointIndex {
                list.groups[section][index].checkpoints[child].done = completed
            } else {
                list.groups[section][index].setDone(completed)
            }
            list.revision += 1
            try store.save(list.encoded(), replacing: bytes, selection: selection, source: .edit("Widget"))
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
