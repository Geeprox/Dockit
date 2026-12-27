import AppKit
import CryptoKit
import DockitCore

/// The web view receives leaf names and short-lived capabilities, never file paths.
/// Only an observed IDEA process can nominate a project.
@MainActor
final class ProjectMonitor {
    private let directory = DockitPaths.support.appendingPathComponent("Context")
    private var historyURL: URL { directory.appendingPathComponent("projects-v1.json") }
    private var tracker = ProjectTracker()
    private var frame: IDEFrame?
    private var loaded = false
    private var samples: [Double] = []
    private var review: Task<Void, Never>?
    private var revision: UUID?
    private var asked: [String] = []
    private var calls: [Double] = []
    private var approved: String?
    private var reviewStatus = ""
    private var recent: [String] = []
    private var recentUntil = Date.distantPast
    private var offered: [String: Destination] = [:]
    private var back: (from: ProjectVisit, to: String, until: Double)?
    private var now: Double { Date().timeIntervalSince1970 }
    private enum Destination: Equatable {
        case favorite(String), related(ProjectVisit, String), line(ProjectVisit)
    }
    var currentProject: String? {
        guard let v = tracker.trail.last, now - v.at <= 90, frame?.open.contains(v.view.root) == true else { return nil }
        return v.view.root
    }
    private func read(_ url: URL, max: Int) -> Data? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              attrs[.type] as? FileAttributeType == .typeRegular,
              (attrs[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(),
              let size = attrs[.size] as? NSNumber, size.intValue <= max,
              let mode = attrs[.posixPermissions] as? NSNumber, mode.intValue & 0o077 == 0 else { return nil }
        return try? Data(contentsOf: url)
    }
    private func save() {
        guard (try? DockitPaths.folder("Context")) != nil,
              let data = try? JSONEncoder().encode(tracker.history) else { return }
        do {
            try data.write(to: historyURL, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: historyURL.path)
        } catch { reviewStatus = "本机记录无法写入" }
    }
    func clear() {
        tracker = ProjectTracker(); recent = []; recentUntil = .distantPast
        try? FileManager.default.removeItem(at: historyURL)
        suspend()
    }
    func cancelReview() {
        review?.cancel(); review = nil; revision = nil
        asked = []; approved = nil; reviewStatus = ""
    }
    func suspend() {
        cancelReview()
        frame = nil; back = nil; offered = [:]; samples = []; tracker.forgetSession()
    }
    func memory(_ gib: Double?) {
        guard frame?.open.isEmpty == false, let gib, gib.isFinite, gib > 0 else { samples = []; return }
        samples = Array((samples + [gib * 1.073741824]).suffix(20))
    }
    func sample(app: NSRunningApplication?, enabled: Bool, allowAI: Bool, quiet: Bool) {
        guard enabled else {
            if loaded { suspend(); tracker = ProjectTracker(); recent = []; recentUntil = .distantPast; loaded = false }
            return
        }
        if !loaded {
            loaded = true
            if let d = read(historyURL, max: 3_000_000), let history = try? JSONDecoder().decode(ProjectHistory.self, from: d) {
                tracker = ProjectTracker(history: history)
            }
        }
        let time = now
        tracker.prune(time)
        if let b = back, time >= b.until || (b.until - time < 90 && frame?.open.contains(b.to) != true) { back = nil }
        guard let app, !app.isTerminated else {
            if frame != nil { suspend() }
            return
        }
        let pid = Int(app.processIdentifier)
        let url = directory.appendingPathComponent("idea-\(pid).json")
        guard let data = read(url, max: 262144), let current = IDEFrame.decode(data, pid: pid, now: time) else {
            if frame != nil { suspend() }
            return
        }
        if frame?.pid != pid { suspend() }
        if current.open.isEmpty { back = nil; samples = [] }
        frame = current
        if tracker.observe(current, now: time, fingerprint: {
            Data(SHA256.hash(data: Data($0.utf8))).base64EncodedString()
        }) { recentUntil = .distantPast; save() }
        if let b = back, let view = current.view, view.root != b.to, view.root != b.from.view.root { back = nil }
        guard allowAI, quiet, app.isActive, let visit = tracker.trail.last, let view = current.view,
              view.root == visit.view.root, time - current.activityAt / 1000 >= 2, back == nil else {
            if !allowAI || current.view == nil { cancelReview() }
            return
        }
        let matches = tracker.history.rank(tracker.trail, now: time)
        let identity = [visit.view.root, visit.fingerprint, String(visit.zone), String(visit.view.clickedAt)] + matches.map(\.root)
        guard identity != asked else { return }
        cancelReview()
        calls.removeAll { time - $0 >= 3600 }
        guard !matches.isEmpty, calls.count < 30, time - (calls.last ?? 0) >= 12,
              let key = KeyVault.read(),
              let request = try? ProjectAdvice.request(key: key, trail: tracker.trail.filter { $0.view.root == view.root },
                                                       options: matches, now: time) else { return }
        let token = UUID()
        revision = token; asked = identity; calls.append(time)
        reviewStatus = "正在判断关联"
        review = Task { [weak self] in
            do {
                let data = try await Intelligence.send(request)
                guard let self, self.revision == token, !Task.isCancelled else { return }
                self.approved = ProjectAdvice.select(data, from: matches)?.root
                self.reviewStatus = self.approved == nil ? "暂不建议" : "已判断关联"
            } catch {
                guard let self, self.revision == token else { return }
                self.reviewStatus = "Decisions 不可用"
            }
        }
    }
    private func exists(_ root: String) -> Bool {
        var isDirectory: ObjCBool = false
        return IDEFrame.validRoot(root) && FileManager.default.fileExists(atPath: root, isDirectory: &isDirectory) && isDirectory.boolValue
    }
    private func safeFile(_ v: ProjectVisit) -> URL? {
        let dir = URL(fileURLWithPath: v.view.root).resolvingSymlinksInPath()
        let target = dir.appendingPathComponent(v.view.file).resolvingSymlinksInPath()
        guard target.path.hasPrefix(dir.path + "/"), (try? target.resourceValues(forKeys:[.isRegularFileKey]))?.isRegularFile == true else { return nil }
        return target
    }
    func payload(running: Bool, enabled: Bool, allowAI: Bool, quiet: Bool) -> [String:Any] {
        let old = offered
        offered = [:]
        guard enabled, loaded else { return ["status":"未启用"] }
        var data: [String:Any] = ["status": frame == nil ? (running ? "等待 Tools 开启采集" : "IDEA 未启动") :
            (reviewStatus.isEmpty ? "已连接 · \(frame?.open.count ?? 0) 个工程" : reviewStatus)]
        func offer(_ dest: Destination, _ root: String, _ kind: String, _ line: Int = 0) -> [String:Any] {
            let id = old.first { pair in
                if case let .related(a, x) = pair.value, case let .related(b, y) = dest {
                    return x == y && a.view == b.view && a.line == b.line
                }
                return pair.value == dest
            }?.key ?? UUID().uuidString
            offered[id] = dest
            return ["id":id, "name":(root as NSString).lastPathComponent, "kind":kind, "line":line]
        }
        guard let frame, !frame.open.isEmpty else {
            if !running || frame != nil {
                if recentUntil <= Date() {
                    recent = Array(tracker.history.favorites(now).lazy.filter { self.exists($0) }.prefix(2))
                    recentUntil = Date().addingTimeInterval(30)
                }
                data["items"] = recent.map {
                    offer(.favorite($0), $0, "favorite")
                }
            }
            return data
        }
        let root = currentProject ?? frame.open[0]
        data["name"] = (root as NSString).lastPathComponent
        data["series"] = samples
        if let b = back, b.until > now, (frame.view?.root == b.to || (frame.open.contains(b.to) && frame.view == nil)),
           safeFile(b.from) != nil {
            data["items"] = [offer(.line(b.from), b.from.view.root, "return", b.from.line)]
        } else if quiet, back == nil, frame.view != nil, let visit = tracker.trail.last, visit.view.root == root {
            let matches = tracker.history.rank(tracker.trail, now: now)
            let key = [root, visit.fingerprint, String(visit.zone), String(visit.view.clickedAt)] + matches.map(\.root)
            let target = allowAI ? matches.first(where: { asked == key && $0.root == approved }) : matches.first
            if let target, exists(target.root), allowAI || matches.count == 1 || target.strength - matches[1].strength > 0.45 {
                data["items"] = [offer(.related(visit, target.root), target.root, "related")]
            }
        }
        return data
    }

    func open(_ token: String, app: URL?, alert: @escaping (String) -> Void) {
        guard let dest = offered[token], let app, let bundle = Bundle(url:app),
              ["com.jetbrains.intellij", "com.jetbrains.intellij.ce"].contains(bundle.bundleIdentifier ?? "") else {
            alert("工程状态已更新"); return
        }
        let root: String
        switch dest {
        case let .favorite(path): root = path
        case let .related(visit, path):
            guard let current = tracker.trail.last, current.view == visit.view, now - current.at < 45 else { alert("代码位置已变化"); return }
            root = path
        case let .line(visit):
            guard let b = back, b.until > now, b.from == visit, let file = safeFile(visit),
                  let executable = bundle.executableURL else { alert("返回位置已过期"); return }
            let process = Process()
            process.executableURL = executable
            process.arguments = ["--line", String(visit.line), file.path]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            do { try process.run(); back = nil; offered = [:] }
            catch { alert("无法按行返回 IDEA") }
            return
        }
        guard tracker.history.known.contains(root), exists(root) else { alert("工程已移动或不可用"); return }
        if case let .related(visit, path) = dest { back = (visit, path, now + 120) }
        offered = [:]
        NSWorkspace.shared.open([URL(fileURLWithPath:root)], withApplicationAt:app, configuration:.init()) { [weak self] _, error in
            if error != nil { Task { @MainActor in self?.back = nil; alert("IDEA 未能打开工程") } }
        }
    }
}
