import XCTest
@testable import WhistleCounter

/// Feeds synthetic audio through the real FFT + detector, the same path the mic uses.
final class WhistleDetectorTests: XCTestCase {
    private let sampleRate = 48_000.0

    private enum Segment {
        case quiet(Double)
        case tone(hz: Double, amplitude: Float, seconds: Double)
    }

    /// Returns how many whistles were counted.
    private func run(_ segments: [Segment], settings: DetectorSettings = DetectorSettings()) -> Int {
        var rng = SystemRandomNumberGenerator()
        var audio: [Float] = []
        for segment in segments {
            switch segment {
            case let .quiet(seconds):
                for _ in 0..<Int(seconds * sampleRate) {
                    audio.append(Float.random(in: -0.005...0.005, using: &rng))
                }
            case let .tone(hz, amplitude, seconds):
                for i in 0..<Int(seconds * sampleRate) {
                    let t = Double(i) / sampleRate
                    audio.append(amplitude * Float(sin(2 * .pi * hz * t)) + Float.random(in: -0.005...0.005, using: &rng))
                }
            }
        }

        let analyzer = SpectrumAnalyzer(fftSize: 2048)
        let detector = WhistleDetector(settings: settings)
        let hop = 1024
        let dt = Double(hop) / sampleRate
        var count = 0
        var start = 0
        while start + 2048 <= audio.count {
            let frame = analyzer.analyze(audio[start..<start + 2048], sampleRate: sampleRate,
                                         band: AudioPipeline.whistleBand)
            if detector.process(frame, dt: dt) { count += 1 }
            start += hop
        }
        return count
    }

    func testCountsThreeSeparateWhistles() {
        let whistle = Segment.tone(hz: 3000, amplitude: 0.3, seconds: 1.5)
        XCTAssertEqual(run([.quiet(1), whistle, .quiet(4), whistle, .quiet(4), whistle, .quiet(2)]), 3)
    }

    func testOneLongWhistleCountsOnce() {
        XCTAssertEqual(run([.quiet(1), .tone(hz: 2500, amplitude: 0.3, seconds: 6), .quiet(2)]), 1)
    }

    func testShortBlipIsIgnored() {
        XCTAssertEqual(run([.quiet(1), .tone(hz: 3000, amplitude: 0.3, seconds: 0.2), .quiet(2)]), 0)
    }

    func testLowHumIsIgnored() {
        XCTAssertEqual(run([.quiet(1), .tone(hz: 200, amplitude: 0.5, seconds: 3), .quiet(1)]), 0)
    }

    func testAppAlarmToneIsNotCounted() {
        // The alarm beeps at 880 Hz; it must never be mistaken for a whistle.
        XCTAssertEqual(run([.quiet(1), .tone(hz: 880, amplitude: 0.9, seconds: 3), .quiet(1)]), 0)
    }

    func testWhistleWithBriefDropoutStillCounts() {
        let part = Segment.tone(hz: 3200, amplitude: 0.3, seconds: 0.6)
        XCTAssertEqual(run([.quiet(1), part, .quiet(0.1), part, .quiet(2)]), 1)
    }

    func testSmokeAlarmBeepsWithRoomEchoAreIgnored() {
        // 0.5 s beeps; the 0.15 s of echo is modelled as a quieter tail on each beep.
        let beep: [Segment] = [.tone(hz: 3100, amplitude: 0.4, seconds: 0.5),
                               .tone(hz: 3100, amplitude: 0.12, seconds: 0.15), .quiet(0.35)]
        XCTAssertEqual(run([.quiet(1)] + Array(repeating: beep, count: 6).flatMap { $0 } + [.quiet(2)]), 0)
    }

    func testFastChangingPitchIsNotAWhistle() {
        // Like speech through a small speaker: loud and high, but the note keeps moving.
        let syllables: [Segment] = [2000, 3400, 2600, 4100, 1800, 3000, 2300, 3800].map {
            .tone(hz: $0, amplitude: 0.3, seconds: 0.18)
        }
        XCTAssertEqual(run([.quiet(1)] + syllables + syllables + [.quiet(2)]), 0)
    }

    func testWhistlesTooCloseTogetherMergeDuringCooldown() {
        let whistle = Segment.tone(hz: 3000, amplitude: 0.3, seconds: 1)
        XCTAssertEqual(run([.quiet(1), whistle, .quiet(1), whistle, .quiet(3)]), 1)
    }
}
