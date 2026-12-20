import SwiftUI
import UniformTypeIdentifiers
import WidgetKit

@main struct ChecklistApp: App {
    var body: some Scene { WindowGroup { ChecklistView() } }
}

struct ChecklistView: View {
    @Environment(\.scenePhase) private var phase
    @State private var state: MobileState?
    @State private var draft = ""
    @State private var problem: String?
    @State private var busy = false
    @State private var picking = false
    @State private var disconnect = false

    private func update(clear: Bool = false, _ action: @escaping @Sendable (MobileStore) throws -> MobileState) async {
        guard !busy else { return }
        busy = true
        let activity = UIApplication.shared.beginBackgroundTask(withName: "Checklist update", expirationHandler: nil)
        defer {
            busy = false
            if activity != .invalid { UIApplication.shared.endBackgroundTask(activity) }
        }
        do {
            state = try await Task.detached { try action(MobileStore.shared()) }.value
            if clear { draft = "" }
            problem = nil
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            if state == nil { state = try? MobileStore.shared().lastKnown() }
            problem = error.localizedDescription
        }
    }

    private func refresh() async { await update { try $0.read() } }

    private func add(_ token: UUID) {
        let title = draft
        Task { await update(clear: true) { try $0.edit(token: token) { try $0.add(title) } } }
    }

    var body: some View {
        NavigationStack {
            List {
                if let problem {
                    Section {
                        Text(problem).foregroundStyle(.red)
                        Button("Refresh") { Task { await refresh() } }
                    }
                }
                if let state, let list = try? state.list {
                    let today = list.groups[1]
                    let current = list.date == SharedList.today()
                    if !current && state.bookmark == nil && list.date < SharedList.today() {
                        Button("Start today and carry unfinished tasks") {
                            Task { await update { try $0.edit(token: state.token) { try $0.startLocalDay() } } }
                        }
                    }
                    Section {
                        HStack {
                            TextField("Add a task for today", text: $draft)
                                .accessibilityIdentifier("capture")
                                .onSubmit { add(state.token) }
                            Button { add(state.token) } label: {
                                Image(systemName: "plus.circle.fill").font(.title2)
                            }.accessibilityLabel("Add task")
                                .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    } header: {
                        HStack {
                            Text(current ? list.date : "Saved day · " + list.date)
                            Spacer()
                            Text("\(today.filter(\.done).count) of \(today.count) done").foregroundStyle(.blue)
                        }
                    } footer: {
                        Text(state.bookmark == nil ? "On this device · New York time" : "Shared file · Pull to refresh · New York time")
                    }
                    ForEach([1,0,2], id: \.self) { group in
                        if group == 1 || !list.groups[group].isEmpty {
                            Section(["Earlier", current ? "Today" : "Saved day", "Upcoming"][group]) {
                                if list.groups[group].isEmpty { Text("No tasks").foregroundStyle(.secondary) }
                                ForEach(list.groups[group]) { row in
                                    Button {
                                        Task { await update { try $0.edit(token: state.token) { try $0.toggle(row.id) } } }
                                    } label: {
                                        HStack(spacing: 12) {
                                            Image(systemName: row.done ? "checkmark.square.fill" : "square").font(.title3)
                                            Text(row.title).foregroundStyle(row.done ? Color.blue : Color.primary)
                                            Spacer()
                                            Text([group == 1 ? "" : row.day, row.time].filter { !$0.isEmpty }.joined(separator: " "))
                                                .foregroundStyle(.secondary).font(.caption)
                                        }
                                    }.accessibilityLabel(row.title).accessibilityValue(row.done ? "Done" : "Open")
                                }
                            }
                        }
                    }
                } else if !busy, problem != nil {
                    Button("Return to on-device list") { disconnect = true }
                }
            }
            .disabled(busy)
            .refreshable { await refresh() }
            .navigationTitle("Checklist")
            .toolbar {
                Menu {
                    Button("Open iCloud Drive folder…") { picking = true }
                    if state?.bookmark != nil { Button("Return to on-device list") { disconnect = true } }
                    Button("Refresh") { Task { await refresh() } }
                } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("List options")
                .disabled(busy)
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
                do {
                    let directory = try result.get()
                    guard let token = state?.token else { throw ListIssue.unavailable }
                    Task { await update { try $0.connect(directory, replacing: token) } }
                } catch { problem = error.localizedDescription }
            }
            .confirmationDialog("Keep the shared file and return to the local list?", isPresented: $disconnect) {
                Button("Use local list") { Task { await update { try $0.disconnect() } } }
            }
        }.task { await refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .sharedListUpdated)) { _ in Task { await refresh() } }
        .onChange(of: phase) { _, value in if value == .active { Task { await refresh() } } }
    }
}
