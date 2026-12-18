import Foundation

/// Appends what the app detects to Documents/events.jsonl (one JSON object per line).
/// Used for testing on a real phone: the file can be copied off the device and compared
/// against the sounds that were played.
final class EventRecorder {
    static let shared = EventRecorder()

    private let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("events.jsonl")
    private let queue = DispatchQueue(label: "whistlecounter.events")

    func clear() {
        queue.async { try? FileManager.default.removeItem(at: self.url) }
    }

    func record(_ type: String, _ fields: [String: Any] = [:]) {
        var entry = fields
        entry["type"] = type
        entry["t"] = (Date().timeIntervalSince1970 * 1000).rounded() / 1000
        queue.async {
            guard var line = try? JSONSerialization.data(withJSONObject: entry, options: [.sortedKeys]) else { return }
            line.append(0x0A)
            if let handle = try? FileHandle(forWritingTo: self.url) {
                handle.seekToEndOfFile()
                handle.write(line)
                try? handle.close()
            } else {
                try? line.write(to: self.url)
            }
        }
    }
}
