import AppKit
import WebKit
import WidgetKit

// A single, offline WKWebView. The script can update only this one fixed file.
let testing = CommandLine.arguments.contains("--self-test")
let fm = FileManager.default
let base = testing ? fm.temporaryDirectory.appendingPathComponent(UUID().uuidString) : fm.homeDirectoryForCurrentUser
let store = ChecklistStore(home: base)
let file = store.checklist
let widgetFile = store.widget
umask(0o077)

func publishWidget(_ state: [String:Any]) throws {
    var summary = try Snapshot.filtered(state)
    // URLs carry only a random, single-use row reference. Keep links stable for
    // unchanged rows across refreshes, but retire them on any change to that row.
    var links=[String:UUID]()
    if let data=try? Data(contentsOf:widgetFile),let old=try? JSONDecoder().decode(Snapshot.self,from:data) {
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
        try store.prepareFolder()
        try bytes.write(to:widgetFile,options:.atomic)
    }
    if !testing { WidgetCenter.shared.reloadTimelines(ofKind:Snapshot.kind) }
}


// The app serializes editor and widget writes on the main actor. An old tap may
// survive edits to other rows but can never target a renamed, removed or changed row.
@MainActor
func setCompletion(from url:URL) throws {
    let rendered=try JSONDecoder().decode(Snapshot.self,from:Data(contentsOf:widgetFile))
    guard let item=rendered.groups.joined().first(where:{$0.completionURL?.absoluteString==url.absoluteString}),
          let token=item.token else {throw InvalidState()}
    let completed = !item.done
    defer { if !testing { editor.checkForChanges() } }
    let bytes=try Data(contentsOf:file)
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
            try store.save(updated, replacing: bytes)
            try publishWidget(state)
            return
        }
    }
    try publishWidget(state)
    throw InvalidState()
}

// reloadTimelines has no completion handler. Keep the CLI connection alive
// for a WidgetCenter round trip, without starting an editor or background job.
func reportWidgetStatus() -> Never {
    WidgetCenter.shared.getCurrentConfigurations { result in
        switch result {
        case .success(let configurations):
            print("Stand-up Checklist widgets configured:", configurations.filter { $0.kind == Snapshot.kind }.count)
            exit(0)
        case .failure(let error):
            print("WidgetKit configuration unavailable:", error.localizedDescription)
            exit(1)
        }
    }
    DispatchQueue.main.asyncAfter(deadline:.now()+8) { print("WidgetKit timed out"); exit(1) }
    dispatchMain()
}

// Finish read-only commands before starting AppKit or creating any data files.
if let command = CommandLine.arguments.dropFirst().first,
   ["--export-html", "--export-json", "--render-html", "--data-path"].contains(command) {
    do {
        guard CommandLine.arguments.count == 2 else { throw InvalidState() }
        if command == "--data-path" {
            print(file.path)
            exit(0)
        }
        let display: Data
        if command == "--render-html" {
            let input = FileHandle.standardInput.readDataToEndOfFile()
            display = try Brief.displayData(fromInput: input)
        } else {
            display = try Brief.displayData(from: Data(contentsOf: file))
        }
        if command == "--export-json" {
            FileHandle.standardOutput.write(display)
        } else {
            print(try Brief.html(with: display))
        }
        exit(0)
    } catch {
        let message = command == "--render-html"
            ? "Expected a date and three groups of [title, done, day, time] rows."
            : "Cannot export the saved checklist. Open Stand-up Checklist and check the list."
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(1)
    }
}

if CommandLine.arguments.contains("--widget-status") { reportWidgetStatus() }

