// Adapted from Ripcu/OpenDock, copyright (c) 2026 Ripcu.
// MIT license reproduced in THIRD_PARTY_NOTICES.md.
import Foundation

enum NativeDock {
    static var report: (String) -> Void = { _ in }
    private static let saved = "nativeDock.saved"

    private static var watchdog: Process?
    private(set) static var ownsReplacement = false
    private static let owner = "nativeDock.owner"

    /// A previous abnormal exit may have left a saved Dock configuration.
    static func recover() {
        if UserDefaults.standard.dictionary(forKey: saved) != nil { apply(false) }
    }

    static func apply(_ replace: Bool) {
        let d = UserDefaults.standard
        let dock = UserDefaults(suiteName: "com.apple.dock")
        if replace {
            guard !ownsReplacement else { return }
            if d.dictionary(forKey: saved) == nil {
                d.set(["autohide": dock?.bool(forKey: "autohide") ?? false,
                       "delay": dock?.object(forKey: "autohide-delay") as? Double ?? -1], forKey: saved)
            }
            guard let original = d.dictionary(forKey: saved), startWatchdog(original) else {
                report("无法启动恢复进程，已保留系统程序坞。")
                return
            }
            guard run(["write", "com.apple.dock", "autohide", "-bool", "true"]),
                  run(["write", "com.apple.dock", "autohide-delay", "-float", "1000"]) else {
                apply(false)
                report("无法替换系统程序坞。")
                return
            }
            ownsReplacement = true
        } else {
            guard let original = d.dictionary(forKey: saved) else { return }
            let restored = run(["write", "com.apple.dock", "autohide", "-bool", (original["autohide"] as? Bool ?? false) ? "true" : "false"])
            let delay = original["delay"] as? Double ?? -1
            let restoredDelay = delay >= 0
                ? run(["write", "com.apple.dock", "autohide-delay", "-float", String(delay)])
                : (dock?.object(forKey: "autohide-delay") == nil || run(["delete", "com.apple.dock", "autohide-delay"]))
            guard restored && restoredDelay else {
                report("恢复系统程序坞失败，请从 Dockit 菜单重试。")
                return
            }
            watchdog?.terminate(); watchdog = nil
            ownsReplacement = false
            d.removeObject(forKey: saved)
            d.removeObject(forKey: owner)
            d.synchronize()
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        process.arguments = ["Dock"]
        do { try process.run(); process.waitUntilExit() }
        catch { report("无法重新启动系统程序坞。") }
    }

    static let recoveryScript = """
        while kill -0 "$1" 2>/dev/null; do sleep 2; done
        [ "$(/usr/bin/defaults read "$4" nativeDock.owner 2>/dev/null)" = "$1" ] || exit 0
        /usr/bin/defaults write com.apple.dock autohide -bool "$2" || exit 1
        if [ "$3" = "-1.0" ]; then
            /usr/bin/defaults delete com.apple.dock autohide-delay 2>/dev/null
        else
            /usr/bin/defaults write com.apple.dock autohide-delay -float "$3" || exit 1
        fi
        /usr/bin/killall Dock 2>/dev/null
        /usr/bin/defaults delete "$4" nativeDock.saved
        /usr/bin/defaults delete "$4" nativeDock.owner
        """

    /// Independent process survives a crash or SIGKILL, restoring only its owner's settings.
    private static func startWatchdog(_ original: [String: Any]) -> Bool {
        guard let domain = Bundle.main.bundleIdentifier else { return false }
        let pid = String(ProcessInfo.processInfo.processIdentifier)
        UserDefaults.standard.set(pid, forKey: owner)
        UserDefaults.standard.synchronize()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", recoveryScript, "Dockit recovery", pid,
                             (original["autohide"] as? Bool ?? false) ? "true" : "false",
                             String(original["delay"] as? Double ?? -1), domain]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run(); watchdog = process; return true }
        catch { return false }
    }

    @discardableResult private static func run(_ args: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        process.arguments = args
        process.standardError = FileHandle.nullDevice
        do { try process.run(); process.waitUntilExit(); return process.terminationStatus == 0 }
        catch { return false }
    }

    /// Apps pinned in the macOS Dock, Finder first (same order as the real Dock).
    static func pinnedApps() -> [String] {
        let items = UserDefaults(suiteName: "com.apple.dock")?.array(forKey: "persistent-apps") as? [[String: Any]] ?? []
        let paths = items.compactMap { item -> String? in
            guard let tile = item["tile-data"] as? [String: Any], let file = tile["file-data"] as? [String: Any],
                  let s = file["_CFURLString"] as? String else { return nil }
            return (URL(string: s)?.path ?? s).removingPercentEncoding
        }
        return ["/System/Library/CoreServices/Finder.app"] + paths.filter { FileManager.default.fileExists(atPath: $0) }
    }
}
