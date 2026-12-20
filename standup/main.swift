import AppKit
import WebKit
import WidgetKit

// A single, offline WKWebView. The script can update only the list opened by the host.
let testing = CommandLine.arguments.contains("--self-test")
let fm = FileManager.default
#if CLI_FIXTURE
let base = URL(fileURLWithPath: ProcessInfo.processInfo.environment["FIXTURE_HOME"]!)
#else
let base = testing ? fm.temporaryDirectory.appendingPathComponent(UUID().uuidString) : fm.homeDirectoryForCurrentUser
#endif
let store = ChecklistStore(home: base)
let widgetFile = store.widget
umask(0o077)

func publishWidget(_ selection: Selection) throws {
    try store.locked {
        try writeSnapshot(selection)
    }
    if !testing { WidgetCenter.shared.reloadTimelines(ofKind:Snapshot.kind) }
}

private func writeSnapshot(_ selection: Selection) throws {
    var summary = try Snapshot.filtered(checked(store.read(selection)))
    summary.selectionID = selection.id
    summary.appearance = Appearance.load(in: store.support)
    // URLs carry only a random, single-use row reference. Keep links stable for
    // unchanged rows across refreshes, but retire them on any change to that row.
    var links=[String:UUID]()
    if let data=try? Data(contentsOf:widgetFile),let old=try? JSONDecoder().decode(Snapshot.self,from:data),
       old.selectionID == selection.id {
        for item in old.groups.joined() {
            if let token=item.token,let id=item.actionID {links[token]=id}
        }
    }
    for i in summary.groups.indices {
        for j in summary.groups[i].indices {
            let token=summary.groups[i][j].token
            summary.groups[i][j].actionID=token.flatMap{links[$0]} ?? UUID()
        }
    }
    let encoder=JSONEncoder()
    encoder.outputFormatting=[.sortedKeys]
    let bytes=try encoder.encode(summary)
    if (try? Data(contentsOf:widgetFile)) != bytes {
        try bytes.write(to:widgetFile,options:.atomic)
    }
}

// The store serializes editor and widget writes. An old tap may
// survive edits to other rows but can never target a renamed, removed or changed row.
func setCompletion(from url:URL) throws {
    let rendered=try JSONDecoder().decode(Snapshot.self,from:Data(contentsOf:widgetFile))
    let selection = try store.active()
    guard rendered.selectionID == selection.id,
          let item=rendered.groups.joined().first(where:{$0.completionURL?.absoluteString==url.absoluteString}),
          let token=item.token else {throw InvalidState()}
    let completed = !item.done
    let bytes=try store.read(selection)
    var state=try checked(bytes)
    let snapshot=try Snapshot.filtered(state)
    guard var groups=state["groups"] as? [[[Any]]],
          let revision=state["revision"] as? Int, revision<Int.max else {throw InvalidState()}
    for (i,rows) in snapshot.groups.enumerated() {
        for (j,item) in rows.enumerated() where item.token == token && item.done != completed {
            groups[i][j][1]=completed
            state["groups"]=groups
            state["revision"]=revision+1
            let updated=try JSONSerialization.data(withJSONObject:state,options:[.sortedKeys])
            try store.save(updated, replacing: bytes, selection: selection, actor: "Widget")
            try publishWidget(selection)
            return
        }
    }
    try publishWidget(selection)
    throw InvalidState()
}

// reloadTimelines has no completion handler. Keep the CLI connection alive
// for a WidgetCenter round trip, without starting an editor or background job.
func reportWidgetStatus() -> Never {
    WidgetCenter.shared.getCurrentConfigurations { result in
        switch result {
        case .success(let configurations):
            print("Checklist widgets configured:", configurations.filter { $0.kind == Snapshot.kind }.count)
            exit(0)
        case .failure(let error):
            print("WidgetKit configuration unavailable:", error.localizedDescription)
            exit(1)
        }
    }
    DispatchQueue.main.asyncAfter(deadline:.now()+8) { print("WidgetKit timed out"); exit(1) }
    dispatchMain()
}

