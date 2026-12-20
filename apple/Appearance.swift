import SwiftUI

enum ChecklistTheme: String, CaseIterable, Codable, Sendable {
    case system = "System", graphite = "Graphite", midnight = "Midnight", daylight = "Daylight"

    func palette(_ system: ColorScheme) -> Palette {
        switch self {
        case .system: system == .dark ? .graphite : .daylight
        case .graphite: .graphite
        case .midnight: .midnight
        case .daylight: .daylight
        }
    }
}

struct Appearance: Codable, Sendable {
    var theme: ChecklistTheme = .system
    var localEvents = false

    static func load(in folder: URL) -> Appearance {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("appearance.json")),
              let prefs = try? JSONDecoder().decode(Self.self, from: data) else { return Appearance() }
        return prefs
    }
    func save(in folder: URL) throws {
        try JSONEncoder().encode(self).write(to: folder.appendingPathComponent("appearance.json"), options: .atomic)
    }
}
