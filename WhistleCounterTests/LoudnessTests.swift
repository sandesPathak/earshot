import XCTest
@testable import WhistleCounter

final class LoudnessTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 2_000_000)
    private func at(_ s: Double) -> Date { t0.addingTimeInterval(s) }

    func testBandEdges() {
        // Approximate dB = dBFS + 110: quiet < 50 ≤ moderate < 70 ≤ loud < 85 ≤ very loud.
        XCTAssertEqual(Loudness.band(dbfs: -120), .quiet)
        XCTAssertEqual(Loudness.band(dbfs: -60.1), .quiet)
        XCTAssertEqual(Loudness.band(dbfs: -60), .moderate)
        XCTAssertEqual(Loudness.band(dbfs: -40.1), .moderate)
        XCTAssertEqual(Loudness.band(dbfs: -40), .loud)
        XCTAssertEqual(Loudness.band(dbfs: -25.1), .loud)
        XCTAssertEqual(Loudness.band(dbfs: -25), .veryLoud)
        XCTAssertEqual(Loudness.band(dbfs: 0), .veryLoud)
    }

    func testBandsAreOrdered() {
        XCTAssertEqual(LoudnessBand.allCases.sorted(), [.quiet, .moderate, .loud, .veryLoud])
    }

    func testDescriptionRoundsToFiveDecibels() {
        XCTAssertEqual(Loudness.describe(dbfs: -35), "Loud, about 75 dB")
        XCTAssertEqual(Loudness.describe(dbfs: -33.4), "Loud, about 75 dB")
        XCTAssertEqual(Loudness.describe(dbfs: -12), "Very loud, about 100 dB")
        XCTAssertEqual(Loudness.describe(dbfs: -75), "Quiet, about 35 dB")
        XCTAssertEqual(Loudness.describe(dbfs: -130), "Quiet, about 0 dB", "never below zero")
    }

    func testWindowKeepsTheLoudestOfTheLastThreeSeconds() {
        var window = LoudnessWindow()
        XCTAssertNil(window.peak(at: at(0)))
        window.add(-30, at: at(0))
        window.add(-50, at: at(1))
        XCTAssertEqual(window.peak(at: at(2)), -30)
        XCTAssertEqual(window.peak(at: at(3.5)), -50, "the -30 reading is too old")
        XCTAssertNil(window.peak(at: at(10)))
        window.reset()
        XCTAssertNil(window.peak(at: at(1)))
    }

    func testTimelineKeepsEachSoundsPeak() {
        var log = SurroundingsLog()
        log.feed(["dog_bark": 0.9], source: .unknown, at: at(0), peakDb: -40)
        log.feed(["dog_bark": 0.9], source: .unknown, at: at(0.75), peakDb: -28)
        log.feed(["dog_bark": 0.9], source: .unknown, at: at(1.5), peakDb: -45)
        XCTAssertEqual(log.entries[0].loudestDb, -28)
        XCTAssertEqual(log.entries[0].loudestAt, at(0.75))
        XCTAssertEqual(log.entries[0].loudnessLine, "Loud, about 80 dB")

        // A repeat a minute later counts on the same row and can raise the peak.
        log.feed(["dog_bark": 0.9], source: .unknown, at: at(60), peakDb: -20)
        log.feed(["dog_bark": 0.9], source: .unknown, at: at(60.75), peakDb: -20)
        XCTAssertEqual(log.entries[0].loudestDb, -20)
    }

    func testNoLevelMeansNoLoudness() {
        var log = SurroundingsLog()
        log.note(SoundCatalog.cookerWhistleID, at: at(0))
        XCTAssertNil(log.entries[0].loudestDb)
        XCTAssertNil(log.entries[0].loudnessLine)
        log.note(SoundCatalog.cookerWhistleID, at: at(2), peakDb: -38)
        XCTAssertEqual(log.entries[0].loudestDb, -38)
    }

    func testSummaryNamesTheLoudestMoment() throws {
        var log = SurroundingsLog()
        log.feed(["snoring": 0.9], source: .unknown, at: at(0), peakDb: -50)
        log.feed(["snoring": 0.9], source: .unknown, at: at(0.75), peakDb: -50)
        // The first result alone doesn't list a bark (two of three are needed), so its level
        // counts from the second one; the engine's 3 s loudness window covers both.
        log.feed(["dog_bark": 0.9], source: .unknown, at: at(600), peakDb: -24)
        log.feed(["dog_bark": 0.9], source: .unknown, at: at(600.75), peakDb: -24)
        log.feed(["dog_bark": 0.9], source: .unknown, at: at(601.5), peakDb: -22)
        let summary = SessionSummary.make(start: at(0), end: at(3600), timeline: log.entries, trackers: [])
        let loudest = try XCTUnwrap(summary.loudest)
        XCTAssertEqual(loudest.soundID, "dog")
        XCTAssertEqual(loudest.dbfs, -22)
        XCTAssertEqual(loudest.at, at(601.5))
        let time = at(601.5).formatted(date: .omitted, time: .shortened)
        XCTAssertEqual(loudest.line, "Dog barking at \(time), very loud")
    }

    func testSummaryWithoutLevelsHasNoLoudest() {
        var log = SurroundingsLog()
        log.note("doorbell", at: at(0))
        XCTAssertNil(SessionSummary.make(start: at(0), end: at(60), timeline: log.entries, trackers: []).loudest)
    }
}