// Staging never opens a window or writes to the task file. Approval is native-only.
if let command = CommandLine.arguments.dropFirst().first,
   ["--suggestion-base", "--check-suggestions", "--stage-suggestions", "--calendar-base", "--proposal-base", "--check-proposal", "--propose", "--proposal-status"].contains(command) {
    do {
        guard CommandLine.arguments.count == 2 else { throw ProposalError.invalid }
        guard let selection = try store.configured() else { throw ProposalError.unconfigured }
        let before = try store.read(selection)
        let inbox = store.inbox(selection)
        switch command {
        case "--suggestion-base":
            print(try store.suggestionQueue(selection).token(selection, before, Date()))
        case "--check-suggestions", "--stage-suggestions":
            var raw = Data()
            while let chunk = try FileHandle.standardInput.read(upToCount: 65537 - raw.count), !chunk.isEmpty {
                raw.append(chunk)
                guard raw.count <= 65536 else { throw ProposalError.invalid }
            }
            let request = try JSONDecoder().decode(SuggestionRequest.self, from: raw)
            let preview = command == "--check-suggestions"
            let count = try store.stageSuggestions(request, selection: selection, preview: preview)
            print(preview ? "Available for review:" : "Staged for review:", count, "· No tasks changed.")
        case "--proposal-base", "--calendar-base":
            FileHandle.standardOutput.write(try Proposal.base(before, selection: selection, includeEvents: command == "--calendar-base"))
        case "--proposal-status":
            if !fm.fileExists(atPath: inbox.path) { print("none") }
            else if (try? Proposal(Data(contentsOf: inbox), selection: selection, before: before)) != nil { print("pending") }
            else { print("stale") }
        default:
            var raw = Data()
            while let chunk = try FileHandle.standardInput.read(upToCount: 512_001 - raw.count), !chunk.isEmpty {
                raw.append(chunk)
                guard raw.count <= 512_000 else { throw ProposalError.invalid }
            }
            let draft = try Proposal(raw, selection: selection, before: before)
            if command == "--propose" {
                try store.stage(raw, selection: selection)
                print("Pending review in Checklist. No tasks changed.")
            } else {
                print("Valid proposal. Review lines:", draft.changes.count)
            }
        }
        exit(0)
    } catch {
        let message = (error as? LocalizedError)?.errorDescription ?? "Cannot read the list or proposal."
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(1)
    }
}

// Finish read-only commands before starting AppKit or creating any data files.
if let command = CommandLine.arguments.dropFirst().first,
   ["--review-html", "--export-html", "--export-json", "--render-html", "--data-path"].contains(command) {
    do {
        guard CommandLine.arguments.count == 2 else { throw InvalidState() }
        if command == "--data-path" {
            let current = try store.active()
            _ = try checked(store.read(current))
            print(current.file.path)
            exit(0)
        }
        let display: Data
        if command == "--review-html" {
            let input = try Brief.displayData(fromInput: FileHandle.standardInput.readDataToEndOfFile())
            let selection = try store.active()
            let saved = try store.read(selection)
            guard try Brief.displayData(from: saved) == input else { throw StorageError.changed }
            let projected = try Brief.calendarDisplay(saved, appearance: Appearance.load(in: store.support))
            guard var view = try JSONSerialization.jsonObject(with: projected) as? [String: Any] else { throw InvalidState() }
            if let queue = try? store.suggestionQueue(selection), !queue.generation.hasPrefix("recover-"),
               let projection = try? queue.projection(selection, saved) {
                view["suggestions"] = projection["items"]
            } else {
                view["reviewUnavailable"] = true
            }
            display = try JSONSerialization.data(withJSONObject: view, options: .sortedKeys)
        } else if command == "--render-html" {
            let input = FileHandle.standardInput.readDataToEndOfFile()
            display = try Brief.displayData(fromInput: input)
        } else {
            let saved = try store.read(store.active())
            display = command == "--export-html"
                ? try Brief.calendarDisplay(saved, appearance: Appearance.load(in: store.support))
                : try Brief.displayData(from: saved)
        }
        if command == "--export-json" {
            FileHandle.standardOutput.write(display)
        } else {
            print(try Brief.html(with: display, appearance: Appearance.load(in: store.support)))
        }
        exit(0)
    } catch {
        let message = command == "--render-html"
            ? "Expected a date and three groups of [title, done, day, time] rows."
            : (error as? LocalizedError)?.errorDescription ?? "Cannot read the saved list. Open Checklist to check storage."
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(1)
    }
}

