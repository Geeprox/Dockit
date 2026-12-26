import Foundation

/// A reference to an explicitly selected file. Verify its identity each time
/// so that replacing a file at the same path cannot silently change a transfer.
struct ShelfFile {
    let id = UUID().uuidString
    let url: URL
    private let device, inode: UInt64
    private let created: Date?

    init?(_ input: URL) {
        guard input.isFileURL, (input.host ?? "").isEmpty || input.host == "localhost",
              input.query == nil, input.fragment == nil, input.path.hasPrefix("/") else { return nil }
        let url = URL(fileURLWithPath: input.path, isDirectory: false)
        let fm = FileManager.default
        guard let attributes = try? fm.attributesOfItem(atPath: url.path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              let device = attributes[.systemNumber] as? NSNumber,
              let inode = attributes[.systemFileNumber] as? NSNumber,
              fm.isReadableFile(atPath: url.path) else { return nil }
        #if os(macOS)
        guard let values = try? url.resourceValues(forKeys: [.isAliasFileKey, .volumeIsLocalKey]),
              values.isAliasFile != true, values.volumeIsLocal == true else { return nil }
        #endif
        self.url = url
        self.device = device.uint64Value
        self.inode = inode.uint64Value
        created = attributes[.creationDate] as? Date
    }

    func matches(_ other: ShelfFile) -> Bool {
        device == other.device && inode == other.inode && created == other.created
    }

    var available: Bool { ShelfFile(url).map(matches) ?? false }

    var name: String {
        let hidden = CharacterSet.controlCharacters.union(.newlines)
        let text = url.lastPathComponent.components(separatedBy: hidden).joined(separator: "�")
        return text.count <= 70 ? text : String(text.prefix(50)) + "…" + text.suffix(18)
    }
}

struct ShelfContents {
    private(set) var items: [ShelfFile] = []
    static let capacity = 12

    mutating func add(_ urls: [URL]) -> (added: Int, skipped: Int, full: Bool) {
        var added = 0, skipped = 0
        for url in urls {
            guard items.count < Self.capacity else { return (added, skipped, true) }
            guard let file = ShelfFile(url) else { skipped += 1; continue }
            guard !items.contains(where: { $0.matches(file) && $0.available }) else { continue }
            items.append(file)
            added += 1
        }
        return (added, skipped, false)
    }

    func selection(_ id: String?) -> [ShelfFile] {
        items.filter { id == nil || $0.id == id }
    }

    mutating func remove(_ id: String) { items.removeAll { $0.id == id } }
    mutating func clear() { items.removeAll() }
}

enum ShelfRegion {
    case handle, tile, editor

    /// CSS rects use a top-left origin. A native view may use either orientation.
    func frame(_ rect: [Double]?, in bounds: CGRect, flipped: Bool) -> CGRect? {
        guard let rect, rect.count == 4, rect.allSatisfy(\.isFinite) else { return nil }
        switch self {
        case .editor: guard (100...400).contains(rect[2]), (28...160).contains(rect[3]) else { return nil }
        case .handle: guard (12...460).contains(rect[2]), (12...90).contains(rect[3]) else { return nil }
        case .tile: guard (8...180).contains(rect[2]), (8...180).contains(rect[3]) else { return nil }
        }
        let y = flipped ? bounds.minY + rect[1] : bounds.maxY - rect[1] - rect[3]
        let box = CGRect(x: bounds.minX + rect[0], y: y, width: rect[2], height: rect[3])
        let visible = box.intersection(bounds)
        return visible.isEmpty ? nil : visible
    }
}

#if canImport(AppKit)
import AppKit
import UniformTypeIdentifiers
import WebKit

@MainActor
final class FileShelf {
    var publish: ([String: Any]) -> Void = { _ in }
    var report: (String) -> Void = { _ in }

    private var files = ShelfContents()
    private var picker: NSOpenPanel?
    private lazy var handle = ShelfHandle(self)
    var handleVisible: Bool { handle.superview != nil }

