import XCTest
@testable import WhistleCounter

/// Feature extraction for taught sounds: mel bands, spectral shapes, trimming and the waveform.
final class TeachFeatureTests: XCTestCase {
    private let rate = TeachSynth.rate

    private func meanBands(_ samples: [Float]) -> [Float] {
        let clip = CapturedClip.make(samples: samples, sampleRate: rate)
        let bands = clip.frames.first!.melDb.count
        return (0..<bands).map { band in clip.frames.map { $0.melDb[band] }.reduce(0, +) / Float(clip.frames.count) }
    }

    func testBandCentresRiseAndCoverTheRange() {
        let bank = MelFilterbank(fftSize: 2048, sampleRate: rate)
        let centres = bank.centresHz
        XCTAssertEqual(centres.count, MelFilterbank.defaultBandCount)
        XCTAssertEqual(centres, centres.sorted())
        XCTAssertLessThan(centres.first!, 200)
        XCTAssertGreaterThan(centres.last!, 6000)
        // Mel spacing: bands are narrower at low pitches than at high ones.
        XCTAssertLessThan(centres[1] - centres[0], centres[39] - centres[38])
    }

    func testToneLandsInTheBandAroundItsPitch() {
        let synth = TeachSynth()
        let bands = meanBands(synth.tone(1000, seconds: 0.5))
        let loudest = bands.indices.max { bands[$0] < bands[$1] }!
        let centre = MelFilterbank(fftSize: 2048, sampleRate: rate).centresHz[loudest]
        XCTAssertEqual(centre, 1000, accuracy: 80)
    }

    func testLevelFollowsLoudness() {
        let synth = TeachSynth()
        let quiet = CapturedClip.make(samples: synth.tone(800, seconds: 0.3, amplitude: 0.02), sampleRate: rate)
        let loud = CapturedClip.make(samples: synth.tone(800, seconds: 0.3, amplitude: 0.2), sampleRate: rate)
        XCTAssertEqual(loud.frames[3].levelDb - quiet.frames[3].levelDb, 20, accuracy: 0.5)
    }

    func testWorksAtOtherSampleRates() {
        let bank = MelFilterbank(fftSize: 2048, sampleRate: 16_000)
        XCTAssertEqual(bank.centresHz.count, MelFilterbank.defaultBandCount)
        XCTAssertLessThan(bank.centresHz.last!, 8000)
        XCTAssertEqual(bank.bands(power: [Float](repeating: 1, count: 1024)).db.count, MelFilterbank.defaultBandCount)
    }

    func testShapeIsUnitLengthAndIgnoresLoudness() {
        let db: [Float] = (0..<40).map { -60 + Float($0 % 7) * 5 }
        let shape = SpectralShape.normalized(db)
        XCTAssertEqual(sqrt(shape.map { $0 * $0 }.reduce(0, +)), 1, accuracy: 1e-4)
        XCTAssertEqual(shape.reduce(0, +), 0, accuracy: 1e-4)
        let louder = SpectralShape.normalized(db.map { $0 + 25 })
        for (a, b) in zip(shape, louder) { XCTAssertEqual(a, b, accuracy: 1e-5) }
    }

    func testFlatSpectrumHasNoShape() {
        XCTAssertEqual(SpectralShape.normalized([Float](repeating: -40, count: 40)), [Float](repeating: 0, count: 40))
        XCTAssertEqual(SpectralShape.normalized([]), [])
    }

    func testVeryQuietBandsAreClampedSoNoiseCantDominate() {
        var db = [Float](repeating: -60, count: 40)
        db[10] = 0
        var deeper = db
        deeper[30] = -110
        // Next to a 0 dB peak, -60 dB and -110 dB are both just "silent" (clamped to -50 dB).
        let a = SpectralShape.normalized(db), b = SpectralShape.normalized(deeper)
        for (x, y) in zip(a, b) { XCTAssertEqual(x, y, accuracy: 1e-5) }
    }

    func testPairingHalvesTheFrameRate() {
        let clip = CapturedClip.make(samples: TeachSynth().tone(500, seconds: 1), sampleRate: rate)
        XCTAssertEqual(clip.featureFrames().count, clip.frames.count / 2)
        XCTAssertEqual(clip.frameSeconds, 1024 / rate, accuracy: 1e-9)
    }

    func testTemplateIsTrimmedToTheSound() {
        var synth = TeachSynth()
        let beep = synth.tone(1200, seconds: 0.5)
        let clip = synth.clip(synth.inRoom(beep, lead: 1.5, tail: 1.5))
        let template = FingerprintBuilder.template(from: clip)!
        let seconds = Double(template.frameCount) * clip.frameSeconds * 2
        XCTAssertEqual(seconds, 0.5, accuracy: 0.2, "should keep the beep, not the room around it")
        XCTAssertEqual(template.bandCount, MelFilterbank.defaultBandCount)
    }

    func testLongSoundIsCappedAtFourSeconds() {
        var synth = TeachSynth()
        let clip = synth.clip(synth.inRoom(synth.tone(900, seconds: 6)))
        let template = FingerprintBuilder.template(from: clip)!
        XCTAssertLessThanOrEqual(Double(template.frameCount) * clip.frameSeconds * 2, FingerprintBuilder.maxSeconds + 0.05)
    }

    func testRoomSoundAloneGivesNoTemplate() {
        var synth = TeachSynth()
        XCTAssertNil(FingerprintBuilder.template(from: synth.clip(synth.roomNoise(3))))
        XCTAssertNil(FingerprintBuilder.template(from: CapturedClip(frameSeconds: 0.02)))
    }

    func testActiveRangeNeedsAClearRise() {
        XCTAssertNil(FingerprintBuilder.activeRange([-60, -58, -55, -60, -59]))
        XCTAssertEqual(FingerprintBuilder.activeRange([-60, -60, -60, -30, -30, -31, -60, -60, -60]), 2...6)
        XCTAssertNil(FingerprintBuilder.activeRange([]))
    }

    func testEnvelopeShowsWhereTheSoundIs() {
        var synth = TeachSynth()
        let clip = synth.clip(synth.inRoom(synth.tone(700, seconds: 1), lead: 1, tail: 1))
        let bars = clip.envelope(bars: 30)
        XCTAssertEqual(bars.count, 30)
        XCTAssertLessThan(bars[2], 0.2)
        XCTAssertGreaterThan(bars[15], 0.8)
        XCTAssertLessThan(bars[28], 0.2)
        XCTAssertEqual(CapturedClip(frameSeconds: 0.02).envelope(bars: 10), [])
    }

    func testPercentile() {
        XCTAssertEqual([Float]().percentile(0.5), 0)
        XCTAssertEqual([Float]([4]).percentile(0.9), 4)
        XCTAssertEqual([Float]([5, 1, 3, 2, 4]).percentile(0.5), 3)
        XCTAssertEqual([Float]([5, 1, 3, 2, 4]).percentile(0), 1)
        XCTAssertEqual([Float]([5, 1, 3, 2, 4]).percentile(1), 5)
    }
}
