import AppKit
import DockitCore

@MainActor
enum Connectors {
    private static let hostName = "app.dockit.bridge"
    private static let origin = "chrome-extension://mgmgogagkphcmejclejnclciadcdkmcj/"
    private static let resources = Bundle.main.resourceURL!
    private static let host = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
        "Library/Application Support/Google/Chrome/NativeMessagingHosts/\(hostName).json")
    private static let executable = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/DockitTabs")
    static var registered: Bool {
        guard let data = try? Data(contentsOf:host),
              let json = try? JSONSerialization.jsonObject(with:data) as? [String:Any] else { return false }
        return json["path"] as? String == executable.path && json["allowed_origins"] as? [String] == [origin]
    }
    /// Install only on a local button click. An unpacked extension stays at a stable path across upgrades.
    static func prepareChrome() throws -> String {
        let fm = FileManager.default
        guard !executable.path.hasPrefix("/Volumes/"), !executable.path.contains("/AppTranslocation/"),
              fm.isExecutableFile(atPath:executable.path) else {
            return "请先将 Dockit 拖到「应用程序」并从那里重新打开。"
        }
        let dir = try DockitPaths.folder("Chrome")
        for name in ["manifest.json","worker.js","popup.html","popup.css","popup.js"] {
            let data = try Data(contentsOf:resources.appendingPathComponent("Chrome/\(name)"))
            try data.write(to:dir.appendingPathComponent(name),options:.atomic)
        }
        try fm.createDirectory(at:host.deletingLastPathComponent(),withIntermediateDirectories:true)
        let manifest: [String:Any] = ["name":hostName, "type":"stdio", "description":"Dockit",
            "path":executable.path,"allowed_origins":[origin]]
        try JSONSerialization.data(withJSONObject:manifest).write(to:host,options:.atomic)
        NSWorkspace.shared.activateFileViewerSelecting([dir])
        return "已选中扩展文件夹。在 Chrome 扩展页加载或点重新加载。"
    }
    static func revealPlugin() throws {
        let name = "Dockit-IntelliJ.zip"
        let file = try DockitPaths.folder("Plugins").appendingPathComponent(name)
        try Data(contentsOf:resources.appendingPathComponent(name)).write(to:file,options:.atomic)
        NSWorkspace.shared.activateFileViewerSelecting([file])
    }
    static func accessibility() {
        if !CGPreflightPostEventAccess() { _ = CGRequestPostEventAccess() }
        NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
}

