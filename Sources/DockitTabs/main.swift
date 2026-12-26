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
let connection = UUID()
struct Ack: Codable { let ticket: UUID; let ok: Bool }
var pending: UUID?
while let prefix = take(4) {
    let length = prefix.withUnsafeBytes { Int($0.loadUnaligned(as: UInt32.self).littleEndian) }
    guard length > 0, length < 65536, let data = take(length) else { break }
    if let ack = try? JSONDecoder().decode(Ack.self, from:data) {
        if ack.ticket == pending {
            try JSONEncoder().encode(ack).write(to:folder.appendingPathComponent("receipt.json"), options:.atomic)
            pending = nil
        }
        continue
    }
    guard let tabs = try? JSONDecoder().decode([Tab].self, from:data) else { break }
    let snapshot = Snapshot(tabs,connection:connection)
    try JSONEncoder().encode(snapshot).write(to: state, options: .atomic)
    var response = [String: Any]()
    if let content = try? Data(contentsOf:request),
       let job = try? JSONDecoder().decode(Snapshot.self,from:content), job.connection == connection {
        try? FileManager.default.removeItem(at:request)
        if abs(job.time.timeIntervalSinceNow) < 6, let ticket = job.request, let first = job.tabs.first,
           snapshot.tabs.contains(where: { $0.id == first.id && $0.title == first.title }) {
            pending = ticket
            response = ["focus":first.id, "title":first.title, "ticket":ticket.uuidString]
        }
    }
    let payload = try JSONSerialization.data(withJSONObject:response)
    var n = UInt32(payload.count).littleEndian
    withUnsafeBytes(of: &n) { output.write(Data($0)) }
    output.write(payload)
}
