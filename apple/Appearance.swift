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
    var displayLayout: ChecklistLayout { layout == nil || layout == .grouped ? .grouped : .single }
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

struct AgendaTime: View {
    let text: String
    let palette: Palette
    var habit = false
    var linked = false
    var wide = false

    var body: some View {
        let color = habit ? (palette.scheme == .dark ? Color(red: 0.76, green: 0.68, blue: 1) : .purple)
            : linked ? palette.accent : palette.muted
        let shape = RoundedRectangle(cornerRadius: 5)
        HStack(spacing: 4) {
            if text.isEmpty {
                Image(systemName: "clock")
                Text("Set time")
            } else {
                let label = wide && text.count <= 17 ? text : TaskClock.compact(text)
                let start = label.prefix(label.first?.isNumber == true ? 5 : label.count)
                Text("\(Text(verbatim: String(start)).fontWeight(.semibold))\(label.dropFirst(start.count))")
                    .accessibilityLabel(text)
            }
        }
        .font(.system(size: wide ? 12 : 11)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.73)
        .foregroundStyle(color)
        .padding(.horizontal, wide ? 5 : 3)
        .frame(width: wide ? 132 : 102, height: 20, alignment: .leading)
        .background(text.isEmpty ? .clear : color.opacity(0.11), in: shape)
        .overlay { if text.isEmpty { shape.strokeBorder(color.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [3, 2])) } }
    }
}
