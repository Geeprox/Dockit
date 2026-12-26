import Foundation
import DockitCore

// Chrome's native messaging transport uses a little-endian 32-bit frame size.
let input = FileHandle.standardInput
let output = FileHandle.standardOutput
func take(_ size: Int) -> Data? {
    var data = Data()
    while data.count < size {
        let part = input.readData(ofLength: size - data.count)
        if part.isEmpty { return nil }
        data.append(part)
    }
    return data
}
let folder = try DockitPaths.folder("Browser")
let request = folder.appendingPathComponent("focus.json")
let state = folder.appendingPathComponent("state.json")
while let prefix = take(4) {
    let length = prefix.withUnsafeBytes { Int($0.loadUnaligned(as: UInt32.self).littleEndian) }
    guard length > 0, length < 65536, let data = take(length),
          let tabs = try? JSONDecoder().decode([Tab].self, from: data) else { break }
    let snapshot = Snapshot(tabs)
    try JSONEncoder().encode(snapshot).write(to: state, options: .atomic)
    var response = [String: Any]()
    if let content = try? Data(contentsOf: request) {
        try? FileManager.default.removeItem(at: request)
        if let job = try? JSONDecoder().decode(Snapshot.self, from: content),
           abs(job.time.timeIntervalSinceNow) < 15, let first = job.tabs.first, snapshot.tabs.contains(where: { $0.id == first.id && $0.title == first.title }) {
            response["focus"] = first.id
            response["title"] = first.title
        }
    }
    let payload = try JSONSerialization.data(withJSONObject:response)
    var n = UInt32(payload.count).littleEndian
    withUnsafeBytes(of: &n) { output.write(Data($0)) }
    output.write(payload)
}
