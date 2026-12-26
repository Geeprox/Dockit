import Foundation
#if os(macOS)
import Darwin
#else
import Glibc
#endif

public enum RepositoryIssue: String, Error, Sendable {
    case unsupported, unavailable, timeout
}

/// A local-only grant. Its random ID is the only identifier accepted from the web view.
/// A replacement directory at the same path requires a new selection.
public struct RepositoryRoot: Codable, Equatable, Sendable {
    public let id: UUID
    private let path: String
    private let device, inode: UInt64

    public var name: String { RepositoryStatus.label((path as NSString).lastPathComponent) }

    public init(selecting url: URL) throws {
        guard url.isFileURL, url.host?.isEmpty != false else { throw RepositoryIssue.unsupported }
        let path = Self.localPath(url.path)
        let identity = try Self.identity(path)
        try Self.checkGitDirectory(path)
        self.path = path
        (device, inode) = identity
        id = UUID()
    }

    public func sameDirectory(as other: RepositoryRoot) -> Bool {
        device == other.device && inode == other.inode
    }

    public func validatedDirectory() throws -> URL {
        guard try Self.identity(path) == (device, inode) else { throw RepositoryIssue.unavailable }
        try Self.checkGitDirectory(path)
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    fileprivate static func localPath(_ path: String) -> String {
        #if os(macOS)
        // Foundation often spells /private/var/folders as /var/folders. Do not resolve arbitrary
        // user symlinks (which may point at an automounted share) while canonicalizing these aliases.
        if path.hasPrefix("/var/") || path.hasPrefix("/tmp/") || path.hasPrefix("/etc/") {
            return "/private" + path
        }
        #endif
        return path
    }

    static func overlapsMount(_ path: String, _ mount: String) -> Bool {
        let root = path.lowercased(), point = mount.lowercased()
        return point == "/" || root == point || root.hasPrefix(point + "/") || point.hasPrefix(root + "/")
    }

    #if os(macOS)
    private static func checkMounts(_ path: String) throws {
        // Consult cached mount metadata before opening the selection. Refuse nested shares too.
        let count = getfsstat(nil, 0, MNT_NOWAIT)
        guard count > 0 && count < 4096 else { throw RepositoryIssue.unavailable }
        var volumes = Array<statfs>(repeating: .init(), count: Int(count) + 8)
        let size = Int32(volumes.count * MemoryLayout<statfs>.stride)
        let found = getfsstat(&volumes, size, MNT_NOWAIT)
        guard found > 0 && found < volumes.count else { throw RepositoryIssue.unavailable }
        for volume in volumes.prefix(Int(found)) where volume.f_flags & UInt32(MNT_LOCAL) == 0 {
            let mount = withUnsafeBytes(of: volume.f_mntonname) {
                String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
            }
            if overlapsMount(path, mount) { throw RepositoryIssue.unsupported }
        }
    }
    #endif

    private static func identity(_ path: String) throws -> (UInt64, UInt64) {
        guard path.hasPrefix("/"), path != "/", !path.contains("\u{0}"),
              !path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }) else {
            throw RepositoryIssue.unsupported
        }
        #if os(macOS)
        // File Provider and iCloud placeholders may be faulted in by an ordinary local read.
        let lower = path.lowercased() + "/"
        guard !lower.contains("/library/cloudstorage/"), !lower.contains("/library/mobile documents/") else {
            throw RepositoryIssue.unsupported
        }
        try checkMounts(path)
        let flags = O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY
        #else
        let flags = O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        #endif
        let fd = open(path, flags)
        guard fd >= 0 else { throw RepositoryIssue.unavailable }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0 else { throw RepositoryIssue.unavailable }
        #if os(macOS)
        var volume = statfs()
        guard fstatfs(fd, &volume) == 0, volume.f_flags & UInt32(MNT_LOCAL) != 0 else {
            throw RepositoryIssue.unsupported
        }
        #endif
        return (UInt64(truncatingIfNeeded: info.st_dev), UInt64(info.st_ino))
    }

    // No parent search, linked worktree gitfiles, alternate object databases or symlinked metadata.
    private static func checkGitDirectory(_ path: String) throws {
        let git = path + "/.git/"
        guard kind(path + "/.git") == Int32(S_IFDIR), kind(git + "HEAD") == Int32(S_IFREG),
              kind(git + "objects") == Int32(S_IFDIR), kind(git + "refs") == Int32(S_IFDIR),
              ["info", "objects/info", "objects/pack", "refs/heads", "refs/remotes"].allSatisfy({
                  [nil, Int32(S_IFDIR)].contains(kind(git + $0))
              }),
              [nil, Int32(S_IFREG)].contains(kind(git + "config")),
              kind(git + "commondir") == nil, kind(git + "objects/info/alternates") == nil,
              kind(git + "objects/info/http-alternates") == nil else { throw RepositoryIssue.unsupported }
    }

    fileprivate static func kind(_ path: String) -> Int32? {
        var file = stat()
        guard lstat(path, &file) == 0 else { return errno == ENOENT ? nil : -1 }
        return Int32(file.st_mode) & Int32(S_IFMT)
    }

    /// Run off the main actor. A single deadline covers setup, both Git calls and output limits.
    public func read(timeout: TimeInterval = 3) throws -> RepositoryStatus {
        try Task.checkCancellation()
        guard timeout.isFinite, timeout > 0 else { throw RepositoryIssue.timeout }
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        let root = try validatedDirectory()
        let files = FileManager.default
        let scratch = URL(fileURLWithPath: Self.localPath(files.temporaryDirectory.path), isDirectory: true)
            .appendingPathComponent("Dockit-" + UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: scratch, withIntermediateDirectories: false,
                                  attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: scratch) }
        let reader = GitReader(root: root.path, scratch: scratch.path, deadline: deadline)
        let result = try reader.status()
        _ = try validatedDirectory()
        try Task.checkCancellation()
        guard ProcessInfo.processInfo.systemUptime < deadline else { throw RepositoryIssue.timeout }
        return result
    }
}

