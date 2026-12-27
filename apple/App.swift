import SwiftUI
import UniformTypeIdentifiers
import WidgetKit

@main struct ChecklistApp: App {
    var body: some Scene { WindowGroup { ChecklistView() } }
}

struct ChecklistView: View {
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme
    @State private var appearance = Appearance()
    private var palette: Palette { appearance.theme.palette(scheme) }

    private func persist(_ next: Appearance) {
        do {
            try next.save(in: MobileStore.shared().folder)
            appearance = next
            WidgetCenter.shared.reloadAllTimelines()
        } catch { problem = "Could not save appearance." }
    }

    @State private var state: MobileState?
    @State private var draft = ""
    @State private var isBreak = false
    @State private var timing = 0
    @State private var start = suggestedStart
    @State private var end = suggestedStart.addingTimeInterval(900)

    private static var suggestedStart: Date {
        let now = Date(), calendar = SharedList.eastern
        let latest = calendar.date(bySettingHour: 23, minute: 44, second: 0, of: now) ?? now
        return min(now, latest)
    }

    private var entryTime: String {
        if isBreak || timing == 2 { return TaskClock.easternTime(start) + "-" + TaskClock.easternTime(end) }
        return timing == 1 ? TaskClock.easternTime(start) : ""
    }
    private var invalidRange: Bool { (isBreak || timing == 2) && !TaskClock.validRange(entryTime) }

    @State private var problem: String?
    @State private var refreshGate = RefreshGate()
    private var busy: Bool { refreshGate.busy }
    @State private var picking = false
    @State private var disconnect = false

    private func update(clear: Bool = false, _ action: @escaping @Sendable (MobileStore) throws -> MobileState) async {
        guard refreshGate.begin() else { return }
        let activity = UIApplication.shared.beginBackgroundTask(withName: "Checklist update", expirationHandler: nil)
        defer {
            if refreshGate.finish() { Task { await refresh() } }
            if activity != .invalid { UIApplication.shared.endBackgroundTask(activity) }
        }
        do {
            state = try await Task.detached { try action(MobileStore.shared()) }.value
            if clear {
                draft = ""
                isBreak = false
                timing = 0
                start = Self.suggestedStart
                end = start.addingTimeInterval(900)
            }
            problem = nil
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            if state == nil { state = try? MobileStore.shared().lastKnown() }
            problem = error.localizedDescription
        }
    }

    private func refresh() async {
        if refreshGate.requestRefresh() { await update { try $0.read() } }
    }

    private func add(_ token: UUID) {
        guard !invalidRange else { return }
        let pause = isBreak, time = entryTime
        let title = pause && draft.trimmingCharacters(in: .whitespaces).isEmpty ? "Break" : draft
        Task { await update(clear: true) { try $0.edit(token: token) { try $0.add(title, time: time, isBreak: pause) } } }
    }

