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

// A file-picker grant belongs to the host. Shared-list edits run there.
struct SharedCompletion: AppIntent {
    static let title: LocalizedStringResource = "Update shared checklist"
    static let isDiscoverable = false
    static let openAppWhenRun = true
    @Parameter(title: "Task") var id: String
    @Parameter(title: "List version") var token: String
    init() {}
    init(_ id: String, token: UUID) {
        self.id = id
        self.token = token.uuidString
    }
    func perform() async throws -> some IntentResult {
        guard let version = UUID(uuidString: token) else { throw ListIssue.changed }
        let store = try MobileStore.shared()
        _ = try store.edit(token: version) { try $0.toggle(id) }
        WidgetCenter.shared.reloadAllTimelines()
        await MainActor.run { NotificationCenter.default.post(name: .sharedListUpdated, object: nil) }
        return .result()
    }
}

extension Notification.Name {
    static let sharedListUpdated = Notification.Name("Checklist.sharedListUpdated")
}

#if !TODAY_EXTENSION
struct CaptureTask: AppIntent {
    static let title: LocalizedStringResource = "Add to Checklist"
    @Parameter(title: "Task") var task: String
    func perform() async throws -> some IntentResult {
        let store = try MobileStore.shared()
        let current = try store.read()
        _ = try store.edit(token: current.token) { list in
            if current.bookmark == nil && list.date < SharedList.today() { try list.startLocalDay() }
            try list.add(task)
        }
        WidgetCenter.shared.reloadAllTimelines()
        await MainActor.run { NotificationCenter.default.post(name: .sharedListUpdated, object: nil) }
        return .result()
    }
}

struct ChecklistShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CaptureTask(), phrases: ["Add a task in \(.applicationName)"],
                    shortTitle: "Add task", systemImageName: "checklist")
    }
}
#endif
