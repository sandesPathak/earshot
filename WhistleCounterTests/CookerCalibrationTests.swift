import XCTest
@testable import WhistleCounter

/// "Learn my cooker": measuring real whistles and turning them into safe detector settings.
final class CookerCalibrationTests: XCTestCase {
    private func measurement(pitch: Double = 3200, spread: Double = 0.02, seconds: Double = 2,
                             rise: Double = 34) -> WhistleMeasurement {
        WhistleMeasurement(pitchHz: pitch, pitchSpread: spread, seconds: seconds, riseDb: rise)
    }

    // MARK: The maths

    func testTypicalWhistle() throws {
        let calibration = try XCTUnwrap(CookerCalibrator.calibrate([measurement()]))
        XCTAssertEqual(calibration.pitchHz, 3200)
        XCTAssertEqual(calibration.bandLowHz, 3200 / 1.8, accuracy: 0.01)
        XCTAssertEqual(calibration.bandHighHz, 3200 * 1.8, accuracy: 0.01)
        XCTAssertEqual(calibration.pitchTolerance, 0.12, accuracy: 1e-6, "never tighter than the standard setting")
        XCTAssertEqual(calibration.minWhistleSeconds, 1.2, accuracy: 1e-9)
        XCTAssertEqual(calibration.sensitivityDb, 14)
    }

    func testEveryValueStaysWithinSafeBounds() throws {
        let long = try XCTUnwrap(CookerCalibrator.calibrate([measurement(spread: 0.3, seconds: 6, rise: 70)]))
        XCTAssertEqual(long.minWhistleSeconds, 1.5)
        XCTAssertEqual(long.sensitivityDb, 20)
        XCTAssertEqual(long.pitchTolerance, 0.2, accuracy: 1e-6)

        let short = try XCTUnwrap(CookerCalibrator.calibrate([measurement(seconds: 0.5, rise: 10)]))
        XCTAssertEqual(short.minWhistleSeconds, 0.7, "never short enough to count smoke alarm beeps")
        XCTAssertEqual(short.sensitivityDb, 8)

        let high = try XCTUnwrap(CookerCalibrator.calibrate([measurement(pitch: 7000)]))
        XCTAssertEqual(high.bandHighHz, 8000)
        let low = try XCTUnwrap(CookerCalibrator.calibrate([measurement(pitch: 900)]))
        XCTAssertEqual(low.bandLowHz, 1000)
        XCTAssertTrue(low.band.contains(900) == false && low.band.contains(1500))
    }

    func testPitchesNoCookerMakesAreRejected() {
        XCTAssertNil(CookerCalibrator.calibrate([]))
        XCTAssertNil(CookerCalibrator.calibrate([measurement(pitch: 300)]))
        XCTAssertNil(CookerCalibrator.calibrate([measurement(pitch: 9000)]))
        // One good recording is enough; the bad one is ignored.
        XCTAssertEqual(CookerCalibrator.calibrate([measurement(pitch: 300), measurement(pitch: 2500)])?.pitchHz, 2500)
    }

    func testTwoWhistlesUseTheShorterAndQuieterOne() throws {
        let calibration = try XCTUnwrap(CookerCalibrator.calibrate([
            measurement(pitch: 3000, seconds: 2.5, rise: 40), measurement(pitch: 3100, seconds: 1.5, rise: 24),
        ]))
        XCTAssertEqual(calibration.minWhistleSeconds, 0.9, accuracy: 1e-9)
        XCTAssertEqual(calibration.sensitivityDb, 10)
        XCTAssertEqual(calibration.pitchHz, 3100, "median of two is the upper one")
    }

    func testApplyChangesOnlyTheBandAndTolerance() throws {
        let calibration = try XCTUnwrap(CookerCalibrator.calibrate([measurement()]))
        var settings = DetectorSettings()
        settings.sensitivityDb = 11
        calibration.apply(to: &settings)
        XCTAssertEqual(settings.band, calibration.band)
        XCTAssertEqual(settings.pitchTolerance, calibration.pitchTolerance)
        XCTAssertEqual(settings.sensitivityDb, 11, "sensitivity is set through the engine's slider")
        XCTAssertEqual(DetectorSettings().band, AudioPipeline.whistleBand)
    }

    func testLongestRunAllowsShortGaps() {
        XCTAssertNil(CookerCalibrator.longestRun([], maxGap: 2))
        XCTAssertNil(CookerCalibrator.longestRun([false, false], maxGap: 2))
        XCTAssertEqual(CookerCalibrator.longestRun([true], maxGap: 0), 0...0)
        XCTAssertEqual(CookerCalibrator.longestRun([true, true, false, true, false, false, false, true], maxGap: 1), 0...3)
        XCTAssertEqual(CookerCalibrator.longestRun([true, false, false, true, true, true], maxGap: 1), 3...5)
    }

    // MARK: Measuring

