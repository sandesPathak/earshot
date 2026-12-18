import XCTest
@testable import WhistleCounter

final class AlertExtrasTests: XCTestCase {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    // MARK: Light flash

    func testFlashEndsWhereTheLightStarted() {
        XCTAssertEqual(FlashPattern.steps(startingOn: false), [true, false, true, false, true, false])
        XCTAssertEqual(FlashPattern.steps(startingOn: true), [false, true, false, true, false, true])
        XCTAssertEqual(FlashPattern.steps(startingOn: true, flashes: 1), [false, true])
        XCTAssertEqual(FlashPattern.steps(startingOn: true, flashes: 0), [])
        XCTAssertEqual(FlashPattern.steps(startingOn: false, flashes: -2), [])
    }

    // MARK: Calming rule

    func testCalmingWaitsForTheAlarmNumber() {
        XCTAssertFalse(CalmingRule.shouldPlay(mode: .alarmAt(3), count: 2, alarmRinging: false, lastPlayed: nil,
                                              gapMinutes: 5, now: now))
        XCTAssertTrue(CalmingRule.shouldPlay(mode: .alarmAt(3), count: 3, alarmRinging: false, lastPlayed: nil,
                                             gapMinutes: 5, now: now))
        XCTAssertTrue(CalmingRule.shouldPlay(mode: .everyTime, count: 1, alarmRinging: false, lastPlayed: nil,
                                             gapMinutes: 5, now: now))
        XCTAssertTrue(CalmingRule.shouldPlay(mode: .silent, count: 1, alarmRinging: false, lastPlayed: nil,
                                             gapMinutes: 5, now: now))
    }

    func testCalmingNeverPlaysOverAnAlarm() {
        XCTAssertFalse(CalmingRule.shouldPlay(mode: .everyTime, count: 9, alarmRinging: true, lastPlayed: nil,
                                              gapMinutes: 5, now: now))
    }

    func testCalmingIsRateLimited() {
        let fiveMinutesAgo = now.addingTimeInterval(-300)
        XCTAssertFalse(CalmingRule.shouldPlay(mode: .everyTime, count: 1, alarmRinging: false,
                                              lastPlayed: fiveMinutesAgo.addingTimeInterval(1), gapMinutes: 5, now: now))
        XCTAssertTrue(CalmingRule.shouldPlay(mode: .everyTime, count: 1, alarmRinging: false,
                                             lastPlayed: fiveMinutesAgo, gapMinutes: 5, now: now))
    }

    func testCalmingSettingsDecodeWithDefaults() throws {
        let decoded = try JSONDecoder().decode(CalmingSettings.self, from: Data(#"{"isOn":true,"choice":"later"}"#.utf8))
        XCTAssertTrue(decoded.isOn)
        XCTAssertEqual(decoded.choice, .brownNoise)
        XCTAssertEqual(decoded.seconds, 30)
        XCTAssertEqual(decoded.gapMinutes, 5)
        XCTAssertFalse(CalmingSettings().isOn, "Calming sounds are off until the user turns them on")
    }

    // MARK: Generated sounds

    func testBrownNoiseIsSoftAndMostlyLow() {
        let samples = CalmingAudio.brownNoiseSamples(seconds: 2)
        XCTAssertEqual(samples.count, 2 * CalmingAudio.sampleRate)
        XCTAssertEqual(samples.map(abs).max() ?? 0, 0.5, accuracy: 0.01, "Normalised to half scale")
        XCTAssertEqual(samples.first, 0, "Fades in, so the loop doesn't click")
        // Brown noise changes slowly from one sample to the next; white noise would jump about.
        let meanStep = zip(samples, samples.dropFirst()).map { abs($1 - $0) }.reduce(0, +) / Float(samples.count - 1)
        let meanLevel = samples.map(abs).reduce(0, +) / Float(samples.count)
        XCTAssertLessThan(meanStep, meanLevel * 0.5)   // white noise: about 1.3
        XCTAssertEqual(samples, CalmingAudio.brownNoiseSamples(seconds: 2), "Same sound every time")
    }

    func testSoftToneLoopsCleanly() {
        let samples = CalmingAudio.softToneSamples()
        XCTAssertEqual(samples.count, 5 * CalmingAudio.sampleRate)
        XCTAssertLessThanOrEqual(samples.map(abs).max() ?? 1, 0.6)
        XCTAssertEqual(samples.first ?? 1, 0, accuracy: 0.001)
        XCTAssertEqual(samples.last ?? 1, 0, accuracy: 0.01)
    }

    func testWavHeader() {
        let data = CalmingAudio.wav([0, 0.5, -0.5, 2])
        XCTAssertEqual(data.count, 44 + 8)
        XCTAssertEqual(String(decoding: data.prefix(4), as: UTF8.self), "RIFF")
        XCTAssertEqual(String(decoding: data[8..<12], as: UTF8.self), "WAVE")
        let lastSample = data.suffix(2).withUnsafeBytes { $0.loadUnaligned(as: Int16.self) }
        XCTAssertEqual(lastSample, Int16.max, "Out-of-range samples are clipped, not wrapped")
    }
}
