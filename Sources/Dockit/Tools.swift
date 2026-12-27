import AppKit
import Security
import DockitCore

enum KeyVault {
    private static func base(_ service: String) -> [String: Any] { [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "app.dockit.dock." + service,
        kSecAttrAccount as String: "default"
    ] }
    static func read(service: String = "openai") -> String? {
        var q = base(service)
        q[kSecReturnData as String] = true
        var output: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &output) == errSecSuccess,
              let data = output as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func save(_ value: String, service: String = "openai") -> Bool {
        let base = base(service)
        let attrs: [String: Any] = [kSecValueData as String: Data(value.utf8),
          kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let status = SecItemUpdate(base as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            return SecItemAdd(base.merging(attrs) { _,v in v } as CFDictionary, nil) == errSecSuccess
        }
        return status == errSecSuccess
    }
    static func remove(service: String = "openai") -> Bool {
        let base = base(service)
        let status = SecItemDelete(base as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}

enum Probes {
    static func processes() -> String? {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-axo", "pid=,ppid=,%cpu=,rss=,comm="]
        p.environment = ["LC_ALL":"C"]
        p.standardOutput = pipe
        do { try p.run() } catch { return nil }
        let result = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 ? String(data:result,encoding:.utf8) : nil
    }
    static func memory() -> Double? {
        var vm = vm_statistics64()
        var size = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let status = withUnsafeMutablePointer(to: &vm) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &size)
            }
        }
        guard status == KERN_SUCCESS else { return nil }
        let used = Double(vm.active_count) + Double(vm.wire_count) + Double(vm.compressor_page_count)
        return min(100,100 * used * Double(vm_kernel_page_size) / Double(ProcessInfo.processInfo.physicalMemory))
    }
    static func widgets() -> [[String: Any]] {
        let fm = FileManager.default
        guard let dir = try? DockitPaths.folder("Widgets"),
              let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]) else { return [] }
        return files.sorted { $0.lastPathComponent < $1.lastPathComponent }.filter { $0.pathExtension == "json" }.prefix(16).compactMap { file -> [String: Any]? in
            guard let meta = try? file.resourceValues(forKeys: [.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]),
                  meta.isRegularFile == true, meta.isSymbolicLink == false, (meta.fileSize ?? 0) <= 16384,
                  let data = try? Data(contentsOf:file), let item = Widget.parse(data),
                  item.id == file.deletingPathExtension().lastPathComponent, let clean = try? JSONEncoder().encode(item) else { return nil }
            return try? JSONSerialization.jsonObject(with:clean) as? [String:Any]
        }
    }
}