    private func frames(level: Float, hz: Float, seconds: Double, frameSeconds: Double = 0.02) -> [ClipFrame] {
        (0..<Int(seconds / frameSeconds)).map { i in
            ClipFrame(melDb: [], levelDb: level, bandDb: level - 3, bandRatio: 0.8,
                      dominantHz: hz + (i % 2 == 0 ? 20 : -20))
        }
    }

    func testMeasuresPitchLengthAndRise() throws {
        var clip = CapturedClip(frameSeconds: 0.02)
        clip.frames = frames(level: -70, hz: 600, seconds: 1) + frames(level: -35, hz: 3000, seconds: 2)
            + frames(level: -70, hz: 600, seconds: 1)
        let measured = try XCTUnwrap(CookerCalibrator.measure(clip))
        XCTAssertEqual(measured.pitchHz, 3000, accuracy: 25)
        XCTAssertEqual(measured.seconds, 2, accuracy: 0.05)
        XCTAssertEqual(measured.riseDb, 35, accuracy: 1)
        XCTAssertLessThan(measured.pitchSpread, 0.02)
    }

    func testNoWhistleInARecordingOfTheRoom() {
        var clip = CapturedClip(frameSeconds: 0.02)
        clip.frames = frames(level: -70, hz: 600, seconds: 3)
        XCTAssertNil(CookerCalibrator.measure(clip))
        XCTAssertNil(CookerCalibrator.measure(CapturedClip(frameSeconds: 0.02)))
    }

    func testAJumpingPitchIsNotAWhistle() {
        var clip = CapturedClip(frameSeconds: 0.02)
        let notes: [Float] = [2000, 3400, 2600, 4100, 1800, 3000, 2300, 3800]
        clip.frames = frames(level: -70, hz: 600, seconds: 1)
            + (0..<12).flatMap { frames(level: -35, hz: notes[$0 % notes.count], seconds: 0.18) }
        XCTAssertNil(CookerCalibrator.measure(clip))
    }

    // MARK: End to end, through the real FFT

    private func whistles(in file: String, settings: DetectorSettings) throws -> Int {
        let samples = try TeachSynth.testSound(file)
        let analyzer = SpectrumAnalyzer(fftSize: 2048)
        let detector = WhistleDetector(settings: settings)
        let dt = 1024 / TeachSynth.rate
        var count = 0
        var start = 0
        while start + 2048 <= samples.count {
            let frame = analyzer.analyze(samples[start..<start + 2048], sampleRate: TeachSynth.rate, band: settings.band)
            if detector.process(frame, dt: dt) { count += 1 }
            start += 1024
        }
        return count
    }

    private func calibrated(from file: String) throws -> (WhistleMeasurement, DetectorSettings) {
        let clip = CapturedClip.make(samples: try TeachSynth.testSound(file), sampleRate: TeachSynth.rate)
        let measured = try XCTUnwrap(CookerCalibrator.measure(clip), file)
        let calibration = try XCTUnwrap(CookerCalibrator.calibrate([measured]))
        var settings = DetectorSettings()
        settings.sensitivityDb = Float(calibration.sensitivityDb)
        settings.minWhistleSeconds = calibration.minWhistleSeconds
        calibration.apply(to: &settings)
        return (measured, settings)
    }

    func testLearnsTheLowCookerAndStillCountsOnlyWhistles() throws {
        let (measured, settings) = try calibrated(from: "whistle_low.wav")
        XCTAssertEqual(measured.pitchHz, 1900, accuracy: 100)
        XCTAssertTrue(settings.band.contains(1900))
        XCTAssertEqual(try whistles(in: "whistle_low.wav", settings: settings), 1)
        for file in ["smoke_alarm.wav", "speech_male.wav", "speech_female.wav", "mixer_grinder.wav"] {
            XCTAssertEqual(try whistles(in: file, settings: settings), 0, file)
        }
    }

    func testCalibratedOnTheClassicWhistleTheKitchenSessionStillCountsThree() throws {
        let (measured, settings) = try calibrated(from: "whistle_classic.wav")
        XCTAssertEqual(measured.pitchHz, 2800, accuracy: 100)
        XCTAssertEqual(try whistles(in: "session_3_whistles.wav", settings: settings), 3)
        // The same cooker heard from another room, 20 dB quieter.
        XCTAssertEqual(try whistles(in: "whistle_quiet.wav", settings: settings), 1)
    }

    // MARK: Saving

    func testStoreRoundTripAndReset() throws {
        let suite = "cooker-calibration-tests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertNil(CookerCalibrationStore.load(from: defaults))
        let calibration = try XCTUnwrap(CookerCalibrator.calibrate([measurement()]))
        CookerCalibrationStore.save(calibration, to: defaults)
        XCTAssertEqual(CookerCalibrationStore.load(from: defaults), calibration)
        CookerCalibrationStore.clear(in: defaults)
        XCTAssertNil(CookerCalibrationStore.load(from: defaults))
    }
}
