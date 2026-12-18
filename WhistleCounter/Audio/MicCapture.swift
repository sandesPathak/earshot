import AVFoundation

/// The microphone: audio session, engine and tap. Restarts itself after phone calls,
/// Siri, or route changes, and reports if it can't.
@MainActor
final class MicCapture {
    var onFailedToResume: ((String) -> Void)?
    var onResumed: ((String) -> Void)?

    private let engine = AVAudioEngine()
    private let pipeline: AudioPipeline
    private var running = false
    private var observers: [NSObjectProtocol] = []

    init(pipeline: AudioPipeline) {
        self.pipeline = pipeline
        observeAudioSystem()
    }

    func start() throws {
        try configureSession()
        try startEngine()
        running = true
    }

    func stop() {
        running = false
        stopEngine()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func configureSession() throws {
        let session = AVAudioSession.sharedInstance()
        // .measurement turns off the mic's automatic gain and noise suppression,
        // which would otherwise flatten a steady whistle into "background".
        try session.setCategory(.playAndRecord, mode: .measurement,
                                options: [.defaultToSpeaker, .mixWithOthers, .allowBluetoothA2DP])
        try session.setActive(true)
    }

    private func startEngine() throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw NSError(domain: "WhistleCounter", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "No microphone input available."])
        }
        try pipeline.prepare(format: format)
        input.removeTap(onBus: 0)
        Self.installTap(on: input, format: format, pipeline: pipeline)
        engine.prepare()
        try engine.start()
    }

    /// Kept nonisolated so the tap closure is not tied to the main actor (it runs on the audio thread).
    nonisolated private static func installTap(on input: AVAudioInputNode, format: AVAudioFormat,
                                               pipeline: AudioPipeline) {
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, time in
            pipeline.ingest(buffer, at: time)
        }
    }

    private func stopEngine() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }

    private func restart(reason: String) {
        guard running else { return }
        stopEngine()
        do {
            try configureSession()
            try startEngine()
            onResumed?(reason)
        } catch {
            running = false
            onFailedToResume?(reason)
        }
    }

    private func observeAudioSystem() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification,
                                            object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let ended = raw.flatMap(AVAudioSession.InterruptionType.init) == .ended
            MainActor.assumeIsolated {
                if ended { self?.restart(reason: "an interruption") }
            }
        })
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange,
                                            object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.restart(reason: "an audio change") }
        })
    }
}
