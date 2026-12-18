import Foundation

/// AudioPipeline's hook for taught sounds: listens for them in each FFT frame, and records
/// frames for teaching when asked. `process` runs on the pipeline's queue; the other methods
/// are called from the main actor, so everything is behind one lock (held for microseconds).
final class TeachTap: @unchecked Sendable {
    private struct Capture {
        var clip: CapturedClip
        let maxFrames: Int
        let completion: @MainActor (CapturedClip) -> Void
    }

    private let lock = NSLock()
    private var models: [TaughtSoundModel] = []
    private var detector = TaughtSoundDetector()
    private var featurizer: FrameFeaturizer?
    private var pairer = FramePairer()
    private var capture: Capture?

    /// Replaces the sounds being listened for.
    func update(models: [TaughtSoundModel]) {
        lock.lock()
        defer { lock.unlock() }
        self.models = models
        detector = TaughtSoundDetector(models: models, frameSeconds: detector.frameSeconds)
    }

    /// Starts recording frames. `completion` runs on the main actor after `maxSeconds`, or
    /// sooner when `endCapture()` is called. A capture already running is ended first.
    func beginCapture(maxSeconds: Double, completion: @escaping @MainActor (CapturedClip) -> Void) {
        endCapture()
        lock.lock()
        defer { lock.unlock() }
        // The real frame length is known from the first frame; 48 kHz is the phone's usual rate.
        let frameSeconds = 1024.0 / 48_000
        capture = Capture(clip: CapturedClip(frameSeconds: frameSeconds),
                          maxFrames: Int(maxSeconds / frameSeconds), completion: completion)
    }

    func endCapture() {
        lock.lock()
        let finished = capture
        capture = nil
        lock.unlock()
        if let finished { deliver(finished) }
    }

    var isCapturing: Bool {
        lock.lock()
        defer { lock.unlock() }
        return capture != nil
    }

    /// Pipeline queue only. Returns the ids of taught sounds heard as of this frame.
    func process(power: [Float], frame: SpectrumFrame, sampleRate: Double, fftSize: Int) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        // Nothing taught and nothing being recorded: skip the work entirely.
        guard capture != nil || !models.isEmpty else { return [] }
        let featurizer = currentFeaturizer(fftSize: fftSize, sampleRate: sampleRate)
        let clipFrame = featurizer.frame(power: power, spectrum: frame)
        record(clipFrame, frameSeconds: Double(fftSize / 2) / sampleRate)

        guard !models.isEmpty, let feature = pairer.add(clipFrame) else { return [] }
        return detector.feed(feature).filter(\.fired).map(\.soundID)
    }

    /// Call with the lock held.
    private func record(_ frame: ClipFrame, frameSeconds: Double) {
        guard var current = capture else { return }
        current.clip.frameSeconds = frameSeconds
        current.clip.frames.append(frame)
        if current.clip.frames.count >= current.maxFrames {
            capture = nil
            deliver(current)
        } else {
            capture = current
        }
    }

    /// Call with the lock held. Rebuilds the filterbank (and the detector's timing) when the
    /// microphone's format changes, e.g. after switching to a Bluetooth headset.
    private func currentFeaturizer(fftSize: Int, sampleRate: Double) -> FrameFeaturizer {
        if let featurizer, featurizer.filterbank.fftSize == fftSize, featurizer.filterbank.sampleRate == sampleRate {
            return featurizer
        }
        let fresh = FrameFeaturizer(fftSize: fftSize, sampleRate: sampleRate)
        featurizer = fresh
        pairer.reset()
        detector = TaughtSoundDetector(models: models, frameSeconds: Double(fftSize) / sampleRate)
        return fresh
    }

    private func deliver(_ capture: Capture) {
        let clip = capture.clip
        let completion = capture.completion
        DispatchQueue.main.async {
            MainActor.assumeIsolated { completion(clip) }
        }
    }
}
