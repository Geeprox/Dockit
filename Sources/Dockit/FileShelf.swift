import Foundation
#if os(macOS)
import Darwin
#else
import Glibc
#endif

/// Reject a known network or File Provider path before opening it. MNT_NOWAIT
/// asks Darwin for cached mount data and does not poll disconnected servers.
enum ShelfVolume {
    static func permits(_ path: String, remote: [String]) -> Bool {
        let prefix = path.lowercased() + "/"
        guard !prefix.contains("/library/cloudstorage/"), !prefix.contains("/library/mobile documents/") else {
            return false
        }
        return !remote.contains { point in
            let root = point.lowercased() + "/"
            return point == "/" || prefix.hasPrefix(root) || prefix.hasPrefix("/system/volumes/data" + root)
        }
    }

    static func current() -> [String]? {
        #if os(macOS)
        let count = getfsstat(nil, 0, MNT_NOWAIT)
        guard count > 0 && count < 4096 else { return nil }
        var mounts = Array<statfs>(repeating: .init(), count: Int(count) + 8)
        let bytes = Int32(mounts.count * MemoryLayout<statfs>.stride)
        let found = getfsstat(&mounts, bytes, MNT_NOWAIT)
        guard found > 0 && found < mounts.count else { return nil }
        return mounts.prefix(Int(found)).compactMap { volume in
            guard volume.f_flags & UInt32(MNT_LOCAL) == 0 else { return nil }
            return withUnsafeBytes(of: volume.f_mntonname) {
                String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
            }
        }
        #else
        return []
        #endif
    }
}

/// A reference to an explicitly selected file. Verify its identity each time
/// so that replacing a file at the same path cannot silently change a transfer.
struct ShelfFile: Sendable {
    let id = UUID().uuidString
    let url: URL
    private let device, inode: UInt64
    #if os(macOS)
    private let createdSeconds, createdNanoseconds: Int64
    #endif

    init?(_ input: URL, remote: [String]? = ShelfVolume.current()) {
        guard let remote, input.isFileURL, input.baseURL == nil,
              (input.host ?? "").isEmpty || input.host == "localhost",
              input.user == nil, input.password == nil, input.port == nil,
              input.query == nil, input.fragment == nil,
              let parts = URLComponents(url: input, resolvingAgainstBaseURL: false),
              !parts.percentEncodedPath.lowercased().contains("%2f") else { return nil }
        var path = parts.path
        guard path.hasPrefix("/"), !path.contains("//"), !path.contains("\u{0}"),
              !path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }) else { return nil }
        #if os(macOS)
        if path.hasPrefix("/var/") || path.hasPrefix("/tmp/") || path.hasPrefix("/etc/") {
            path = "/private" + path
        }
        #endif
        guard ShelfVolume.permits(path, remote: remote) else { return nil }
        #if os(macOS)
        let fd = open(path, O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK | O_EVTONLY)
        guard fd >= 0 else { return nil }
        #else
        let flags = O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK
        var fd = open("/", flags | O_DIRECTORY)
        guard fd >= 0 else { return nil }
        for component in path.split(separator: "/") {
            let child = openat(fd, String(component), flags)
            close(fd)
            guard child >= 0 else { return nil }
            fd = child
        }
        #endif
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, Int32(info.st_mode) & Int32(S_IFMT) == Int32(S_IFREG) else { return nil }
        let url = URL(fileURLWithPath: path, isDirectory: false)
        #if os(macOS)
        var volume = statfs()
        guard fstatfs(fd, &volume) == 0, volume.f_flags & UInt32(MNT_LOCAL) != 0,
              let values = try? url.resourceValues(forKeys: [.isAliasFileKey, .isUbiquitousItemKey]),
              values.isAliasFile != true, values.isUbiquitousItem != true,
              FileManager.default.isReadableFile(atPath: path) else { return nil }
        createdSeconds = Int64(info.st_birthtimespec.tv_sec)
        createdNanoseconds = Int64(info.st_birthtimespec.tv_nsec)
        #endif
        self.url = url
        device = UInt64(truncatingIfNeeded: info.st_dev)
        inode = UInt64(info.st_ino)
    }

    func matches(_ other: ShelfFile) -> Bool {
        #if os(macOS)
        guard createdSeconds == other.createdSeconds && createdNanoseconds == other.createdNanoseconds else { return false }
        #endif
        return device == other.device && inode == other.inode
    }

    var available: Bool { ShelfFile(url).map(matches) ?? false }

    var name: String {
        let hidden = CharacterSet.controlCharacters.union(.newlines)
        let text = url.lastPathComponent.components(separatedBy: hidden).joined(separator: "�")
        return text.count <= 70 ? text : String(text.prefix(50)) + "…" + text.suffix(18)
    }
}

