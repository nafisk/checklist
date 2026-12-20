import AppIntents
import WidgetKit

struct CompleteItem: AppIntent {
    static let title: LocalizedStringResource = "Toggle checklist task"
    static let isDiscoverable = false
    @Parameter(title: "Task") var id: String
    @Parameter(title: "List version") var token: String
    init() {}
    init(_ id: String, token: UUID) {
        self.id = id
        self.token = token.uuidString
    }
    func perform() async throws -> some IntentResult {
        defer { WidgetCenter.shared.reloadAllTimelines() }
        guard let version = UUID(uuidString: token) else { throw ListIssue.changed }
        _ = try MobileStore.shared().edit(token: version) { try $0.toggle(id) }
        return .result()
    }
}

struct CaptureTask: AppIntent {
    static let title: LocalizedStringResource = "Add to Checklist"
    @Parameter(title: "Task") var task: String
    func perform() async throws -> some IntentResult {
        let store = try MobileStore.shared()
        let current = try store.read()
        _ = try store.edit(token: current.token) { try $0.add(task) }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct ChecklistShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CaptureTask(), phrases: ["Add a task in \(.applicationName)"],
                    shortTitle: "Add task", systemImageName: "checklist")
    }
}
