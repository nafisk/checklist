import Foundation

struct Version: Codable, Sendable {
    let timestamp: Date
    let actor: String
    let revision: Int
    let before: Data
    let changes: [String]

    func restored(over current: Data) throws -> Data {
        var state = try checked(before)
        guard let revision = try checked(current)["revision"] as? Int, revision < Int.max else {
            throw StorageError.changed
        }
        state["revision"] = revision + 1
        return try JSONSerialization.data(withJSONObject: state, options: .sortedKeys)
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
    func commit(_ bytes: Data, replacing previous: Data, revision: Int, selection: Selection, actor: String) throws {
        let folder = historyFolder(selection)
        try createFolder(folder)
        let version = Version(timestamp: Date(), actor: actor, revision: revision, before: previous,
                              changes: try differences(previous, bytes))
        let url = folder.appendingPathComponent(String(format: "%020lld-", Int64(revision)) + UUID().uuidString + ".json")
        try JSONEncoder().encode(version).write(to: url, options: .atomic)
        do {
            guard try read(selection) == previous else { throw StorageError.changed }
            try CoordinatedList.replace(selection.file, expected: previous, with: bytes)
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        if let files = try? versions(selection) {
            for file in files.dropFirst(30) { try? FileManager.default.removeItem(at: file) }
        }
    }
}
