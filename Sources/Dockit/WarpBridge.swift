import AppKit
import DockitCore
import Security

private enum WarpApplication {
    static let bundleID = "dev.warp.Warp-Stable"

    /// Scope the handoff to Warp Stable, even if a different app has registered the warp: scheme.
    /// Verify the executable outside the main actor without enabling network trust evaluation.
    static func verified(_ app: URL) -> Bool {
        guard WarpLocation.canCheckApplication(at: app),
              let bundle = Bundle(url: app), bundle.bundleIdentifier == bundleID,
              let types = bundle.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]],
              types.contains(where: { ($0["CFBundleURLSchemes"] as? [String])?.contains("warp") == true }) else {
            return false
        }
        var code: SecStaticCode?, requirement: SecRequirement?
        let rule = #"anchor apple generic and identifier "dev.warp.Warp-Stable" and certificate leaf[subject.OU] = "2BBY89MBSN""#
        let empty = SecCSFlags(rawValue: 0)
        guard SecStaticCodeCreateWithPath(app as CFURL, empty, &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(rule as CFString, empty, &requirement) == errSecSuccess,
              let requirement else { return false }
        // SecStaticCodeCheckValidity accepts this flag and still checks the executable.
        // kSecCSFastExecutableValidation is only valid for per-resource validation.
        let flags = SecCSFlags(rawValue: kSecCSDoNotValidateResources)
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }
}

@MainActor
final class WarpBridge {
    var publish: ([String: Any]) -> Void = { _ in }
    var report: (String) -> Void = { _ in }

    private static let key = "localWarpLocation.v1"
    private static var application: URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: WarpApplication.bundleID)
    }
    static var installed: Bool { application != nil }

    private let defaults: UserDefaults
    private var saved: WarpLocation?
    private var picker: NSOpenPanel?
    private var revision = UUID()
    private var refreshing = UUID()
    private var opening = UUID()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key) {
            saved = try? JSONDecoder().decode(WarpLocation.self, from: data)
        }
    }

    func ready() {
        guard let saved else { send(available: false); return }
        refreshing = UUID()
        let token = refreshing
        Task {
            let available = await Task.detached(priority: .utility) { saved.available }.value
            if token == refreshing { send(available: available) }
        }
    }

    private func send(available: Bool) {
        refreshing = UUID()
        let position: Any = saved.map { $0.payload(available: available) as Any } ?? NSNull()
        publish(["installed": Self.installed, "position": position])
    }

    /// The web view can request a picker or use the ID of the stored grant. It cannot submit a path.
    func handle(_ action: String, _ obj: [String: Any]) {
        switch action {
        case "warpChoose": choose()
        case "warpRefresh": ready()
        case "warpForget", "warpFinder", "warpOpen", "warpWindow":
            guard let position = saved, obj["id"] as? String == position.id.uuidString else { return }
            if action == "warpForget" {
                cancelOpening()
                revision = UUID()
                saved = nil
                defaults.removeObject(forKey: Self.key)
                send(available: false)
                return
            }
            let destination: WarpLocation.Destination = action == "warpFinder" ? .finder :
                (action == "warpWindow" ? .window : .tab)
            launch(.pinned(position), destination)
        default: break
        }
    }

    private func choose() {
        guard picker == nil else { return }
        cancelOpening()
        let panel = NSOpenPanel()
        picker = panel
        panel.title = "固定常用文件夹"
        panel.prompt = "固定文件夹"
        panel.message = "任选一个本机文件夹，之后可用访达或 Warp 打开。"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = false
        panel.allowsMultipleSelection = false
        panel.resolvesAliases = false
        panel.treatsFilePackagesAsDirectories = false
        let token = revision
        // Dockit's panel is nonactivating. Only an explicit picker request needs keyboard focus.
        NSApp.activate()
        panel.begin { [weak self] result in
            guard let self, let panel = self.picker else { return }
            self.picker = nil
            guard result == .OK, let url = panel.url, self.revision == token else { return }
            self.save(url)
        }
    }

    private func save(_ url: URL) {
        revision = UUID()
        let token = revision
        Task {
            let selected = await Task.detached(priority: .userInitiated) { WarpLocation(selecting: url) }.value
            guard revision == token else { return }
            guard let selected, let data = try? JSONEncoder().encode(selected) else {
                report("请选择可访问的本机文件夹。网络卷、云盘和符号链接不受支持。")
                return
            }
            cancelOpening()
            saved = selected
            defaults.set(data, forKey: Self.key)
            send(available: true)
        }
    }

    /// Native callers supply an already-authorized repository or a selected file's parent.
    /// Such one-time destinations are never promoted to the persistent shortcut.
    func open(_ directory: URL) { launch(.once(directory), .tab) }
    func cancelOpening() { opening = UUID() }

    private enum Source: Sendable {
        case pinned(WarpLocation)
        case once(URL)
    }

    private func launch(_ source: Source, _ destination: WarpLocation.Destination) {
        cancelOpening()
        let token = opening
        let finder = destination == .finder
        let finderURL = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app", isDirectory: true)
        guard let app = finder ? finderURL : Self.application else {
            ready()
            report("未找到 Warp 稳定版。可用访达打开文件夹。")
            return
        }
        let foreground = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let started = ProcessInfo.processInfo.systemUptime
        Task {
            let (trusted, target) = await Task.detached(priority: .userInitiated) { () -> (Bool, URL?) in
                let location: WarpLocation?
                switch source {
                case .pinned(let pin): location = pin
                case .once(let url): location = WarpLocation(selecting: url)
                }
                guard let location else { return (true, nil) }
                guard finder || WarpApplication.verified(app) else { return (false, nil) }
                // Recheck the directory after signature verification, even for one-time drops.
                return (true, location.target(destination))
            }.value
            guard token == opening, NSWorkspace.shared.frontmostApplication?.processIdentifier == foreground else {
                return
            }
            guard trusted, finder || Self.application == app else {
                report("无法验证 Warp 稳定版或它的目录链接支持，请检查安装。")
                return
            }
            guard let target else {
                if case .pinned = source { send(available: false) }
                report("文件夹已移动、被替换或不可访问，请重新选择。")
                return
            }
            guard ProcessInfo.processInfo.systemUptime - started < 4 else {
                report("检查目录或应用超时，请重试。")
                return
            }
            do {
                _ = try await NSWorkspace.shared.open([target], withApplicationAt: app, configuration: .init())
            } catch {
                if token == opening { report(finder ? "无法在访达中打开文件夹。" : "无法在 Warp 中打开文件夹。") }
            }
        }
    }
}
