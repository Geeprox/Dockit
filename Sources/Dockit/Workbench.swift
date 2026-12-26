import AppKit

/// Explicit local actions. Neither the app directory nor the user's repositories,
/// helper events, file names and return point participate in model requests.
@MainActor
final class Workbench {
    private let tools = LocalTools()
    private let repos = RepositoryMonitor()
    private let agents = AgentMonitor()
    private let notes = NotesBridge()
    private let reminders = RemindersBridge()
    private let warp = WarpBridge()
    private unowned let surface: Surface
    private unowned let apps: Applications
    private var listing = false
    private var pairing = false
    private var lastPairs = Data()
    private var bookmark: (id: String, app: NSRunningApplication)?

    init(surface: Surface, apps: Applications) {
        self.surface = surface
        self.apps = apps
        let report: (String) -> Void = { [weak surface] in surface?.send("toast", ["text": $0]) }
        repos.publish = { [weak surface] in surface?.send("repositories", $0) }
        repos.icon = { [weak tools] url in tools?.icon(url) }
        repos.report = report
        agents.publish = { [weak surface] in surface?.send("agentEvents", $0) }
        agents.report = report
        surface.shelf.publish = { [weak surface] in surface?.send("shelf", $0) }
        surface.shelf.report = report
        notes.publish = { [weak surface] in surface?.send("noteResult", $0) }
        notes.report = report
        reminders.publish = { [weak surface] in surface?.send("reminders", $0) }
        reminders.report = report
        warp.publish = { [weak surface] in surface?.send("warp", $0) }
        warp.report = report
    }

    func ready() {
        notes.anchor = surface.panel.contentView
        reminders.ready()
        warp.ready()
        surface.send("pinned", tools.pinned())
        syncPairs(force: true)
        repos.refresh(manual: true)
        agents.refresh(manual: true)
        surface.shelf.send()
    }

    func tick() {
        reminders.tick()
        repos.refresh()
        agents.refresh()
        if pairing { syncPairs() }
        if let bookmark, bookmark.app.isTerminated {
            self.bookmark = nil
            surface.send("bookmarkExpired", ["id": bookmark.id])
        }
    }

    func stop() {
        repos.stop()
        reminders.stop()
        cancelOpening()
    }

    func cancelOpening() {
        repos.cancelOpening()
        surface.shelf.cancelOpening()
        warp.cancelOpening()
    }

    func openDroppedDirectory(_ url: URL) { warp.open(url) }

    func activityChanged() {
        guard pairing else { return }
        tools.observe()
        syncPairs()
    }
    private func syncPairs(force: Bool = false) {
        let pairs = tools.pairs()
        guard let data = try? JSONSerialization.data(withJSONObject: pairs, options: .sortedKeys),
              force || lastPairs != data else { return }
        lastPairs = data
        surface.send("pairs", pairs)
    }
    private func toast(_ text: String) { surface.send("toast", ["text": text]) }

    /// An app-level bookmark is bound to one running instance, never just a
    /// display name or PID. A quit and relaunch must not revive the old ticket.
    func remember(_ candidate: NSRunningApplication?, automatic: Bool = false) {
        guard let app = candidate, !app.isTerminated,
              app.activationPolicy == .regular, app.processIdentifier != getpid(),
              let bundle = app.bundleIdentifier, let name = app.localizedName else {
            if !automatic { toast("没有可记录的前台应用。") }
            return
        }
        let id = UUID().uuidString
        bookmark = (id, app)
        surface.send("bookmark", ["id": id, "app": Applications.key(for: bundle), "name": name, "automatic": automatic])
    }

    func handle(_ action: String, _ obj: [String: Any], downloads: [URL]) {
        let id = obj["id"] as? String ?? ""
        let source = obj["source"] as? String ?? ""
        switch action {
        case "noteOpen", "noteCopy", "noteSave":
            notes.handle(action, obj)
        case "reminderConnect", "reminderDisconnect", "reminderRefresh", "reminderOpen", "reminderSettings":
            reminders.handle(action, obj)
        case "warpChoose", "warpForget", "warpOpen", "warpWindow", "warpFinder", "warpRefresh":
            warp.handle(action, obj)
        case "repoWarp":
            repos.withDirectory(id: id) { [weak self] url in self?.warp.open(url) }
        case "shelfWarp":
            surface.shelf.withParentDirectory(id: id) { [weak self] url in self?.warp.open(url) }
        case "catalog":
            guard !listing else { return }
            listing = true
            Task {
                let result = await tools.catalog(apps: apps)
                surface.send("localTools", result)
                listing = false
            }
        case "chooseTool":
            Task {
                if let result = await tools.choose() { surface.send("chosenTool", result) }
            }
        case "pinTools":
            guard let selected = obj["ids"] as? [String], selected.count <= 4 else { return }
            tools.setPinned(ids: selected)
            surface.send("pinned", tools.pinned())
        case "tool":
            if !tools.activate(id, onFailure: { [weak self] in self?.toast("未能打开此应用。") }) {
                toast("应用已移动或移除，请重新选择。")
            }
        case "pairing":
            pairing = obj["enabled"] as? Bool == true
            tools.setEnabled(pairing)
            syncPairs(force: true)
        case "resetPairs":
            tools.clear()
            syncPairs(force: true)
        case "swap":
            if !tools.switchTo(id) { toast("应用状态已变更，请重新选择。") }
        case "repoAdd": repos.add()
        case "repoRemove": repos.remove(id: id)
        case "repoRefresh": repos.refresh(manual: true)
        case "repoOpen": repos.open(id: id, editor: obj["editor"] as? String ?? "finder")
        case "shelfAdd": surface.shelf.add()
        case "shelfSend": surface.shelf.send()
        case "shelfRemove": surface.shelf.remove(id: id)
        case "shelfClear": surface.shelf.clear()
        case "shelfCopy":
            // A missing/invalid single-file ID must never silently copy everything.
            guard !id.isEmpty || obj["all"] as? Bool == true else { return }
            surface.shelf.copy(id: id.isEmpty ? nil : id, paths: obj["paths"] as? Bool == true)
        case "shelfReveal": surface.shelf.reveal(id: id)
        case "shelfDownload":
            guard let i = obj["index"] as? Int, downloads.indices.contains(i),
                  downloads[i].lastPathComponent == obj["name"] as? String else {
                toast("下载列表已变化，请重新选择。"); return
            }
            surface.shelf.add([downloads[i]])
        case "agentSetup": agents.setup(source: source)
        case "agentDisable": agents.disable(source: source)
        case "agentDismiss": agents.dismiss(id: id)
        case "rememberApp": remember(NSWorkspace.shared.frontmostApplication)
        case "forgetApp": bookmark = nil
        case "resumeApp":
            guard let point = bookmark, point.id == id, !point.app.isTerminated else {
                surface.send("bookmarkExpired", ["id": id])
                toast("原来的应用已退出。")
                return
            }
            if point.app.isHidden { point.app.unhide() }
            if !point.app.isActive && !point.app.activate(options: []) { toast("未能返回原来的应用。") }
        default: break
        }
    }
}