// Standalone refresh for the morning brief, without opening the editor.
if CommandLine.arguments.contains("--refresh-widget") {
    do {
        let saved=try Data(contentsOf:file)
        try publishWidget(checked(saved))
        if try Data(contentsOf:file) != saved { try publishWidget(checked(Data(contentsOf:file))) }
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
    var snapshot = Data()
    var revision = 0
    var loaded = false
    private var reviewed: Data?
    private var quitRequest: UUID?
    private var needsReload = false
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
            window.title = "Stand-up Checklist"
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
            do {try setCompletion(from:url)}
            catch {
                NSSound.beep()
                WidgetCenter.shared.reloadTimelines(ofKind:Snapshot.kind)
            }
            if !requestedEditor && !testing {
                // A link can launch the app without an editor. Exit after WidgetKit
                // has received the reload unless the user also requested the editor.
                WidgetCenter.shared.getCurrentConfigurations { _ in
                    Task { @MainActor in self.endCheckboxLaunch() }
                }
                DispatchQueue.main.asyncAfter(deadline:.now()+3) {self.endCheckboxLaunch()}
            }
            return
        }
        guard let i=(0...2).first(where:{url.absoluteString=="nafis-standup://capture/\($0)"}) else {return}
        captureGroup=i
        showEditor()
    }

    private func endCheckboxLaunch() {
        if checkboxLaunch && !requestedEditor && !testing {app.terminate(nil)}
    }

    private func focusCapture() {
        guard loaded, let group=captureGroup else {return}
        captureGroup=nil
        window.makeFirstResponder(view)
        view.evaluateJavaScript("quickCapture(\(group))")
    }

    func checkForChanges() {
        guard loaded, quitRequest == nil, !testing else {return}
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
                view.evaluateJavaScript("resumeEditor()")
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
        alert.messageText = "Could not open the stand-up"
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
        do {
            if testing {
                try store.prepareFolder()
                let sample = #"{"date":"2026-12-19","revision":0,"deleted":[],"groups":[[["Example",false,"","","old"]],[],[]]}"#
                try Data(sample.utf8).write(to: file, options: .withoutOverwriting)
            } else {
                try store.createIfMissing()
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
                window.title = "Stand-up Checklist"
                window.contentMinSize = NSSize(width:340,height:320)
                window.setFrameAutosaveName("Standup")
                let menu = NSMenu()
                let appMenu = NSMenu()
                appMenu.addItem(withTitle:"Quick Capture",action:#selector(quickCapture),keyEquivalent:"n").target=self
                appMenu.addItem(withTitle:"Quit Stand-up Checklist",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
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
                window.desktopMenu.addItem(withTitle:"Quit Stand-up Checklist",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q").target = app
                let displayItem = NSMenuItem(); menu.addItem(displayItem); displayItem.submenu = display
                app.mainMenu = menu
                if present {showEditor()}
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
        } catch { stop(error) }
    }

    func render() throws {
        snapshot = try Data(contentsOf: file)
        let state = try checked(snapshot)
        revision = state["revision"] as! Int
        do {try publishWidget(state)} catch {window?.title="Stand-up Checklist · Widget refresh failed"}
        let html = try Brief.html(with: snapshot)
        loaded = false
        view.loadHTMLString(html, baseURL: nil)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy)->Void) {
        decisionHandler(!loaded && action.request.url?.absoluteString == "about:blank" ? .allow : .cancel)
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping @MainActor @Sendable (Any?,String?)->Void) {
        do {
            guard message.frameInfo.isMainFrame, message.webView === view else {throw InvalidState()}
            let request=message.body as? [String:String]
            let disk=try Data(contentsOf:file)
            let action=request?["action"]
            if testing,action == "fixture" {
                var external=try checked(disk)
                external["revision"]=(external["revision"] as! Int)+1
                var groups=external["groups"] as! [[[Any]]]
                groups[1].append(["External",false,"","",UUID().uuidString])
                external["groups"]=groups
                try JSONSerialization.data(withJSONObject:external).write(to:file,options:.atomic)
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
            let state = try store.save(bytes, replacing: disk)
            adopt(state,bytes)
            if resolving {replyHandler(true,nil)} else {replyHandler(revision,nil)}
        } catch { replyHandler(nil,"Save failed. Check file permissions.") }
    }

    private func adopt(_ state:[String:Any], _ bytes:Data) {
        snapshot=bytes
        revision=state["revision"] as! Int
        reviewed=nil
        do {
            try publishWidget(state)
            needsReload=true
            window.title="Stand-up Checklist"
        } catch {window.title="Stand-up Checklist · Saved, widget refresh failed"}
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded=true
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
        let before=try checked(Data(contentsOf:file))
        application(app,open:[url])
        let after=try Data(contentsOf:file)
        let state=try checked(after)
        let result=try JSONDecoder().decode(Snapshot.self,from:Data(contentsOf:widgetFile))
        guard result.done==2,result.groups[1][0].done,!result.groups[1][1].done,
              state["deleted"] as? [String]==before["deleted"] as? [String],
              state["revision"] as? Int == (before["revision"] as! Int)+1,
              let fresh=result.groups[1][0].completionURL else {throw InvalidState()}
        var rejected=false
        do {try setCompletion(from:url)} catch is InvalidState {rejected=true}
        guard rejected,try Data(contentsOf:file)==after else {throw InvalidState()}
        try setCompletion(from:fresh)
        let restored=try Snapshot.filtered(checked(Data(contentsOf:file)))
        guard restored.done==1,restored.groups[1][0].done==false else {throw InvalidState()}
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