if CommandLine.arguments.contains("--widget-status") { reportWidgetStatus() }

// Standalone refresh for the morning brief, without opening the editor.
if CommandLine.arguments.contains("--refresh-widget") {
    do {
        try publishWidget(store.active())
        print("Widget snapshot refreshed, timeline reload requested")
        reportWidgetStatus()
    } catch { print("Widget refresh failed");exit(1) }
}
let app = NSApplication.shared

// A borderless window still needs keyboard focus for the inline editor.
final class StandupWindow: NSWindow {
    static let normalStyle: NSWindow.StyleMask = [.titled,.closable,.miniaturizable,.resizable]
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    let desktopMenu = NSMenu()

    override func sendEvent(_ event: NSEvent) {
        // Only the date strip moves the window. The rows keep their own drag handler.
        if !styleMask.contains(.titled), let contentView,
           event.type == .leftMouseDown || event.type == .rightMouseDown,
           event.locationInWindow.y > frame.height - 42 {
            if event.type == .rightMouseDown || event.modifierFlags.contains(.control) {
                NSMenu.popUpContextMenu(desktopMenu, with:event, for:contentView)
            } else {
                performDrag(with:event)
            }
            return
        }
        super.sendEvent(event)
    }
}

@MainActor
final class Editor: NSObject, NSApplicationDelegate, WKScriptMessageHandlerWithReply, WKNavigationDelegate, NSWindowDelegate {
    var view: WKWebView!
    var window: StandupWindow!
    private var selection: Selection!
    var snapshot = Data()
    var revision = 0
    var loaded = false
    private var reviewed: Data?
    private var quitRequest: UUID?
    private var needsReload = false
    private var storageBusy = false
    private var pendingClicks = 0
    private var requestedEditor=false
    private var checkboxLaunch=false
    private var finishedLaunching=false
    private var captureGroup:Int?
    private let desktopItem = NSMenuItem()
    private var originalBehavior: NSWindow.CollectionBehavior = []

    // Keep the same window, WebView, selection and save handler in both modes.
    private func placeOnDesktop(_ enabled: Bool) {
        // Autosave stores the outer frame. Preserve it across launches and toggles.
        let frame = window.frame
        window.styleMask = enabled ? .borderless : StandupWindow.normalStyle
        window.setFrame(frame, display:true)
        window.isOpaque = !enabled
        window.backgroundColor = enabled ? .clear : .windowBackgroundColor
        view.wantsLayer = true
        view.layer?.cornerRadius = enabled ? 22 : 0
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = enabled
        window.isExcludedFromWindowsMenu = enabled
        if enabled {
            originalBehavior = window.collectionBehavior
            window.collectionBehavior = [.stationary, .ignoresCycle]
            window.level = NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        } else {
            window.level = .normal
            window.collectionBehavior = originalBehavior
            window.title = "Checklist"
        }
        if !testing { app.setActivationPolicy(enabled ? .accessory : .regular) }
        desktopItem.state = enabled ? .on : .off
    }

    @objc private func toggleDesktop() {
        let enabled = desktopItem.state != .on
        placeOnDesktop(enabled)
        window.makeKeyAndOrderFront(nil)
    }

    // A widget click opens the same editor, even if it was pinned or minimized.
    private func showEditor() {
        requestedEditor=true
        guard let window else {
            // A second click can request the editor while a checkbox reload is in flight.
            if finishedLaunching { createEditor() }
            return
        }
        if !testing && app.activationPolicy() != .regular { app.setActivationPolicy(.regular) }
        if desktopItem.state == .on { placeOnDesktop(false) }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        if !testing { app.activate() }
        checkForChanges()
    }

    @objc func quickCapture() {
        captureGroup=1
        showEditor()
    }

