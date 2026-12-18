import XCTest
@testable import WhistleCounter

/// Teaches the matcher a sound from a few synthesized recordings, then checks it hears that
/// sound again (quieter, faster, in a noisier room) and nothing else: speech, appliances,
/// other chimes and plain tones, including the clips in TestSounds/.
final class TaughtSoundMatcherTests: XCTestCase {
    /// "My doorbell": G5 then D#5, a different tune from the ding-dong in TestSounds (E5, C5).
    private static let myChime: [(hz: Double, seconds: Double)] = [(784, 0.6), (622, 1.0)]

    private var synth = TeachSynth(seed: 42)

    /// Four recordings of the chime at different distances and speeds, plus 5 s of room sound.
    private func teachChime() -> TeachingOutcome {
        let variants: [(gain: Float, tempo: Double, lead: Double)] = [(1, 1, 0.8), (0.7, 0.98, 1.2), (1.2, 1.02, 0.5),
                                                                       (0.5, 1, 1.0)]
        let examples = variants.map { variant in
            synth.clip(synth.inRoom(synth.chime(Self.myChime, tempo: variant.tempo), lead: variant.lead, gain: variant.gain))
        }
        let background = synth.clip(synth.roomNoise(5))
        return SoundTeacher.learn(examples: examples, background: background)!
    }

    /// How often a detector with the taught fingerprints counts the sound in `samples`,
    /// streamed frame by frame like the microphone.
    private func matches(_ outcome: TeachingOutcome, in samples: [Float]) -> Int {
        let clip = synth.clip(samples)
        return SoundTeacher.matches(in: clip, templates: outcome.templates, threshold: outcome.threshold)
    }

    private func score(_ outcome: TeachingOutcome, _ samples: [Float]) -> Float {
        SoundTeacher.bestScore(of: synth.clip(samples), templates: outcome.templates)
    }

    // MARK: Teaching

    func testSelfTestRecognisesEveryRecordingAndNothingInTheRoom() {
        let outcome = teachChime()
        XCTAssertEqual(outcome.templates.count, 4)
        XCTAssertEqual(outcome.recognised, 4)
        XCTAssertEqual(outcome.falseMatches, 0)
        XCTAssertTrue(outcome.isReliable)
        XCTAssertEqual(outcome.summary, "Recognised 4 of 4 recordings, 0 false matches in background")
        XCTAssertGreaterThanOrEqual(outcome.threshold, SoundTeacher.baseThreshold)
        XCTAssertLessThanOrEqual(outcome.threshold, SoundTeacher.maxThreshold)
    }

    func testRecordingsWithNothingInThemAreNotEnough() {
        let silent = (0..<3).map { _ in synth.clip(synth.roomNoise(3)) }
        XCTAssertNil(SoundTeacher.learn(examples: silent, background: nil))
    }

    func testThresholdRule() {
        // Quiet room, consistent examples: rises toward the examples, stays below the weakest.
        XCTAssertEqual(SoundTeacher.chooseThreshold(positives: [0.95, 0.97], background: 0), 0.8, accuracy: 1e-4)
        // A room that resembles the sound pushes it up...
        XCTAssertEqual(SoundTeacher.chooseThreshold(positives: [0.8], background: 0.7), 0.78, accuracy: 1e-4)
        // ...but never past the ceiling, and never below the floor.
        XCTAssertEqual(SoundTeacher.chooseThreshold(positives: [0.99], background: 0.95), SoundTeacher.maxThreshold)
        XCTAssertEqual(SoundTeacher.chooseThreshold(positives: [0.5], background: 0), SoundTeacher.baseThreshold)
    }

    // MARK: Hearing it again

    func testHearsTheChimeAgainOnce() {
        let outcome = teachChime()
        XCTAssertEqual(matches(outcome, in: synth.inRoom(synth.chime(Self.myChime), lead: 2, tail: 2)), 1)
    }

    func testHearsAQuieterFasterChimeInANoisierRoom() {
        let outcome = teachChime()
        let far = synth.inRoom(synth.chime(Self.myChime, tempo: 1.05), lead: 2, tail: 2, gain: 0.3, noise: 0.008)
        XCTAssertEqual(matches(outcome, in: far), 1)
    }

    func testCountsTwoRingsSeparately() {
        let outcome = teachChime()
        let ring = synth.chime(Self.myChime)
        let twice = synth.inRoom(ring + synth.silence(3) + ring, lead: 1, tail: 2)
        XCTAssertEqual(matches(outcome, in: twice), 2)
    }

    // MARK: Ignoring everything else

    func testIgnoresOtherChimesAndTones() {
        let outcome = teachChime()
        let others: [(String, [Float])] = [
            ("the ding-dong a semitone lower", synth.chime([(740, 0.6), (587, 1.0)])),
            ("the notes the other way round", synth.chime([(622, 0.6), (784, 1.0)])),
            ("its first note alone, held", synth.tone(784, seconds: 1.6)),
            ("its second note alone, held", synth.tone(622, seconds: 1.6)),
            ("a 1 kHz beep", synth.tone(1000, seconds: 1)),
            ("a 440 Hz tone", synth.tone(440, seconds: 2)),
            ("a high chime", synth.chime([(1568, 0.6), (1244, 1.0)])),
        ]
        for (name, sound) in others {
            let samples = synth.inRoom(sound, lead: 1, tail: 1)
            XCTAssertEqual(matches(outcome, in: samples), 0, "\(name) scored \(score(outcome, samples))")
        }
    }

