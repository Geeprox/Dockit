import AppKit
import DockitCore
import UniformTypeIdentifiers

extension Applications {
    // Use the Dock's existing keys everywhere, including third-party applications.
    static func key(for bundle: String) -> String {
        known[bundle] ?? "run." + Data(bundle.utf8).base64EncodedString()
            .replacingOccurrences(of: "/", with: "_")
    }
}

@MainActor
final class LocalTools {
    private let workspace = NSWorkspace.shared
    private var history = AppPairs()
    private var directory: [String: String] = [:]
    private var chosen: [String: URL] = [:]
    private var choosing = false
    private static let pinsKey = "localTools.pinnedBundles"
    private var saved: [String: String] {
        UserDefaults.standard.dictionary(forKey: Self.pinsKey) as? [String: String] ?? [:]
    }

    // Look up these bundle identifiers only when the user opens the directory.
    // A match is never assumed to exist. Any other pinned or running GUI app
    // can also be selected, including privately distributed tools.
    private static let categories = [
        "com.openai.codex": "开发", "com.qoder.app": "开发", "com.apple.dt.Xcode": "开发",
        "com.jetbrains.intellij": "开发", "com.jetbrains.intellij.ce": "开发",
        "com.jetbrains.WebStorm": "开发", "com.jetbrains.pycharm": "开发",
        "com.microsoft.VSCode": "开发", "com.todesktop.230313mzl4w4u92": "开发",
        "dev.zed.Zed": "开发", "com.github.GitHubClient": "开发",
        "com.docker.docker": "开发", "com.postmanlabs.mac": "开发",
        "com.openai.chat": "助手", "com.anthropic.claudefordesktop": "助手",
        "com.apple.Terminal": "终端", "com.googlecode.iterm2": "终端",
        "com.mitchellh.ghostty": "终端", "dev.warp.Warp-Stable": "终端",
        "com.google.Chrome": "浏览器", "com.apple.Safari": "浏览器",
        "com.microsoft.edgemac": "浏览器", "org.mozilla.firefox": "浏览器",
        "company.thebrowser.Browser": "浏览器", "com.brave.Browser": "浏览器",
        "com.figma.Desktop": "设计", "com.bohemiancoding.sketch3": "设计",
        "com.adobe.Photoshop": "设计", "com.adobe.illustrator": "设计",
        "com.apple.Preview": "设计", "com.apple.iWork.Keynote": "设计",
        "com.tencent.xinWeChat": "协作", "com.tencent.WeWorkMac": "协作",
        "com.alibaba.DingTalkMac": "协作", "com.tencent.qq": "协作",
        "com.electron.lark": "协作", "com.larksuite.larkApp": "协作",
        "com.tinyspeck.slackmacgap": "协作", "com.microsoft.teams2": "协作",
        "us.zoom.xos": "协作", "com.apple.MobileSMS": "协作", "com.apple.mail": "协作",
        "com.apple.Notes": "笔记", "notion.id": "笔记", "md.obsidian": "笔记",
        "com.apple.Music": "音乐", "com.spotify.client": "音乐",
        "com.netease.163music": "音乐", "com.tencent.QQMusicMac": "音乐",
        "com.apple.iCal": "日程", "com.apple.reminders": "日程",
        "com.flexibits.fantastical2.mac": "日程", "com.TickTick.task.mac": "日程",
        "com.apple.finder": "文件与 NAS", "com.panic.Transmit": "文件与 NAS",
        "ch.sudo.cyberduck": "文件与 NAS", "qnap.com.qfinder": "文件与 NAS",
        "com.synology.CloudStation": "文件与 NAS", "com.synology.CloudStationUI": "文件与 NAS",
        "com.apple.ActivityMonitor": "系统"
    ]

    private func isExternal(_ bundle: String) -> Bool {
        !bundle.isEmpty && bundle != Bundle.main.bundleIdentifier && bundle != "app.dockit.dock"
    }

    private func bundle(of app: NSRunningApplication) -> String? {
        guard !app.isTerminated, app.activationPolicy == .regular, app.processIdentifier != getpid(),
              let bundle = app.bundleIdentifier, isExternal(bundle) else { return nil }
        return bundle
    }