    private func task(_ row: TaskRow, group: Int, state: MobileState, list: SharedList, parentDay: String? = nil) -> some View {
        let event = list.events?[row.id]
        let day = SharedList.resolvedDay(parentDay ?? row.day, group: group, base: list.date)
        let clock = event?.label(for: row.time, day: day, local: appearance.localEvents) ?? TaskClock.label(row.time)
        let subtitle = [group == 1 ? "" : row.day, clock].filter { !$0.isEmpty }.joined(separator: " ")
        return HStack(spacing: Palette.spacing) {
            if row.isBreak {
                Label(row.title, systemImage: "cup.and.saucer").foregroundStyle(palette.muted)
                Spacer(minLength: 0)
            } else {
                Button {
                    Task { await update { try $0.edit(token: state.token) { try $0.toggle(row.id) } } }
                } label: {
                    HStack(spacing: Palette.spacing) {
                        Image(systemName: row.done ? "checkmark.square.fill" : "square")
                            .font(.title3).foregroundStyle(row.done ? palette.accent : palette.muted)
                        Text(row.title).foregroundStyle(row.done ? palette.accent : palette.ink)
                        Spacer(minLength: 0)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(row.title).accessibilityValue(row.done ? "Done" : "Open")
            }
            if let event, let url = event.destination {
                Link(destination: url) {
                    HStack(spacing: 3) {
                        Text(subtitle.isEmpty ? "Calendar" : subtitle)
                        Image(systemName: "arrow.up.right")
                    }.font(.caption)
                }.buttonStyle(.borderless).accessibilityLabel("Open calendar event for " + row.title)
            } else if !subtitle.isEmpty {
                Text(subtitle).foregroundStyle(palette.muted).font(.caption)
            }
        }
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
                    let today = list.groups[1].filter { !$0.isBreak }
                    let current = list.date == SharedList.today()
                    if !current && state.bookmark == nil && list.date < SharedList.today() {
                        Button("Start today and carry unfinished tasks") {
                            Task { await update { try $0.edit(token: state.token) { try $0.startLocalDay() } } }
                        }
                    }
                    Section {
                        Picker("Entry type", selection: $isBreak) {
                            Text("Task").tag(false)
                            Text("Break").tag(true)
                        }.pickerStyle(.segmented)
                        if !isBreak {
                            Picker("Time", selection: $timing) {
                                Text("Flexible").tag(0)
                                Text("Start only").tag(1)
                                Text("Start and end").tag(2)
                            }
                        }
                        if isBreak || timing > 0 {
                            DatePicker("Start · ET", selection: $start, displayedComponents: .hourAndMinute)
                                .environment(\.timeZone, SharedList.eastern.timeZone)
                        }
                        if isBreak || timing == 2 {
                            DatePicker("End · ET", selection: $end, displayedComponents: .hourAndMinute)
                                .environment(\.timeZone, SharedList.eastern.timeZone)
                            if invalidRange { Text("End must be after start.").foregroundStyle(.red) }
                        }
                        HStack {
                            TextField(isBreak ? "Break (optional name)" : "Add a task for today", text: $draft)
                                .accessibilityIdentifier("capture")
                                .onSubmit { add(state.token) }
                            Button { add(state.token) } label: {
                                Image(systemName: "plus.circle.fill").font(.title2)
                            }.accessibilityLabel(isBreak ? "Add break" : "Add task")
                                .disabled(invalidRange || (!isBreak && draft.trimmingCharacters(in: .whitespaces).isEmpty))
                        }
                    } header: {
                        HStack {
                            Text(current ? list.date : "Saved day · " + list.date)
                            Spacer()
                            Text("\(today.filter(\.done).count) of \(today.count) done").foregroundStyle(palette.accent)
                        }
                    } footer: {
                        Text(state.bookmark == nil ? "On this device · New York time" : "Shared file · Pull to refresh · New York time")
                    }
                    .listRowBackground(palette.panel)
                    ForEach([1,0,2], id: \.self) { group in
                        if group == 1 || !list.groups[group].isEmpty {
                            Section(["Earlier", current ? "Today" : "Saved day", "Upcoming"][group]) {
                                if list.groups[group].isEmpty { Text("No tasks").foregroundStyle(.secondary) }
                                ForEach(group == 1 ? list.agenda : list.groups[group]) { row in
                                    task(row, group: group, state: state, list: list)
                                    ForEach(row.checkpoints) { step in
                                        task(step.displayRow, group: group, state: state, list: list, parentDay: row.day)
                                            .padding(.leading, 26)
                                    }
                                }
                            }.listRowBackground(palette.panel)
                        }
                    }
                } else if !busy, problem != nil {
                    Button("Return to on-device list") { disconnect = true }
                }
            }
            .scrollContentBackground(.hidden)
            .background(palette.background)
            .foregroundStyle(palette.ink)
            .disabled(busy)
            .refreshable { await refresh() }
            .navigationTitle("Checklist")
            .toolbar {
                Menu {
                    Picker("Theme", selection: Binding(get: { appearance.theme }, set: {
                        persist(Appearance(theme: $0, localEvents: appearance.localEvents))
                    })) {
                        ForEach(ChecklistTheme.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.menu)
                    Toggle("Events in device time", isOn: Binding(get: { appearance.localEvents }, set: {
                        persist(Appearance(theme: appearance.theme, localEvents: $0))
                    }))
                    Button("Open iCloud Drive folder…") { picking = true }
                    if state?.bookmark != nil { Button("Return to on-device list") { disconnect = true } }
                    Button("Refresh") { Task { await refresh() } }
                } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("List options")
                .accessibilityValue(appearance.theme == .system
                    ? (scheme == .dark ? "System (Dark)" : "System (Light)") : appearance.theme.rawValue)
                .disabled(busy)
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
                do {
                    let directory = try result.get()
                    let token = state?.token
                    Task { await update { try $0.connect(directory, replacing: token) } }
                } catch { problem = error.localizedDescription }
            }
            .confirmationDialog("Keep the shared file and return to the local list?", isPresented: $disconnect) {
                Button("Use local list") { Task { await update { try $0.disconnect() } } }
            }
        }
        .tint(palette.accent)
        .preferredColorScheme(appearance.theme == .system ? nil : palette.scheme)
        .task {
            if let store = try? MobileStore.shared() { appearance = .load(in: store.folder) }
            await refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: .sharedListUpdated)) { _ in Task { await refresh() } }
        .onChange(of: phase) { _, value in if value == .active { Task { await refresh() } } }
    }
}
