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

enum ChecklistLayout: String, Codable, Sendable {
    // Keep reading the previous column choices as a single timeline.
    case auto, single, double, grouped
}

struct Appearance: Codable, Sendable {
    // Missing in older settings and in snapshots from before the Mac layout picker.
    var layout: ChecklistLayout? = nil
    var displayLayout: ChecklistLayout { layout == .grouped ? .grouped : .single }
    var theme: ChecklistTheme = .system
    var localEvents = false
    var hideSuggestions: Bool? = nil

    static func load(in folder: URL) -> Appearance {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("appearance.json")),
              let prefs = try? JSONDecoder().decode(Self.self, from: data) else { return Appearance() }
        return prefs
    }
    func save(in folder: URL) throws {
        try JSONEncoder().encode(self).write(to: folder.appendingPathComponent("appearance.json"), options: .atomic)
    }
}
