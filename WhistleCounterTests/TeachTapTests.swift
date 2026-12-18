import XCTest
@testable import WhistleCounter

/// The pipeline hook: recording clips for teaching, and hearing taught sounds frame by frame.
final class TeachTapTests: XCTestCase {
    private let rate = TeachSynth.rate

    /// Feeds samples through the real FFT into the tap, as AudioPipeline does.
    @discardableResult
    private func stream(_ samples: [Float], into tap: TeachTap) -> [String] {
        let spectrum = SpectrumAnalyzer(fftSize: 2048)
        var heard: [String] = []
        var start = 0
        while start + 2048 <= samples.count {
            let frame = spectrum.analyze(samples[start..<start + 2048], sampleRate: rate, band: AudioPipeline.whistleBand)
            heard += tap.process(power: spectrum.power, frame: frame, sampleRate: rate, fftSize: 2048)
            start += 1024
        }
        return heard
    }

    func testCaptureStopsAtItsLength() {
        let tap = TeachTap()
        let done = expectation(description: "capture delivered")
        var captured: CapturedClip?
        tap.beginCapture(maxSeconds: 0.5) { clip in
            captured = clip
            done.fulfill()
        }
        XCTAssertTrue(tap.isCapturing)
        stream(TeachSynth().tone(600, seconds: 2), into: tap)
        wait(for: [done], timeout: 2)
        XCTAssertFalse(tap.isCapturing)
        XCTAssertEqual(captured?.duration ?? 0, 0.5, accuracy: 0.03)
        XCTAssertEqual(captured?.frameSeconds ?? 0, 1024 / rate, accuracy: 1e-9)
    }

    func testCaptureCanEndEarly() {
        let tap = TeachTap()
        let done = expectation(description: "capture delivered")
        var frames = -1
        tap.beginCapture(maxSeconds: 6) { clip in
            frames = clip.frames.count
            done.fulfill()
        }
        stream(TeachSynth().tone(600, seconds: 0.3), into: tap)
        tap.endCapture()
        wait(for: [done], timeout: 2)
        XCTAssertGreaterThan(frames, 5)
        tap.endCapture() // Ending again is harmless.
    }

    func testHearsATaughtSoundOnce() throws {
        var synth = TeachSynth(seed: 3)
        let chime = synth.chime([(784, 0.6), (622, 1.0)])
        let examples = (0..<3).map { take in synth.clip(synth.inRoom(chime, lead: 0.6 + 0.3 * Double(take))) }
        let outcome = try XCTUnwrap(SoundTeacher.learn(examples: examples, background: synth.clip(synth.roomNoise(4))))
        let tap = TeachTap()
        tap.update(models: [TaughtSoundModel(soundID: "taught:test", templates: outcome.templates,
                                             threshold: outcome.threshold)])
        XCTAssertEqual(stream(synth.inRoom(chime, lead: 2, tail: 2), into: tap), ["taught:test"])
        XCTAssertEqual(stream(synth.inRoom(synth.tone(1000, seconds: 1.5), lead: 1), into: tap), [])
    }

    func testNothingTaughtHearsNothing() {
        XCTAssertEqual(stream(TeachSynth().tone(784, seconds: 1), into: TeachTap()), [])
    }
}