    private func running() -> [String: NSRunningApplication] {
        var result: [String: NSRunningApplication] = [:]
        for app in workspace.runningApplications {
            guard let bundle = bundle(of: app) else { continue }
            let key = Applications.key(for: bundle)
            if result[key] == nil || app.isActive { result[key] = app }
        }
        return result
    }

    private func verifiedBundle(at url: URL) -> String? {
        guard url.isFileURL, url.pathExtension.lowercased() == "app",
              FileManager.default.fileExists(atPath: url.path),
              let app = Bundle(url: url), app.infoDictionary?["CFBundlePackageType"] as? String == "APPL",
              let bundle = app.bundleIdentifier, isExternal(bundle) else { return nil }
        return bundle
    }

    private func installed(_ bundle: String) -> URL? {
        if let url = chosen[bundle], verifiedBundle(at: url) == bundle { return url }
        guard isExternal(bundle), let url = workspace.urlForApplication(withBundleIdentifier: bundle),
              verifiedBundle(at: url) == bundle else { return nil }
        return url
    }

    private var dockPins: [String] {
        (UserDefaults.standard.stringArray(forKey: "pinned") ?? []) + NativeDock.pinnedApps()
    }

    /// User-selected applications can live outside /Applications or be
    /// unregistered with Launch Services. Keep their URLs in memory only.
    func choose() async -> [String: Any]? {
        guard !choosing else { return nil }
        choosing = true
        defer { choosing = false }
        let panel = NSOpenPanel()
        panel.title = "选择搭档应用"
        panel.prompt = "选择"
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        let accepted = await withCheckedContinuation { continuation in
            panel.begin { continuation.resume(returning: $0 == .OK) }
        }
        guard accepted, let url = panel.url, let bundle = verifiedBundle(at: url) else { return nil }
        let id = Applications.key(for: bundle)
        chosen[bundle] = url
        directory[id] = bundle
        let live = running()[id]
        let name = live?.localizedName ?? (FileManager.default.displayName(atPath: url.path) as NSString).deletingPathExtension
        let pinned = dockPins.contains { verifiedBundle(at: URL(fileURLWithPath: $0)) == bundle }
        return ["id": id, "name": name, "category": "其他", "running": live != nil,
                "pinned": pinned, "art": icon(url) ?? ""]
    }

    func icon(_ url: URL) -> String? {
        // Limit each PNG even when the system supplies a 1024-pixel master.
        var rect = NSRect(x: 0, y: 0, width: 96, height: 96)
        let image = workspace.icon(forFile: url.path)
        guard let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil),
              let context = CGContext(data: nil, width: 96, height: 96, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(cg, in: CGRect(x: 0, y: 0, width: 96, height: 96))
        guard let small = context.makeImage(),
              let png = NSBitmapImageRep(cgImage: small).representation(using: .png, properties: [:]) else { return nil }
        return "data:image/png;base64," + png.base64EncodedString()
    }

    func catalog(apps: Applications) async -> [String: Any] {
        var found: [String: (bundle: String, url: URL)] = [:]
        let candidates = Set(Self.categories.keys).union(saved.values).union(chosen.keys)
        for (index, bundle) in candidates.sorted().enumerated() {
            if index % 6 == 0 { await Task.yield() }
            guard let url = installed(bundle) else { continue }
            let id = Applications.key(for: bundle)
            // Some editions share a card. Match Applications.collect() before
            // user-pinned and running copies take precedence.
            if found[id] == nil { found[id] = (bundle, url) }
        }
        var pinned = Set<String>()
        for path in dockPins {
            let url = URL(fileURLWithPath: path)
            guard let bundle = verifiedBundle(at: url) else { continue }
            let id = Applications.key(for: bundle)
            found[id] = (bundle, url)
            pinned.insert(id)
        }
        let live = running()
        for (id, app) in live {
            guard let bundle = app.bundleIdentifier, let url = app.bundleURL,
                  verifiedBundle(at: url) == bundle else { continue }
            found[id] = (bundle, url)
        }
        var rows: [[String: Any]] = [], art: [String: String] = [:]
        for (id, item) in found {
            if rows.count % 4 == 0 { await Task.yield() }
            let name = live[id]?.localizedName ?? apps.fmName(item.url)
            let category = Self.categories[item.bundle] ?? "其他"
            var row: [String: Any] = ["id": id, "name": name, "category": category,
                                      "running": live[id] != nil, "pinned": pinned.contains(id)]
            row["editor"] = RepositoryMonitor.editorID(for: item.bundle)
            rows.append(row)
            art[id] = icon(item.url)
        }
        directory = found.mapValues(\.bundle)
        for bundle in chosen.keys { directory[Applications.key(for: bundle)] = bundle }
        rows.sort { lhs, rhs in
            let a = lhs["name"] as? String ?? "", b = rhs["name"] as? String ?? ""
            return a.localizedStandardCompare(b) == .orderedAscending
        }
        return ["apps": rows, "art": art]
    }

