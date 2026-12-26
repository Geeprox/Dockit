import AppKit
import DockitCore

/// Local-only channel, deliberately separate from preferences, widgets and AI inputs.
@MainActor
final class RepositoryMonitor {
    var publish: (([String: Any]) -> Void)?
    var report: ((String) -> Void)?

    var icon: ((URL) -> String?)?
    private static let key = "localRepositoryRoots.v1"
    private static let limit = 4
    private static let editors: [(id: String, name: String, bundles: [String])] = [
        ("idea", "IntelliJ IDEA", ["com.jetbrains.intellij", "com.jetbrains.intellij.ce"]),
        ("vscode", "VS Code", ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders"]),
        ("cursor", "Cursor", ["com.todesktop.230313mzl4w4u92"]),
        ("qoder", "Qoder", ["com.qoder.app"]),
        ("pycharm", "PyCharm", ["com.jetbrains.pycharm", "com.jetbrains.pycharm.ce"]),
        ("webstorm", "WebStorm", ["com.jetbrains.WebStorm"]),
        ("zed", "Zed", ["dev.zed.Zed"]),
        ("xcode", "Xcode", ["com.apple.dt.Xcode"])
    ]
    static func editorID(for bundle: String) -> String? {
        editors.first { $0.bundles.contains(bundle) }?.id
    }

    private let defaults: UserDefaults
    private var roots: [RepositoryRoot] = []
    private var results: [UUID: Result<RepositoryStatus, RepositoryIssue>] = [:]
    private var available: [UUID: Bool] = [:]
    private var editors: [[String: String]] = []
    private var worker: Task<Void, Never>?
    private var generation = UUID()
    private var lastScan = -Double.infinity
    private var choosing = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([RepositoryRoot].self, from: data) {
            roots = Array(saved.prefix(Self.limit))
        }
    }

    func add() {
        guard !choosing else { return }
        guard roots.count < Self.limit else { report?("最多可添加 4 个仓库。"); return }
        choosing = true
        let chooser = NSOpenPanel()
        chooser.canChooseDirectories = true
        chooser.canChooseFiles = false
        chooser.canCreateDirectories = false
        chooser.allowsMultipleSelection = false
        chooser.resolvesAliases = false
        chooser.prompt = "添加仓库"
        chooser.message = "选择包含 .git 目录的本机项目根目录。只在本机查看状态。"
        NSApp.activate(ignoringOtherApps: true)
        guard chooser.runModal() == .OK, let url = chooser.url else { choosing = false; return }
        let token = generation
        Task {
            defer { choosing = false }
            let selected = await Task.detached(priority: .userInitiated) {
                try? RepositoryRoot(selecting: url)
            }.value
            guard generation == token else { return }
            guard let selected else {
                report?("请选择包含 .git 目录的本机仓库根目录，暂不支持外部工作树。")
                return
            }
            guard !roots.contains(where: { $0.sameDirectory(as: selected) }) else {
                report?("这个仓库已经添加。")
                return
            }
            roots.append(selected)
            save()
        }
    }

    func remove(id: String) {
        guard let index = roots.firstIndex(where: { $0.id.uuidString == id }) else { return }
        let key = roots.remove(at: index).id
        results.removeValue(forKey: key)
        available.removeValue(forKey: key)
        save()
    }

    private func save() {
        if roots.isEmpty { defaults.removeObject(forKey: Self.key) }
        else if let data = try? JSONEncoder().encode(roots) { defaults.set(data, forKey: Self.key) }
        stop()
        lastScan = -Double.infinity
        refresh(manual: true)
    }

    func stop() {
        generation = UUID()
        worker?.cancel()
        worker = nil
    }