    func application(_ application:NSApplication, open urls:[URL]) {
        guard urls.count==1,let url=urls.first else {return}
        if url.scheme=="nafis-standup",url.host=="check" {
            checkboxLaunch=true
            guard !storageBusy else { NSSound.beep(); return }
            if testing { try? setCompletion(from: url); return }
            pendingClicks += 1
            Task {
                do { try await Task.detached { try setCompletion(from: url) }.value }
                catch {
                    NSSound.beep()
                    WidgetCenter.shared.reloadTimelines(ofKind: Snapshot.kind)
                }
                pendingClicks -= 1
                checkForChanges()
                if !requestedEditor {
                    WidgetCenter.shared.getCurrentConfigurations { _ in
                        Task { @MainActor in self.endCheckboxLaunch() }
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now()+3) { self.endCheckboxLaunch() }
                }
            }
            return
        }
        guard let i=(0...2).first(where:{url.absoluteString=="nafis-standup://capture/\($0)"}) else {return}
        captureGroup=i
        showEditor()
    }

    private func endCheckboxLaunch() {
        if checkboxLaunch && pendingClicks == 0 && !requestedEditor && !testing {app.terminate(nil)}
    }

    private func focusCapture() {
        guard loaded, let group=captureGroup else {return}
        captureGroup=nil
        window.makeFirstResponder(view)
        view.evaluateJavaScript("quickCapture(\(group))")
    }

    func checkForChanges() {
        guard loaded, !storageBusy, quitRequest == nil, !testing else {return}
        updateProposalButton()
        view.callAsyncJavaScript("updateDay(); await checkExternal(); return true",arguments:[:],in:nil,in:.page) { [weak self] _ in
            self?.focusCapture()
        }
    }

    func windowDidBecomeKey(_ notification: Notification) { checkForChanges() }

    func windowShouldClose(_ sender:NSWindow) -> Bool {
        app.terminate(nil)
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !storageBusy, pendingClicks == 0 else { return .terminateCancel }
        guard loaded else {return .terminateNow}
        guard quitRequest == nil else {return .terminateLater}
        let request=UUID()
        quitRequest=request
        view.callAsyncJavaScript("return await prepareQuit()",arguments:[:],in:nil,in:.page) { [weak self] response in
            guard let self, self.quitRequest == request else {return}
            guard (try? response.get() as? Bool) == true else {
                self.finishQuit(request, saved:false);return
            }
            guard self.needsReload else {self.finishQuit(request,saved:true);return}
            WidgetCenter.shared.getCurrentConfigurations { _ in
                Task { @MainActor in self.finishQuit(request,saved:true) }
            }
            // The checklist is durable. A slow widget service must not block quit.
            DispatchQueue.main.asyncAfter(deadline:.now()+1) {self.finishQuit(request,saved:true)}
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+5) { [weak self] in self?.finishQuit(request,saved:false) }
        return .terminateLater
    }

