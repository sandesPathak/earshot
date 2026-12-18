import XCTest
@testable import WhistleCounter

/// The changes the real recordings (TestSounds/real) called for, checked on their own.
final class RealRecordingFixesTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 2_000_000)

    private func listed(_ results: [[String: Double]]) -> [String] {
        var log = SurroundingsLog()
        for (i, confidences) in results.enumerated() {
            log.feed(confidences, source: .unknown, at: t0.addingTimeInterval(Double(i) * 0.75))
        }
        return log.entries.map(\.sound.name)
    }

    // MARK: The broad "door" label

    func testDoorLabelHeardWithADoorbellIsTheDoorbellOnly() {
        let ring = ["door_bell": 0.96, "door": 0.95]
        XCTAssertEqual(listed([ring, ring]), ["Doorbell"])
    }

    func testDoorLabelHeardWithAKnockIsKnockingOnly() {
        let knock = ["knock": 0.9, "door": 0.92]
        XCTAssertEqual(listed([knock, knock]), ["Knocking"])
    }

    func testDoorLabelOnItsOwnIsStillADoor() {
        XCTAssertEqual(listed([["door": 0.9], ["door": 0.85]]), ["Door"])
    }

    func testDoorLabelGoesToTheDoorbellFromHalfSureUp() {
        XCTAssertEqual(SoundCatalog.sound(forLabel: "door", in: ["door": 0.9, "door_bell": 0.5]).id, "doorbell")
        XCTAssertEqual(SoundCatalog.sound(forLabel: "door", in: ["door": 0.9, "door_bell": 0.49]).id, "door")
        XCTAssertEqual(SoundCatalog.sound(forLabel: "door", in: [:]).id, "door")
    }

    func testOtherLabelsAreUnchangedByTheResultTheyCameIn() {
        let confidences = ["dog_bark": 0.9, "door_bell": 0.9]
        XCTAssertEqual(SoundCatalog.sound(forLabel: "dog_bark", in: confidences).id, "dog")
        XCTAssertEqual(SoundCatalog.sound(forLabel: "speech", in: confidences).id, "talking")
    }

    // MARK: Chime doorbells

    func testDingDongChimeHeardAsATuningForkIsTheDoorbell() {
        XCTAssertEqual(SoundCatalog.sound(forLabel: "tuning_fork").id, "doorbell")
        XCTAssertEqual(listed([["tuning_fork": 0.95], ["tuning_fork": 0.9]]), ["Doorbell"])
    }

    // MARK: Whistle detector gaps

    func testSmokeAlarmBeepsWithShortEchoGapsAreNotAWhistle() {
        // 0.5 s beep, 0.3 s of fading echo, then only 0.17 s of real quiet: what the recordings show.
        var beeps: [Float] = []
        for _ in 0..<6 {
            beeps += tone(hz: 3300, amplitude: 0.4, seconds: 0.5)
            beeps += tone(hz: 3300, amplitude: 0.02, seconds: 0.3)
            beeps += quiet(0.17)
        }
        let audio = quiet(1) + beeps + quiet(2)
        XCTAssertEqual(countWhistles(audio), 0)
        var oldSettings = DetectorSettings()
        oldSettings.maxGapSeconds = 0.25
        XCTAssertEqual(countWhistles(audio, settings: oldSettings), 1, "the old allowance joined the beeps")
    }

    func testWhistleWithAShortDropoutStillCounts() {
        let part = tone(hz: 3000, amplitude: 0.3, seconds: 0.7)
        XCTAssertEqual(countWhistles(quiet(1) + part + quiet(0.06) + part + quiet(2)), 1)
    }

    func testDefaultGapAllowanceIsShorterThanTheQuietBetweenBeeps() {
        XCTAssertLessThan(DetectorSettings().maxGapSeconds, 0.15)
        XCTAssertGreaterThan(DetectorSettings().maxGapSeconds, 0.06)
    }

    private let sampleRate = 48_000.0

    private func tone(hz: Double, amplitude: Float, seconds: Double) -> [Float] {
        (0..<Int(seconds * sampleRate)).map { i in
            amplitude * Float(sin(2 * .pi * hz * Double(i) / sampleRate)) + noise(i)
        }
    }

    private func quiet(_ seconds: Double) -> [Float] {
        (0..<Int(seconds * sampleRate)).map(noise)
    }

    /// Deterministic low hiss (a hash of the sample index), so a quiet stretch isn't digital silence.
    private func noise(_ i: Int) -> Float {
        var x = UInt32(truncatingIfNeeded: i) &* 2_654_435_761
        x ^= x >> 15
        x = x &* 2_246_822_519
        x ^= x >> 13
        return Float(x >> 8) / Float(1 << 24) * 0.01 - 0.005
    }

    private func countWhistles(_ audio: [Float], settings: DetectorSettings = DetectorSettings()) -> Int {
        let analyzer = SpectrumAnalyzer(fftSize: 2048)
        let detector = WhistleDetector(settings: settings)
        let dt = 1024 / sampleRate
        var count = 0
        var start = 0
        while start + 2048 <= audio.count {
            let frame = analyzer.analyze(audio[start..<start + 2048], sampleRate: sampleRate, band: AudioPipeline.whistleBand)
            if detector.process(frame, dt: dt) { count += 1 }
            start += 1024
        }
        return count
    }
}