    func add() {
        guard picker == nil else { return }
        let panel = NSOpenPanel()
        panel.title = "选择要暂存的文件"
        panel.prompt = "暂存"
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.canCreateDirectories = false
        panel.allowsMultipleSelection = true
        panel.resolvesAliases = false
        picker = panel
        panel.begin { [weak self] result in
            guard let self, let panel = self.picker else { return }
            self.picker = nil
            if result == .OK { self.add(panel.urls) }
        }
    }

    // URLs only ever come from the native picker, Finder drop, or a previously
    // resolved RecentDownloads entry. The web layer gets random IDs instead.
    @discardableResult
    func add(_ urls: [URL]) -> Bool {
        let (added, skipped, full) = files.add(urls)
        send()
        if full { report("暂存夹最多容纳 12 个文件，剩余文件未加入。") }
        else if skipped > 0 { report("已加入 \(added) 个文件，跳过了 \(skipped) 个非本机文件或不可用项目。") }
        else if added == 0 { report("文件已在暂存夹中。") }
        else { report("已暂存 \(added) 个文件。") }
        return added > 0
    }

    func remove(id: String) {
        files.remove(id)
        send()
    }

    func clear() {
        files.clear()
        send()
    }

    private func usable(_ id: String?) -> [ShelfFile] {
        let selected = files.selection(id)
        let result = selected.filter(\.available)
        if result.count != selected.count || result.isEmpty {
            send()
            if result.isEmpty { report("没有可用文件，请重新选择。") }
            else { report("已跳过 \(selected.count - result.count) 个不可用文件。") }
        }
        return result
    }

    func parentDirectory(id: String) -> URL? {
        guard !id.isEmpty else { return nil }
        return usable(id).first?.url.deletingLastPathComponent()
    }

    func copy(id: String?, paths: Bool) {
        let selection = usable(id)
        guard !selection.isEmpty else { return }
        if paths && selection.contains(where: { $0.url.path.rangeOfCharacter(from: .newlines) != nil }) {
            report("文件路径包含换行，请直接复制文件。")
            return
        }
        // Only this explicit action touches the general pasteboard. No reads.
        let board = NSPasteboard.general
        board.clearContents()
        let ok = paths
            ? board.setString(selection.map { $0.url.path }.joined(separator: "\n"), forType: .string)
            : board.writeObjects(selection.map { $0.url as NSURL })
        guard ok else { report("无法复制到剪贴板。"); return }
        let skipped = files.selection(id).count - selection.count
        let note = skipped > 0 ? "已跳过 \(skipped) 个不可用文件。" : ""
        report("已复制 \(selection.count) 个" + (paths ? "文件路径。" : "文件。") + note)
    }

    func reveal(id: String) {
        guard let file = usable(id).first else { return }
        NSWorkspace.shared.activateFileViewerSelecting([file.url])
    }

    // Use a type icon, never a Quick Look preview or the file's contents.
    private func icon(for file: ShelfFile) -> NSImage {
        let type = UTType(filenameExtension: file.url.pathExtension) ?? .data
        return NSWorkspace.shared.icon(for: type)
    }

    private func thumbnail(_ image: NSImage) -> String {
        var rect = NSRect(x: 0, y: 0, width: 48, height: 48)
        guard let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil),
              let context = CGContext(data: nil, width: 48, height: 48, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return "" }
        context.interpolationQuality = .high
        context.draw(cg, in: CGRect(x: 0, y: 0, width: 48, height: 48))
        guard let small = context.makeImage(),
              let png = NSBitmapImageRep(cgImage: small).representation(using: .png, properties: [:]) else { return "" }
        return "data:image/png;base64," + png.base64EncodedString()
    }

    func send() {
        let items = files.items.map { file -> [String: Any] in
            ["id": file.id, "name": file.name, "available": file.available, "art": thumbnail(icon(for: file))]
        }
        publish(["items": items])
    }

    /// Mount a transparent native view only over the web card's dedicated
    /// drag handle. Geometry is reported in CSS coordinates from the top left.
    func place(in content: NSView?, rect: [Double]?) {
        guard let content,
              let frame = ShelfRegion.handle.frame(rect, in: content.bounds, flipped: content.isFlipped) else {
            handle.removeFromSuperview()
            return
        }
        handle.frame = frame
        if handle.superview !== content { content.addSubview(handle, positioned: .above, relativeTo: nil) }
    }

