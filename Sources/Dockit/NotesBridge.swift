import AppKit
import DockitCore

/// A user-initiated handoff to the system Notes share extension. The editable
/// draft stays in the card. No note database, browser, or pasteboard is read.
@MainActor
final class NotesBridge: NSObject, NSSharingServiceDelegate {
    var publish: ([String: Any]) -> Void = { _ in }
    var report: (String) -> Void = { _ in }
    weak var anchor: NSView?

    private typealias Request = NoteRequestGate.Request
    private var gate = NoteRequestGate()
    private var service: NSSharingService?
    private var button: [Double]?
    private var timeout: Task<Void, Never>?

    func handle(_ action: String, _ obj: [String: Any]) {
        guard let operation = NoteRequestGate.Action(rawValue: action) else { return }
        guard let nonce = obj["nonce"] as? String, let request = Request(operation, nonce: nonce) else {
            report("速记请求无效，请重试。")
            return
        }
        switch gate.begin(request) {
        case .duplicate: return
        case .busy:
            send(request, .busy, "请先完成上一次备忘录操作。")
            return
        case .accepted: break
        }

        if operation == .open {
            openNotes(request)
            return
        }
        guard let text = obj["text"] as? String, let draft = NoteDraft(text) else {
            finish(request, .invalid, "请输入非空纯文本，长度上限为 \(NoteDraft.limit)。")
            return
        }
        if operation == .copy {
            let board = NSPasteboard.general
            board.clearContents()
            if board.setString(draft.text, forType: .string) {
                finish(request, .copied, "已复制文本，可在备忘录中粘贴。")
            } else { finish(request, .failed, "未能复制文本，草稿已保留。") }
            return
        }

        // AppKit has no addToNotes constant. Resolve only the known extension
        // identifier. Never guess from a localized title or pick another app.
        let name = NSSharingService.Name(rawValue: "com.apple.Notes.SharingExtension")
        let items: [Any] = [draft.text as NSString]
        guard let share = NSSharingService(named: name), share.canPerform(withItems: items) else {
            finish(request, .unavailable, "备忘录分享不可用。可以复制文本，再打开备忘录粘贴。")
            return
        }
        service = share
        button = obj["rect"] as? [Double]
        share.delegate = self
        waitForReply(request, "请在备忘录窗口中确认保存。")
        share.perform(withItems: items)
    }

    private func openNotes(_ request: Request) {
        let workspace = NSWorkspace.shared
        let id = "com.apple.Notes"
        guard let url = workspace.urlForApplication(withBundleIdentifier: id), url.isFileURL,
              Bundle(url: url)?.bundleIdentifier == id else {
            finish(request, .unavailable, "未找到系统备忘录应用。")
            return
        }
        waitForReply(request, "正在打开备忘录。")
        workspace.openApplication(at: url, configuration: .init()) { [weak self] app, error in
            let opened = app != nil && error == nil
            Task { @MainActor in
                if opened { self?.finish(request, .opened, "已打开备忘录。") }
                else { self?.finish(request, .failed, "未能打开备忘录，草稿已保留。") }
            }
        }
    }

    private func waitForReply(_ request: Request, _ message: String) {
        send(request, .pending, message)
        timeout = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 120_000_000_000) } catch { return }
            self?.finish(request, .unknown, "未收到系统回执。草稿已保留，请先到备忘录核对。")
        }
    }

    private func send(_ request: Request, _ status: NoteRequestGate.Status, _ message: String) {
        publish(["nonce": request.nonce, "action": request.action.rawValue, "status": status.rawValue, "message": message])
    }

    private func finish(_ request: Request, _ status: NoteRequestGate.Status, _ message: String) {
        guard gate.finish(request, status: status) else { return }
        timeout?.cancel()
        timeout = nil
        service?.delegate = nil
        service = nil
        button = nil
        send(request, status, message)
    }

    func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
        guard sharingService === service, let request = gate.active, request.action == .save else { return }
        finish(request, .shared, "已完成备忘录分享。")
    }

    func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        guard sharingService === service, let request = gate.active, request.action == .save else { return }
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain && error.code == NSUserCancelledError {
            finish(request, .cancelled, "已取消分享，草稿已保留。")
        } else {
            finish(request, .failed, "备忘录分享失败，草稿已保留。")
        }
    }

    func sharingService(_ sharingService: NSSharingService, sourceWindowForShareItems items: [Any],
                        sharingContentScope: UnsafeMutablePointer<NSSharingService.SharingContentScope>) -> NSWindow? {
        guard sharingService === service else { return nil }
        return anchor?.window ?? NSApp.keyWindow
    }

    func anchoringView(for sharingService: NSSharingService, showRelativeTo positioningRect: UnsafeMutablePointer<NSRect>,
                       preferredEdge: UnsafeMutablePointer<NSRectEdge>) -> NSView? {
        guard sharingService === service, let view = anchor ?? NSApp.keyWindow?.contentView,
              view.window != nil, !view.bounds.isEmpty else { return nil }
        let bounds = view.bounds
        var target = NSRect(x: bounds.midX, y: bounds.midY, width: 1, height: 1)
        if let r = button, r.count == 4, r.allSatisfy(\.isFinite), r[2] > 0, r[3] > 0 {
            let y = view.isFlipped ? bounds.minY + r[1] : bounds.maxY - r[1] - r[3]
            let box = NSRect(x: bounds.minX + r[0], y: y, width: r[2], height: r[3]).intersection(bounds)
            if !box.isEmpty { target = box }
        }
        positioningRect.pointee = target
        preferredEdge.pointee = view.isFlipped ? .minY : .maxY
        return view
    }
}
