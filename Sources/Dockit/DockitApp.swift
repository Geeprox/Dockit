import AppKit
import CoreGraphics
import UniformTypeIdentifiers
import DockitCore

@main
@MainActor
final class DockitApp: NSObject, NSApplicationDelegate {
    static func main() {
        let app = NSApplication.shared
        let delegate = DockitApp()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
    private let surface = Surface()
    private let apps = Applications()
    private lazy var workbench = Workbench(surface: surface, apps: apps)
    private let codex = CodexAccountUsage()
    private let localContext = ContextService()
    private var ideaEnabled: Bool { prefs["ideaContext"] as? Bool == true }
    private var reviewProjects: Bool { ideaEnabled && flags.ai && hasKey && prefs["aiProjects"] as? Bool == true }
    private var qoderScreen: Bool { prefs["qoderScreen"] as? Bool == true }
    private var dingLocal: Bool { prefs["dingLocal"] as? Bool == true }
    private func updateLocalContext(scan: Bool = false) {
        guard !inactive, !asleep, !ProcessInfo.processInfo.arguments.contains("--verify-layout") else { return }
        let quiet = (rhythm == .pause || rhythm == .working || rhythm == .transition) && prefs["mode"] as? String != "focus"
        // A mouse-down changes the rhythm to engaged. Keep the click capability
        // alive until mouse-up without using the press to authorize an API call.
        let holding = NSEvent.pressedMouseButtons != 0 && !surface.panel.ignoresMouseEvents
        localContext.projects.sample(app:apps.live["idea"], enabled:ideaEnabled, allowAI:reviewProjects, quiet:quiet)
        if scan { localContext.scan(apps:apps,qoder:qoderScreen,ding:dingLocal) }
        localContext.publish(surface:surface,running:apps.live["idea"] != nil,enabled:ideaEnabled,
            ai:reviewProjects,quiet:quiet || holding,qoder:qoderScreen,ding:dingLocal)
    }
    private var meter = Monitor()
    private var memoryTrail = MemoryTrail()
    private var energy = EnergyMonitor()
    private var energyReview = EnergyReview()
    private var energyCall: Task<Void,Never>?
    private var allowEnergyReview: Bool { hasKey && flags.ai && prefs["aiPower"] as? Bool == true }
    private var downloadURLs: [URL] = []
    private var loadingDownloads = false
    private var status: NSStatusItem!
    private var timer: Timer?
    private var replaceItem: NSMenuItem!
    private var hasMemoDraft = false
    private var collecting = false
    private var tabRequest: UUID?
    private var requestedPage: (token: UUID, connection: UUID)?
    private var tabIntent: UUID?
    private var selection = UUID()
    private var takeReceipt: (selection: UUID, nonce: String)?
    private func acknowledge(_ token: UUID, _ ok: Bool) {
        guard let receipt = takeReceipt, receipt.selection == token else { return }
        takeReceipt = nil
        surface.send("takeResult", ["nonce": receipt.nonce, "ok": ok])
    }
    private func newSelection() {
        workbench.cancelOpening()
        acknowledge(selection, false)
        selection = UUID()
    }
    private var observedTabs: Snapshot?
    private var lastConnectionState = Data()
    private var refreshPending = false
    private var lastActivity = Activity()
    private var threadRequest = UUID()
    private var showThreadNames: Bool { prefs["threadNames"] as? Bool == true && flags.codex }
    private var sessions: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions")
    }
    private var gate = DecisionGate()
    private var board = DecisionBoard()
    private var lastLimitedCount: Int?
    private var visits = BrowserVisits()
    private var beat: Timer?
    private var asleep = false, inactive = false
    private var epoch = 0
    private var switchedAt: TimeInterval = -60
    private var front = (id: "", name: "")
    private var rhythm: WorkMoment = .working
    private var lastRhythm = ""
    private var inFlight: Task<Void,Never>?
    private var revision = 0
    private var settle: Task<Void,Never>?
    private var observers: [DispatchSourceFileSystemObject] = []
    private var spaceRequest: (direction:Int, started:Date)?
    private var returnID = UUID()
    private var returnSource: NSRunningApplication?
    private var returnTarget: String?
    private var returnUntil = Date.distantPast
    private var latest = [String:Candidate]()
    private var prefs = UserDefaults.standard.dictionary(forKey:"prefs") ?? [:]
    private var hasKey = false
    private var flags: (ai:Bool,codex:Bool) { (prefs["ai"] as? Bool == true, prefs["codex"] as? Bool == true) }
    private func toast(_ text:String) { surface.send("toast",["text":text]) }