public struct RepositoryStatus: Equatable, Sendable {
    public private(set) var branch = ""
    public private(set) var changed = 0, staged = 0, conflicts = 0, untracked = 0
    public private(set) var ahead: Int?, behind: Int?

    public var payload: [String: Any] {
        var data: [String: Any] = ["branch": branch, "changed": changed, "staged": staged,
                                   "conflicts": conflicts, "untracked": untracked]
        if let ahead, let behind { data["ahead"] = ahead; data["behind"] = behind }
        return data
    }

    static func label(_ source: String) -> String {
        let excluded = CharacterSet.controlCharacters.union(.newlines)
        let scalars = source.unicodeScalars.prefix(100).filter { !excluded.contains($0) }
        return String(String.UnicodeScalarView(scalars))
    }

    /// git-status(1), porcelain v2 -z. Inspect only the type and XY bytes of path records.
    /// Untracked directories are collapsed. Conflicts have their own count.
    static func parse(_ bytes: Data) throws -> Self {
        guard bytes.last == 0 else { throw RepositoryIssue.unavailable }
        var sample = Self()
        for row in bytes.split(separator: 0) {
            switch row.first {
            case 35: // #
                let header = String(decoding: row, as: UTF8.self)
                if header.hasPrefix("# branch.head ") {
                    let head = String(header.dropFirst("# branch.head ".count))
                    sample.branch = head == "(detached)" ? "HEAD" : label(head)
                } else if header.hasPrefix("# branch.ab ") {
                    let pair = header.dropFirst("# branch.ab ".count).split(separator: " ")
                    if pair.count == 2, pair[0].first == "+", pair[1].first == "-",
                       let a = Int(pair[0].dropFirst()), let b = Int(pair[1].dropFirst()), a >= 0, b >= 0 {
                        sample.ahead = a
                        sample.behind = b
                    }
                }
            case 49: // 1 XY ... (--no-renames)
                guard row.count > 4 else { throw RepositoryIssue.unavailable }
                if row[row.startIndex + 2] != 46 { sample.staged += 1 }
                if row[row.startIndex + 3] != 46 { sample.changed += 1 }
            case 117: sample.conflicts += 1 // u
            case 63: sample.untracked += 1 // ?
            default: throw RepositoryIssue.unavailable
            }
        }
        guard !sample.branch.isEmpty else { throw RepositoryIssue.unavailable }
        return sample
    }
}