    // Persist only user-selected app identities so a custom app can be opened
    // after a restart. Never decode a web-supplied key into a bundle ID or path.
    func setPinned(ids: [String]) {
        let live = running(), previous = saved
        var next: [String: String] = [:]
        for id in Set(ids) {
            guard let bundle = live[id]?.bundleIdentifier ?? directory[id] ?? previous[id],
                  Applications.key(for: bundle) == id else { continue }
            next[id] = bundle
        }
        if next.isEmpty { UserDefaults.standard.removeObject(forKey: Self.pinsKey) }
        else { UserDefaults.standard.set(next, forKey: Self.pinsKey) }
    }

    func pinned() -> [String: Any] {
        var names: [String: String] = [:], art: [String: String] = [:]
        for (id, bundle) in saved {
            guard Applications.key(for: bundle) == id, let url = installed(bundle) else { continue }
            names[id] = (FileManager.default.displayName(atPath: url.path) as NSString).deletingPathExtension
            art[id] = icon(url)
        }
        return ["names": names, "art": art]
    }

    @discardableResult
    func activate(_ id: String, onFailure: @escaping @MainActor @Sendable () -> Void = {}) -> Bool {
        if let app = running()[id] { return focus(app) }
        guard let bundle = directory[id] ?? saved[id], Applications.key(for: bundle) == id,
              let url = installed(bundle) else { return false }
        workspace.openApplication(at: url, configuration: .init()) { app, error in
            if app == nil || error != nil { Task { @MainActor in onFailure() } }
        }
        return true
    }

    private func focus(_ app: NSRunningApplication) -> Bool {
        guard bundle(of: app) != nil else { return false }
        if app.isHidden { app.unhide() }
        return app.isActive || app.activate(options: [])
    }

    func setEnabled(_ enabled: Bool) {
        history.setEnabled(enabled)
        if enabled { observe() }
    }

    func clear() { history.clear() }

    // Called by DockitApp's existing didActivateApplication observer. It never
    // launches, activates, or switches anything in response to a notification.
    func observe() {
        guard history.isEnabled, let front = workspace.frontmostApplication,
              let bundle = bundle(of: front) else { return }
        history.observe(Applications.key(for: bundle), at: Date.timeIntervalSinceReferenceDate)
    }

    func pairs() -> [String: Any] {
        let live = history.isEnabled ? running() : [:]
        let state = history.snapshot(running: Set(live.keys), at: Date.timeIntervalSinceReferenceDate)
        var ids = Set([state.current, state.previous].compactMap { $0 })
        let suggestions = state.suggestions.map { pair -> [String: Any] in
            ids.insert(pair.a)
            ids.insert(pair.b)
            return ["a": pair.a, "b": pair.b, "count": pair.count]
        }
        var names: [String: String] = [:]
        for id in ids { names[id] = live[id]?.localizedName }
        return ["enabled": history.isEnabled, "current": state.current ?? "", "previous": state.previous ?? "",
                "suggestions": suggestions, "names": names]
    }

    @discardableResult
    func switchTo(_ id: String) -> Bool {
        guard history.isEnabled else { return false }
        let live = running()
        let state = history.snapshot(running: Set(live.keys), at: Date.timeIntervalSinceReferenceDate)
        guard let app = live[id], id != state.current,
              id == state.previous || state.suggestions.contains(where: { $0.a == id || $0.b == id })
        else { return false }
        return focus(app)
    }
}
