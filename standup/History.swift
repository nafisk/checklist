import Foundation

enum SaveSource {
    case edit(String)
    case approval(Proposal)
    case restore(Int)

    var actor: String {
        switch self {
        case .edit(let name): name
        case .approval(let proposal): "Approved proposal · " + proposal.agent
        case .restore(let revision): "Restored revision \(revision)"
        }
    }
}

struct Version: Codable, Sendable {
    let timestamp: Date
    let actor: String
    let revision: Int
    let before: Data
    let changes: [String]
    var inlineResult: String?

    func restored(over current: Data) throws -> Data {
        var list = try SharedList.read(before)
        list.revision = try SharedList.read(current).revision + 1
        return try list.encoded()
    }
}

extension ChecklistStore {
    func historyFolder(_ selection: Selection) -> URL {
        support.appendingPathComponent("History").appendingPathComponent(selection.id.uuidString)
    }

    func versions(_ selection: Selection) throws -> [URL] {
        let dir = historyFolder(selection)
        guard FileManager.default.fileExists(atPath: dir.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    // Capture before replacing the list. If the write fails, remove the unused version.
    func commit(_ next: ListDocument, replacing previous: ListDocument, selection: Selection, source: SaveSource, inlineAdd: Bool = false) throws {
        let folder = historyFolder(selection)
        try createFolder(folder)
        let version = Version(timestamp: Date(), actor: source.actor, revision: previous.list.revision, before: previous.bytes,
                              changes: differences(previous.list, next.list),
                              inlineResult: inlineAdd ? Proposal.digest(next.bytes) : nil)
        // A file restored outside Checklist can have a lower revision. Retention follows save order.
        let existing = try versions(selection)
        let last = existing.compactMap { UInt64($0.lastPathComponent.prefix(20)) }.max() ?? 0
        guard last < UInt64.max else { throw InvalidState() }
        let suffix: String
        switch source {
        case .edit: suffix = ".json"
        case .approval, .restore: suffix = ".review.json"
        }
        let name = String(format: "%020llu-", last + 1) + UUID().uuidString
        let url = folder.appendingPathComponent(name + suffix)
        try JSONEncoder().encode(version).write(to: url, options: .atomic)
        do {
            guard try read(selection) == previous.bytes else { throw StorageError.changed }
            let replace = { try CoordinatedList.replace(selection.file, expected: previous.bytes, with: next.bytes) }
            if case .restore = source {
                try replace()
            } else {
                try withDayHistory(selection, previous: previous.list, next: next.list, at: version.timestamp, write: replace)
            }
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        let files = [url] + existing
        var keep = Set(files.lazy.filter { $0.lastPathComponent.hasSuffix(".review.json") }.prefix(3))
        for file in files where keep.count < 30 { keep.insert(file) }
        for file in files where !keep.contains(file) { try? FileManager.default.removeItem(at: file) }
    }
}