private struct GitReader {
    let root, scratch: String
    let deadline: TimeInterval
    private var source: String { root + "/.git/" }

    private func input(_ name: String, limit: Int) throws -> FileHandle {
        #if os(macOS)
        let flags = O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW_ANY
        #else
        let flags = O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW
        #endif
        let fd = open(source + name, flags)
        guard fd >= 0 else { throw RepositoryIssue.unavailable }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard fstat(fd, &info) == 0, Int32(info.st_mode) & Int32(S_IFMT) == Int32(S_IFREG),
              info.st_size <= limit else { throw RepositoryIssue.unsupported }
        return handle
    }

    private func readHead() throws -> Data {
        let head = try input("HEAD", limit: 4096)
        guard let contents = try head.read(upToCount: 4097), contents.count <= 4096 else {
            throw RepositoryIssue.unsupported
        }
        return contents
    }

    func status() throws -> RepositoryStatus {
        // A real repository's config can launch filter.*.clean/process even during status.
        // Give Git a private metadata directory without config, hooks, modules or remotes.
        let contents = try readHead()
        try contents.write(to: URL(fileURLWithPath: scratch + "/HEAD"))
        let files = FileManager.default
        try files.createDirectory(atPath: scratch + "/info", withIntermediateDirectories: false)
        for name in ["objects", "refs", "index", "packed-refs", "shallow", "info/exclude", "info/attributes"] {
            guard let kind = RepositoryRoot.kind(source + name) else { continue }
            guard kind == (name == "objects" || name == "refs" ? Int32(S_IFDIR) : Int32(S_IFREG)) else {
                throw RepositoryIssue.unsupported
            }
            try files.createSymbolicLink(atPath: scratch + "/" + name, withDestinationPath: source + name)
        }
        let config = try readSettings()
        let output = try run(["-c", "core.hooksPath=/dev/null", "-c", "core.fsmonitor=false",
                              "-c", "submodule.recurse=false", "status", "--porcelain=v2", "-z",
                              "--branch", "--ahead-behind", "--no-renames", "--ignore-submodules=all",
                              "--untracked-files=normal"], settings: config, limit: 4_194_304)
        // A branch switch during the scan could otherwise mix the previous HEAD and the new index.
        guard try readHead() == contents else { throw RepositoryIssue.unavailable }
        return try RepositoryStatus.parse(output)
    }

