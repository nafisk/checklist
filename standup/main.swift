import AppKit
import WebKit
import WidgetKit

// A single, offline WKWebView. The script can update only the list opened by the host.
#if CLI_FIXTURE
nonisolated let testing = true
#elseif SELF_TEST
nonisolated let testing = CommandLine.arguments.contains("--self-test")
#else
nonisolated let testing = false
#endif
let fm = FileManager.default
#if CLI_FIXTURE
nonisolated let base = URL(fileURLWithPath: ProcessInfo.processInfo.environment["FIXTURE_HOME"]!)
#else
nonisolated let base = testing ? FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) : FileManager.default.homeDirectoryForCurrentUser
#endif
nonisolated let store = ChecklistStore(home: base)
nonisolated let widgetFile = store.widget
umask(0o077)

runCLI()
let app = NSApplication.shared

// A borderless window still needs keyboard focus for the inline editor.
final class StandupWindow: NSWindow {
    static let normalStyle: NSWindow.StyleMask = [.titled,.closable,.miniaturizable,.resizable]
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    let desktopMenu = NSMenu()

    override func sendEvent(_ event: NSEvent) {
        if !styleMask.contains(.titled), let contentView,
           event.type == .leftMouseDown || event.type == .rightMouseDown,
           event.locationInWindow.y > frame.height - 16 {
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
    private var clickTail: Task<Void, Never>?
    private var widgetUpdate: Task<Void, Never>?
    private var refreshAgain = false
    private var requestedEditor=false
    private var widgetLaunch=false
    private var finishedLaunching=false
    private var captureTarget: CaptureTarget?
    private var revealTarget: URL?
    private let desktopItem = NSMenuItem()
    private let layoutMenu = NSMenu(title: "Layout")

    @objc private func chooseLayout(_ sender: NSMenuItem) {
        guard loaded, let choice = sender.representedObject as? String else { return }
        view.callAsyncJavaScript("return await checklistHost.setLayout(choice)",
                                 arguments: ["choice": choice], in: nil, in: .page)
    }

    private func addLayoutMenu(to menu: NSMenu) {
        let choices: [(String, ChecklistLayout)] = [
            ("Timeline", .single), ("Grouped", .grouped)
        ]
        for (name, layout) in choices {
            let item = layoutMenu.addItem(withTitle: name, action: #selector(chooseLayout(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = layout.rawValue
        }
        menu.addItem(withTitle: "Layout", action: nil, keyEquivalent: "").submenu = layoutMenu
        menu.addItem(.separator())
    }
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
        revealTarget = nil
        captureTarget = CaptureTarget(group: 1)
        showEditor()
    }

    func application(_ application:NSApplication, open urls:[URL]) {
        guard urls.count==1,let url=urls.first else {return}
        if url.scheme == "nafis-standup", ["check", "page", "collapse", "expand"].contains(url.host ?? "") {
            widgetLaunch=true
            guard !storageBusy else { NSSound.beep(); return }
            pendingClicks += 1
            let previous = clickTail
            clickTail = Task {
                await previous?.value
                do {
                    try await Task.detached {
                        if url.host == "page" { try turnWidgetPage(url) }
                        else if url.host == "check" { try setCompletion(from: url) }
                        else { try setWidgetDisclosure(url) }
                    }.value
                }
                catch {
                    NSSound.beep()
                    WidgetCenter.shared.reloadTimelines(ofKind: Snapshot.kind)
                }
                pendingClicks -= 1
                checkForChanges()
                if !requestedEditor && !testing {
                    WidgetCenter.shared.getCurrentConfigurations { _ in
                        Task { @MainActor in self.endWidgetLaunch() }
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now()+3) { self.endWidgetLaunch() }
                }
            }
            return
        }
        if url == Snapshot.suggestionsURL || (url.scheme == "nafis-standup" && (url.host == "edit" || url.host == "schedule") && UUID(uuidString: url.lastPathComponent) != nil) {
            revealTarget = url
            captureTarget = nil
            showEditor()
            return
        }
        guard let target = CaptureTarget(url: url) else { return }
        revealTarget = nil
        captureTarget = target
        showEditor()
    }

    private func endWidgetLaunch() {
        if widgetLaunch && pendingClicks == 0 && !requestedEditor && !testing {app.terminate(nil)}
    }

    private func focusTarget() {
        guard loaded else { return }
        if let url = revealTarget, let selection {
            revealTarget = nil
            if url == Snapshot.suggestionsURL {
                view.callAsyncJavaScript("await checklistHost.reveal(null)", arguments: [:], in: nil, in: .page)
            } else {
                let document = snapshot
                Task {
                    let id = await Task.detached { try? editorRowID(url, selection: selection, document: document) }.value
                    guard let id, self.selection == selection, self.snapshot == document else { return }
                    view.callAsyncJavaScript("await checklistHost.reveal(id, schedule)", arguments: ["id": id, "schedule": url.host == "schedule"], in: nil, in: .page)
                }
            }
            return
        }
        guard let target = captureTarget else { return }
        captureTarget = nil
        window.makeFirstResponder(view)
        view.callAsyncJavaScript("checklistHost.quickCapture(group, day)",
                                 arguments: ["group": target.group, "day": target.day], in: nil, in: .page)
    }

    func checkForChanges() {
        guard loaded, !storageBusy, quitRequest == nil, !testing else {return}
        updateProposalButton()
        view.callAsyncJavaScript("await checklistHost.checkExternal(); return true",arguments:[:],in:nil,in:.page) { [weak self] _ in
            self?.focusTarget()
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
        view.callAsyncJavaScript("return await checklistHost.prepareQuit()",arguments:[:],in:nil,in:.page) { [weak self] response in
            guard let self, self.quitRequest == request else {return}
            guard (try? response.get() as? Bool) == true else {
                self.finishQuit(request, saved:false);return
            }
            Task {
                await self.widgetUpdate?.value
                guard self.quitRequest == request else { return }
                guard self.needsReload else { self.finishQuit(request, saved:true); return }
                WidgetCenter.shared.getCurrentConfigurations { _ in
                    Task { @MainActor in self.finishQuit(request,saved:true) }
                }
            }
            // The checklist is durable. A slow widget service must not block quit.
            DispatchQueue.main.asyncAfter(deadline:.now()+2) {self.finishQuit(request,saved:true)}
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
                view.evaluateJavaScript("checklistHost.resumeEditor()", completionHandler: nil)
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
        if !widgetLaunch || requestedEditor {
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
#if SELF_TEST
            if testing {
                try store.createFolder(store.support)
                let sample = #"{"date":"2026-12-19","revision":0,"deleted":[],"groups":[[["Example",false,"","","old"]],[],[]]}"#
                try Data(sample.utf8).write(to: store.local, options: .withoutOverwriting)
            }
#endif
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
                    if opened.created { captureTarget = CaptureTarget(group: 1) }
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
            guard let browser = Bundle.main.url(forResource: "day-browser", withExtension: "js") else { throw InvalidState() }
            conf.userContentController.addUserScript(WKUserScript(
                source: try String(contentsOf: browser, encoding: .utf8),
                injectionTime: .atDocumentEnd, forMainFrameOnly: true))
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
                addLayoutMenu(to: display)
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
                if present || requestedEditor || captureTarget != nil {showEditor()}
            } else {
#if SELF_TEST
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
                addLayoutMenu(to: NSMenu(title: "View"))
                try seedPastDay()
                print("PASS: widget activation and reopen restore the same editor above desktop widgets")
#endif
            }
            try render()
        } catch { storageBusy = false; stop(error) }
    }

    @objc private func retryWidget() {
        guard selection != nil else { return }
        if widgetUpdate != nil { refreshAgain = true; return }
        widgetUpdate = Task {
            defer { widgetUpdate = nil }
            repeat {
                refreshAgain = false
                guard let current = selection else { return }
                do {
                    try await Task.detached { try publishWidget(current) }.value
                    if current == selection { window.title = "Checklist"; needsReload = true }
                } catch {
                    if current == selection { window.title = "Checklist · Widget refresh failed, retry with ⌘R" }
                }
            } while refreshAgain
        }
    }

    private func updateProposalButton() {
        guard loaded, let selection else { return }
        let pending = fm.fileExists(atPath: store.inbox(selection).path)
        view.evaluateJavaScript("checklistHost.setProposalPending(" + String(pending) + ")")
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
                    view.callAsyncJavaScript("return await checklistHost.preparePanel()", arguments: [:], in: nil, in: .page) {
                        continuation.resume(returning: (try? $0.get() as? Bool) == true)
                    }
                }
                guard ready else {
                    let alert = NSAlert()
                    alert.messageText = "Finish your current edit or review first."
                    alert.runModal()
                    _ = try? await view.evaluateJavaScript("checklistHost.resumeEditor()")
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
            _ = try? await view.evaluateJavaScript("checklistHost.resumeEditor()")
        }
    }

    func render() throws {
        snapshot = try store.read(selection)
        var state = try checked(snapshot)
        state["collapsedParents"] = Array(collapsedParents(selection))
        revision = state["revision"] as! Int
        retryWidget()
        let prefs = Appearance.load(in: store.support)
        applyAppearance(prefs)
        let html = try Brief.html(with: JSONSerialization.data(withJSONObject: state), appearance: prefs)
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

    #if SELF_TEST
    private var openedEvent: [String] = []
    #endif

    private enum Action: String {
        case dayHistory, reviewProposal, appearance, disclosure, collapsedParents, calendar, suggestions, decide, inspect, adopt, resolve, save
        #if SELF_TEST
        case stageFixture, captureFixture, fixture, calendarFixture
        #endif
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping @MainActor @Sendable (Any?,String?)->Void) {
        guard message.frameInfo.isMainFrame, message.webView === view,
              let request = message.body as? [String:String],
              let name = request["action"], let action = Action(rawValue: name) else {
            replyHandler(nil, "Unknown editor request.")
            return
        }
        Task {
            do { try await handle(action, request, replyHandler: replyHandler) }
            catch { replyHandler(nil, (error as? LocalizedError)?.errorDescription ?? "Check the file and its permissions.") }
        }
    }

    private func handle(_ action: Action, _ request: [String:String],
                        replyHandler: @escaping @MainActor @Sendable (Any?,String?)->Void) async throws {
        if action == .reviewProposal {
            replyHandler(true,nil)
            reviewProposal()
            return
        }
        if action == .appearance {
            guard let raw = request["json"] else { throw InvalidState() }
            let prefs = try JSONDecoder().decode(Appearance.self, from: Data(raw.utf8))
            try await Task.detached {
                try store.locked { try prefs.save(in: store.support) }
            }.value
            applyAppearance(prefs)
            retryWidget()
            replyHandler(true,nil);return
        }
        guard let current = selection else { throw StorageError.missing }
        if action == .dayHistory {
            guard let day = request["day"] else { throw InvalidState() }
            let page = try await Task.detached { try store.dayHistory(current, day: day) }.value
            guard current == selection else { throw StorageError.changed }
            replyHandler(try JSONSerialization.jsonObject(with: page), nil)
            return
        }
        if action == .collapsedParents {
            replyHandler(Array(collapsedParents(current)), nil)
            return
        }
        if action == .disclosure {
            guard let id = request["id"], let raw = request["collapsed"], let collapsed = Bool(raw)
            else { throw InvalidState() }
            try await Task.detached { try setDisclosure(current, id: id, collapsed: collapsed) }.value
            guard current == selection else { throw StorageError.changed }
            retryWidget()
            replyHandler(true, nil)
            return
        }
        let disk = try await Task.detached { try store.read(current) }.value
        guard current == selection else { throw StorageError.changed }
        if action == .calendar {
            guard let id = request["id"], disk == snapshot,
                  let url = try SharedList.read(disk).events?[id]?.destination
            else { replyHandler(false, nil); return }
            #if SELF_TEST
            if testing { openedEvent = [id, url.absoluteString]; replyHandler(true, nil); return }
            #endif
            replyHandler(NSWorkspace.shared.open(url), nil)
            return
        }
#if SELF_TEST
        if testing, action == .calendarFixture {
            replyHandler(openedEvent, nil)
            openedEvent = []
            return
        }
        if testing, action == .stageFixture {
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
        if testing, action == .captureFixture {
            view.takeSnapshot(with: nil) { image, _ in
                guard let data = image?.tiffRepresentation,
                      let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:])
                else { replyHandler(nil, "Snapshot failed"); return }
                let captures = ["calendar": "calendar.png", "history": "past-day.png"]
                let name = captures[request["screen"] ?? ""] ?? "suggestions.png"
                let target = base.appendingPathComponent(name)
                do { try png.write(to: target); replyHandler(true,nil) }
                catch { replyHandler(nil, "Cannot save test snapshot") }
            }
            return
        }
#endif
        if action == .suggestions || action == .decide {
            do {
                guard disk == snapshot else { throw StorageError.changed }
                if action == .suggestions {
                    replyHandler(try store.suggestionQueue(selection).projection(selection, disk, now: suggestionTime), nil)
                } else {
                    guard let json = request["json"] else { throw InvalidState() }
                    let decision = try JSONDecoder().decode(SuggestionDecision.self, from: Data(json.utf8))
                    let now = suggestionTime
                    let bytes = try await Task.detached {
                        try store.decide(decision, selection: current, before: disk, now: now)
                    }.value
                    guard selection == current else { throw StorageError.changed }
                    let state = try checked(bytes)
                    if bytes != disk { adopt(state, bytes) } else { retryWidget() }
                    replyHandler(state, nil)
                }
            } catch {
                replyHandler(nil, (error as? LocalizedError)?.errorDescription ?? "Could not verify suggestions.")
            }
            return
        }
#if SELF_TEST
        if testing,action == .fixture {
            var external=try checked(disk)
            external["revision"]=(external["revision"] as! Int)+1
            var groups=external["groups"] as! [[[Any]]]
            groups[1].append(["External",false,"","",UUID().uuidString])
            external["groups"]=groups
            try JSONSerialization.data(withJSONObject:external).write(to:selection.file,options:.atomic)
            replyHandler(true,nil);return
        }
#endif
        if action == .inspect {
            guard disk != snapshot else {reviewed=nil;replyHandler(false,nil);return}
            let state=try checked(disk)
            reviewed=disk
            replyHandler(state,nil)
            return
        }
        if action == .adopt {
            guard reviewed == disk else {replyHandler(false,nil);return}
            let state=try checked(disk)
            adopt(state,disk)
            replyHandler(true,nil)
            return
        }
        guard action == .save || action == .resolve, let json = request["json"] else { throw InvalidState() }
        let resolving = action == .resolve
        guard disk == (resolving ? reviewed : snapshot) else { throw StorageError.changed }
        let bytes = Data(json.utf8)
        try await Task.detached {
            try store.save(bytes, replacing: disk, selection: current)
        }.value
        guard current == selection else { throw StorageError.changed }
        adopt(try checked(bytes), bytes)
        if resolving { replyHandler(true,nil) } else { replyHandler(revision,nil) }
    }

    private func applyAppearance(_ prefs: Appearance) {
        for item in layoutMenu.items {
            item.state = item.representedObject as? String == prefs.displayLayout.rawValue ? .on : .off
        }
        switch prefs.theme {
        case .system: window.appearance = nil
        case .daylight: window.appearance = NSAppearance(named: .aqua)
        case .midnight, .graphite: window.appearance = NSAppearance(named: .darkAqua)
        }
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
        focusTarget()
#if SELF_TEST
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
                        Task { @MainActor in
                            do {
                                await self.widgetUpdate?.value
                                let exported = try Data(contentsOf: widgetFile)
                                let sample = try JSONDecoder().decode(Snapshot.self,from:exported)
                                guard sample.total==3,sample.done==1,sample.groups[2].first?.title=="Recovered",
                                      sample.groups[2].first?.time=="6 PM",
                                      !String(decoding:exported,as:UTF8.self).contains("deleted") else {throw InvalidState()}
                                print("PASS: widget snapshot projection, quit flush, conflict recovery, external reload and noon ranges")
                                print("PASS: day arrows, Today, year jump, leap day, read-only completions and carry-forward")
                                print("PASS: native add, rename, move, check, delete, readback and reload")
                                print("PASS: Saturday to Sunday review, defer, finish, undo and quick capture")
                                try await self.testWidget(sample)
                                if let directory = ProcessInfo.processInfo.environment["CHECKLIST_TEST_OUTPUT"] {
                                    for name in ["suggestions.png", "calendar.png", "past-day.png"] {
                                        try fm.copyItem(at: base.appendingPathComponent(name),
                                                        to: URL(fileURLWithPath: directory).appendingPathComponent(name))
                                    }
                                }
                                try fm.removeItem(at:base)
                                exit(0)
                            } catch {self.stop(error)}
                        }
                    }
                } catch {stop(error)}
            }
        } catch {stop(error)}
