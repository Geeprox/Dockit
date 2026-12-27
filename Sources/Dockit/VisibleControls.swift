import AppKit
import ApplicationServices
import DockitCore

/// Only invoked off the main thread, after per-feature opt-in and macOS approval.
/// No global event taps, keyboard injection, screenshots, or background window activation.
enum VisibleControls {
    private struct Node {
        let el: AXUIElement
        func attr(_ name: String) -> CFTypeRef? {
            var v: CFTypeRef?
            guard AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success else { return nil }
            return v
        }
        func text(_ key: String) -> String { attr(key) as? String ?? "" }
        var role: String { text("AXRole") }
        var label: String {
            let title = text("AXTitle")
            if !title.isEmpty { return title }
            if role == "AXStaticText" { return text("AXValue") }
            return text("AXDescription")
        }
        var children: [Node] {
            guard let array = attr("AXChildren") as? [AXUIElement] else { return [] }
            return array.prefix(60).map { Node(el: $0) }
        }
        var frame: CGRect? {
            guard let p = attr("AXPosition"), let s = attr("AXSize"),
                  CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
            var point = CGPoint.zero, size = CGSize.zero
            guard AXValueGetValue(p as! AXValue, .cgPoint, &point),
                  AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
            return CGRect(origin: point, size: size)
        }
    }
    private static func window(_ pid: pid_t) -> Node? {
        guard pid > 0, AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.11)
        let root = Node(el: app)
        guard let raw = root.attr("AXMainWindow") ?? root.attr("AXFocusedWindow"),
              CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        let w = Node(el: raw as! AXUIElement)
        guard w.attr("AXMinimized") as? Bool != true else { return nil }
        return w
    }
    private static func scan(_ base: Node, limit: Int, depth: Int, end: TimeInterval, visit: (Node,String) -> Bool) {
        var queue = [(base,0)], offset = 0
        while offset < min(queue.count,limit), ProcessInfo.processInfo.systemUptime < end {
            let (n,d) = queue[offset]; offset += 1
            let role = n.role
            if ["AXTextArea","AXTextField","AXComboBox","AXSearchField","AXSecureTextField","AXDocument","AXImage"].contains(role) { continue }
            if visit(n,role), d < depth, queue.count < limit {
                queue += n.children.prefix(limit - queue.count).map { ($0,d+1) }
            }
        }
    }
    static func balance(_ pid: pid_t) -> QoderBalance? {
        guard let root = window(pid) else { return nil }
        var found: QoderBalance?
        let end = ProcessInfo.processInfo.systemUptime + 0.65
        scan(root, limit: 240, depth: 13, end: end) { node, role in
            guard found == nil else { return false }
            if ["AXStaticText","AXButton","AXMenuItem","AXProgressIndicator"].contains(role) {
                let name = node.label
                found = QoderBalance.visible(name) ?? QoderBalance.visible(node.text("AXHelp"))
                return false
            }
            if ["AXGroup","AXRow","AXCell"].contains(role) {
                let children = node.children
                if (2...5).contains(children.count), children.allSatisfy({ $0.role == "AXStaticText" }) {
                    found = QoderBalance.visible(children.map(\.label).joined(separator: " "))
                    return false
                }
            }
            return !["AXOutline","AXBrowser"].contains(role)
        }
        return found
    }

    private static func rows(_ pid: pid_t) -> [(VisibleChat,Node)] {
        guard let root = window(pid), let bounds = root.frame else { return [] }
        let end = ProcessInfo.processInfo.systemUptime + 0.85
        var result = [(VisibleChat,Node)]()
        scan(root, limit: 160, depth: 12, end: end) { list, role in
            guard result.isEmpty else { return false }
            guard ["AXList","AXTable","AXOutline","AXScrollArea","AXGroup"].contains(role) else { return true }
            let ident = list.text("AXIdentifier").lowercased(), title = list.text("AXTitle")
            let named = ["conversation","sessionlist","chatlist","chat-list"].contains { ident.contains($0) }
                || ["会话","消息列表","会话列表","Chats","Conversations"].contains(title)
            guard named || ["AXList","AXTable","AXOutline"].contains(role),
                  let view = list.frame, view.width >= 145, view.width <= min(540, bounds.width * 0.58),
                  view.minX < bounds.minX + bounds.width * 0.32 else { return true }
            let visible = list.attr("AXVisibleRows") as? [AXUIElement]
            let candidates = visible?.prefix(34).map { Node(el: $0) } ?? list.children
            for row in candidates.prefix(34) {
                if ProcessInfo.processInfo.systemUptime >= end { break }
                guard ["AXRow","AXListItem","AXCell"].contains(row.role) || (named && row.role == "AXGroup"),
                      let frame = row.frame, frame.intersects(view), (34...118).contains(frame.height) else { continue }
                var name = row.text("AXTitle"), mentioned = false, unread = false
                scan(row, limit: 18, depth: 4, end: end) { part, role in
                    let ident = part.text("AXIdentifier").lowercased()
                    if ["preview","snippet","content","lastmessage","subtitle","time"].contains(where: { ident.contains($0) }) { return false }
                    if ["mention","atme","at_me"].contains(where: { ident.contains($0) }) { mentioned = true }
                    if ident.contains("unread") || ident.contains("badge") { unread = true }
                    if role == "AXStaticText" {
                        if name.isEmpty || ident.contains("nickname") || ident.contains("sessiontitle") {
                            let label = part.label
                            if ["[有人@我]","有人@我","@我","@Me"].contains(label) { mentioned = true }
                            else if !label.isEmpty { name = label }
                        }
                        return false
                    }
                    return true
                }
                let selected = row.attr("AXSelected") as? Bool == true
                if let c = VisibleChat(title:name, selected:selected, mentioned:mentioned, unread:unread) {
                    result.append((c,row))
                }
            }
            return result.isEmpty
        }
        return result
    }
    static func conversations(_ pid: pid_t) -> [VisibleChat] { rows(pid).map { $0.0 } }
    static func select(_ title: String, pid: pid_t) -> Bool {
        let matches = rows(pid).filter { $0.0.name == title }
        guard matches.count == 1, let (c, row) = matches.first else { return false }
        if c.selected { return true }
        if AXUIElementPerformAction(row.el, kAXPressAction as CFString) == .success { return true }
        return AXUIElementSetAttributeValue(row.el, kAXSelectedAttribute as CFString, kCFBooleanTrue) == .success
    }
}