    // Ask Git to parse only the tracking map and built-in comparison flags. No URLs or includes.
    private func readSettings() throws -> [String: String] {
        guard RepositoryRoot.kind(source + "config") != nil else { return [:] }
        let allowed = #"^(branch\..*\.(remote|merge)|remote\..*\.fetch|core\.(filemode|ignorecase|precomposeunicode|symlinks|autocrlf|sparsecheckout)|extensions\..*)$"#
        let file = try input("config", limit: 1_048_576)
        let output = try run(["config", "--no-includes", "--file", "-", "--null", "--get-regexp", allowed],
                             stdin: file, limit: 65_536)
        var settings = [String: String](), count = 0
        for record in output.split(separator: 0) {
            let parts = record.split(separator: 10, maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, let key = String(bytes: parts[0], encoding: .utf8),
                  let value = String(bytes: parts[1], encoding: .utf8), count < 256 else {
                throw RepositoryIssue.unsupported
            }
            guard !key.hasPrefix("extensions."), key != "core.sparsecheckout" || value == "false" else {
                throw RepositoryIssue.unsupported
            }
            settings["GIT_CONFIG_KEY_\(count)"] = key
            settings["GIT_CONFIG_VALUE_\(count)"] = value
            count += 1
        }
        settings["GIT_CONFIG_COUNT"] = String(count)
        return settings
    }

    private func checkTime() throws {
        try Task.checkCancellation()
        guard ProcessInfo.processInfo.systemUptime < deadline else { throw RepositoryIssue.timeout }
    }

    private func run(_ arguments: [String], settings: [String: String] = [:],
                     stdin: FileHandle? = nil, limit: Int) throws -> Data {
        try checkTime()
        let process = Process(), pipe = Pipe()
        let args = ["--no-optional-locks", "--no-replace-objects"] + arguments
        #if os(macOS)
        // Use an installed Apple binary directly. The /usr/bin/git shim may prompt for a download.
        let candidates = ["/Library/Developer/CommandLineTools/usr/bin/git",
                          "/Applications/Xcode.app/Contents/Developer/usr/bin/git"]
        guard let selected = candidates.first(where: FileManager.default.isExecutableFile(atPath:)),
              let resolved = realpath(selected, nil) else {
            throw RepositoryIssue.unavailable
        }
        defer { free(resolved) }
        let git = String(cString: resolved)
        // Extra protection for symlinks changed during a scan. Paths are parameters, never profile text.
        let profile = """
        (version 1)
        (deny default)
        (import "system.sb")
        (allow process-exec (literal (param "GIT")))
        (allow file-read-metadata sysctl-read)
        (allow file-read* (subpath (param "ROOT")) (subpath (param "PRIVATE"))
          (subpath (param "TOOLS")) (subpath "/System") (subpath "/usr/lib")
          (subpath "/usr/share") (literal "/dev/null"))
        (deny process-fork network* file-write*)
        """
        let toolRoot = ((git as NSString).deletingLastPathComponent as NSString).deletingLastPathComponent
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
        process.arguments = ["-D", "ROOT=" + root, "-D", "PRIVATE=" + scratch, "-D", "GIT=" + git,
                             "-D", "TOOLS=" + toolRoot, "-p", profile, git] + args
        #else
        // Dockit itself only builds for macOS. Exercise the same isolated Git metadata in Linux tests.
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = args
        #endif
        process.currentDirectoryURL = URL(fileURLWithPath: scratch, isDirectory: true)
        process.environment = [
            "PATH": "/usr/bin:/bin", "HOME": "/dev/null", "LC_ALL": "C",
            "GIT_DIR": scratch, "GIT_WORK_TREE": root, "GIT_CONFIG_NOSYSTEM": "1",
            "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_ATTR_NOSYSTEM": "1", "GIT_NO_LAZY_FETCH": "1",
            "GIT_ALLOW_PROTOCOL": "", "GIT_TERMINAL_PROMPT": "0", "GIT_OPTIONAL_LOCKS": "0"
        ].merging(settings) { existing, _ in existing }
        process.standardInput = stdin ?? FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        try process.run()
        defer {
            if process.isRunning { _ = kill(process.processIdentifier, SIGKILL) }
            try? pipe.fileHandleForReading.close()
        }

        // Drain while running, including output larger than a pipe buffer. Never return partial counts.
        var data = Data(), buffer = [UInt8](repeating: 0, count: 16_384)
        var poller = pollfd(fd: pipe.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
        while true {
            try checkTime()
            let ready = poll(&poller, 1, 50)
            if ready == 0 || (ready < 0 && errno == EINTR) { continue }
            guard ready > 0 else { throw RepositoryIssue.unavailable }
            let size = read(poller.fd, &buffer, buffer.count)
            if size < 0 && errno == EINTR { continue }
            guard size >= 0, data.count + size <= limit else { throw RepositoryIssue.unsupported }
            if size == 0 { break }
            data.append(contentsOf: buffer.prefix(size))
        }
        while done.wait(timeout: .now() + .milliseconds(50)) == .timedOut { try checkTime() }
        guard process.terminationReason == .exit,
              process.terminationStatus == 0 || (stdin != nil && process.terminationStatus == 1 && data.isEmpty) else {
            throw RepositoryIssue.unavailable
        }
        return data
    }
}
