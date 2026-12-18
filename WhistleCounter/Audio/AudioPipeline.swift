import AVFoundation
import SoundAnalysis

struct LevelReading: Equatable {
    var bandDb: Float = -120
    var floorDb: Float = -120
    var thresholdDb: Float = -105
    var peakHz: Float = 0
    var isWhistling = false
    var totalDb: Float = -120
    var source: SoundSource = .unknown
    var bassToMidDb: Float?
    /// The loudest `totalDb` since the last reading, so short sounds aren't missed between readings.
    var peakTotalDb: Float = -120
}

struct HeardSound: Identifiable, Equatable {
    let label: String
    let confidence: Double
    var id: String { label }
}

/// Runs off the main thread: takes mic buffers, runs the whistle detector and Apple's
/// sound classifier, and reports results back on the main actor.
final class AudioPipeline: NSObject, SNResultsObserving, @unchecked Sendable {
    /// The whistle band. Pressure cooker whistles sit roughly in 1.5–6 kHz.
    static let whistleBand: ClosedRange<Double> = 1500...6000

    var onWhistle: (@MainActor () -> Void)?
    var onLevel: (@MainActor (LevelReading) -> Void)?
    /// Every label's confidence for the latest classifier window (about twice a second).
    var onSounds: (@MainActor ([String: Double]) -> Void)?
    /// The classifier failed and is being rebuilt, so sounds aren't recognised for a moment.
    var onClassifierRestart: (@MainActor () -> Void)?
    /// Rolling audio for sound clips; empty unless clips are turned on.
    let clipTap = ClipTap()
    /// A sound the user taught Earshot was heard (its "taught:" sound id).
    var onTaughtSound: (@MainActor (String) -> Void)?
    /// Listens for taught sounds and records frames while teaching.
    let teachTap = TeachTap()

    private let queue = DispatchQueue(label: "whistlecounter.audio", qos: .userInitiated)
    private let spectrum = SpectrumAnalyzer(fftSize: 2048)
    private let detector = WhistleDetector()
    private let playback = PlaybackEstimator()
    private var source: SoundSource = .unknown
    private var hop: Int { spectrum.fftSize / 2 }
    private var pending: [Float] = []
    private var sampleRate: Double = 48_000
    private var framesSinceLevelPublish = 0
    private var loudestSincePublish: Float = -120
    private var streamAnalyzer: SNAudioStreamAnalyzer?
    private var format: AVAudioFormat?
    /// Our own running sample count: the classifier needs positions that are continuous.
    private var framePosition: AVAudioFramePosition = 0
    private var classifierRestarts: [Date] = []
    /// Set while a scheduled session waits for its start time: the mic stays on (iOS won't
    /// let an app turn it on later from the background) but no analysis runs, to save battery.
    private var paused = false

    /// Every sound label Apple's built-in classifier knows (about 300).
    static func knownSoundLabels() -> [String] {
        let request = try? SNClassifySoundRequest(classifierIdentifier: .version1)
        return (request?.knownClassifications ?? []).sorted()
    }

    /// Call before installing the mic tap, with the tap's format.
    func prepare(format: AVAudioFormat) throws {
        let analyzer = try makeClassifier(format: format)
        queue.sync {
            self.format = format
            sampleRate = format.sampleRate
            pending.removeAll(keepingCapacity: true)
            detector.reset()
            playback.reset()
            streamAnalyzer = analyzer
            framePosition = 0
        }
    }

    private func makeClassifier(format: AVAudioFormat) throws -> SNAudioStreamAnalyzer {
        let analyzer = SNAudioStreamAnalyzer(format: format)
        let request = try SNClassifySoundRequest(classifierIdentifier: .version1)
        // Apple's 3 s window (shorter ones gave more wrong guesses, like "cat" during music),
        // overlapping by three quarters so a fresh answer still comes every 0.75 s.
        request.windowDuration = CMTime(seconds: 3, preferredTimescale: 48_000)
        request.overlapFactor = 0.75
        try analyzer.add(request, withObserver: self)
        return analyzer
    }

    /// The classifier stops for good after an error, so build a fresh one. On the phone it
    /// fails a few times in a row while the app moves to the background, then works again,
    /// so after 5 quick restarts it waits 5 s before trying again instead of giving up.
    private func restartClassifier() {
        guard let format else { return }
        let now = Date()
        classifierRestarts = classifierRestarts.filter { now.timeIntervalSince($0) < 60 } + [now]
        streamAnalyzer = nil
        let delay: TimeInterval = classifierRestarts.count > 5 ? 5 : 0
        queue.asyncAfter(deadline: .now() + delay) {
            guard self.streamAnalyzer == nil else { return }
            self.streamAnalyzer = try? self.makeClassifier(format: format)
            self.framePosition = 0
            EventRecorder.shared.record("classifierRestarted", ["afterSeconds": delay])
        }
    }