#endif
    }
#if SELF_TEST
    private func seedPastDay() throws {
        let day = "2026-12-17"
        var plan = SharedList(date: day)
        var parent = TaskRow(title: "Review the launch plan", day: day, time: "9 AM", id: "launch")
        parent.checkpoints = [Checkpoint(id: "update", title: "Update the timeline", done: false, time: "09:00-09:15"),
                              Checkpoint(id: "confirm", title: "Confirm the release date", done: false)]
        plan.groups[1] = [
            parent,
            TaskRow(title: "Team check-in", day: day, time: "10:30 AM", id: "team"),
            TaskRow(title: "Send the weekly notes", day: day, time: "1:15 PM", id: "notes"),
            TaskRow(title: "Book the bike tune-up", day: day, time: "4 PM", id: "bike"),
            TaskRow(title: "Order the desk lamp", day: day, id: "lamp"),
            TaskRow(title: "Schedule the workshop", day: day, id: "workshop")
        ]
        var result = plan
        for index in 0..<4 { result.groups[1][index].setDone(true) }
        result.groups[1][4].day = "2026-12-21"
        result.groups[1][5].day = "2026-12-22"
        let instant = ISO8601DateFormatter().date(from: day + "T22:00:00Z")!
        try store.locked {
            try store.withDayHistory(selection, previous: plan, next: result, at: instant) {}
        }
    }

    private func testCheckpointLinks() throws {
        let bytes = try store.read(selection)
        var list = try SharedList.read(bytes)
        list.groups[1][0].time = ""
        list.groups[1][0].checkpoints = [
            Checkpoint(id: "private-step-one", title: "Review", done: false),
            Checkpoint(id: "private-step-two", title: "Review", done: false)
        ]
        list.revision += 1
        let updated = try list.encoded()
        try store.save(updated, replacing: bytes, selection: selection)
        try publishWidget(selection)
        let display = try Brief.displayData(from: updated)
        guard !String(decoding: display, as: UTF8.self).contains("private-step"),
              try Brief.displayData(fromInput: display) == display else { throw InvalidState() }
        let widget = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: widgetFile))
        guard let first = widget.groups[1][1].completionURL, let second = widget.groups[1][2].completionURL
        else { throw InvalidState() }
        guard let schedule = widget.groups[1][0].scheduleURL,
              try editorRowID(schedule, selection: selection, document: updated) == list.groups[1][0].id
        else { throw InvalidState() }
        var rescheduled = list
        rescheduled.groups[1][0].time = "10:30"
        guard try editorRowID(schedule, selection: selection, document: rescheduled.encoded()) == nil
        else { throw InvalidState() }
        guard let link = widget.groups[1][2].editorURL, !link.absoluteString.contains("private-step"),
              try editorRowID(link, selection: selection, document: updated) == "private-step-two",
              try editorRowID(second, selection: selection, document: updated) == nil
        else { throw InvalidState() }
        var reordered = list
        reordered.groups[1].swapAt(0, 1)
        guard try editorRowID(link, selection: selection, document: reordered.encoded()) == "private-step-two"
        else { throw InvalidState() }
        var changedEvent = list
        changedEvent.events = ["private-step-two": CalendarEvent(url: "https://calendar.google.com/calendar/event?eid=changed",
                                                                day: list.date, time: "")]
        guard try editorRowID(link, selection: selection, document: changedEvent.encoded()) == nil else { throw InvalidState() }
        try setCompletion(from: second)
        guard try editorRowID(link, selection: selection, document: updated) == nil else { throw InvalidState() }
        print("PASS: widget editor links distinguish duplicate checkpoint titles and reject stale links")
        let saved = try SharedList.read(store.read(selection))
        guard saved.groups[1][0].checkpoints.map(\.done) == [false, true],
              saved.groups[1][0].done == list.groups[1][0].done else { throw InvalidState() }
        do { try setCompletion(from: second); throw StorageError.changed } catch is InvalidState {}
        try setCompletion(from: first)
        let result = try SharedList.read(store.read(selection))
        guard result.groups[1][0].done, result.groups[1][0].checkpoints.allSatisfy(\.done) else { throw InvalidState() }
        func tap(_ offset: Int) throws -> TaskRow {
            let latest = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: widgetFile))
            guard let link = latest.groups[1][offset].completionURL else { throw InvalidState() }
            try setCompletion(from: link)
            return try SharedList.read(store.read(selection)).groups[1][0]
        }
        let reopened = try tap(1)
        guard !reopened.done, reopened.checkpoints.map(\.done) == [false, true] else { throw InvalidState() }
        func snapshotNow() throws -> Snapshot {
            try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: widgetFile))
        }
        let beforeFold = try store.read(selection)
        guard let fold = try snapshotNow().groups[1][0].disclosureURL else { throw InvalidState() }
        try setWidgetDisclosure(fold)
        try publishWidget(selection)
        let folded = try snapshotNow()
        guard folded.groups[1].count == widget.groups[1].count - 2,
              folded.groups[1][0].foldedTotal == 2, folded.groups[1][0].foldedDone == 1,
              try store.read(selection) == beforeFold, collapsedParents(selection).contains(reopened.id),
              !String(decoding: try Data(contentsOf: widgetFile), as: UTF8.self).contains("private-step")
        else { throw InvalidState() }
        do { try setWidgetDisclosure(fold); throw StorageError.changed } catch is InvalidState {}
        let finished = try tap(0)
        guard let expand = try snapshotNow().groups[1][0].disclosureURL,
              try snapshotNow().groups[1][0].foldedDone == 2 else { throw InvalidState() }
        let beforeExpand = try store.read(selection)
        try setWidgetDisclosure(expand)
        guard try store.read(selection) == beforeExpand, collapsedParents(selection).isEmpty,
              try snapshotNow().groups[1].count == widget.groups[1].count else { throw InvalidState() }
        print("PASS: disclosure persists across refresh and bulk completion, rejects stale links and never edits tasks")
        guard finished.done, finished.checkpoints.allSatisfy(\.done) else { throw InvalidState() }
        let reset = try tap(0)
        guard !reset.done, !reset.checkpoints.contains(where: \.done) else { throw InvalidState() }
        print("PASS: nested completion in both directions, sibling taps, duplicate rejection and display round trip")
    }

    private func testWidget(_ sample:Snapshot) async throws {
        guard testing,let url=sample.groups[1].first?.completionURL else {throw InvalidState()}
        let unchanged = try store.read(selection)
        guard sample.appearance?.layout == .grouped, Appearance.load(in: store.support).layout == .grouped
        else { throw InvalidState() }
        guard layoutMenu.items.count == 2, layoutMenu.items[1].state == .on else { throw InvalidState() }
        chooseLayout(layoutMenu.items[0])
        let saved: Bool = await withCheckedContinuation { continuation in
            view.callAsyncJavaScript("await preferenceSave; return preferences.layout === 'single'",
                                     arguments: [:], in: nil, in: .page) { result in
                continuation.resume(returning: (try? result.get() as? Bool) == true)
            }
        }
        guard saved else { throw InvalidState() }
        await widgetUpdate?.value
        let single = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: widgetFile))
        guard single.appearance?.layout == .single, layoutMenu.items[0].state == .on,
              try store.read(selection) == unchanged else { throw InvalidState() }
        print("PASS: widget follows the app menu without changing tasks")
        let before=try checked(unchanged)
        application(app,open:[url])
        await clickTail?.value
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
        let restored=try Snapshot.filtered(SharedList.read(store.read(selection)))
        guard restored.done==1,restored.groups[1][0].done==false else {throw InvalidState()}
        let pair = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf:widgetFile))
        guard let page = pair.pageURL(wide: true, start: 1) else { throw InvalidState() }
        let beforePage = try store.read(selection)
        application(app, open: [page])
        await clickTail?.value
        try publishWidget(selection)
        let turned = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: widgetFile))
        guard turned.pageStarts == ["wide": 1], try store.read(selection) == beforePage else { throw InvalidState() }
        print("PASS: page navigation survives refresh without changing the list")
        let clicks = pair.groups[1].compactMap(\.completionURL)
        guard clicks.count == 2 else { throw InvalidState() }
        for click in clicks { application(app, open:[click]) }
        await clickTail?.value
        let toggled = try SharedList.read(store.read(selection))
        guard toggled.groups[1].allSatisfy(\.done) else { throw InvalidState() }
        print("PASS: two rapid taps on separate widget rows")
        try testCheckpointLinks()
        let oldWidget = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: widgetFile))
        guard let oldLink = oldWidget.groups[1][0].completionURL,
              let oldFold = oldWidget.groups[1][0].disclosureURL else { throw InvalidState() }
        let copy = base.appendingPathComponent("copy/standup.json")
        let original = try store.read(selection)
        selection = try store.select(copy, action: .copy(selection, original), expected: selection)
        do { try setCompletion(from: oldLink); throw StorageError.changed } catch is InvalidState {}
        do { try setWidgetDisclosure(oldFold); throw StorageError.changed } catch is InvalidState {}
        guard collapsedParents(selection).isEmpty else { throw InvalidState() }
        try publishWidget(selection)
        let republished = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: widgetFile))
        guard republished.selectionID == selection.id,
              republished.groups[1][0].completionURL != oldLink, try store.read(selection) == original
        else { throw InvalidState() }
        print("PASS: widget link check, duplicate rejection and uncheck on identical fictional titles")
    }

#endif
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool { !testing }
}
let editor = Editor()
app.delegate = editor
#if SELF_TEST
if testing {
    DispatchQueue.main.asyncAfter(deadline: .now() + 20) {
        print("Test failed: editor self-test timed out")
        exit(1)
    }
}
#endif
app.setActivationPolicy(.accessory)
app.run()
