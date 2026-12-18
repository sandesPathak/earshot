import Foundation

/// The last few seconds of mono audio, overwritten in a circle.
///
/// Samples are addressed by their absolute position in the stream (0 = first sample ever
/// written), so a caller can mark "now", wait, and later ask for the audio around that mark.
struct AudioRingBuffer {
    let capacity: Int
    /// How many samples have ever been written. The newest sample is at `written - 1`.
    private(set) var written: Int64 = 0
    private var storage: [Float]

    init(capacity: Int) {
        precondition(capacity > 0, "capacity must be positive")
        self.capacity = capacity
        storage = [Float](repeating: 0, count: capacity)
    }

    /// The oldest position still held.
    var oldestAvailable: Int64 { max(0, written - Int64(capacity)) }

    mutating func append(_ samples: UnsafeBufferPointer<Float>) {
        // Only the last `capacity` samples of a long write can survive.
        let skipped = max(0, samples.count - capacity)
        var position = Int((written + Int64(skipped)) % Int64(capacity))
        for sample in samples[skipped...] {
            storage[position] = sample
            position += 1
            if position == capacity { position = 0 }
        }
        written += Int64(samples.count)
    }

    mutating func append(_ samples: [Float]) {
        samples.withUnsafeBufferPointer { append($0) }
    }

    /// The samples from `start` up to (not including) `end`, trimmed to what is still held.
    /// Returns an empty array when none of that range is available.
    func samples(from start: Int64, to end: Int64) -> [Float] {
        let first = max(start, oldestAvailable)
        let last = min(end, written)
        guard first < last else { return [] }
        var result: [Float] = []
        result.reserveCapacity(Int(last - first))
        for position in first..<last {
            result.append(storage[Int(position % Int64(capacity))])
        }
        return result
    }
}
