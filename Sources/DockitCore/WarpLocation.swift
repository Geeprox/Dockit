import Foundation
#if os(macOS)
import Darwin
#else
import Glibc
#endif

/// An explicitly selected directory. Only the local preferences store gets the Codable form.
public struct WarpLocation: Codable, Sendable, Equatable {
    public enum Destination: Sendable { case finder, tab, window }

    public let id: UUID
    private let path: String
    private let identity: Identity

    private struct Identity: Codable, Sendable, Equatable {
        let device, inode: UInt64
        #if os(macOS)
        let createdSeconds, createdNanoseconds: Int64
        #endif
    }

    public init?(selecting directory: URL) {
        guard let path = Self.localPath(directory), let identity = Self.inspect(path) else { return nil }
        self.id = UUID()
        self.path = path
        self.identity = identity
    }

    /// Gate the bundle location before looking up any application resources.
    /// Signature and bundle identifier checks still belong to the native caller.
    public static func canCheckApplication(at url: URL) -> Bool {
        guard let path = localPath(url), url.pathExtension.lowercased() == "app" else { return false }
        return inspect(path, application: true) != nil
    }

    private static func localPath(_ directory: URL) -> String? {
        guard directory.isFileURL, directory.baseURL == nil,
              (directory.host ?? "").isEmpty || directory.host == "localhost",
              directory.port == nil, directory.user == nil, directory.password == nil,
              directory.query == nil, directory.fragment == nil,
              let components = URLComponents(url: directory, resolvingAgainstBaseURL: false),
              !components.percentEncodedPath.lowercased().contains("%2f") else { return nil }
        return DockitPaths.localPath(directory.path)
    }

    public var available: Bool { Self.inspect(path) == identity }

    /// No paths or deep links are dispatched to the web view.
    public func payload(available: Bool) -> [String: Any] {
        let leaf = (path as NSString).lastPathComponent
        let printable = leaf.unicodeScalars.prefix(80).filter { !CharacterSet.controlCharacters.contains($0) }
        return ["id": id.uuidString, "name": String(String.UnicodeScalarView(printable)), "available": available]
    }

    /// The URI has one percent-encoded query value. In particular '+' must not decode as a space.
    /// https://docs.warp.dev/terminal/more-features/uri-scheme/
    public func target(_ destination: Destination) -> URL? {
        guard available else { return nil }
        if destination == .finder { return URL(fileURLWithPath: path, isDirectory: true) }
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        guard let encoded = path.addingPercentEncoding(withAllowedCharacters: unreserved) else { return nil }
        var link = URLComponents()
        link.scheme = "warp"
        link.host = "action"
        link.path = destination == .window ? "/new_window" : "/new_tab"
        link.percentEncodedQueryItems = [URLQueryItem(name: "path", value: encoded)]
        return link.url
    }

    private static func inspect(_ path: String, application: Bool = false) -> Identity? {
        guard path.hasPrefix("/"), !path.hasPrefix("//"), path != "/",
              !path.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 || CharacterSet.newlines.contains($0) }),
              !path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }),
              application || (path as NSString).pathExtension.lowercased() != "app" else { return nil }
        #if os(macOS)
        guard localMount(path) else { return nil }
        let fd = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY)
        guard fd >= 0 else { return nil }
        #else
        // O_NOFOLLOW_ANY is Darwin-specific. Walk components in the portable test target.
        let flags = O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        var fd = open("/", flags)
        guard fd >= 0 else { return nil }
        for component in path.split(separator: "/") {
            let next = openat(fd, String(component), flags)
            close(fd)
            guard next >= 0 else { return nil }
            fd = next
        }
        #endif
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0 else { return nil }
        let device = UInt64(truncatingIfNeeded: info.st_dev), inode = UInt64(info.st_ino)
        #if os(macOS)
        var volume = statfs()
        guard fstatfs(fd, &volume) == 0, volume.f_flags & UInt32(MNT_LOCAL) != 0 else { return nil }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        guard let values = try? directory.resourceValues(forKeys: [.isPackageKey, .isAliasFileKey, .isUbiquitousItemKey]),
              application || values.isPackage != true, values.isAliasFile != true,
              values.isUbiquitousItem != true else { return nil }
        let created = info.st_birthtimespec
        return Identity(device: device, inode: inode, createdSeconds: Int64(created.tv_sec),
                        createdNanoseconds: Int64(created.tv_nsec))
        #else
        return Identity(device: device, inode: inode)
        #endif
    }

    #if os(macOS)
    private static func localMount(_ path: String) -> Bool {
        // Do not attempt to open a known network mount or hydrate a cloud placeholder.
        let prefix = path.lowercased() + "/"
        guard !prefix.contains("/library/cloudstorage/"), !prefix.contains("/library/mobile documents/") else {
            return false
        }
        let count = getfsstat(nil, 0, MNT_NOWAIT)
        guard count > 0 && count < 4096 else { return false }
        var mounts = Array<statfs>(repeating: .init(), count: Int(count) + 8)
        let bytes = Int32(mounts.count * MemoryLayout<statfs>.stride)
        let found = getfsstat(&mounts, bytes, MNT_NOWAIT)
        guard found > 0 && found < mounts.count else { return false }
        for volume in mounts.prefix(Int(found)) where volume.f_flags & UInt32(MNT_LOCAL) == 0 {
            let point = withUnsafeBytes(of: volume.f_mntonname) {
                String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
            }
            if point == "/" || prefix.hasPrefix(point.lowercased() + "/") { return false }
        }
        return true
    }
    #endif
}
