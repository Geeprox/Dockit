// swift-tools-version: 5.10
import PackageDescription

var targets: [Target] = [
    .target(name: "DockitCore"),
    .executableTarget(name: "DockitTabs", dependencies: ["DockitCore"]),
    .testTarget(name: "DockitCoreTests", dependencies: ["DockitCore"])
]
#if os(macOS)
targets.append(.executableTarget(name: "DockitHook", dependencies: ["DockitCore"]))
targets.append(.executableTarget(name: "Dockit", dependencies: ["DockitCore"]))
#endif
let package = Package(name: "Dockit", platforms: [.macOS(.v14)], targets: targets)