    func refresh(manual: Bool = false) {
        if manual {
            editors = Self.editors.compactMap { app in
                guard let url = application(for: app.id) else { return nil }
                var row = ["id": app.id, "name": app.name]
                if !roots.isEmpty { row["art"] = icon?(url) }
                return row
            }
            send()
        }
        let now = ProcessInfo.processInfo.systemUptime
        guard worker == nil, !roots.isEmpty, now - lastScan >= (manual ? 2 : 30) else { return }
        lastScan = now
        let token = generation
        worker = Task.detached(priority: .utility) { [weak self, roots] in
            // Sequential scans bound disk activity to one repository at a time.
            for root in roots {
                guard !Task.isCancelled else { return }
                let result: Result<RepositoryStatus, RepositoryIssue>
                let canOpen: Bool
                do {
                    result = .success(try root.read())
                    canOpen = true
                } catch {
                    result = .failure(error as? RepositoryIssue ?? .unavailable)
                    guard !Task.isCancelled else { return }
                    // A Git timeout, an unsupported index or missing command
                    // line tools need not make an authorized folder unusable.
                    canOpen = (try? root.validatedDirectory()) != nil
                }
                guard !Task.isCancelled else { return }
                await self?.receive(result, canOpen: canOpen, for: root, token: token)
            }
            await self?.finished(token)
        }
    }

    private func receive(_ result: Result<RepositoryStatus, RepositoryIssue>, canOpen: Bool,
                         for root: RepositoryRoot, token: UUID) {
        guard token == generation, roots.contains(root) else { return }
        if results[root.id] != result || available[root.id] != canOpen {
            results[root.id] = result
            available[root.id] = canOpen
            send()
        }
    }

    private func finished(_ token: UUID) {
        if token == generation { worker = nil }
    }

    private func send() {
        let items = roots.map { root -> [String: Any] in
            var item: [String: Any] = ["id": root.id.uuidString, "name": root.name,
                                       "canOpen": available[root.id] ?? false]
            switch results[root.id] {
            case .success(let sample):
                item["state"] = "ready"
                item.merge(sample.payload) { current, _ in current }
            case .failure(let issue): item["state"] = issue.rawValue
            case nil: item["state"] = "loading"
            }
            return item
        }
        publish?(["items": items, "editors": editors])
    }

    private func application(for id: String) -> URL? {
        guard let app = Self.editors.first(where: { $0.id == id }) else { return nil }
        if app.bundles.count > 1 {
            let active = NSWorkspace.shared.runningApplications.filter {
                app.bundles.contains($0.bundleIdentifier ?? "") && $0.activationPolicy == .regular
            }
            if let chosen = (active.first(where: { $0.isActive }) ?? active.first)?.bundleURL { return chosen }
        }
        for bundle in app.bundles {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) { return url }
        }
        return nil
    }

    private var pendingOpen = UUID()
    func cancelOpening() { pendingOpen = UUID() }

    /// Only a current, previously selected repository can supply a directory.
    /// A second click or a foreground change cancels a slow filesystem check.
    func withDirectory(id: String, perform: @escaping @MainActor (URL) async -> Void) {
        cancelOpening()
        let request = pendingOpen
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let started = ProcessInfo.processInfo.systemUptime
        guard let root = roots.first(where: { $0.id.uuidString == id }) else { return }
        let token = generation
        Task {
            let directory = await Task.detached(priority: .userInitiated) {
                try? root.validatedDirectory()
            }.value
            guard token == generation, roots.contains(root), request == pendingOpen,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == front else { return }
            guard ProcessInfo.processInfo.systemUptime - started < 4 else {
                report?("项目检查超时，请重试。")
                return
            }
            guard let directory else { report?("项目已移动或不可用，请重新添加。"); return }
            await perform(directory)
        }
    }

    func open(id: String, editor: String) {
        withDirectory(id: id) { [weak self] directory in
            guard let self else { return }
            if editor == "finder" {
                NSWorkspace.shared.activateFileViewerSelecting([directory])
                return
            }
            guard let app = application(for: editor) else { report?("未找到所选编辑器。"); return }
            do {
                _ = try await NSWorkspace.shared.open([directory], withApplicationAt: app,
                                                      configuration: NSWorkspace.OpenConfiguration())
            } catch { report?("无法用所选编辑器打开项目。") }
        }
    }
}
