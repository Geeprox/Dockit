import AppKit
import DockitCore

/// Local, opt-in receipts. Nothing here is added to widget or model inputs.
@MainActor
final class AgentMonitor {
    var publish: ([String: Any]) -> Void = { _ in }
    var report: (String) -> Void = { _ in }

    private typealias Source = AgentEventStore.Source
    private let store = AgentEventStore()
    private let queue = DispatchQueue(label: "app.dockit.agent-events", qos: .utility)
    private var last: AgentEventStore.Snapshot?
    private var refreshing = false

    private enum Action: Sendable {
        case refresh, setup(Source, URL), disable(Source), dismiss(AgentEventStore.Item)
    }

    func refresh(manual: Bool = false) {
        guard !refreshing || manual else { return }
        refreshing = true
        submit(.refresh, manual: manual)
    }

    func setup(source: String) {
        guard let value = Source(rawValue: source) else { return }
        let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/DockitHook")
        submit(.setup(value, helper))
    }

    func disable(source: String) {
        guard let value = Source(rawValue: source) else { return }
        submit(.disable(value))
    }

    func dismiss(id: String) {
        guard let item = last?.items.first(where: { $0.id == id }) else { return }
        submit(.dismiss(item))
    }

    private func submit(_ action: Action, manual: Bool = true) {
        queue.async { [weak self, store] in
            do {
                switch action {
                case .setup(let source, let helper): try store.enable(source, helper: helper)
                case .disable(let source): try store.disable(source)
                case .dismiss(let item): try store.dismiss(item)
                case .refresh: break
                }
                let snapshot = try store.snapshot()
                DispatchQueue.main.async { [weak self] in
                    self?.apply(snapshot, action: action, manual: manual)
                }
            } catch {
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    if case .refresh = action { self.refreshing = false }
                    if manual { self.report("无法更新许可提示。请检查 Dockit 安装和本机目录权限。") }
                }
            }
        }
    }

    private func apply(_ snapshot: AgentEventStore.Snapshot, action: Action, manual: Bool) {
        if manual || last != snapshot {
            last = snapshot
            publish(snapshot.payload)
        }
        switch action {
        case .refresh:
            refreshing = false
            if manual, let source = snapshot.unavailable.first {
                let name = source == .qoder ? "Qoder" : "Claude Code"
                report("\(name) 本机提示记录不可用。请检查目录权限并重新启用。")
            }
        case .setup(let source, _):
            let pasteboard = NSPasteboard.general
            guard let text = try? source.configuration() else { report("无法生成配置。"); return }
            pasteboard.clearContents()
            guard pasteboard.setString(text, forType: .string) else {
                report("已开启，配置未复制。请重试。")
                return
            }
            let file = ".\(source.rawValue)/settings.local.json"
            report("已复制配置。请合并到项目的 \(file)，" + (source == .qoder ? "重启 IDE。" : "用 /hooks 检查。"))
        case .disable:
            report("已关闭并清空该来源的提示。可从配置移除 DockitHook。")
        case .dismiss: break
        }
    }
}
