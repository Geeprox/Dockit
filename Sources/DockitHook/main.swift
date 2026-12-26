import Foundation
import DockitCore

// This helper never participates in permission decisions. No output, no command
// execution and a successful exit even when input or the local store is unavailable.
private func run() throws {
    guard CommandLine.arguments.count == 2,
          let source = AgentEventStore.Source(rawValue: CommandLine.arguments[1]) else { return }
    var data = Data()
    let limit = AgentEventStore.inputLimit
    while let chunk = try FileHandle.standardInput.read(upToCount: limit + 1 - data.count), !chunk.isEmpty {
        data.append(chunk)
        guard data.count <= limit else { return }
    }
    try AgentEventStore().receive(data, from: source)
}

try? run()