    fileprivate func dragItems(at point: NSPoint) -> [NSDraggingItem] {
        usable(nil).enumerated().map { index, file in
            let item = NSDraggingItem(pasteboardWriter: file.url as NSURL)
            let offset = CGFloat(min(index, 4) * 3)
            let frame = NSRect(x: point.x - 18 + offset, y: point.y - 18 - offset, width: 36, height: 36)
            item.setDraggingFrame(frame, contents: icon(for: file))
            return item
        }
    }

    fileprivate func accepts(_ sender: NSDraggingInfo) -> Bool {
        // AppKit exposes no source object for a cross-process drag. Reject our
        // own outbound drag and require a real file URL, never text or promises.
        sender.draggingSource == nil && sender.draggingSourceOperationMask.contains(.copy)
            && sender.draggingPasteboard.types?.contains(.fileURL) == true
    }

    fileprivate func receiveDrop(_ sender: NSDraggingInfo) -> Bool {
        guard accepts(sender),
              let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                       options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty else { return false }
        return add(urls)
    }
}

@MainActor
private final class ShelfHandle: NSView, NSDraggingSource {
    private weak var shelf: FileShelf?
    private var pressed: NSPoint?

    init(_ shelf: FileShelf) {
        self.shelf = shelf
        super.init(frame: .zero)
        registerForDraggedTypes([.fileURL])
        wantsLayer = true
        layer?.cornerRadius = 10
        setAccessibilityLabel("点按选择文件，拖入文件暂存，拖出全部可用文件")
        setAccessibilityRole(.button)
    }

    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func accessibilityPerformPress() -> Bool { shelf?.add(); return true }

    override func mouseDown(with event: NSEvent) { pressed = event.locationInWindow }

    override func mouseUp(with event: NSEvent) {
        defer { pressed = nil }
        if pressed != nil && bounds.contains(convert(event.locationInWindow, from: nil)) { shelf?.add() }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let pressed else { return }
        let p = event.locationInWindow
        guard hypot(p.x - pressed.x, p.y - pressed.y) >= 4 else { return }
        self.pressed = nil
        guard let items = shelf?.dragItems(at: convert(p, from: nil)), !items.isEmpty else { return }
        _ = beginDraggingSession(with: items, event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? .copy : []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard shelf?.accepts(sender) == true else { return [] }
        layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.18).cgColor
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { layer?.backgroundColor = nil }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        defer { layer?.backgroundColor = nil }
        return shelf?.receiveDrop(sender) == true
    }
}

/// WKWebView already registers as a drag destination on macOS. Intercept file
/// drags there, before WebKit can forward a path to the page or load a file.
/// This leaves ordinary mouse events, hover, and pointer-based reordering alone.
@MainActor
final class ShelfWebView: WKWebView {
    weak var shelf: FileShelf? {
        didSet {
            let additions: [NSPasteboard.PasteboardType] = [.fileURL, .URL, .string]
            registerForDraggedTypes(registeredDraggedTypes + additions.filter { !registeredDraggedTypes.contains($0) })
        }
    }
    var shelfTileRect: [Double]? {
        didSet { if shelfTileRect == nil && hovering == .shelf { highlight(nil) } }
    }
    var warpTileRect: [Double]? {
        didSet { if warpTileRect == nil && hovering == .warp { highlight(nil) } }
    }
    var noteTileRect: [Double]? {
        didSet { if noteTileRect == nil && hovering == .memo { highlight(nil) } }
    }
    var noteTextRect: [Double]?
    var noteHover: (Bool) -> Void = { _ in }
    var noteDrop: ((_ text: String, _ link: Bool) -> Void)?
    var shelfHover: (Bool) -> Void = { _ in }
    var warpHover: (Bool) -> Void = { _ in }
    var warpDrop: ((URL) -> Void)?
    private enum Destination { case shelf, warp, memo }
    private var hovering: Destination?
    private var intercept = false