    func applicationDidFinishLaunching(_ notification:Notification) {
        guard NSRunningApplication.runningApplications(withBundleIdentifier:Bundle.main.bundleIdentifier ?? "app.dockit.dock").count < 2 else {
            NSApp.terminate(nil); return
        }
        NativeDock.report = { [weak self] message in self?.toast(message) }
        NativeDock.recover()
        status = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        status.button?.image = NSImage(systemSymbolName:"water.waves", accessibilityDescription:"Dockit")
        status.button?.toolTip = "Dockit"
        let menu = NSMenu()
        for (label,id) in [("需要接手","inbox"),("工作模式","mode"),("切换桌面","spaces"),("应用连接…","connections"),("卡片库…","library"),("匹配本机应用…","matches"),("排列与显示…","plugins"),("智能接手…","ai"),("Dockit 设置…","settings")] {
            let item = menu.addItem(withTitle:label,action:#selector(reveal(_:)),keyEquivalent:id == "settings" ? "," : "")
            item.representedObject = id; item.target = self
        }
        menu.addItem(.separator())
        replaceItem = menu.addItem(withTitle:"替换系统程序坞",action:#selector(replaceDock),keyEquivalent:"")
        replaceItem.target = self
        menu.addItem(withTitle:"退出 Dockit",action:#selector(quitFromMenu),keyEquivalent:"q").target = self
        status.menu = menu
        surface.receive = { [weak self] action,data in self?.handle(action,data) }
        surface.openDroppedDirectory = { [weak self] directory in
            self?.newSelection()
            self?.workbench.openDroppedDirectory(directory)
        }
        surface.start()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector:#selector(activityChanged(_:)),
            name:NSWorkspace.didActivateApplicationNotification, object:nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector:#selector(spaceChanged(_:)),
            name:NSWorkspace.activeSpaceDidChangeNotification, object:nil)
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector:#selector(availability(_:)), name:name, object:nil)
        }
        watchChanges()
    }
    func applicationWillTerminate(_ notification:Notification) {
        guard status != nil else { return }
        observers.forEach { $0.cancel() }
        settle?.cancel()
        inFlight?.cancel()
        timer?.invalidate();beat?.invalidate();codex.stop();localContext.suspend();workbench.stop();NativeDock.apply(false)
    }

    @objc private func reveal(_ item:NSMenuItem) {
        guard let name = item.representedObject as? String else { return }
        surface.send("show",["name":name])
    }
    // Protect a draft on an explicit menu quit. Never delay logout, a system
    // shutdown or a failed WebKit process, and never persist the note to disk.
    @objc private func quitFromMenu() {
        if hasMemoDraft {
            let alert = NSAlert()
            alert.messageText = "退出会清空速记草稿"
            alert.informativeText = "草稿只在本次运行中保留。你可以先回去分享或复制。"
            alert.addButton(withTitle: "回到速记")
            let discard = alert.addButton(withTitle: "放弃草稿并退出")
            discard.hasDestructiveAction = true
            discard.keyEquivalent = ""
            NSApp.activate()
            guard alert.runModal() == .alertSecondButtonReturn else {
                surface.send("show", ["name": "memo"])
                return
            }
        }
        NSApp.terminate(nil)
    }

    @objc private func replaceDock() {
        if !NativeDock.ownsReplacement {
            let alert = NSAlert()
            alert.messageText = "暂时隐藏系统程序坞？"
            alert.informativeText = "Dockit 将备份自动隐藏设置，调整显示延迟并重新启动系统程序坞。退出 Dockit 或取消勾选会恢复。"
            alert.addButton(withTitle:"替换")
            alert.addButton(withTitle:"取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        NativeDock.apply(!NativeDock.ownsReplacement)
        replaceItem.state = NativeDock.ownsReplacement ? .on : .off
        surface.reposition()
        DispatchQueue.main.asyncAfter(deadline:.now()+1.4) { self.surface.reposition() }
    }
    private func updateKey(_ delete:Bool) {
        let alert = NSAlert()
        alert.messageText = delete ? "移除 OpenAI 密钥？" : "OpenAI API 密钥"
        let field = NSSecureTextField(frame:NSRect(x:0,y:0,width:320,height:26))
        if !delete {
            field.placeholderString = "sk-…"
            alert.informativeText = "只存入本机系统钥匙串，用于你开启的智能分析。"
            alert.accessoryView = field
            alert.window.initialFirstResponder = field
        }
        alert.addButton(withTitle:delete ? "移除" : "存入钥匙串")
        alert.addButton(withTitle:"取消")
        NSApp.activate(ignoringOtherApps:true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let value = field.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        field.stringValue = ""
        guard delete ? KeyVault.remove() : (!value.isEmpty && !value.contains("\n") && KeyVault.save(value)) else {
            toast("钥匙串更新失败，请检查输入与访问权限。");return
        }
        resetAnalysis()
        localContext.projects.cancelReview()
        hasKey = !delete
        if delete { latest.removeAll(); prefs["ai"] = false; UserDefaults.standard.set(prefs,forKey:"prefs") }
        surface.send("key",["hasKey":hasKey])
    }
    private func handle(_ action:String,_ obj:[String:Any]) {
        // A slow reply from a previous click is never authority to steal focus.
        if ["openProject","openChat","openTab","openThread","take","returnApp","space","launch","powerSettings","tool","swap","repoOpen",
            "resumeApp","shelfReveal","revealFile","chooseTool","shelfAdd","repoAdd",
            "warpChoose","warpOpen","warpWindow","warpFinder","repoWarp","shelfWarp",
            "noteOpen","noteSave","reminderOpen","reminderSettings","reminderConnect"].contains(action) {
            newSelection()
        }
        switch action {
        case "ready":
            lastConnectionState = Data()
            localContext.resetView()
            hasKey = KeyVault.read() != nil
            surface.send("ready",["prefs":prefs,"hasKey":hasKey,"model":Intelligence.model,"systemGlass":surface.usesSystemGlass])
            if flags.codex { codex.start() }
            lastRhythm = ""
            sampleMoment()
            beat?.invalidate()
            beat = Timer.scheduledTimer(withTimeInterval:0.75,repeats:true) { [weak self] _ in
                Task { @MainActor in self?.sampleMoment(); self?.updateLocalContext() }
            }
            // A reloaded web view needs the cached decisions, even if no
            // evidence has changed enough to justify another request.
            if !board.notices.isEmpty { present(mode:prefs["mode"] as? String ?? "all", manual:false) }
            workbench.ready()
            tick()
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval:4,repeats:true) { [weak self] _ in
                Task { @MainActor in self?.tick() }
            }
        case "memoPresence":
            hasMemoDraft = obj["present"] as? Bool == true
        case "prefs":
            guard let next = obj["prefs"] as? [String:Any] else { return }
            let previous = flags
            let invalidate = (prefs["aiTabs"] as? Bool != next["aiTabs"] as? Bool) ||
                ["ai","signals","notifications","aiApps","aiPower","codex"].contains { field in
                (prefs[field] as? Bool ?? false) != (next[field] as? Bool ?? false)
            }
            if next["threadNames"] as? Bool != prefs["threadNames"] as? Bool ||
               next["codex"] as? Bool != prefs["codex"] as? Bool { threadRequest = UUID() }
            let rescan = ["ideaContext","aiProjects","ai","dingLocal","qoderScreen"].contains {
                (prefs[$0] as? Bool ?? false) != (next[$0] as? Bool ?? false)
            }
            let switched = next["mode"] as? String != prefs["mode"] as? String
            prefs = next
            if switched { changeMoment() }
            UserDefaults.standard.set(next,forKey:"prefs")
            if flags.codex != previous.codex {
                if flags.codex { codex.start() } else { codex.stop(); lastActivity = Activity() }
                tick()
            }
            if invalidate { resetAnalysis() }
            if rescan { updateLocalContext(scan:true) }
            enqueue()
        case "openProject":
            if ideaEnabled, let id = obj["id"] as? String {
                localContext.projects.open(id, app:apps.urls["idea"]) { [weak self] in self?.toast($0) }
            }
        case "openChat":
            if dingLocal, let id = obj["id"] as? String {
                localContext.chat(id, apps:apps) { [weak self] in self?.toast($0) }
            }
        case "connect":
            do {
                switch obj["service"] as? String {
                case "chrome": toast(try Connectors.prepareChrome())
                case "idea": try Connectors.revealPlugin()
                case "codex": if flags.codex { codex.refresh(manual:true); tick() }
                case "access": Connectors.accessibility()
                case "qoderSetup", "qoderRemove":
                    let message = localContext.settings(remove:obj["service"] as? String == "qoderRemove")
                    if !message.isEmpty { toast(message); updateLocalContext(scan:true) }
                case "qoderRefresh": localContext.refresh(); updateLocalContext(scan:true)
                case "clearProjects": localContext.projects.clear(); updateLocalContext(); toast("已清除历史，当前工程将重新记录")
                default: return
                }
                syncConnections()
            } catch { toast("无法准备连接文件，请检查 Dockit 安装位置及写入权限。") }
        case "openTab":
            if let id = obj["id"] as? Int, let title = obj["title"] as? String {
                guard obj["connection"] as? String == observedTabs?.connection.uuidString else {
                    toast("Chrome 连接已变化，请重新选择标签页。"); return
                }
                focusTab(id:id,title:title,pageToken:obj["token"] as? String)
            }
        case "recentThreads":
            guard flags.codex else { return }
            let token = UUID()
            threadRequest = token
            Task {
                let names = showThreadNames
                let result = await codex.recentThreads(showNames: names)
                guard token == threadRequest, flags.codex, names == showThreadNames else { return }
                surface.send("recentThreads", result)
            }
        case "pinThread":
            let id = obj["id"] as? String
            guard flags.codex, let id else { _ = codex.pinThread(nil); return }
            if !codex.pinThread(id) { surface.send("threadExpired", ["id": id]) }
        case "openThread":
            if let id = obj["id"] as? String {
                if let kind = obj["kind"] as? String {
                    guard ["waiting","running","completed"].contains(kind), let turn = obj["turn"] as? String,
                          let nonce = obj["nonce"] as? String, UUID(uuidString:nonce) != nil else { return }
                    takeReceipt = (selection,nonce)
                    focusThread(id, waitingOnly:kind == "waiting", expected:kind, turn:turn)
                } else { focusThread(id, waitingOnly:false) }
            }
        case "key","forget":updateKey(action == "forget")
        case "analyze":analyze(manual:true)
        case "take":
            guard let id = obj["id"] as? String, let nonce = obj["nonce"] as? String, UUID(uuidString:nonce) != nil else { return }
            takeReceipt = (selection,nonce)
            focus(id)
        case "pinReturn":
            let automatic = obj["automatic"] as? Bool == true
            guard (!automatic || prefs["keepReturn"] as? Bool == true),
                  let app = returnSource, Date() < returnUntil, !app.isTerminated,
                  obj["token"] as? String == returnID.uuidString else { return }
            workbench.remember(app, automatic: automatic)
            clearReturn()
        case "returnApp":
            if obj["token"] as? String == returnID.uuidString, let app = returnSource, !app.isTerminated, Date() < returnUntil,
               NSWorkspace.shared.frontmostApplication?.bundleIdentifier == returnTarget {
                app.unhide()
                if !app.activate(options:[]) { toast("未能返回之前的应用。") }
            }
            clearReturn()
        case "space":
            if let direction = obj["direction"] as? Int { stepSpace(direction) }
        case "launch":
            if let id = obj["id"] as? String {
                if id == "codex", apps.urls[id] == nil { toast("未找到 Codex 桌面应用，请在原来的终端继续。") }
                else { apps.activate(id) }
            }
        case "powerSettings":
            if let settings = URL(string:"x-apple.systempreferences:com.apple.Battery-Settings.extension"),
               !NSWorkspace.shared.open(settings) { toast("请打开系统设置中的电池。") }
        case "downloads":
            guard !loadingDownloads else { return }
            loadingDownloads = true
            downloadURLs.removeAll()
            Task {
                let files = await Task.detached(priority:.userInitiated) {
                    RecentDownloads.list()
                }.value
                loadingDownloads = false
                downloadURLs = files ?? []
                surface.send("downloads",["files":downloadURLs.map { $0.lastPathComponent }, "unavailable":files == nil])
            }
        case "revealFile":
            if let i = obj["index"] as? Int, downloadURLs.indices.contains(i) {
                NSWorkspace.shared.activateFileViewerSelecting([downloadURLs[i]])
            }
        case "copyColor":
            guard let value = obj["hex"] as? String,
                  value.range(of:"^#[0-9A-F]{6}$",options:.regularExpression) != nil else { return }
            NSPasteboard.general.clearContents()
            if NSPasteboard.general.setString(value,forType:.string) { toast("已复制 " + value) }
        case "directory":if let dir = try? DockitPaths.folder("Widgets") { NSWorkspace.shared.open(dir) }
        case "addApp":
            let chooser = NSOpenPanel()
            chooser.allowedContentTypes = [.applicationBundle]
            chooser.directoryURL = URL(fileURLWithPath:"/Applications")
            if chooser.runModal() == .OK, let url = chooser.url {
                var pinned = UserDefaults.standard.stringArray(forKey:"pinned") ?? []
                pinned.removeAll { $0 == url.path }
                pinned.insert(url.path,at:0)
                UserDefaults.standard.set(pinned,forKey:"pinned");tick()
            }
        default: workbench.handle(action, obj, downloads: downloadURLs)
        }
    }
    // Only offer relative navigation. Public macOS notifications expose no Space IDs.
    private func stepSpace(_ direction:Int) {
        guard spaceRequest == nil, direction == -1 || direction == 1 else { return }
        guard CGPreflightPostEventAccess() else {
            surface.send("spaceResult",["text":"点此允许辅助功能","access":false])
            toast("请在系统设置的「隐私与安全性 → 辅助功能」中允许 Dockit，或使用 Control + 方向键。")
            return
        }
        let key: CGKeyCode = direction == -1 ? 123 : 124
        guard let source = CGEventSource(stateID:.combinedSessionState),
              let down = CGEvent(keyboardEventSource:source, virtualKey:key, keyDown:true),
              let up = CGEvent(keyboardEventSource:source, virtualKey:key, keyDown:false) else {
            surface.send("spaceResult",["text":"无法发送快捷键"])
            return
        }
        let start = Date()
        spaceRequest = (direction,start)
        for event in [down,up] {
            event.flags = [.maskControl,.maskNumericPad,.maskSecondaryFn]
            event.post(tap:.cghidEventTap)
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+1.3) { [weak self] in
            guard let self, self.spaceRequest?.started == start else { return }
            self.spaceRequest = nil
            self.surface.send("spaceResult",["text":"未检测到桌面切换"])
        }
    }
    @objc private func spaceChanged(_ notification:Notification) {
        changeMoment()
        guard let request = spaceRequest else { return }
        spaceRequest = nil
        surface.send("spaceResult",["ok":true,"direction":request.direction,"text":"桌面已切换"])
    }
    private func tick() {
        guard !collecting else { refreshPending = true; return }
        collecting = true
        surface.send("apps",apps.collect())
        updateLocalContext(scan:true)
        workbench.tick()
        syncConnections()
        let appMap = apps.apps, instances = apps.instances, track = flags.codex, root = sessions, prior = lastActivity
        Task {
            let sample = await Task.detached(priority:.utility) {
                return (Probes.processes(), Probes.memory(), track ? Activity.recent(in:root, previous:prior) : Activity(), Probes.widgets(), BatteryReader.read())
            }.value
            defer {
                collecting = false
                if refreshPending { refreshPending = false; tick() }
            }
            let visible = sample.3.map { widget -> [String:Any] in
                var copy = widget
                if widget["presentation"] as? String == "overlay",
                   let bundle = widget["bundleID"] as? String,
                   let match = apps.live.first(where: { $0.value.bundleIdentifier == bundle && !$0.value.isTerminated }) {
                    copy["overlayApp"] = match.key
                }
                return copy
            }
            var payload: [String:Any] = ["external":visible]
            if let ps = sample.0 {
                meter.sample(ps,apps:appMap,cores:ProcessInfo.processInfo.activeProcessorCount)
                if let app = apps.live["idea"], instances["idea"] == apps.instances["idea"] {
                    localContext.projects.memory(meter.residentByPID[Int(app.processIdentifier)])
                } else { localContext.projects.memory(nil) }
                payload["top"] = meter.top.map(\.payload)
                payload["hot"] = meter.hot;payload["cpu"] = meter.cpu
                payload["mem"] = sample.1
            }
            if sample.0 == nil { localContext.projects.memory(nil) }
            let growth = memoryTrail.sample(sample.0 == nil ? [:] : meter.appMemory, instances:instances,
                at:Date.timeIntervalSinceReferenceDate, ram:Double(ProcessInfo.processInfo.physicalMemory)/1073741824)
            payload["growth"] = growth.map(\.payload)
            let activity = flags.codex && track ? sample.2 : Activity()
            lastActivity = activity
            if flags.codex { codex.observeTasks(activity.tasks) }
            var usage: [String:Any] = ["tasks":activity.tasks, "completed":activity.completed, "error":codex.status,
                                      "status":"仅统计近 10 分钟能确认起止状态的本机任务"]
            let liveUsage = codex.snapshot.flatMap { value in
                value.accountWindow() != nil ? value : nil
            }
            if flags.codex, let snapshot = liveUsage ?? activity.quota, !snapshot.stale {
                usage["source"] = snapshot.source
                usage["recorded"] = snapshot.recordedAt.timeIntervalSince1970
                let primary = snapshot.accountWindow()
                if let primary {
                    usage["remaining"] = 100 - primary.used
                    usage["reset"] = primary.resets?.timeIntervalSince1970
                    usage["minutes"] = primary.minutes
                } else { usage["error"] = "本时段额度不可用。" }
                if let other = snapshot.windows.first(where:{ $0.id != primary?.id && $0.id.hasPrefix("codex.") && !$0.expired && $0.minutes == 10080 }) {
                    usage["secondary"] = 100 - other.used
                    usage["secondaryReset"] = other.resets?.timeIntervalSince1970
                }
            } else if codex.snapshot?.stale == true { usage["error"] = "额度已过期，正在等待新数据。" }
            payload["codex"] = usage
            let battery = energy.sample(sample.4,at:Date.timeIntervalSinceReferenceDate)
            if let battery {
                if !battery.canReview { resetEnergyReview() }
                payload["energy"] = energyReview.display(battery,now:Date.timeIntervalSinceReferenceDate).payload
            } else {
                resetEnergyReview()
                if let source = sample.4, source.plugged {
                    payload["energy"] = ["level":"ac","percent":source.percent] as [String:Any]
                } else { payload["energy"] = ["level":"absent"] }
            }
            surface.send("sample",payload)
            if ProcessInfo.processInfo.arguments.contains("--verify-layout") {
                surface.verifyLayout()
            }
            // Never leave stale links on screen after a source was closed or revoked.
            if !latest.isEmpty { reconcile(context()) }
            if flags.ai && hasKey { analyze() }
            if let battery { reviewEnergy(battery) }
        }
    }

    // React to atomic writes immediately. The existing 4 s sampler also covers stale
    // browser snapshots and file providers that don't rename their temporary files.
    private func watchChanges() {
        for name in ["Browser","Widgets","IntelliJ"] {
            guard let folder = try? DockitPaths.folder(name) else { continue }
            let fd = open(folder.path, O_EVTONLY)
            guard fd >= 0 else { continue }
            let observer = DispatchSource.makeFileSystemObjectSource(fileDescriptor:fd,
                eventMask:[.write,.rename], queue:.main)
            observer.setEventHandler { [weak self] in
                Task { @MainActor in
                    if name != "Widgets" { self?.syncConnections() }
                    if name == "Widgets", let self, !self.latest.isEmpty { self.reconcile(self.context()) }
                    self?.enqueue()
                }
            }
            observer.setCancelHandler { close(fd) }
            observers.append(observer)
            observer.resume()
        }
    }
    @objc private func activityChanged(_ notification: Notification) {
        sampleMoment()
        workbench.activityChanged()
        if returnSource != nil && (NSWorkspace.shared.frontmostApplication?.bundleIdentifier != returnTarget || Date() >= returnUntil) {
            clearReturn()
        }
        enqueue()
    }
    @objc private func availability(_ note: Notification) {
        switch note.name {
        case NSWorkspace.screensDidSleepNotification: asleep = true
        case NSWorkspace.screensDidWakeNotification: asleep = false
        case NSWorkspace.sessionDidResignActiveNotification: inactive = true
        case NSWorkspace.sessionDidBecomeActiveNotification: inactive = false
        default: return
        }
        if asleep || inactive { localContext.suspend() }
        sampleMoment()
        updateLocalContext(scan:true)
    }
    private func changeMoment() {
        epoch += 1
        switchedAt = ProcessInfo.processInfo.systemUptime
        sampleMoment()
    }
    // The Core Graphics counters give intervals without reading events, text
    // or coordinates. This timer updates only the local delivery policy.
    private func sampleMoment() {
        let now = ProcessInfo.processInfo.systemUptime
        if let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            let id = app.bundleIdentifier.map { Applications.key(for: $0) } ?? ""
            if id != front.id {
                if !front.id.isEmpty { epoch += 1; switchedAt = now }
                front = (id, app.localizedName ?? "")
            }
        }
        func idle(_ type: CGEventType) -> TimeInterval {
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType:type)
        }
        let previous = rhythm
        let available = !asleep && !inactive
        rhythm = WorkMoment.classify(
            sinceInput:NSEvent.pressedMouseButtons != 0 ? 0 : min(idle(.keyDown),idle(.leftMouseDown),idle(.rightMouseDown),idle(.scrollWheel)),
            sinceMovement:idle(.mouseMoved),sinceSwitch:now - switchedAt,available:available)
        if rhythm == .away && previous != .away {
            settle?.cancel()
            if inFlight != nil {
                revision += 1
                inFlight?.cancel()
                inFlight = nil
                gate.discard()
                surface.send("deferred")
            }
        }
        visits.observe(observedTabs, chromeFront:front.id == "chrome" && rhythm != .away, now:now)
        let stamp = "\(epoch).\(rhythm.rawValue).\(front.id)"
        if stamp != lastRhythm {
            lastRhythm = stamp
            surface.send("rhythm",["phase":rhythm.rawValue,"epoch":epoch,"front":front.id])
        }
        if previous == .away && rhythm != .away { enqueue() }
    }
    private func clearReturn() {
        returnSource = nil
        returnTarget = nil
        surface.send("returnApp",[:])
    }
    private func prepareReturn(to target:String) {
        let foreground = NSWorkspace.shared.frontmostApplication
        clearReturn()
        if let source = foreground, source.processIdentifier != getpid(),
           let destination = apps.live[target]?.bundleIdentifier,
           source.bundleIdentifier != destination, let name = source.localizedName {
            returnSource = source
            returnTarget = destination
            returnUntil = Date().addingTimeInterval(15)
            let token = UUID()
            returnID = token
            let previous = apps.live.first { $0.value.processIdentifier == source.processIdentifier }?.key
            surface.send("returnApp",["name":name,"token":token.uuidString,"app":previous ?? ""])
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
                guard let self, self.returnSource != nil, self.returnID == token else { return }
                self.clearReturn()
            }
        }
    }
    private func handoff(to target:String) {
        guard let app = apps.live[target], !app.isTerminated else {
            acknowledge(selection, false); toast("原应用已退出，提醒已保留。"); return
        }
        prepareReturn(to:target)
        if app.isHidden { app.unhide() }
        let ok = app.isActive || app.activate(options: [])
        acknowledge(selection, ok)
        if !ok { clearReturn(); toast("未能切换应用，提醒已保留。") }
    }
    private func enqueue() {
        guard hasKey, flags.ai else { return }
        settle?.cancel()
        settle = Task { [weak self] in
            do { try await Task.sleep(nanoseconds:350_000_000) } catch { return }
            self?.analyze()
        }
    }
    private func resetEnergyReview() {
        energyCall?.cancel(); energyCall = nil
        energyReview.discard()
    }
    private func reviewEnergy(_ battery:EnergyStatus) {
        let now = Date.timeIntervalSinceReferenceDate
        guard allowEnergyReview, rhythm != .away, rhythm != .switching, inFlight == nil,
              energyCall == nil, energyReview.due(battery,now:now), gate.reserveEnergy(),
              let key = KeyVault.read(),
              let request = try? EnergyReview.request(battery,key:key,moment:rhythm,
                    mode:prefs["mode"] as? String ?? "all") else { return }
        let token = energyReview.begin(battery,now:now)
        energyCall = Task { [weak self] in
            let vote = try? await EnergyReview.parse(Intelligence.send(request))
            guard let self, !Task.isCancelled, allowEnergyReview else { return }
            energyCall = nil
            energyReview.accept(vote,token:token)
            // Apply only on the next local sample, after checking AC and current load.
        }
    }
    private func resetAnalysis() {
        resetEnergyReview()
        revision += 1
        settle?.cancel()
        inFlight?.cancel()
        inFlight = nil
        latest.removeAll()
        gate.discard()
        board = DecisionBoard()
        lastLimitedCount = nil
        surface.send("cleared")
    }
    private func context() -> Context {
        var list = [Candidate]()
        let signals = prefs["signals"] as? Bool == true
        let notifications = prefs["notifications"] as? Bool == true
        if signals || notifications {
            for widget in Probes.widgets() {
                guard let bundle = widget["bundleID"] as? String, let id = widget["id"] as? String,
                      let pair = apps.live.first(where: { $0.value.bundleIdentifier == bundle && !$0.value.isTerminated })
                      else { continue }
                let app = pair.value.localizedName ?? "App"
                let status = signals ? widget["signal"] as? String : nil
                let title = notifications ? widget["notificationTitle"] as? String : nil
                guard title != nil || status != nil else { continue }
                list.append(Candidate("widget-" + id, status.map { "app." + $0 } ?? "notification",
                                      title ?? app, target:pair.key, deadlineUnix:widget["deadlineUnix"] as? Int))
            }
        }
        // Preserve the narrow grant on upgrades. A brand-new setup with
        // only application analysis enabled must not send manual titles.
        let legacy = flags.ai && prefs["aiApps"] == nil && prefs["aiTabs"] == nil
        let policy = SourcePolicy(titles:legacy ? nil : prefs["aiTabs"] as? Bool == true,
            apps:prefs["aiApps"] as? Bool == true, codex:flags.codex)
        return policy.context(front:front.name, frontID:front.id, mode:prefs["mode"] as? String ?? "all",
            browser:Snapshot.read(), tasks:lastActivity.tasks, build:currentBuild(), widgets:list, seen:visits.seen)
    }

