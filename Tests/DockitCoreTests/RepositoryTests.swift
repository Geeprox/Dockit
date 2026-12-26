import XCTest
@testable import DockitCore

final class RepositoryTests: XCTestCase {
    private let files = FileManager.default
    private var temporary: URL!
    private var directory: URL!

    override func setUpWithError() throws {
        temporary = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        directory = temporary.appendingPathComponent("项目 with spaces", isDirectory: true)
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        try git("init", "-q", "-b", "main")
    }

    override func tearDownWithError() throws {
        try files.removeItem(at: temporary)
    }

    // Only operate on the suite's newly created local fixtures. Do not load real user config or hooks.
    private func git(_ arguments: String..., expecting code: Int32 = 0) throws {
        let command = Process()
        command.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        command.arguments = ["-c", "user.name=Fixture", "-c", "user.email=test@example.invalid",
                             "-c", "core.hooksPath=/dev/null"] + arguments
        command.environment = ["HOME": "/dev/null", "PATH": "/usr/bin:/bin",
                               "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null",
                               "GIT_ALLOW_PROTOCOL": "", "GIT_TERMINAL_PROMPT": "0"]
        command.currentDirectoryURL = directory
        command.standardInput = FileHandle.nullDevice
        command.standardOutput = FileHandle.nullDevice
        command.standardError = FileHandle.nullDevice
        try command.run()
        command.waitUntilExit()
        XCTAssertEqual(command.terminationStatus, code, arguments.joined(separator: " "))
    }

    private func write(_ text: String, to name: String) throws {
        try Data(text.utf8).write(to: directory.appendingPathComponent(name))
    }

    private func commit(_ version: String) throws {
        try write(version + "\n", to: "tracked.txt")
        try git("add", "tracked.txt")
        try git("commit", "-qm", version)
    }

    func testFreshAndDetachedHeadHaveNoInventedTrackingCounts() throws {
        let root = try RepositoryRoot(selecting: directory)
        let restored = try JSONDecoder().decode(RepositoryRoot.self, from: JSONEncoder().encode(root))
        XCTAssertEqual(root, restored)
        XCTAssertEqual(root.name, "项目 with spaces")
        XCTAssertTrue(try RepositoryRoot(selecting: directory).sameDirectory(as: root))
        let empty = try restored.read()
        XCTAssertEqual(empty.branch, "main")
        XCTAssertNil(empty.ahead)
        XCTAssertNil(empty.payload["behind"])
        try commit("initial")
        try git("checkout", "--detach", "-q")
        let detached = try restored.read()
        XCTAssertEqual(detached.branch, "HEAD")
        XCTAssertNil(detached.behind)
        XCTAssertEqual(detached.changed, 0)
    }

    func testStagedAndWorkingCopyCountsDoNotExposePathsOrChangeIndex() throws {
        try commit("first")
        try write("stage", to: "tracked.txt")
        try git("add", "tracked.txt")
        try write("further changes", to: "tracked.txt")
        try write("private contents", to: "secret\n# branch.head not-real")
        try write("even more", to: "second.txt")
        let index = directory.appendingPathComponent(".git/index")
        let before = try Data(contentsOf: index)
        let modified = try files.attributesOfItem(atPath: index.path)[.modificationDate] as? Date
        let result = try RepositoryRoot(selecting: directory).read()
        XCTAssertEqual(result.branch, "main")
        XCTAssertEqual(result.changed, 1)
        XCTAssertEqual(result.staged, 1)
        XCTAssertEqual(result.untracked, 2)
        XCTAssertEqual(result.conflicts, 0)
        XCTAssertEqual(Set(result.payload.keys), ["branch", "changed", "staged", "conflicts", "untracked"])
        let json = String(decoding: try JSONSerialization.data(withJSONObject: result.payload), as: UTF8.self)
        for forbidden in ["secret", "tracked.txt", "private", "not-real", "second.txt", temporary.path] {
            XCTAssertFalse(json.contains(forbidden))
        }
        XCTAssertEqual(try Data(contentsOf: index), before)
        XCTAssertEqual(try files.attributesOfItem(atPath: index.path)[.modificationDate] as? Date, modified)
        XCTAssertFalse(files.fileExists(atPath: index.path + ".lock"))
    }

    func testOnlyLocalTrackingHistoryAndPackedRefs() throws {
        try commit("base")
        try git("checkout", "-qb", "topic/local")
        try commit("local")
        try git("checkout", "-q", "main")
        try commit("upstream")
        try git("update-ref", "refs/remotes/origin/main", "HEAD")
        try git("checkout", "-q", "topic/local")
        try git("config", "branch.topic/local.remote", "origin")
        try git("config", "branch.topic/local.merge", "refs/heads/main")
        try git("config", "remote.origin.fetch", "+refs/heads/*:refs/remotes/origin/*")
        try git("pack-refs", "--all")
        let root = try RepositoryRoot(selecting: directory)
        let result = try root.read()
        XCTAssertEqual(result.branch, "topic/local")
        XCTAssertEqual(result.ahead, 1)
        XCTAssertEqual(result.behind, 1)
        try git("update-ref", "-d", "refs/remotes/origin/main")
        let missing = try root.read()
        XCTAssertNil(missing.ahead)
        XCTAssertNil(missing.behind)
    }

