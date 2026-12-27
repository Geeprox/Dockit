import AppKit
import ApplicationServices
import DockitCore

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// Settings and credentials stay in AppKit. The only chat action exposed to
/// WebKit is redeeming the current, revalidated one-use row identifier.
@MainActor
final class ContextService {
    let projects = ProjectMonitor()
    private struct Credential: Codable {
        let team: QoderTeam
        let key: String
    }
    private var configured: Bool { UserDefaults.standard.bool(forKey: "qoder.team.configured") }
    private var teamBalance: QoderBalance?
    private var screenBalance: QoderBalance?
    private var nextPoll = Date.distantPast
    private var teamStatus = ""
    private var network: Task<Void,Never>?
    private var networkID = UUID()
    private var scanning = false
    private var scanID = UUID()
    private var qoderID = "", dingID = ""
    private var qoderPID: pid_t = 0, dingPID: pid_t = 0
    private var current: VisibleChat?
    private var chatID = UUID()
    private var chatTime = Date.distantPast
    private var preferences = ChatPreference()
    private var chatStatus = ""
    private var previous = Data()

    func suspend() {
        scanID = UUID()
        networkID = UUID(); network?.cancel(); network = nil
        projects.suspend()
        current = nil; preferences = ChatPreference(); screenBalance = nil; teamBalance = nil
        chatTime = .distantPast; chatID = UUID(); nextPoll = .distantPast
    }
    func resetView() { previous = Data() }