struct ShelfContents: Sendable {
    private(set) var items: [ShelfFile] = []
    static let capacity = 12

    typealias Addition = (added: Int, skipped: Int, full: Bool)

    mutating func add(_ urls: [URL]) -> Addition {
        var added = 0, skipped = 0
        let remote = ShelfVolume.current()
        for url in urls {
            guard items.count < Self.capacity else { return (added, skipped, true) }
            guard let file = ShelfFile(url, remote: remote) else { skipped += 1; continue }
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

/// Serialize incoming drops. A removal invalidates queued snapshots so an old
/// batch cannot restore files the user has just cleared.
@MainActor
final class ShelfStore {
    private(set) var contents = ShelfContents()
    private var additions: Task<Void, Never>?
    private var queue = UUID()
    private var revision = UUID()

    @discardableResult
    func add(_ urls: [URL], completion: @escaping (ShelfContents.Addition) -> Void) -> Task<Void, Never> {
        let previous = additions, token = queue
        let task = Task {
            await previous?.value
            guard token == queue else { return }
            let (next, result) = await Task.detached(priority: .userInitiated) { [initial = contents] in
                var copy = initial
                let result = copy.add(urls)
                return (copy, result)
            }.value
            guard token == queue else { return }
            contents = next
            if result.added > 0 { revision = UUID() }
            completion(result)
        }
        additions = task
        return task
    }

    func discard(_ id: String? = nil) {
        queue = UUID()
        additions = nil
        revision = UUID()
        if let id { contents.remove(id) } else { contents.clear() }
    }

    struct Check {
        fileprivate let revision: UUID
        let started = ProcessInfo.processInfo.systemUptime
        let count: Int
        fileprivate let task: Task<[ShelfFile], Never>
    }

    func prepare(_ id: String? = nil) -> Check {
        let files = contents.selection(id)
        let task = Task.detached(priority: .userInitiated) {
            let remote = ShelfVolume.current()
            return files.filter { file in ShelfFile(file.url, remote: remote).map(file.matches) ?? false }
        }
        return Check(revision: revision, count: files.count, task: task)
    }

    func current(_ check: Check) -> Bool { check.revision == revision }

    func resolve(_ check: Check) async -> [ShelfFile]? {
        guard current(check), !Task.isCancelled else { return nil }
        let files = await check.task.value
        return !Task.isCancelled && current(check) ? files : nil
    }
}

enum ShelfRegion {
    case handle, tile, editor

    /// CSS rects use a top-left origin. A native view may use either orientation.
    func frame(_ rect: [Double]?, in bounds: CGRect, flipped: Bool) -> CGRect? {
        guard let rect, rect.count == 4, rect.allSatisfy(\.isFinite) else { return nil }
        switch self {
        case .editor: guard (100...400).contains(rect[2]), (28...160).contains(rect[3]) else { return nil }
        case .handle: guard (12...460).contains(rect[2]), (12...90).contains(rect[3]) else { return nil }
        // Warp is 154 pt wide and the maximum user scale is 118% (181.72 pt).
        case .tile: guard (8...182).contains(rect[2]), (8...180).contains(rect[3]) else { return nil }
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

    private let files = ShelfStore()
    private var operation = UUID()
    private var refresh = UUID()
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
        NSApp.activate()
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
        guard !urls.isEmpty else { return false }
        guard files.contents.items.count < ShelfContents.capacity else {
            report("暂存夹最多容纳 12 个文件。")
            return false
        }
        files.add(urls) { [weak self] result in
            guard let self else { return }
            self.send()
            let (added, skipped, full) = result
            if full { self.report("暂存夹最多容纳 12 个文件，剩余文件未加入。") }
            else if skipped > 0 { self.report("已加入 \(added) 个文件，跳过了 \(skipped) 个非本机文件或不可用项目。") }
            else if added == 0 { self.report("文件已在暂存夹中。") }
            else { self.report("已暂存 \(added) 个文件。") }
        }
        return true // A copy-only drop was queued. Report the accepted count after checking.
    }

    func remove(id: String) {
        files.discard(id)
        send()
    }

    func clear() {
        files.discard()
        send()
    }

    func cancelOpening() { operation = UUID() }

    private func usable(_ check: ShelfStore.Check) async -> [ShelfFile]? {
        guard let valid = await files.resolve(check) else { return nil }
        guard ProcessInfo.processInfo.systemUptime - check.started < 4 else {
            report("文件检查超时，请重试。")
            return nil
        }
        if valid.isEmpty || valid.count != check.count {
            send()
            if valid.isEmpty { report("没有可用文件，请重新选择。"); return nil }
            report("已跳过 \(check.count - valid.count) 个不可用文件。")
        }
        return valid
    }

    private func perform(_ id: String?, action: @escaping ([ShelfFile], Int) -> Void) {
        cancelOpening()
        let token = operation, check = files.prepare(id)
        let foreground = NSWorkspace.shared.frontmostApplication?.processIdentifier
        Task {
            guard let selection = await usable(check), token == operation,
                  foreground == NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
            action(selection, check.count - selection.count)
        }
    }

    func withParentDirectory(id: String, _ action: @escaping (URL) -> Void) {
        guard !id.isEmpty else { return }
        perform(id) { files, _ in action(files[0].url.deletingLastPathComponent()) }
    }

    func copy(id: String?, paths: Bool) {
        let original = NSPasteboard.general.changeCount
        perform(id) { [weak self] selection, skipped in
            guard let self else { return }
            guard NSPasteboard.general.changeCount == original else {
                self.report("剪贴板已更新，未覆盖新内容。")
                return
            }
            self.write(selection, paths: paths, skipped: skipped)
        }
    }

    private func write(_ selection: [ShelfFile], paths: Bool, skipped: Int) {
        if paths && selection.contains(where: { $0.url.path.rangeOfCharacter(from: .newlines) != nil }) {
            report("文件路径包含换行，请直接复制文件。")
            return
        }
        // Only an explicit copy may write. No pasteboard contents are read.
        let board = NSPasteboard.general
        board.clearContents()
        let ok = paths
            ? board.setString(selection.map { $0.url.path }.joined(separator: "\n"), forType: .string)
            : board.writeObjects(selection.map { $0.url as NSURL })
        guard ok else { report("无法复制到剪贴板。"); return }
        let note = skipped > 0 ? "已跳过 \(skipped) 个不可用文件。" : ""
        report("已复制 \(selection.count) 个" + (paths ? "文件路径。" : "文件。") + note)
    }

    func reveal(id: String) {
        perform(id) { files, _ in NSWorkspace.shared.activateFileViewerSelecting([files[0].url]) }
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
        refresh = UUID()
        guard !files.contents.items.isEmpty else { publish(["items": []]); return }
        let token = refresh, check = files.prepare()
        Task {
            guard let valid = await files.resolve(check), token == refresh else { return }
            let ids = Set(valid.map(\.id))
            let items = files.contents.items.map { file -> [String: Any] in
                ["id": file.id, "name": file.name, "available": ids.contains(file.id), "art": thumbnail(icon(for: file))]
            }
            publish(["items": items])
        }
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

    fileprivate func prepareDrag() -> ShelfStore.Check { files.prepare() }

    fileprivate func dragItems(at point: NSPoint, check: ShelfStore.Check) async -> [NSDraggingItem] {
        guard files.current(check) else { report("暂存文件已变化，请重新拖动。"); return [] }
        let latest = ProcessInfo.processInfo.systemUptime - check.started < 0.5 ? check : files.prepare()
        guard let valid = await usable(latest) else { return [] }
        return valid.enumerated().map { index, file in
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
    private var prepared: ShelfStore.Check?
    private var pending: Task<Void, Never>?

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

    override func mouseDown(with event: NSEvent) {
        pending?.cancel()
        pending = nil
        pressed = event.locationInWindow
        prepared = shelf?.prepareDrag()
    }

    override func mouseUp(with event: NSEvent) {
        defer { pressed = nil; prepared = nil }
        if let pending {
            pending.cancel()
            self.pending = nil
            shelf?.report("文件仍在核对，请重新拖动。")
            return
        }
        if pressed != nil && bounds.contains(convert(event.locationInWindow, from: nil)) { shelf?.add() }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let pressed, let prepared, let shelf else { return }
        let p = event.locationInWindow
        guard hypot(p.x - pressed.x, p.y - pressed.y) >= 4 else { return }
        self.pressed = nil
        self.prepared = nil
        let point = convert(p, from: nil)
        // Resume from this very event. A short drag may not generate a second mouseDragged.
        pending = Task {
            let items = await shelf.dragItems(at: point, check: prepared)
            guard !Task.isCancelled else { return }
            pending = nil
            guard !items.isEmpty, window != nil else { return }
            guard NSEvent.pressedMouseButtons & 1 != 0 else {
                shelf.report("请重新拖动文件。")
                return
            }
            _ = beginDraggingSession(with: items, event: event, source: self)
        }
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
    // Route them only while a local text editor is available in our key panel.
    var canEditText = false
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if canEditText, window?.isKeyWindow == true,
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
