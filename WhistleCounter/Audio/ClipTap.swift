import AVFoundation

/// Keeps the last 12 seconds of mic audio while sound clips are on, so a clip can start a few
/// seconds before the moment a sound was recognised. Holds nothing at all while clips are off.
///
/// `append` runs on the pipeline's audio queue and `capture` on the main actor, so the ring
/// is guarded by a lock.
final class ClipTap: @unchecked Sendable {
    static let keepSeconds: Double = 12

    private let lock = NSLock()
    private var enabled = false
    private var ring: AudioRingBuffer?
    private var sampleRate: Double = 0
    /// Bumped whenever a new ring starts, since its positions restart from zero.
    private var generation = 0
    private let waitQueue = DispatchQueue(label: "whistlecounter.cliptap", qos: .utility)

    /// Turning clips off frees the buffer straight away.
    func setEnabled(_ on: Bool) {
        lock.withLock {
            enabled = on
            if !on { ring = nil }
        }
    }

    /// Called with each mic buffer. Uses the first channel, like the rest of the pipeline.
    func append(_ buffer: AVAudioPCMBuffer) {
        guard let channel = buffer.floatChannelData?[0] else { return }
        let rate = buffer.format.sampleRate
        lock.withLock {
            guard enabled else { return }
            if ring == nil || sampleRate != rate {
                sampleRate = rate
                ring = AudioRingBuffer(capacity: Int(rate * Self.keepSeconds))
                generation += 1
            }
            ring?.append(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
        }
    }

    /// Marks this moment, waits `after` seconds, then hands back the audio from `before`
    /// seconds earlier to `after` seconds later (shorter if listening stopped meanwhile).
    /// `done` runs on a background queue; it gets no samples if clips were off.
    func capture(before: Double, after: Double, done: @escaping @Sendable ([Float], Double) -> Void) {
        let mark: (position: Int64, rate: Double, generation: Int)? = lock.withLock {
            guard let ring, enabled else { return nil }
            return (ring.written, sampleRate, generation)
        }
        guard let mark else { return done([], 0) }
        waitQueue.asyncAfter(deadline: .now() + after) {
            let samples: [Float] = self.lock.withLock {
                guard let ring = self.ring, self.generation == mark.generation else { return [] }
                return ring.samples(from: mark.position - Int64(before * mark.rate),
                                    to: mark.position + Int64(after * mark.rate))
            }
            done(samples, mark.rate)
        }
    }
}