    func setPaused(_ paused: Bool) {
        queue.async {
            guard self.paused != paused else { return }
            self.paused = paused
            if !paused {
                // Start clean: the classifier needs continuous audio, the detector a fresh floor.
                self.pending.removeAll(keepingCapacity: true)
                self.detector.reset()
                self.playback.reset()
                if let format = self.format {
                    self.streamAnalyzer = try? self.makeClassifier(format: format)
                    self.framePosition = 0
                }
            }
        }
    }

    func update(settings: DetectorSettings) {
        queue.async { self.detector.settings = settings }
    }

    /// Called from the audio tap thread.
    /// The engine reuses its tap buffers, so each one is copied before leaving the audio thread.
    func ingest(_ buffer: AVAudioPCMBuffer, at time: AVAudioTime) {
        guard let copy = buffer.copied() else { return }
        queue.async {
            guard !self.paused else { return }
            self.streamAnalyzer?.analyze(copy, atAudioFramePosition: self.framePosition)
            self.framePosition += AVAudioFramePosition(copy.frameLength)
            self.clipTap.append(copy)
            let channel = copy.floatChannelData![0]
            self.pending.append(contentsOf: UnsafeBufferPointer(start: channel, count: Int(copy.frameLength)))
            self.drainPending()
        }
    }

    private func drainPending() {
        let fftSize = spectrum.fftSize
        let dt = Double(hop) / sampleRate
        while pending.count >= fftSize {
            let frame = spectrum.analyze(pending[0..<fftSize], sampleRate: sampleRate, band: detector.settings.band)
            pending.removeFirst(hop)

            source = playback.feed(frame, dt: dt)
            if detector.process(frame, dt: dt) {
                publish { $0.onWhistle?() }
            }
            for id in teachTap.process(power: spectrum.power, frame: frame, sampleRate: sampleRate, fftSize: fftSize) {
                publish { $0.onTaughtSound?(id) }
            }
            framesSinceLevelPublish += 1
            loudestSincePublish = max(loudestSincePublish, frame.totalDb)
            if framesSinceLevelPublish >= 4 {
                framesSinceLevelPublish = 0
                let floor = detector.noiseFloorDb ?? frame.bandDb
                let reading = LevelReading(bandDb: frame.bandDb, floorDb: floor,
                                           thresholdDb: detector.thresholdDb ?? floor,
                                           peakHz: frame.peakHz, isWhistling: detector.isWhistling,
                                           totalDb: frame.totalDb, source: source,
                                           bassToMidDb: playback.medianBassToMidDb, peakTotalDb: loudestSincePublish)
                loudestSincePublish = -120
                publish { $0.onLevel?(reading) }
            }
        }
    }

    // MARK: SNResultsObserving

    func request(_ request: SNRequest, didFailWithError error: Error) {
        EventRecorder.shared.record("classifierError", ["message": error.localizedDescription])
        publish { $0.onClassifierRestart?() }
        queue.async { self.restartClassifier() }
    }

    func requestDidComplete(_ request: SNRequest) {
        EventRecorder.shared.record("classifierStopped")
    }

    private var lastHeartbeat = Date.distantPast

    func request(_ request: SNRequest, didProduce result: SNResult) {
        guard let result = result as? SNClassificationResult else { return }
        if Date().timeIntervalSince(lastHeartbeat) >= 5, let top = result.classifications.first {
            lastHeartbeat = Date()
            EventRecorder.shared.record("classifier", ["top": "\(top.identifier):\(Int(top.confidence * 100))"])
        }
        var confidences: [String: Double] = [:]
        for c in result.classifications { confidences[c.identifier] = c.confidence }
        publish { $0.onSounds?(confidences) }
    }

    private func publish(_ body: @escaping @MainActor (AudioPipeline) -> Void) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated { body(self) }
        }
    }
}

extension AVAudioPCMBuffer {
    /// A copy of a float buffer that the audio engine can't overwrite.
    func copied() -> AVAudioPCMBuffer? {
        guard let source = floatChannelData,
              let copy = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameLength),
              let destination = copy.floatChannelData else { return nil }
        copy.frameLength = frameLength
        for channel in 0..<Int(format.channelCount) {
            destination[channel].update(from: source[channel], count: Int(frameLength))
        }
        return copy
    }
}