    func testIgnoresTheTestSounds() throws {
        let outcome = teachChime()
        let files = ["speech_male.wav", "speech_female.wav", "speech_female_phone.wav", "mixer_grinder.wav",
                     "tap_water.wav", "utensil_clang.wav", "phone_ring.wav", "smoke_alarm.wav", "whistle_classic.wav",
                     "doorbell.wav"]
        for file in files {
            let samples = try TeachSynth.testSound(file)
            XCTAssertEqual(matches(outcome, in: samples), 0, "\(file) scored \(score(outcome, samples))")
        }
    }

    // MARK: Another kind of sound

    func testLearnsAWashingMachineBeepTune() throws {
        let tune = synth.beeps([2000, 2000, 2400], on: 0.25, off: 0.15)
        let examples = (0..<3).map { i in synth.clip(synth.inRoom(tune, lead: 0.6 + Double(i) * 0.3, gain: 1 - Float(i) * 0.2)) }
        let outcome = try XCTUnwrap(SoundTeacher.learn(examples: examples, background: synth.clip(synth.roomNoise(5))))
        XCTAssertEqual(outcome.recognised, 3)
        XCTAssertEqual(outcome.falseMatches, 0)
        XCTAssertEqual(matches(outcome, in: synth.inRoom(tune, lead: 2, gain: 0.5)), 1)

        let lookalikes: [(String, [Float])] = [
            ("one long beep", synth.tone(2000, seconds: 1.2)),
            ("a lower tune", synth.beeps([1200, 1200, 1500], on: 0.25, off: 0.15)),
            ("the smoke alarm", try TeachSynth.testSound("smoke_alarm.wav")),
            ("the microwave-style beeps", synth.beeps([1000, 1000, 1000], on: 0.3, off: 0.3)),
            ("the same beeps without the higher last one", synth.beeps([2000, 2000, 2000], on: 0.25, off: 0.15)),
        ]
        for (name, sound) in lookalikes {
            let samples = synth.inRoom(sound, lead: 1)
            XCTAssertEqual(matches(outcome, in: samples), 0, "\(name) scored \(score(outcome, samples))")
        }
    }

    func testLearnsTheTestSoundsDoorbell() throws {
        let doorbell = try TeachSynth.testSound("doorbell.wav")
        let examples = [Float(1), 0.6, 0.4].map { gain in synth.clip(synth.inRoom(doorbell, lead: 0.5, gain: gain)) }
        let outcome = try XCTUnwrap(SoundTeacher.learn(examples: examples, background: synth.clip(synth.roomNoise(5))))
        XCTAssertEqual(outcome.recognised, 3)
        XCTAssertEqual(outcome.falseMatches, 0)
        XCTAssertEqual(matches(outcome, in: synth.inRoom(doorbell, lead: 1.5, gain: 0.5, noise: 0.008)), 1)
        for file in ["phone_ring.wav", "smoke_alarm.wav", "speech_female.wav", "utensil_clang.wav", "whistle_low.wav"] {
            let samples = try TeachSynth.testSound(file)
            XCTAssertEqual(matches(outcome, in: samples), 0, "\(file) scored \(score(outcome, samples))")
        }
        XCTAssertEqual(matches(outcome, in: synth.inRoom(synth.chime(Self.myChime), lead: 1)), 0, "a different doorbell")
    }

    // MARK: Pieces

    func testIdenticalShapesScoreOneAndUnrelatedScoreLow() {
        let rising = (0..<10).map { i -> [Float] in
            var db = [Float](repeating: -60, count: 40)
            db[i * 3] = 0
            return SpectralShape.normalized(db)
        }
        let template = SoundTemplate(frames: rising.map { FeatureFrame(shape: $0, levelDb: 0) }, floorDb: -100)
        let same = FingerprintMatcher.score(template, window: rising.flatMap { $0 }, windowFrames: 10)
        XCTAssertEqual(same, 1, accuracy: 1e-4)
        let falling = Array(rising.reversed())
        let reversed = FingerprintMatcher.score(template, window: falling.flatMap { $0 }, windowFrames: 10)
        XCTAssertLessThan(reversed, 0.5)
        XCTAssertEqual(FingerprintMatcher.score(template, window: [], windowFrames: 0), 0)
    }

    func testFindsTheTemplateInsideALongerWindow() {
        let shapes = (0..<6).map { i -> [Float] in
            var db = [Float](repeating: -60, count: 40)
            db[5 + i * 4] = 0
            return SpectralShape.normalized(db)
        }
        let noise = SpectralShape.normalized((0..<40).map { Float($0 % 5) * -3 })
        let template = SoundTemplate(frames: shapes.map { FeatureFrame(shape: $0, levelDb: 0) }, floorDb: -100)
        let window = [noise, noise, noise] + shapes + [noise, noise]
        XCTAssertEqual(FingerprintMatcher.score(template, window: window.flatMap { $0 }, windowFrames: window.count), 1,
                       accuracy: 1e-4)
    }

    func testDetectorStaysIdleInAQuietRoom() {
        let outcome = teachChime()
        let model = TaughtSoundModel(soundID: "taught:x", templates: outcome.templates, threshold: 0)
        let detector = TaughtSoundDetector(models: [model])
        let evaluations = synth.clip(synth.roomNoise(4)).featureFrames().flatMap(detector.feed)
        XCTAssertTrue(evaluations.isEmpty, "the energy gate should skip every check")
    }

    func testDetectorWithNothingTaughtDoesNothing() {
        let detector = TaughtSoundDetector()
        XCTAssertTrue(synth.clip(synth.chime(Self.myChime)).featureFrames().flatMap(detector.feed).isEmpty)
    }
}