    func settings(remove: Bool) -> String {
        if remove {
            guard KeyVault.remove(service:"qoder") else { return "无法移除 Qoder 凭证" }
        } else {
            let alert = NSAlert()
            alert.messageText = "连接 Qoder 团队用量"
            alert.informativeText = "填写组织 ID、成员 ID 和有权读取该成员额度的组织 OpenAPI 密钥。仅存入本机钥匙串，每两分钟向 api.qoder.com 查询一次。"
            let org = NSTextField(), member = NSTextField(), key = NSSecureTextField()
            let box = NSView(frame:NSRect(x:0,y:0,width:352,height:106))
            for (i, field) in [org,member,key].enumerated() {
                field.frame = NSRect(x:0,y:CGFloat(76-36*i),width:352,height:26)
                field.placeholderString = ["组织 ID","成员 ID","组织 OpenAPI 密钥"][i]
                box.addSubview(field)
            }
            org.nextKeyView = member; member.nextKeyView = key
            alert.accessoryView = box; alert.window.initialFirstResponder = org
            alert.addButton(withTitle:"连接"); alert.addButton(withTitle:"取消")
            NSApp.activate(ignoringOtherApps:true)
            defer { key.stringValue = "" }
            guard alert.runModal() == .alertFirstButtonReturn else { return "" }
            let value = key.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
            guard let team = QoderTeam(organization: org.stringValue.trimmingCharacters(in:.whitespacesAndNewlines),
                                       member: member.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)),
                  team.request(key:value) != nil,
                  let json = try? JSONEncoder().encode(Credential(team:team,key:value)),
                  KeyVault.save(String(decoding: json, as: UTF8.self),service:"qoder")
            else { return "请检查组织、成员 ID 和密钥，确认钥匙串允许写入" }
        }
        UserDefaults.standard.set(!remove, forKey:"qoder.team.configured")
        networkID = UUID(); network?.cancel(); network = nil; nextPoll = .distantPast
        screenBalance = nil; teamBalance = nil; teamStatus = ""
        return remove ? "已移除 Qoder 团队连接" : "已保存，正在核对额度"
    }
    private func queryTeam() {
        guard configured, network == nil, Date() >= nextPoll else { return }
        nextPoll = Date().addingTimeInterval(120)
        guard let s = KeyVault.read(service:"qoder"), let c = try? JSONDecoder().decode(Credential.self,from:Data(s.utf8)),
              let req = c.team.request(key:c.key) else { teamStatus = "无法读取钥匙串"; teamBalance = nil; return }
        let token = UUID()
        networkID = token; teamStatus = "正在读取"
        network = Task { [weak self] in
            let session = URLSession(configuration:.ephemeral,delegate:NoRedirect(),delegateQueue:nil)
            defer { session.finishTasksAndInvalidate() }
            let value = try? await session.data(for:req)
            guard let self, self.networkID == token, !Task.isCancelled else { return }
            self.network = nil
            let code = (value?.1 as? HTTPURLResponse)?.statusCode
            if code == 200, let data = value?.0, let balance = c.team.read(data) {
                self.teamBalance = balance; self.teamStatus = "团队总额度"
            } else {
                self.teamBalance = nil
                if code == 401 || code == 403 { self.teamStatus = "无读取权限"; self.nextPoll = Date().addingTimeInterval(900) }
                else if code == 429 { self.teamStatus = "暂时限流"; self.nextPoll = Date().addingTimeInterval(600) }
                else { self.teamStatus = code == 200 ? "成员受限或额度不可用" : "查询失败，请检查连接" }
            }
        }
    }
    func refresh() { nextPoll = .distantPast }

    func scan(apps: Applications, qoder: Bool, ding: Bool) {
        queryTeam()
        let keys = Array(apps.live.keys).sorted() + Array(apps.urls.keys).sorted()
        qoderID = keys.first(where: apps.isQoder) ?? ""
        dingID = keys.first(where: apps.isDing) ?? ""
        let ax = AXIsProcessTrusted()
        let q = !configured && qoder && ax ? apps.live[qoderID]?.processIdentifier ?? 0 : 0
        let d = ding && ax ? apps.live[dingID]?.processIdentifier ?? 0 : 0
        if d != dingPID || q != qoderPID {
            scanID = UUID()
            if d != dingPID { current = nil; preferences = ChatPreference(); chatStatus = "" }
            if q != qoderPID { screenBalance = nil }
            dingPID = d; qoderPID = q
        }
        guard !scanning, q > 0 || d > 0 else { return }
        let token = scanID
        scanning = true
        Task {
            let result = await Task.detached(priority:.utility) {
                (q > 0 ? VisibleControls.balance(q) : nil, d > 0 ? VisibleControls.conversations(d) : [])
            }.value
            defer { scanning = false }
            guard token == scanID, AXIsProcessTrusted() else { return }
            if let value = result.0 { screenBalance = value }
            guard d > 0, apps.live[dingID]?.processIdentifier == d else { return }
            let foreground = apps.live[dingID]?.isActive == true
            let choice = preferences.observe(result.1, project:projects.currentProject, foreground:foreground,
                                              now:Date().timeIntervalSince1970)
            chatStatus = result.1.isEmpty ? "未发现会话控件" : "可见 \(result.1.count) 个会话"
            if current?.name != choice?.name { chatID = UUID() }
            current = choice; chatTime = Date()
        }
    }

    func chat(_ id: String, apps: Applications, alert: @escaping (String)->Void) {
        guard AXIsProcessTrusted(), id == chatID.uuidString, let chat = current, Date().timeIntervalSince(chatTime) < 10,
              let app = apps.live[dingID], app.processIdentifier == dingPID, !app.isTerminated else {
            alert("会话列表已变化"); return
        }
        let pid = dingPID
        chatID = UUID(); current = nil
        Task {
            let ok = await Task.detached(priority:.userInitiated) { VisibleControls.select(chat.name, pid:pid) }.value
            if !ok { alert("当前钉钉版本未开放该会话的直接切换") }
            if !app.isTerminated, dingPID == pid { app.unhide(); app.activate(options:[]) }
        }
    }

    func publish(surface: Surface, running: Bool, enabled: Bool, ai: Bool, quiet: Bool, qoder: Bool, ding: Bool) {
        let now = Date(), trusted = AXIsProcessTrusted()
        var q: [String:Any] = ["id":qoderID, "team":configured, "status":configured ? teamStatus :
            (!qoder ? "未启用" : !trusted ? "需辅助功能" : qoderPID == 0 ? "等待 Qoder 启动" : "等待用量界面")]
        if let balance = configured ? teamBalance : (trusted && qoder ? screenBalance : nil), balance.expires > now {
            q["remaining"] = balance.percent
            q["status"] = (configured ? "团队 · " : "套餐 · ") + "剩余 \(Int(balance.percent.rounded()))%"
        }
        var d: [String:Any] = ["id":dingID, "status":!ding ? "未启用" : !trusted ? "需辅助功能" :
            dingPID == 0 ? "等待钉钉启动" : chatStatus]
        if let c = current, ding, trusted, quiet, now.timeIntervalSince(chatTime) < 10 {
            d["item"] = ["id":chatID.uuidString, "name":c.name, "kind":c.mentioned ? "mention" : c.unread ? "unread" : "recent"]
        }
        let payload: [String:Any] = [
            "trusted":trusted, "qoder":q, "ding":d,
            "idea":projects.payload(running:running, enabled:enabled, allowAI:ai, quiet:quiet)
        ]
        if let data = try? JSONSerialization.data(withJSONObject:payload,options:.sortedKeys), data != previous {
            previous = data; surface.send("contextUpdate",payload)
        }
    }
}