    private func analyze(manual: Bool = false) {
        guard manual || (flags.ai && hasKey) else { return }
        sampleMoment()
        let live = context()
        reconcile(live)
        guard manual || (rhythm != .away && rhythm != .switching) else { return }
        guard let input = board.batch(live, manual:manual, allowEmpty:prefs["auto"] as? Bool == true) else { return }
        if !manual && gate.limited() {
            let pending = board.countPending(live)
            if lastLimitedCount != pending { surface.send("limit",["pending":pending]) }
            lastLimitedCount = pending
            return
        }
        lastLimitedCount = nil
        if inFlight != nil {
            if !manual { return }
            revision += 1
            inFlight?.cancel()
            inFlight = nil
        }
        guard gate.start(input,manual:manual) else { return }
        guard let key = KeyVault.read() else {
            gate.retry()
            surface.send("aiError",["text":"请先设置 API 密钥。"])
            return
        }
        let token = revision
        inFlight = Task {
            defer { if token == revision { inFlight = nil } }
            do {
                let start = ProcessInfo.processInfo.systemUptime
                let timingAllowed = prefs["aiTabs"] as? Bool == true || prefs["aiApps"] as? Bool == true
                let decision = try await Intelligence.run(key:key,context:input,moment:timingAllowed ? rhythm : .working)
                let elapsed = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
                guard hasKey, revision == token, !Task.isCancelled else { return }
                let fresh = context()
                reconcile(fresh)
                guard board.accept(decision, from:input, live:fresh) else {
                    gate.discard()
                    if manual { surface.send("aiError",["text":"工作内容已变更，已忽略旧结果。"]) }
                    enqueue()
                    return
                }
                present(mode:decision.mode, manual:manual, elapsed:elapsed)
            } catch {
                guard revision == token, !Task.isCancelled else { return }
                gate.retry()
                surface.send("aiError",["text":(error as? IntelligenceError)?.errorDescription ?? "分析暂时不可用，请检查网络。","manual":manual])
            }
        }
    }
    private func reconcile(_ live: Context) {
        let lost = board.prune(live)
        guard !lost.isEmpty else { return }
        gate.discard()
        lost.forEach { latest.removeValue(forKey:$0) }
        surface.send("invalidate",["ids":lost])
    }
    private func present(mode: String, manual: Bool, elapsed: Int? = nil) {
        let fresh = context()
        reconcile(fresh)
        let judgments = board.notices
        latest = Dictionary(uniqueKeysWithValues:judgments.map { ($0.item.id,$0.item) })
        let status = ["app.failed":"任务失败", "app.needsInput":"等待确认", "app.completed":"任务完成"]
        let notices: [[String:Any]] = judgments.map { n in
            let item = n.item, tab = item.tab != nil
            let app = apps.names[item.target] ?? "应用"
            let label = tab ? "Chrome · 标签页" : "\(app) · \(status[item.kind] ?? "通知")"
            var notice: [String:Any] = ["id":item.id,"title":item.name,"reason":n.reason,"lane":n.lane,
                "priority":n.priority, "actionable":n.actionable, "kind":item.kind, "timing":n.delivery.rawValue,
                "label":label, "app":item.target, "cta":tab ? "返回标签页" : "切回应用"]
            if let seconds = item.deadlineUnix { notice["deadline"] = seconds * 1_000 }
            if let page = item.tab { notice["tabID"] = page.id }
            return notice
        }
        var payload: [String:Any] = ["mode":mode,"queue":notices,"manual":manual,"pending":board.countPending(fresh)]
        if let elapsed { payload["requestMs"] = elapsed }
        surface.send("analysis",payload)
    }
    private func currentBuild() -> IDEBuild? {
        guard let app = apps.live["idea"], !app.isTerminated, let date = app.launchDate else { return nil }
        return IDEBuild.read(pid:app.processIdentifier,launch:date)
    }
    private func syncConnections() {
        let browser = Snapshot.read()
        observedTabs = browser
        visits.observe(browser,chromeFront:front.id == "chrome" && rhythm != .away,
            now:ProcessInfo.processInfo.systemUptime)
        var data: [String:Any] = [
            "registered":Connectors.registered,
            "connection": browser?.connection.uuidString ?? "",
            "access":CGPreflightPostEventAccess(),
            "connected":browser != nil, "automatic":browser?.automatic == true, "modern":browser?.automatic != nil,
            "total":browser?.total ?? browser?.tabs.count ?? 0,
            "tabs":(browser?.tabs ?? []).map { tab -> [String:Any] in
                var row: [String:Any] = ["id":tab.id,"title":tab.title,"active":tab.active ?? false]
                if let token = tab.token { row["token"] = token.uuidString }
                return row
            }
        ]
        if let build = currentBuild() {
            data["idea"] = ["id":build.id.uuidString, "phase":build.phase.rawValue, "started":build.started, "count":build.count] as [String:Any]
        }
        if let encoded = try? JSONSerialization.data(withJSONObject:data,options:.sortedKeys), encoded != lastConnectionState {
            lastConnectionState = encoded
            surface.send("connections",data)
            if !latest.isEmpty { reconcile(context()) }
        }
        guard let pending = tabRequest,
              let bytes = try? Data(contentsOf:DockitPaths.support.appendingPathComponent("Browser/receipt.json")),
              let receipt = try? JSONSerialization.jsonObject(with:bytes) as? [String:Any],
              receipt["ticket"] as? String == pending.uuidString else { return }
        tabRequest = nil
        let confirmed = requestedPage
        requestedPage = nil
        guard let token = tabIntent, token == selection else { return }
        let ok = receipt["ok"] as? Bool == true
        acknowledge(token, ok)
        if ok, let confirmed {
            visits.confirmed(token:confirmed.token,connection:confirmed.connection)
            if !latest.isEmpty { reconcile(context()) }
        }
        if !ok { clearReturn(); toast("标签页已变更，请重新选择。") }
    }
    // Verify a live task or a user-selected thread still listed by the local
    // client. Explicitly use Codex, regardless of the custom scheme handler.
    private func focusThread(_ id: String, waitingOnly: Bool, expected: String? = nil, turn: String? = nil) {
        let token = selection
        guard flags.codex, let uuid = UUID(uuidString: id), uuid.uuidString.lowercased() == id else {
            acknowledge(token, false); return
        }
        let foreground = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let root = sessions, prior = lastActivity
        Task {
            var valid = await Task.detached(priority: .userInitiated) {
                let current = Activity.recent(in: root, previous: prior)
                if let expected, let turn { return current.matches(id:id,kind:expected,turn:turn) }
                return current.tasks.contains {
                    $0["id"] as? String == id && (!waitingOnly || $0["waiting"] as? Bool == true)
                }
            }.value
            if expected == nil && !valid && !waitingOnly && flags.codex { valid = await codex.verifyThread(id) }
            guard token == selection, NSWorkspace.shared.frontmostApplication?.processIdentifier == foreground else {
                acknowledge(token, false); return
            }
            guard valid && flags.codex else {
                acknowledge(token, false)
                guard flags.codex else { return }
                if !waitingOnly && expected == nil {
                    toast("无法核实这条会话，请检查本机 Codex 连接。")
                } else { toast("任务状态已更新。") }
                tick(); return
            }
            guard let app = apps.urls["codex"], Bundle(url: app)?.bundleIdentifier == "com.openai.codex",
                  let url = URL(string: "codex://threads/" + id) else {
                acknowledge(token, false); toast("请回到运行 Codex 的终端继续。"); return
            }
            if expected == nil { prepareReturn(to: "codex") } else { clearReturn() }
            NSWorkspace.shared.open([url], withApplicationAt: app, configuration: .init()) { [weak self] opened, error in
                let ok = error == nil && opened != nil
                Task { @MainActor in
                    guard let self, self.selection == token else { return }
                    self.acknowledge(token, ok)
                    if !ok { self.clearReturn(); self.toast("未能定位会话，请从 Codex 打开。") }
                }
            }
        }
    }
    private func focus(_ id:String) {
        if id.hasPrefix("local.idea.") {
            guard let build = currentBuild(), build.phase == .failed, id == "local.idea." + build.id.uuidString else {
                acknowledge(selection, false); syncConnections(); toast("构建状态已更新。"); return
            }
            handoff(to:"idea"); return
        }
        if id.hasPrefix("local.codex.") {
            focusThread(String(id.dropFirst("local.codex.".count)), waitingOnly: true)
            return
        }
        guard let candidate = latest[id], context().candidates.contains(candidate) else {
            acknowledge(selection, false); toast("来源已变更或离线，请重新分析。")
            return
        }
        guard let page = candidate.tab else { handoff(to:candidate.target); return }
        focusTab(id:page.id,title:page.title,pageToken:page.token?.uuidString)
    }
    private func focusTab(id:Int,title:String,pageToken:String?) {
        let token = selection
        guard tabRequest == nil else { acknowledge(token, false); toast("正在切换标签页…"); return }
        let ticket = UUID()
        guard let browser = Snapshot.read(), browser.connection == observedTabs?.connection,
              let tab = browser.tabs.first(where:{ $0.id == id && $0.title == title && $0.token?.uuidString == pageToken }),
              let url = try? DockitPaths.folder("Browser").appendingPathComponent("focus.json"),
              let data = try? JSONEncoder().encode(Snapshot([tab],connection:browser.connection,request:ticket)) else {
            acknowledge(token, false); toast("标签页已变更或离线，请重新选择。");syncConnections();return
        }
        do {
            try data.write(to:url,options:.atomic)
            tabRequest = ticket
            requestedPage = tab.token.map { ($0, browser.connection) }
            tabIntent = token
            // The extension focuses the confirmed tab itself. Activating Chrome
            // here could first show an unrelated window, even if the tab is gone.
            prepareReturn(to:"chrome")
            DispatchQueue.main.asyncAfter(deadline:.now()+6) { [weak self] in
                guard let self, self.tabRequest == ticket else { return }
                self.syncConnections()
                guard self.tabRequest == ticket else { return }
                self.tabRequest = nil
                self.requestedPage = nil
                guard self.selection == token else { return }
                self.acknowledge(token, false)
                self.clearReturn()
                self.toast("Chrome 未确认切换，请检查标签授权。")
            }
        } catch { acknowledge(token, false); toast("未能切换标签页。") }
    }
}
