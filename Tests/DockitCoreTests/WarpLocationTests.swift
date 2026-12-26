import XCTest
@testable import DockitCore

final class WarpLocationTests: XCTestCase {
    private let files = FileManager.default
    private var root: URL!

    override func setUpWithError() throws {
        root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try files.removeItem(at: root)
    }

    private func directory(_ name: String) throws -> URL {
        let url = root.appendingPathComponent(name, isDirectory: true)
        try files.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }

    func testOnlyDirectoryActionsWithOneQueryValue() throws {
        let folder = try directory("开发 + 缓存 %2F #?&path=foo&command=ignored")
        let location = try XCTUnwrap(WarpLocation(selecting: folder))
        for (destination, action) in [(WarpLocation.Destination.tab, "/new_tab"), (.window, "/new_window")] {
            let target = try XCTUnwrap(location.target(destination))
            let parts = try XCTUnwrap(URLComponents(url: target, resolvingAgainstBaseURL: false))
            XCTAssertEqual(parts.scheme, "warp")
            XCTAssertEqual(parts.host, "action")
            XCTAssertEqual(parts.path, action)
            XCTAssertNil(parts.fragment)
            XCTAssertNil(parts.user)
            XCTAssertNil(parts.password)
            XCTAssertNil(parts.port)
            XCTAssertEqual(parts.queryItems, [URLQueryItem(name: "path", value: DockitPaths.localPath(folder.path))])
            let raw = try XCTUnwrap(parts.percentEncodedQuery)
            XCTAssertTrue(raw.hasPrefix("path=%2F"))
            XCTAssertTrue(raw.contains("%2B"))
            XCTAssertTrue(raw.contains("%252F"))
            for delimiter in ["+", "&", "?", "#", " "] { XCTAssertFalse(raw.contains(delimiter)) }
        }
        let finder = try XCTUnwrap(location.target(.finder))
        XCTAssertTrue(finder.isFileURL)
        XCTAssertTrue(finder.hasDirectoryPath)
        XCTAssertEqual(finder.path, DockitPaths.localPath(folder.path))
        XCTAssertNil(finder.query)
    }

    func testPunctuationRemainsDataAndNeverBecomesASecondParameter() throws {
        let folder = try directory("a(b) '$x' \"feature\";cd & flag=✓")
        let location = try XCTUnwrap(WarpLocation(selecting: folder))
        let text = try XCTUnwrap(location.target(.tab)?.absoluteString)
        XCTAssertNotNil(text.range(of: #"^warp://action/new_tab\?path=[a-zA-Z0-9._~%\-]+$"#, options: .regularExpression))
        XCTAssertEqual(URLComponents(string: text)?.queryItems?.first?.value, DockitPaths.localPath(folder.path))
    }

    func testOnlyTheLeafNameAndOpaqueIdentityArePublic() throws {
        let folder = try directory("工作区")
        let location = try XCTUnwrap(WarpLocation(selecting: folder))
        let restored = try JSONDecoder().decode(WarpLocation.self, from: JSONEncoder().encode(location))
        XCTAssertEqual(restored, location)
        XCTAssertTrue(restored.available)
        let payload = restored.payload(available: true)
        XCTAssertEqual(Set(payload.keys), ["id", "name", "available"])
        XCTAssertEqual(payload["name"] as? String, "工作区")
        XCTAssertEqual(payload["id"] as? String, location.id.uuidString)
        XCTAssertEqual(payload["available"] as? Bool, true)
        let text = String(decoding: try JSONSerialization.data(withJSONObject: payload), as: UTF8.self)
        XCTAssertFalse(text.contains(root.lastPathComponent))
        XCTAssertFalse(text.contains("warp:"))
        XCTAssertNotEqual(WarpLocation(selecting: folder)?.id, location.id)
    }

    func testChangesInsideFolderAreAllowedButReplacementRevokesEveryAction() throws {
        let folder = try directory("tasks")
        let location = try XCTUnwrap(WarpLocation(selecting: folder))
        try Data("fixture".utf8).write(to: folder.appendingPathComponent("new-file"))
        XCTAssertTrue(location.available)
        try files.moveItem(at: folder, to: root.appendingPathComponent("moved", isDirectory: true))
        XCTAssertFalse(location.available)
        _ = try directory("tasks")
        XCTAssertFalse(location.available)
        XCTAssertNil(location.target(.finder))
        XCTAssertNil(location.target(.tab))
        XCTAssertNil(location.target(.window))
        XCTAssertNotNil(WarpLocation(selecting: folder)?.target(.tab))
    }

    func testSymbolicLinksAndLinkSubstitutionAreRejected() throws {
        let folder = try directory("folder")
        let child = folder.appendingPathComponent("child", isDirectory: true)
        try files.createDirectory(at: child, withIntermediateDirectories: false)
        let pin = try XCTUnwrap(WarpLocation(selecting: child))
        let moved = root.appendingPathComponent("renamed", isDirectory: true)
        try files.moveItem(at: folder, to: moved)
        // Destination identity is unchanged. A substituted ancestor must still invalidate the pin.
        try files.createSymbolicLink(at: folder, withDestinationURL: moved)
        XCTAssertNil(WarpLocation(selecting: folder))
        XCTAssertNil(WarpLocation(selecting: child))
        XCTAssertFalse(pin.available)
        XCTAssertNil(pin.target(.window))
    }

    func testNoFilesWebLinksOrDecoratedFileURLs() throws {
        let script = root.appendingPathComponent("example.command")
        try Data("fixture".utf8).write(to: script)
        XCTAssertNil(WarpLocation(selecting: script))
        let unexpected = ["https://example.invalid/", "warp://action/new_tab?path=%2F",
                          "file://server.invalid/share", "file://user@localhost/tmp/",
                          root.absoluteString + "?scheme=warp", root.absoluteString + "#fragment"]
        for text in unexpected {
            let url = try XCTUnwrap(URL(string: text))
            XCTAssertNil(WarpLocation(selecting: url), text)
        }
        XCTAssertNil(WarpLocation(selecting: URL(fileURLWithPath: "/", isDirectory: true)))
        XCTAssertNil(WarpLocation(selecting: try directory("first\nsecond")))
        XCTAssertNil(WarpLocation(selecting: root.appendingPathComponent("missing", isDirectory: true)))
    }

    func testApplicationCheckCannotPromoteABundleToAnOpenableDirectory() throws {
        let app = try directory("Fixture.app")
        XCTAssertTrue(WarpLocation.canCheckApplication(at: app))
        XCTAssertNil(WarpLocation(selecting: app))
        XCTAssertFalse(WarpLocation.canCheckApplication(at: root))
        let alias = root.appendingPathComponent("Alias.app", isDirectory: true)
        try files.createSymbolicLink(at: alias, withDestinationURL: app)
        XCTAssertFalse(WarpLocation.canCheckApplication(at: alias))
        XCTAssertFalse(WarpLocation.canCheckApplication(at: try XCTUnwrap(URL(string: "file://server.invalid/Warp.app"))))
    }
}