    private func finishQuit(_ request: UUID, saved: Bool) {
        guard quitRequest == request else {return}
        quitRequest=nil
        if !saved {
            let alert=NSAlert()
            alert.messageText="Keep your unfinished changes?"
            alert.informativeText="An edit, review or save is unfinished. Stay to finish it or quit and discard unsaved changes."
            alert.addButton(withTitle:"Keep Editing")
            alert.addButton(withTitle:"Discard and Quit")
            if alert.runModal() != .alertSecondButtonReturn {
                view.evaluateJavaScript("resumeEditor()", completionHandler: nil)
                app.reply(toApplicationShouldTerminate:false)
                return
            }
        }
        app.reply(toApplicationShouldTerminate:true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showEditor()
        return false
    }

    func application(_ application: NSApplication, continue userActivity: NSUserActivity,
                     restorationHandler: @escaping ([any NSUserActivityRestoring]) -> Void) -> Bool {
        guard userActivity.userInfo?[WidgetCenter.UserInfoKey.kind] as? String == Snapshot.kind else {
            return false
        }
        showEditor()
        return true
    }

    func stop(_ error: Error) {
        if testing { print("Test failed:", error); exit(1) }
        let alert = NSAlert()
        alert.messageText = "Could not open Checklist"
        alert.informativeText = "Check the saved list and its permissions. No tasks were overwritten."
        alert.runModal()
        app.terminate(nil)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        finishedLaunching=true
        if !checkboxLaunch || requestedEditor {
            let regularLaunch=notification.userInfo?[NSApplication.launchIsDefaultUserInfoKey] as? Bool ?? false
            createEditor(present:requestedEditor || regularLaunch || app.isActive)
        }
    }

    private func createEditor(present:Bool=true) {
        guard !storageBusy else { return }
        storageBusy = true
        Task { await openEditor(present: present) }
    }

    private func openEditor(present: Bool) async {
        defer { storageBusy = false }

        do {
            if testing {
                try store.createFolder(store.support)
                let sample = #"{"date":"2026-12-19","revision":0,"deleted":[],"groups":[[["Example",false,"","","old"]],[],[]]}"#
                try Data(sample.utf8).write(to: store.local, options: .withoutOverwriting)
            }
            let ui = StorageUI(store: store)
            if !testing && present { app.setActivationPolicy(.regular); app.activate() }
            while selection == nil {
                do {
                    guard let opened = try await ui.start() else {
                        storageBusy = false
                        app.terminate(nil)
                        return
                    }
                    selection = opened.selection
                    if opened.created { captureGroup = 1 }
                } catch {
                    if testing { throw error }
                    if !ui.retrySetup(error) {
                        storageBusy = false
                        app.terminate(nil)
                        return
                    }
                }
            }
            let conf = WKWebViewConfiguration()
            conf.websiteDataStore = .nonPersistent()
            conf.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "saveStandup")
            view = WKWebView(frame: NSRect(x:0, y:0, width:720, height:650), configuration:conf)
            view.navigationDelegate = self
            view.setValue(false, forKey: "drawsBackground")
            window = StandupWindow(contentRect: view.frame, styleMask:StandupWindow.normalStyle,
                              backing:.buffered, defer:false)
            window.isReleasedWhenClosed = false
            window.contentView = view
            window.center()
            if !testing {
                window.delegate = self
                window.title = "Checklist"
                window.contentMinSize = NSSize(width:340,height:320)
                window.setFrameAutosaveName("Standup")
                let menu = NSMenu()
                let appMenu = NSMenu()
                let proposalItem = appMenu.addItem(withTitle:"Review Proposal…",action:#selector(reviewProposal),keyEquivalent:"p")
                proposalItem.target = self
                proposalItem.keyEquivalentModifierMask = [.command, .shift]
                appMenu.addItem(withTitle:"Change History…",action:#selector(showHistory),keyEquivalent:"").target=self
                appMenu.addItem(withTitle:"Settings…",action:#selector(storageSettings),keyEquivalent:",").target=self
                appMenu.addItem(withTitle:"Refresh Widget",action:#selector(retryWidget),keyEquivalent:"r").target=self
                appMenu.addItem(withTitle:"Quick Capture",action:#selector(quickCapture),keyEquivalent:"n").target=self
                appMenu.addItem(withTitle:"Quit Checklist",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
                let appItem = NSMenuItem(); menu.addItem(appItem); appItem.submenu = appMenu
                let edit = NSMenu(title:"Edit")
                for (title,action,key) in [("Undo","undo:","z"),("Cut","cut:","x"),("Copy","copy:","c"),("Paste","paste:","v"),("Select All","selectAll:","a")] {
                    edit.addItem(withTitle:title, action:NSSelectorFromString(action), keyEquivalent:key)
                }
                let editItem = NSMenuItem(); menu.addItem(editItem); editItem.submenu = edit
                let display = NSMenu(title:"View")
                desktopItem.title = "Keep on Desktop"
                desktopItem.action = #selector(toggleDesktop)
                desktopItem.target = self
                desktopItem.keyEquivalent = "d"
                desktopItem.keyEquivalentModifierMask = [.command,.shift]
                display.addItem(desktopItem)
                let restore = window.desktopMenu.addItem(withTitle:"Open as Window", action:#selector(toggleDesktop), keyEquivalent:"")
                restore.target = self
                window.desktopMenu.addItem(withTitle:"Quit Checklist",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q").target = app
                let displayItem = NSMenuItem(); menu.addItem(displayItem); displayItem.submenu = display
                app.mainMenu = menu
                if present || requestedEditor || captureGroup != nil {showEditor()}
            } else {
                let original = window.collectionBehavior
                let frame = window.frame
                placeOnDesktop(true)
                guard window.level.rawValue < 0, window.collectionBehavior.contains(.stationary),
                      window.styleMask == .borderless, window.canBecomeKey, !window.isOpaque,
                      view.layer?.cornerRadius == 22, app.activationPolicy() == .accessory,
                      window.contentView === view else {throw InvalidState()}
                let click = NSUserActivity(activityType: "test.widget")
                click.addUserInfoEntries(from: [WidgetCenter.UserInfoKey.kind: Snapshot.kind])
                guard application(app, continue:click, restorationHandler:{ _ in }) else { throw InvalidState() }
                guard window.level == .normal, window.collectionBehavior == original,
                      window.contentView === view, window.styleMask.contains(.titled),
                      window.frame == frame else {throw InvalidState()}
                placeOnDesktop(true)
                _ = applicationShouldHandleReopen(app, hasVisibleWindows:true)
                guard window.level == .normal, window.isVisible, window.styleMask.contains(.titled),
                      window.contentView === view else { throw InvalidState() }
                window.orderOut(nil)
                print("PASS: widget activation and reopen restore the same editor above desktop widgets")
            }
            try render()
        } catch { storageBusy = false; stop(error) }
    }

    @objc private func retryWidget() {
        do {
            try publishWidget(selection)
            window.title = "Checklist"
            needsReload = true
        } catch { window.title = "Checklist · Widget refresh failed, retry with ⌘R" }
    }

    private func updateProposalButton() {
        guard loaded, let selection else { return }
        view.evaluateJavaScript("refreshSuggestions()")
        let hidden = !fm.fileExists(atPath: store.inbox(selection).path)
        view.evaluateJavaScript("document.getElementById('proposal').hidden = " + String(hidden))
    }

    private enum Panel { case settings, proposal, history }
    @objc private func storageSettings() { presentPanel(.settings) }
    @objc private func reviewProposal() { presentPanel(.proposal) }
    @objc private func showHistory() { presentPanel(.history) }

    private func presentPanel(_ panel: Panel) {
        guard loaded, !storageBusy, pendingClicks == 0, quitRequest == nil else { NSSound.beep(); return }
        storageBusy = true
        Task {
            defer { storageBusy = false; updateProposalButton() }
            let ui = StorageUI(store: store)
            do {
                let ready: Bool = await withCheckedContinuation { continuation in
                    view.callAsyncJavaScript("return !checking && await prepareQuit()", arguments: [:], in: nil, in: .page) {
                        continuation.resume(returning: (try? $0.get() as? Bool) == true)
                    }
                }
                guard ready else {
                    let alert = NSAlert()
                    alert.messageText = "Finish your current edit or review first."
                    alert.runModal()
                    _ = try? await view.evaluateJavaScript("if (closing) resumeEditor()")
                    return
                }
                if panel != .settings, try store.read(selection) != snapshot {
                    reviewed = nil
                    try render()
                    return
                }
                let review = ReviewUI(store: store, selection: selection, snapshot: snapshot)
                let reload: Bool
                switch panel {
                case .proposal: reload = try await review.review()
                case .history: reload = try await review.history()
                case .settings:
                    let opened = try await ui.settings(selection, snapshot: snapshot)
                    if let opened { selection = opened.selection }
                    reload = opened != nil
                }
                if reload {
                    reviewed = nil
                    do { try render() } catch { storageBusy = false; stop(error) }
                    return
                }
            } catch { ui.explain(error) }
            _ = try? await view.evaluateJavaScript("if (closing) resumeEditor()")
        }
    }

    func render() throws {
        snapshot = try store.read(selection)
        let state = try checked(snapshot)
        revision = state["revision"] as! Int
        retryWidget()
        let html = try Brief.html(with: JSONSerialization.data(withJSONObject: state), appearance: Appearance.load(in: store.support))
        loaded = false
        view.loadHTMLString(html, baseURL: nil)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy)->Void) {
        decisionHandler(!loaded && action.request.url?.absoluteString == "about:blank" ? .allow : .cancel)
    }

    private var suggestionTime: Date {
        testing ? Suggestion.clock().date(from: "2026-12-19 08:00")! : Date()
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping @MainActor @Sendable (Any?,String?)->Void) {
        do {
            guard message.frameInfo.isMainFrame, message.webView === view else {throw InvalidState()}
            let request=message.body as? [String:String]
            let action=request?["action"]
            if action == "reviewProposal" {
                replyHandler(true,nil)
                reviewProposal()
                return
            }
            if action == "appearance", let raw = request?["json"] {
                let prefs = try JSONDecoder().decode(Appearance.self, from: Data(raw.utf8))
                try prefs.save(in: store.support)
                retryWidget()
                replyHandler(true,nil);return
            }
            let disk=try store.read(selection)
            if action == "calendar" {
                guard let id = request?["id"], disk == snapshot,
                      let url = try SharedList.read(disk).events?[id]?.destination
                else { replyHandler(false, nil); return }
                replyHandler(testing || NSWorkspace.shared.open(url), nil)
                return
            }
            if testing, action == "stageFixture" {
                let base = try store.suggestionQueue(selection).token(selection, disk, suggestionTime)
                let items: [SuggestionRequest.Input] = [
                    .init(key: "paper", evidence: "v1", title: "Review the project outline", day: "2026-12-19",
                          why: "The team asked for feedback before Monday.", slots: ["11:00-11:30","14:00-14:30"]),
                    .init(key: "library", evidence: "v1", title: "Pick up reserved books", day: "2026-12-21",
                          why: "Your library hold expires Monday.", slots: ["15:00-15:30"]),
                    .init(key: "errand", evidence: "v1", title: "Plan the grocery run", day: "2026-12-19",
                          why: "Check the pantry before shopping.", slots: [])
                ]
                _ = try store.stageSuggestions(.init(base: base, items: items), selection: selection, preview: false, now: suggestionTime)
                replyHandler(true,nil);return
            }
            if testing, action == "captureFixture" {
                view.takeSnapshot(with: nil) { image, _ in
                    guard let data = image?.tiffRepresentation,
                          let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:])
                    else { replyHandler(nil, "Snapshot failed"); return }
                    let target = base.appendingPathComponent("suggestions.png")
                    do { try png.write(to: target); replyHandler(true,nil) }
                    catch { replyHandler(nil, "Cannot save test snapshot") }
                }
                return
            }
            if action == "suggestions" || action == "decide" {
                do {
                    guard disk == snapshot else { throw StorageError.changed }
                    if action == "suggestions" {
                        replyHandler(try store.suggestionQueue(selection).projection(selection, disk, now: suggestionTime), nil)
                    } else {
                        guard let json = request?["json"] else { throw InvalidState() }
                        let decision = try JSONDecoder().decode(SuggestionDecision.self, from: Data(json.utf8))
                        let bytes = try store.decide(decision, selection: selection, before: disk, now: suggestionTime)
                        let state = try checked(bytes)
                        if bytes != disk { adopt(state, bytes) }
                        replyHandler(state, nil)
                    }
                } catch {
                    replyHandler(nil, (error as? LocalizedError)?.errorDescription ?? "Could not verify suggestions.")
                }
                return
            }
            if testing,action == "fixture" {
                var external=try checked(disk)
                external["revision"]=(external["revision"] as! Int)+1
                var groups=external["groups"] as! [[[Any]]]
                groups[1].append(["External",false,"","",UUID().uuidString])
                external["groups"]=groups
                try JSONSerialization.data(withJSONObject:external).write(to:selection.file,options:.atomic)
                replyHandler(true,nil);return
            }
            if action == "inspect" {
                guard disk != snapshot else {reviewed=nil;replyHandler(false,nil);return}
                let state=try checked(disk)
                reviewed=disk
                replyHandler(state,nil)
                return
            }
            if action == "adopt" {
                guard reviewed == disk else {replyHandler(false,nil);return}
                let state=try checked(disk)
                adopt(state,disk)
                replyHandler(true,nil)
                return
            }
            let resolving=action == "resolve"
            let expected=resolving ? reviewed : snapshot
            guard disk == expected else {
                replyHandler(nil,"The saved list changed. Review your edits.");return
            }
            guard let json=resolving ? request?["json"] : message.body as? String else {throw InvalidState()}
            let bytes=Data(json.utf8)
            let current = selection!
            Task {
                do {
                    try await Task.detached {
                        _ = try store.save(bytes, replacing: disk, selection: current)
                    }.value
                    guard current == selection else { throw StorageError.changed }
                    adopt(try checked(bytes), bytes)
                    if resolving {replyHandler(true,nil)} else {replyHandler(revision,nil)}
                } catch {
                    replyHandler(nil, (error as? LocalizedError)?.errorDescription ?? "Check the file and its permissions.")
                }
            }
        } catch { replyHandler(nil,"Save failed. Check file permissions.") }
    }

    private func adopt(_ state:[String:Any], _ bytes:Data) {
        snapshot=bytes
        revision=state["revision"] as! Int
        reviewed=nil
        retryWidget()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded=true
        updateProposalButton()
        focusCapture()
        guard testing else { return }
        do {
            guard let resource = Bundle.main.url(forResource:"test",withExtension:"js") else {throw InvalidState()}
            let script = try String(contentsOf:resource,encoding:.utf8)
            webView.callAsyncJavaScript(script, arguments:["revisionOnLoad":revision],in:nil,in:.page) { [self] response in
                do {
                    let result = try response.get() as? String
                    if result == "reload" {
                        guard revision > 0 else {throw InvalidState()}
                        try render()
                    } else {
                        guard result == "ok" else {throw InvalidState()}
                        let exported=try Data(contentsOf:widgetFile)
                        let sample=try JSONDecoder().decode(Snapshot.self,from:exported)
                        guard sample.total==3,sample.done==1,sample.groups[2].first?.title=="Recovered",
                              sample.groups[2].first?.time=="6 PM",
                              !String(decoding:exported,as:UTF8.self).contains("deleted") else {throw InvalidState()}
                        print("PASS: widget snapshot projection, quit flush, conflict recovery, external reload and noon ranges")
                        print("PASS: native add, rename, move, check, delete, readback and reload")
                        print("PASS: Saturday to Sunday review, defer, finish, undo and quick capture")
                        Task { @MainActor in
                            do {
                                try self.testWidget(sample)
                                if let directory = ProcessInfo.processInfo.environment["CHECKLIST_TEST_OUTPUT"] {
                                    try fm.copyItem(at: base.appendingPathComponent("suggestions.png"),
                                                    to: URL(fileURLWithPath: directory).appendingPathComponent("suggestions.png"))
                                }
                                try fm.removeItem(at:base)
                                exit(0)
                            } catch {self.stop(error)}
                        }
                    }
                } catch {stop(error)}
            }
        } catch {stop(error)}
    }
    private func testWidget(_ sample:Snapshot) throws {
        guard testing,let url=sample.groups[1].first?.completionURL else {throw InvalidState()}
        let before=try checked(store.read(selection))
        application(app,open:[url])
        let after=try store.read(selection)
        let state=try checked(after)
        let result=try JSONDecoder().decode(Snapshot.self,from:Data(contentsOf:widgetFile))
        guard result.done==2,result.groups[1][0].done,!result.groups[1][1].done,
              state["deleted"] as? [String]==before["deleted"] as? [String],
              state["revision"] as? Int == (before["revision"] as! Int)+1,
              let fresh=result.groups[1][0].completionURL else {throw InvalidState()}
        var rejected=false
        do {try setCompletion(from:url)} catch is InvalidState {rejected=true}
        guard rejected,try store.read(selection)==after else {throw InvalidState()}
        try setCompletion(from:fresh)
        let restored=try Snapshot.filtered(checked(store.read(selection)))
        guard restored.done==1,restored.groups[1][0].done==false else {throw InvalidState()}
        let oldWidget = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: widgetFile))
        guard let oldLink = oldWidget.groups[1][0].completionURL else { throw InvalidState() }
        let copy = base.appendingPathComponent("copy/standup.json")
        let original = try store.read(selection)
        selection = try store.select(copy, action: .copy(selection, original), expected: selection)
        do { try setCompletion(from: oldLink); throw StorageError.changed } catch is InvalidState {}
        try publishWidget(selection)
        let republished = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: widgetFile))
        guard republished.selectionID == selection.id,
              republished.groups[1][0].completionURL != oldLink, try store.read(selection) == original
        else { throw InvalidState() }
        print("PASS: widget link check, duplicate rejection and uncheck on identical fictional titles")
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool { !testing }
}
let editor = Editor()
app.delegate = editor
if testing {
    DispatchQueue.main.asyncAfter(deadline: .now() + 20) {
        print("Test failed: editor self-test timed out")
        exit(1)
    }
}
app.setActivationPolicy(.accessory)
app.run()
