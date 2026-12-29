import SwiftUI
import UniformTypeIdentifiers
import WidgetKit

@main struct ChecklistApp: App {
    var body: some Scene { WindowGroup { ChecklistView() } }
}

struct ChecklistView: View {
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme
    @Environment(\.horizontalSizeClass) private var sizeClass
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

    @State private var folded = Set<String>()
    @State private var scheduleSheet = ScheduleSheet.shared

    private func task(_ row: TaskRow, group: Int, state: MobileState, list: SharedList, parentDay: String? = nil) -> some View {
        let event = list.events?[row.id]
        let day = SharedList.resolvedDay(parentDay ?? row.day, group: group, base: list.date)
        let clock = event?.label(for: row.time, day: day, local: appearance.localEvents) ?? TaskClock.label(row.time)
        let child = parentDay != nil
        let done = row.checkpoints.filter(\.done).count
        let wide = sizeClass == .regular
        let chip = AgendaTime(text: clock, palette: palette, habit: row.title.marksHabit, linked: event != nil, wide: wide)
        return HStack(spacing: 6) {
            if !clock.isEmpty { chip }
            else if !child {
                Button { scheduleSheet.selection = .init(row: row, token: state.token) } label: { chip.frame(minHeight: 32) }
                    .buttonStyle(.plain).accessibilityLabel("Set time for " + row.title.taskTitle)
            } else {
                Image(systemName: "arrow.turn.down.right").font(.caption).foregroundStyle(palette.muted)
                    .frame(width: wide ? 132 : 102, alignment: .trailing).offset(x: 16)
            }
            if row.isBreak {
                Label(row.title, systemImage: "cup.and.saucer").foregroundStyle(palette.muted)
                Spacer(minLength: 0)
            } else {
                Button {
                    Task { await update { try $0.edit(token: state.token) { try $0.toggle(row.id) } } }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: row.done ? "checkmark.square.fill" : done > 0 ? "minus.square.fill" : "square")
                            .font(child ? .body : .title3).foregroundStyle(row.done || done > 0 ? palette.accent : palette.muted)
                        Text(row.title.taskTitle).foregroundStyle(row.done ? palette.muted : palette.ink)
                            .multilineTextAlignment(.leading)
                        if row.title.marksHabit { Image(systemName: "repeat").font(.caption).foregroundStyle(.purple) }
                        Spacer(minLength: 0)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(row.title.taskTitle).accessibilityValue(row.done ? "Done" : "Open")
                    .padding(.leading, child ? 16 : 0)
            }
            if !row.checkpoints.isEmpty {
                let closed = folded.contains(row.id)
                Button {
                    if closed { folded.remove(row.id) } else { folded.insert(row.id) }
                } label: {
                    HStack(spacing: 3) {
                        Text("\(done)/\(row.checkpoints.count)").monospacedDigit()
                        Image(systemName: closed ? "chevron.right" : "chevron.down")
                    }.font(.caption).foregroundStyle(palette.muted).fixedSize().frame(minHeight: 32)
                }.buttonStyle(.plain).accessibilityLabel((closed ? "Expand " : "Collapse ") + row.title.taskTitle + ", \(done) of \(row.checkpoints.count)")
            }
            if let url = event?.destination {
                Link(destination: url) { Image(systemName: "calendar").frame(minHeight: 32) }
                    .buttonStyle(.borderless).accessibilityLabel("Open calendar event for " + row.title.taskTitle)
            }
        }
    }

    private func section(_ row: TaskRow, group: Int) -> String {
        if group != 1 { return row.day }
        let band = TaskClock.band(row.time)
        return appearance.displayLayout == .grouped || band == "Flexible" ? band : ""
    }

    @ViewBuilder private func rows(_ list: SharedList, group: Int, state: MobileState) -> some View {
        let entries = list.agenda(in: group)
        ForEach(Array(entries.enumerated()), id: \.element.id) { index, row in
            let label = section(row, group: group)
            if !label.isEmpty && (index == 0 || section(entries[index-1], group: group) != label) {
                Text(label).font(.subheadline.weight(.semibold)).foregroundStyle(palette.muted)
            }
            task(row, group: group, state: state, list: list)
            if !folded.contains(row.id) {
                ForEach(row.checkpoints) { step in
                    task(step.displayRow, group: group, state: state, list: list, parentDay: row.day)
                }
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
                                rows(list, group: group, state: state)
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
                    Picker("Layout", selection: Binding(get: { appearance.displayLayout }, set: {
                        var next = appearance
                        next.layout = $0
                        persist(next)
                    })) {
                        Text("Grouped").tag(ChecklistLayout.grouped)
                        Text("Timeline").tag(ChecklistLayout.single)
                    }.pickerStyle(.menu)
                    Picker("Theme", selection: Binding(get: { appearance.theme }, set: {
                        var next = appearance
                        next.theme = $0
                        persist(next)
                    })) {
                        ForEach(ChecklistTheme.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.menu)
                    Toggle("Events in device time", isOn: Binding(get: { appearance.localEvents }, set: {
                        var next = appearance
                        next.localEvents = $0
                        persist(next)
                    }))
                    Button("Open iCloud Drive folder…") { picking = true }
                    if state?.bookmark != nil { Button("Return to on-device list") { disconnect = true } }
                    Button("Refresh") { Task { await refresh() } }
                } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("List options")
                .accessibilityValue(appearance.theme == .system
                    ? (scheme == .dark ? "System (Dark)" : "System (Light)") : appearance.theme.rawValue)
                .disabled(busy)
            }
            .sheet(item: $scheduleSheet.selection) { selection in
                TimeForm(title: selection.row.title.taskTitle, start: Self.suggestedStart) { time in
                    let id = selection.row.id, token = selection.token
                    Task { await update { try $0.edit(token: token) { try $0.schedule(id, time: time) } } }
                }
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

private struct TimeForm: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    @State var start: Date
    @State private var includeEnd = false
    @State private var end = Date()
    let save: (String) -> Void

    var body: some View {
        let time = TaskClock.easternTime(start) + (includeEnd ? "-" + TaskClock.easternTime(end) : "")
        NavigationStack {
            Form {
                Text(title)
                DatePicker("Start · ET", selection: $start, displayedComponents: .hourAndMinute)
                Toggle("Add end time", isOn: $includeEnd)
                if includeEnd {
                    DatePicker("End · ET", selection: $end, displayedComponents: .hourAndMinute)
                    if !TaskClock.validRange(time) { Text("End must be after start.").foregroundStyle(.red) }
                }
            }
            .environment(\.timeZone, SharedList.eastern.timeZone)
            .onAppear { end = start.addingTimeInterval(900) }
            .navigationTitle("Set time").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(time); dismiss() }.disabled(includeEnd && !TaskClock.validRange(time))
                }
            }
        }.presentationDetents([.medium, .large])
    }
}