@MainActor
final class Applications {
    static let known = ["com.apple.finder":"finder","com.apple.Safari":"safari","com.apple.MobileSMS":"messages",
                         "com.google.Chrome":"chrome","com.figma.Desktop":"figma","com.openai.codex":"codex",
                         "com.apple.ActivityMonitor":"monitor","com.jetbrains.intellij":"idea","com.jetbrains.intellij.ce":"idea"]
    var urls: [String: URL] = [:]
    var live: [String: NSRunningApplication] = [:]
    var names: [String: String] = [:]
    var apps: [Int: (String, String)] = [:]
    var instances: [String:String] = [:]
    private var delivered = Set<String>()
    private let workspace = NSWorkspace.shared
    private func id(_ bundle: String) -> String {
        Self.key(for: bundle)
    }
    func collect() -> [String: Any] {
        live.removeAll(); apps.removeAll(); names.removeAll(); urls.removeAll()
        for (bundle,key) in Self.known.sorted(by: { $0.key < $1.key }) where urls[key] == nil {
            urls[key] = workspace.urlForApplication(withBundleIdentifier:bundle)
        }
        // Keep the existing run.* identity so pins and learned pairs survive upgrades.
        for bundle in ["com.qoder.app", "com.qoder.ide", "com.qoder.Qoder", "com.alibaba.DingTalkMac", "com.alibaba.AliDing", "com.apple.Notes", "com.apple.reminders", "dev.warp.Warp-Stable"] {
            urls[id(bundle)] = workspace.urlForApplication(withBundleIdentifier: bundle)
        }
        let additional = UserDefaults.standard.stringArray(forKey:"pinned") ?? []
        var pinned = [String]()
        for path in additional + NativeDock.pinnedApps() {
            let url = URL(fileURLWithPath:path)
            guard let bundle = Bundle(url:url)?.bundleIdentifier, bundle != Bundle.main.bundleIdentifier else { continue }
            let key = id(bundle)
            if !pinned.contains(key) { pinned.append(key) }
            urls[key] = url
            names[key] = fmName(url)
        }
        var processes = [String:[String]]()
        for app in workspace.runningApplications.filter({ $0.activationPolicy == .regular && $0.processIdentifier != getpid() }) {
            guard let bundle = app.bundleIdentifier, let url = app.bundleURL, let name = app.localizedName else { continue }
            let key = id(bundle)
            if live[key] == nil || app.isActive {
                urls[key] = url; names[key] = name; live[key] = app
            }
            apps[Int(app.processIdentifier)] = (key, name)
            processes[key, default: []].append("\(app.processIdentifier)-\(app.launchDate?.timeIntervalSince1970 ?? 0)")
        }
        instances = processes.mapValues { $0.sorted().joined(separator: ",") }
        var newIcons = [String:String]()
        for (key,url) in urls where !delivered.contains(key) {
            let image = workspace.icon(forFile:url.path)
            var rect = NSRect(x:0,y:0,width:160,height:160)
            if let cg = image.cgImage(forProposedRect:&rect,context:nil,hints:nil),
               let png = NSBitmapImageRep(cgImage:cg).representation(using:.png,properties:[:]) {
                let encoded = "data:image/png;base64," + png.base64EncodedString()
                newIcons[key] = encoded; delivered.insert(key)
            }
        }
        let discover = urls.keys.filter { isQoder($0) || isDing($0) }.sorted()
        for key in discover where names[key] == nil { if let url = urls[key] { names[key] = fmName(url) } }
        let extra = (pinned + Set(Array(live.keys) + discover).filter { !pinned.contains($0) }.sorted()).filter { $0.hasPrefix("run.") || $0 == "monitor" }
        return ["art":newIcons,"running":live.keys.sorted(),"installed":urls.keys.sorted(),
                "apps":extra.map { ["id":$0,"name":names[$0] ?? $0, "pinned":pinned.contains($0)] as [String:Any] }]
    }
    func isQoder(_ key: String) -> Bool {
        guard let url = urls[key], let id = Bundle(url: url)?.bundleIdentifier?.lowercased() else { return false }
        return ["com.qoder.app","com.qoder.qoder","com.qoder.ide","com.qoder"].contains(id) ||
            (id.hasPrefix("com.qoder.") && url.lastPathComponent.lowercased() == "qoder.app")
    }
    func isDing(_ key: String) -> Bool {
        guard let url = urls[key], let id = Bundle(url: url)?.bundleIdentifier?.lowercased() else { return false }
        return id == "com.alibaba.dingtalkmac" || id == "com.alibaba.aliding" || id.hasPrefix("com.alibaba.dingtalkmac.") ||
            (id.hasPrefix("com.alibaba.") && ["钉钉","阿里钉","DingTalk","DingTalkMac","AliDing"].contains(names[key] ?? fmName(url)))
    }
    func fmName(_ url:URL) -> String { (FileManager.default.displayName(atPath:url.path) as NSString).deletingPathExtension }
    func activate(_ key:String) {
        if key == "folder" {
            if let url = FileManager.default.urls(for:.downloadsDirectory,in:.userDomainMask).first { workspace.open(url) }
        } else if key == "trash" {
            workspace.open(URL(fileURLWithPath:NSHomeDirectory()).appendingPathComponent(".Trash"))
        } else if let app = live[key] {
            app.unhide()
            if let url = urls[key] { workspace.openApplication(at:url,configuration:.init(),completionHandler:nil) }
            else { app.activate(options:[.activateAllWindows]) }
        } else if let url = urls[key] {
            workspace.openApplication(at:url,configuration:.init(),completionHandler:nil)
        } else { NSSound.beep() }
    }
}

// A click requests names only. Keep paths in the native process and never execute a downloaded file.
enum RecentDownloads {
    static func list() -> [URL]? {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.addedToDirectoryDateKey, .contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey]
        guard let dir = fm.urls(for:.downloadsDirectory, in:.userDomainMask).first,
              let files = try? fm.contentsOfDirectory(at:dir, includingPropertiesForKeys:Array(keys), options:.skipsHiddenFiles)
        else { return nil }
        let dated = files.compactMap { url -> (URL,Date)? in
            guard !["crdownload","part","download"].contains(url.pathExtension.lowercased()),
                  let m = try? url.resourceValues(forKeys: keys),
                  m.isRegularFile == true, m.isSymbolicLink == false else { return nil }
            return (url,m.addedToDirectoryDate ?? m.contentModificationDate ?? .distantPast)
        }
        return dated.sorted { $0.1 > $1.1 }.prefix(5).map { $0.0 }
    }
}