    func testConflictsHaveTheirOwnCount() throws {
        try commit("base")
        try git("checkout", "-qb", "topic")
        try commit("topic")
        try git("checkout", "-q", "main")
        try commit("local")
        try git("merge", "topic", expecting: 1)
        let sample = try RepositoryRoot(selecting: directory).read()
        XCTAssertEqual(sample.conflicts, 1)
        XCTAssertEqual(sample.changed, 0)
        XCTAssertEqual(sample.staged, 0)
    }

    func testFiltersMonitorAndIncludesAreNeverRun() throws {
        try commit("base")
        try write("*.txt filter=custom\n", to: ".gitattributes")
        try write("modified result\n", to: "tracked.txt")
        try write("[filter \"custom\"]\n  process = touch included-command-ran\n", to: ".git/extra")
        try write("""
        [core]
            fsmonitor = touch monitor-ran
            hooksPath = hooks
        [filter "custom"]
            clean = touch filter-ran
            required = true
        [include]
            path = extra
        """, to: ".git/config")
        let sample = try RepositoryRoot(selecting: directory).read()
        XCTAssertEqual(sample.changed, 1)
        for marker in ["filter-ran", "monitor-ran", "included-command-ran"] {
            XCTAssertFalse(files.fileExists(atPath: directory.appendingPathComponent(marker).path))
        }
    }

    func testGrantRejectsNestedDirectoryExternalMetadataAndReplacement() throws {
        let root = try RepositoryRoot(selecting: directory)
        let nested = directory.appendingPathComponent("subdir", isDirectory: true)
        try files.createDirectory(at: nested, withIntermediateDirectories: false)
        XCTAssertThrowsError(try RepositoryRoot(selecting: nested))
        try Data("gitdir: ../.git".utf8).write(to: nested.appendingPathComponent(".git"))
        XCTAssertThrowsError(try RepositoryRoot(selecting: nested))
        try write("ignored", to: ".git/objects/info/alternates")
        XCTAssertThrowsError(try root.read())
        try files.moveItem(at: directory, to: temporary.appendingPathComponent("moved"))
        try files.createDirectory(at: directory, withIntermediateDirectories: false)
        try git("init", "-q", "-b", "main")
        XCTAssertThrowsError(try root.validatedDirectory())
        XCTAssertThrowsError(try root.read())
    }

    func testSymlinksAndTimedOutScansAreNotReportedAsClean() throws {
        let root = try RepositoryRoot(selecting: directory)
        XCTAssertThrowsError(try root.read(timeout: 0)) { error in
            XCTAssertEqual(error as? RepositoryIssue, .timeout)
        }
        try files.createSymbolicLink(at: directory.appendingPathComponent(".git/index"),
                                     withDestinationURL: temporary.appendingPathComponent("outside"))
        XCTAssertThrowsError(try root.read())
        XCTAssertThrowsError(try RepositoryStatus.parse(Data("# branch.head main".utf8)))
    }

    func testMountBoundariesAndExternalConfigAreRejected() throws {
        XCTAssertTrue(RepositoryRoot.overlapsMount("/Volumes/Team/work", "/volumes/team"))
        XCTAssertTrue(RepositoryRoot.overlapsMount("/Projects/site", "/Projects/site/data"))
        XCTAssertTrue(RepositoryRoot.overlapsMount("/Projects/site", "/Projects/site"))
        XCTAssertFalse(RepositoryRoot.overlapsMount("/Projects/site", "/Projects/site-old"))
        XCTAssertFalse(RepositoryRoot.overlapsMount("/Volumes/local", "/Volumes/remote"))
        XCTAssertThrowsError(try RepositoryRoot(selecting: XCTUnwrap(URL(string: "file://host/share/repo"))))
        let config = directory.appendingPathComponent(".git/config")
        let redirected = temporary.appendingPathComponent("elsewhere")
        try files.moveItem(at: config, to: redirected)
        try files.createSymbolicLink(at: config, withDestinationURL: redirected)
        XCTAssertThrowsError(try RepositoryRoot(selecting: directory))
    }

    func testIgnoredFilesAndCollapsedUntrackedDirectories() throws {
        try files.createDirectory(at: directory.appendingPathComponent(".git/info"), withIntermediateDirectories: true)
        try write("*.ignored\n", to: ".git/info/exclude")
        try write("excluded", to: "one.ignored")
        try files.createDirectory(at: directory.appendingPathComponent("new"), withIntermediateDirectories: false)
        try write("a", to: "new/a")
        try write("b", to: "new/b")
        let root = try RepositoryRoot(selecting: directory)
        let status = try root.read()
        XCTAssertEqual(status.untracked, 1)
        XCTAssertEqual(status.changed + status.staged + status.conflicts, 0)
    }

    func testOutputLargerThanAPipeBufferIsDrained() throws {
        for number in 0..<640 {
            try write("", to: String(repeating: "x", count: 110) + String(number))
        }
        let status = try RepositoryRoot(selecting: directory).read()
        XCTAssertEqual(status.untracked, 640)
    }
}
