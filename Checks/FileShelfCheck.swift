// swiftc Sources/Dockit/FileShelf.swift Checks/FileShelfCheck.swift -o /tmp/dockit-shelf-check
// /tmp/dockit-shelf-check
import Foundation

@main
struct FileShelfCheck {
    @MainActor
    static func main() async throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: dir) }
        let original = dir.appendingPathComponent("用户\n报告\u{202E}.pdf")
        let alias = dir.appendingPathComponent("link")
        let moved = dir.appendingPathComponent("moved.pdf")
        try Data("original".utf8).write(to: original)
        try fm.createSymbolicLink(at: alias, withDestinationURL: original)

        var shelf = ShelfContents()
        let inputs = [dir, alias, URL(string: "https://example.invalid/private")!, original, original]
        let first = shelf.add(inputs)
        precondition(first.added == 1 && first.skipped == 3 && !first.full)
        let item = shelf.items[0]
        precondition(UUID(uuidString: item.id) != nil && item.available)
        precondition(ShelfFile(original, remote: nil) == nil)
        precondition(ShelfFile(original, remote: [item.url.deletingLastPathComponent().path]) == nil)
        precondition(ShelfFile(URL(string: "file://server.invalid/Volumes/shared/log.txt")!) == nil)
        for path in ["/Volumes/Share/log", "/volumes/share", "/System/Volumes/Data/Volumes/Share/log",
                     "/Users/test/Library/CloudStorage/work/log", "/Users/test/Library/Mobile Documents/work/log"] {
            precondition(!ShelfVolume.permits(path, remote: ["/Volumes/Share"]))
        }
        precondition(ShelfVolume.permits("/Volumes/ShareLocal/log", remote: ["/Volumes/Share"]))
        let parent = dir.appendingPathComponent("source", isDirectory: true)
        let next = dir.appendingPathComponent("renamed", isDirectory: true)
        try fm.createDirectory(at: parent, withIntermediateDirectories: false)
        let child = parent.appendingPathComponent("child")
        try Data().write(to: child)
        let old = ShelfFile(child)!
        try fm.moveItem(at: parent, to: next)
        try fm.createSymbolicLink(at: parent, withDestinationURL: next)
        precondition(!old.available && ShelfFile(child) == nil)
        precondition(!item.name.contains("\n") && !item.name.contains("\u{202E}") && item.name.hasSuffix(".pdf"))
        precondition(shelf.selection(original.path).isEmpty)
        precondition(shelf.selection(item.id).first?.id == item.id)

        try fm.moveItem(at: original, to: moved)
        precondition(!item.available)
        try Data("replacement".utf8).write(to: original)
        precondition(!item.available)
        let again = shelf.add([original])
        precondition(again.added == 1 && shelf.items[1].id != item.id)
        shelf.remove(item.id)
        precondition(shelf.items.count == 1 && shelf.items[0].available)

        let more = try (0..<14).map { n in
            let file = dir.appendingPathComponent("sample-\(n).txt")
            try Data().write(to: file)
            return file
        }
        let batch = shelf.add(more)
        precondition(batch.full && batch.added == 11 && shelf.selection(nil).count == 12)
        precondition(shelf.items.last?.name == "sample-10.txt")
        shelf.clear()
        precondition(shelf.items.isEmpty)
        precondition(([original, moved] + more).allSatisfy { fm.fileExists(atPath: $0.path) })

        let store = ShelfStore()
        let abandoned = store.add([original]) { _ in preconditionFailure("late completion after clear") }
        store.discard()
        await abandoned.value
        precondition(store.contents.items.isEmpty)
        store.add([more[0]]) { result in precondition(result.added == 1) }
        await store.add([more[1]]) { result in precondition(result.added == 1) }.value
        precondition(store.contents.items.map(\.name) == ["sample-0.txt", "sample-1.txt"])
        let stale = store.prepare()
        store.discard(store.contents.items[0].id)
        precondition(!store.current(stale))
        let canceled = await store.resolve(stale)
        precondition(canceled == nil)
        let checked = await store.resolve(store.prepare())
        precondition(checked?.map(\.name) == ["sample-1.txt"])

        let bounds = CGRect(x: 5, y: 8, width: 800, height: 640)
        let tile = [400.0, 500, 95, 90]
        let warp = [50.0, 400, 154 * 1.18, 72 * 1.18]
        for flipped in [true, false] {
            let width = ShelfRegion.tile.frame(warp, in: bounds, flipped: flipped)?.width ?? 0
            precondition(abs(width - CGFloat(warp[2])) < 0.001)
            precondition(ShelfRegion.tile.frame([50, 400, 183, 85], in: bounds, flipped: flipped) == nil)
            precondition(ShelfRegion.tile.frame([50, 400, .infinity, 85], in: bounds, flipped: flipped) == nil)
        }
        precondition(ShelfRegion.editor.frame([10, 200, 300, 96], in: bounds, flipped: true) == CGRect(x: 15, y: 208, width: 300, height: 96))
        precondition(ShelfRegion.editor.frame([0, 0, 430, 640], in: bounds, flipped: true) == nil)
        let topDown = ShelfRegion.tile.frame(tile, in: bounds, flipped: true)
        let bottomUp = ShelfRegion.tile.frame(tile, in: bounds, flipped: false)
        precondition(topDown == CGRect(x: 405, y: 508, width: 95, height: 90))
        precondition(bottomUp == CGRect(x: 405, y: 58, width: 95, height: 90))
        precondition(ShelfRegion.handle.frame([-20, 30, 300, 60], in: bounds, flipped: true)?.width == 280)
        for bad in [nil, [], [5, 5, 0, 50], [0, 0, 800, 640], [5, .nan, 40, 40], [700, 800, 90, 80]] as [[Double]?] {
            precondition(ShelfRegion.tile.frame(bad, in: bounds, flipped: true) == nil)
            precondition(ShelfRegion.handle.frame(bad, in: bounds, flipped: false) == nil)
        }
        print("PASS local file identity, parent links, mount exclusions, ordered batches, stale selections and drag regions")
    }
}