    // An accessory app has no main Edit menu to forward text shortcuts.
    // Route them only while editing this draft in our own key panel.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if noteTextRect != nil, window?.isKeyWindow == true,
           event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
           let key = event.charactersIgnoringModifiers?.lowercased(),
           let selector = ["a": "selectAll:", "c": "copy:", "x": "cut:", "v": "paste:"][key],
           NSApp.sendAction(NSSelectorFromString(selector), to: nil, from: self) { return true }
        return super.performKeyEquivalent(with: event)
    }

    private func highlight(_ next: Destination?) {
        guard hovering != next else { return }
        if hovering == .shelf || next == .shelf { shelfHover(next == .shelf) }
        if hovering == .memo || next == .memo { noteHover(next == .memo) }
        if hovering == .warp || next == .warp { warpHover(next == .warp) }
        hovering = next
    }

    private func overTile(_ sender: NSDraggingInfo) -> Destination? {
        let point = convert(sender.draggingLocation, from: nil)
        let board = sender.draggingPasteboard
        let types = board.types ?? []
        if noteDrop != nil, sender.draggingSource == nil, sender.draggingSourceOperationMask.contains(.copy),
           !types.contains(.fileURL), types.contains(.string) || types.contains(.URL),
           board.pasteboardItems?.count == 1,
           ShelfRegion.tile.frame(noteTileRect, in: bounds, flipped: isFlipped)?.contains(point) == true ||
           ShelfRegion.editor.frame(noteTextRect, in: bounds, flipped: isFlipped)?.contains(point) == true {
            return .memo
        }
        guard shelf?.accepts(sender) == true else { return nil }
        if ShelfRegion.tile.frame(shelfTileRect, in: bounds, flipped: isFlipped)?.contains(point) == true {
            return .shelf
        }
        if warpDrop != nil, sender.draggingPasteboard.pasteboardItems?.count == 1,
           ShelfRegion.tile.frame(warpTileRect, in: bounds, flipped: isFlipped)?.contains(point) == true {
            return .warp
        }
        return nil
    }

    private func updateDrop(_ sender: NSDraggingInfo) -> NSDragOperation {
        let next = overTile(sender)
        highlight(next)
        return next == nil ? [] : .copy
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let types = sender.draggingPasteboard.types ?? []
        // Refuse legacy filenames, promised files and external URL navigation
        // even when no modern file URL accompanies them.
        intercept = types.contains(.fileURL)
            || (sender.draggingSource == nil && (types.contains(.URL) || types.contains(.string)))
            || types.contains { type in
                type.rawValue == "NSFilenamesPboardType" || type.rawValue == "NSFilesPromisePboardType"
                    || NSFilePromiseReceiver.readableDraggedTypes.contains(type.rawValue)
            }
        return intercept ? updateDrop(sender) : super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        intercept ? updateDrop(sender) : super.draggingUpdated(sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        if intercept { highlight(nil) } else { super.draggingExited(sender) }
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        intercept ? overTile(sender) != nil : super.prepareForDragOperation(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard intercept else { return super.performDragOperation(sender) }
        defer { highlight(nil) }
        switch overTile(sender) {
        case .shelf: return shelf?.receiveDrop(sender) == true
        case .memo:
            // Read only after the user releases a single item over the card.
            // Never forward markup, files or a promised filename to the editor.
            let board = sender.draggingPasteboard
            let link = board.types?.contains(.URL) == true
            guard let noteDrop, let text = board.string(forType: link ? .URL : .string) else { return false }
            noteDrop(text, link)
            return true
        case .warp:
            // Keep paths in the native process. Warp verifies the directory's
            // identity, local volume and folder type before starting a new tab.
            guard let warpDrop, let urls = sender.draggingPasteboard.readObjects(
                forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]
            ) as? [URL], urls.count == 1, let url = urls.first, url.isFileURL else { return false }
            warpDrop(url)
            return true
        case nil: return false
        }
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        if intercept { highlight(nil) } else { super.concludeDragOperation(sender) }
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        if intercept { highlight(nil) } else { super.draggingEnded(sender) }
        intercept = false
    }
}
#endif
