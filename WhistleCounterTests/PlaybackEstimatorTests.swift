import AVFoundation
import XCTest
@testable import WhistleCounter

/// Checks the live-vs-speaker guess on voices and instruments, and on the same sounds
/// run through a simulated phone speaker (steep bass cut at 400 Hz).
final class PlaybackEstimatorTests: XCTestCase {
    private let rate = 48_000.0

    // MARK: Sources

    private func speech(_ file: String) throws -> [Float] {
        let url = Bundle(for: Self.self).url(forResource: "TestSounds", withExtension: nil)!.appendingPathComponent(file)
        let f = try AVAudioFile(forReading: url)
        let buffer = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length))!
        try f.read(into: buffer)
        return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }

    /// Plucked strings: low E, A, D notes with decaying harmonics, like a strummed acoustic guitar.
    private func guitar() -> [Float] {
        let notes = [82.4, 110.0, 146.8, 98.0, 130.8, 164.8]
        return notes.flatMap { f0 -> [Float] in
            (0..<Int(0.7 * rate)).map { i in
                let t = Double(i) / rate
                var tone = 0.0
                for h in 1...8 {
                    let n = Double(h)
                    let decay: Double = exp(-t * n * 1.5) / n
                    tone += decay * sin(2 * Double.pi * f0 * n * t)
                }
                return Float(0.4 * tone)
            }
        }
    }

    /// Piano-like chords with a bass note under them.
    private func piano() -> [Float] {
        let chords: [[Double]] = [[65.4, 261.6, 329.6, 392.0], [87.3, 349.2, 440.0, 523.3], [98.0, 392.0, 493.9, 587.3]]
        return chords.flatMap { chord -> [Float] in
            (0..<Int(1.0 * rate)).map { i in
                let t = Double(i) / rate
                let v = chord.reduce(0.0) { acc, f in acc + exp(-t * 2.5) * (sin(2 * .pi * f * t) + 0.3 * sin(4 * .pi * f * t)) }
                return Float(0.2 * v)
            }
        }
    }

    // MARK: Simulated speakers

    /// Butterworth high-pass applied twice (24 dB/octave), the way tiny speakers lose bass.
    private func smallSpeaker(_ x: [Float], cutoff: Double) -> [Float] {
        func highpass(_ x: [Float]) -> [Float] {
            let w = 2 * Double.pi * cutoff / rate, alpha = sin(w) / (2 * 0.7071), c = cos(w)
            let a0 = 1 + alpha
            let b0 = (1 + c) / 2 / a0, b1 = -(1 + c) / a0, b2 = (1 + c) / 2 / a0
            let a1 = -2 * c / a0, a2 = (1 - alpha) / a0
            var y = [Float](repeating: 0, count: x.count)
            var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
            for i in x.indices {
                let v = b0 * Double(x[i]) + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
                x2 = x1; x1 = Double(x[i]); y2 = y1; y1 = v; y[i] = Float(v)
            }
            return y
        }
        return highpass(highpass(x))
    }

    /// Adds quiet room noise in front so the estimator learns the background first.
    private func estimate(_ signal: [Float]) -> (SoundSource, Float?) {
        var audio = (0..<Int(rate)).map { _ in Float.random(in: -0.002...0.002) }
        audio += signal.map { $0 + Float.random(in: -0.002...0.002) }
        let analyzer = SpectrumAnalyzer(fftSize: 2048)
        let estimator = PlaybackEstimator()
        var source = SoundSource.unknown
        var start = 0
        while start + 2048 <= audio.count {
            let frame = analyzer.analyze(audio[start..<start + 2048], sampleRate: rate, band: AudioPipeline.whistleBand)
            source = estimator.feed(frame, dt: 1024 / rate)
            start += 1024
        }
        return (source, estimator.medianBassToMidDb)
    }

    // MARK: Tests

    func testLiveSoundsVersusPhoneSpeaker() throws {
        let sources: [(String, [Float])] = [
            ("male voice", try speech("source_speech_male.wav")),
            ("female voice", try speech("source_speech_female.wav")),
            ("guitar", guitar()),
            ("piano", piano()),
        ]
        var failures: [String] = []
        for (name, live) in sources {
            let (liveGuess, liveDb) = estimate(live)
            let (phoneGuess, phoneDb) = estimate(smallSpeaker(live, cutoff: 400))
            let (laptopGuess, laptopDb) = estimate(smallSpeaker(live, cutoff: 200))
            print(String(format: "CALIB|%@|live %.1f dB → %@|laptop %.1f dB → %@|phone %.1f dB → %@",
                         name, liveDb ?? .nan, liveGuess.rawValue, laptopDb ?? .nan, laptopGuess.rawValue,
                         phoneDb ?? .nan, phoneGuess.rawValue))
            if liveGuess != .liveOrFullRange { failures.append("\(name) live → \(liveGuess)") }
            if phoneGuess != .smallSpeaker { failures.append("\(name) phone → \(phoneGuess)") }
        }
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }

    func testNeedsAboutASecondOfSoundBeforeGuessing() {
        XCTAssertEqual(estimate(Array(guitar().prefix(Int(0.5 * rate)))).0, .unknown)
    }
}
