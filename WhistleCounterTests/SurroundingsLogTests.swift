import XCTest
@testable import WhistleCounter

final class SurroundingsLogTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 2_000_000)
    private func at(_ s: Double) -> Date { t0.addingTimeInterval(s) }

    func testContinuousSoundIsOneRowWithADuration() {
        var log = SurroundingsLog()
        for i in 0..<200 { log.feed(["music": 0.9], source: .unknown, at: at(Double(i) * 0.75)) }
        XCTAssertEqual(log.entries.count, 1)
        XCTAssertEqual(log.entries[0].detail, "for 2 min")
    }

    func testRepeatedBarksMergeIntoOneRow() {
        var log = SurroundingsLog()
        for start in [0.0, 20, 45] {
            log.feed(["dog_bark": 0.9], source: .unknown, at: at(start))
            log.feed(["dog": 0.8], source: .unknown, at: at(start + 0.75))
        }
        XCTAssertEqual(log.entries.count, 1)
        XCTAssertEqual(log.entries[0].sound.name, "Dog barking")
        XCTAssertEqual(log.entries[0].detail, "3 times")
    }

    func testNewestFirstAndLongGapsStartNewRows() {
        var log = SurroundingsLog()
        twice(&log, ["door_bell": 0.9], at: 0)
        twice(&log, ["speech": 0.9], source: .smallSpeaker, at: 10)
        twice(&log, ["door_bell": 0.9], at: 300)
        XCTAssertEqual(log.entries.map(\.sound.name), ["Doorbell", "Someone talking", "Doorbell"])
        XCTAssertEqual(log.entries[1].detail, "from a phone speaker")
    }

    private func twice(_ log: inout SurroundingsLog, _ c: [String: Double], source: SoundSource = .unknown, at s: Double) {
        log.feed(c, source: source, at: at(s))
        log.feed(c, source: source, at: at(s + 0.75))
    }

    func testOneResultIsNotEnough() {
        var log = SurroundingsLog()
        log.feed(["cat_meow": 0.9], source: .unknown, at: at(0))
        log.feed([:], source: .unknown, at: at(0.75))
        log.feed([:], source: .unknown, at: at(1.5))
        log.feed([:], source: .unknown, at: at(2.25))
        XCTAssertTrue(log.entries.isEmpty)
        twice(&log, ["cat_meow": 0.9], at: 10)
        XCTAssertEqual(log.entries.map(\.sound.name), ["Cat meowing"])
    }

    func testOldEvidenceDoesNotCarryOverAGap() {
        var log = SurroundingsLog()
        log.feed(["door_slam": 0.9], source: .unknown, at: at(0))
        log.feed(["door_slam": 0.9], source: .unknown, at: at(5))
        XCTAssertTrue(log.entries.isEmpty)
    }

    func testOverMusicOtherSoundsMustBeClearer() {
        var log = SurroundingsLog()
        for i in 0..<6 { log.feed(["music": 0.85, "cat_meow": 0.72, "door_slam": 0.7], source: .unknown, at: at(Double(i) * 0.75)) }
        XCTAssertEqual(log.entries.map(\.sound.name), ["Music"])
        twice(&log, ["music": 0.85, "dog_bark": 0.88], at: 5)
        XCTAssertEqual(log.entries.first?.sound.name, "Dog barking")
    }

    func testEngineSoundsAreACarEngineWithTheirLabels() {
        var log = SurroundingsLog()
        log.feed(["engine_idling": 0.65, "engine": 0.61], source: .unknown, at: at(0))
        log.feed(["engine_idling": 0.82], source: .unknown, at: at(0.75))
        XCTAssertEqual(log.entries.first?.sound.name, "Car engine")
        XCTAssertEqual(log.entries.first?.labelLine, "Engine idling 82%")
        XCTAssertEqual(log.entries.first?.peak, 0.82)
    }

    func testDoorIsOneHomeSound() {
        var log = SurroundingsLog()
        log.feed(["door_slam": 0.8], source: .unknown, at: at(0))
        log.feed(["door": 0.7], source: .unknown, at: at(0.75))
        XCTAssertEqual(log.entries.map(\.sound.name), ["Door"])
    }

    func testSmokeAlarmIsListedFromOneClearResult() {
        var log = SurroundingsLog()
        log.feed(["smoke_detector": 0.9], source: .unknown, at: at(0))
        XCTAssertEqual(log.entries.map(\.sound.name), ["Smoke alarm"])
    }

    func testHiddenSoundsAreNeverListed() {
        var log = SurroundingsLog()
        log.muted = ["cat"]
        twice(&log, ["cat_meow": 0.95], at: 0)
        XCTAssertTrue(log.entries.isEmpty)
    }

    func testEachRepeatTimeIsKept() {
        var log = SurroundingsLog()
        for s in [0.0, 30, 60] { twice(&log, ["dog_bark": 0.9], at: s) }
        XCTAssertEqual(log.entries.first?.times, [at(0.75), at(30.75), at(60.75)])
    }

    func testOddLowConfidenceGuessesAreLeftOut() {
        var log = SurroundingsLog()
        log.feed(["insect": 0.71, "silence": 0.99, "speech": 0.4], source: .unknown, at: at(0))
        XCTAssertTrue(log.entries.isEmpty)
    }

    func testOneOffOddGuessIsIgnoredButRepeatedOneIsListed() {
        var log = SurroundingsLog()
        log.feed(["music": 0.8, "horse_neigh": 0.93], source: .unknown, at: at(0))
        log.feed(["music": 0.8], source: .unknown, at: at(0.75))
        XCTAssertEqual(log.entries.map(\.sound.name), ["Music"])
        log.feed(["music": 0.8], source: .unknown, at: at(1.5))
        log.feed(["music": 0.8], source: .unknown, at: at(2.25))
        XCTAssertEqual(log.entries.count, 1)
    }
}
