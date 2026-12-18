import XCTest
@testable import WhistleCounter

final class TrendsTests: XCTestCase {
    /// 10 PM local time, so an 8-hour session crosses midnight wherever the tests run.
    private let night0 = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 22))!

    /// A session starting `day` days after `night0` at night, with snoring for `snoreMinutes`
    /// (in `snoreBouts` stretches) and `barks` separate barks.
    private func night(_ day: Int, snoreMinutes: Double = 0, snoreBouts: Int = 1, barks: Int = 0,
                       tags: [String]? = nil, overnight: Bool = true) -> SessionSummary {
        let start = night0.addingTimeInterval(Double(day) * 86_400)
        var items: [SessionSummary.Item] = []
        if snoreMinutes > 0 {
            items.append(.init(soundID: "snoring", occurrences: snoreBouts, seconds: snoreMinutes * 60, first: start, last: start))
        }
        if barks > 0 {
            items.append(.init(soundID: "dog", occurrences: barks, seconds: Double(barks) * 3, first: start, last: start))
        }
        let length: TimeInterval = overnight ? 8 * 3600 : 60
        return SessionSummary(start: start, end: start.addingTimeInterval(length), items: items, counters: [],
                              moments: [], tags: tags)
    }

    func testMetricIsMinutesForLongSoundsAndCountForShortOnes() {
        let sessions = [night(0, snoreMinutes: 40, snoreBouts: 3, barks: 5)]
        XCTAssertEqual(Trends.metric(for: "snoring", in: sessions), .minutes)
        XCTAssertEqual(Trends.metric(for: "dog", in: sessions), .count)
        XCTAssertEqual(Trends.metric(for: "doorbell", in: sessions), .count)
    }

    func testTrendUsesLastFourteenSessionsOldestFirstWithZeroWhenNotHeard() {
        // Newest first, as the engine keeps them: day 19 down to day 0.
        let sessions = (0..<20).reversed().map { night($0, snoreMinutes: $0 % 2 == 0 ? Double($0) : 0, snoreBouts: 1) }
        let trend = Trends.trend(for: "snoring", in: sessions)
        XCTAssertEqual(trend.metric, .minutes)
        XCTAssertEqual(trend.points.count, 14)
        XCTAssertEqual(trend.points.first?.date, sessions[13].start)
        XCTAssertEqual(trend.points.last?.date, sessions[0].start)
        XCTAssertEqual(trend.points.map(\.value), [6, 0, 8, 0, 10, 0, 12, 0, 14, 0, 16, 0, 18, 0])
    }

    func testBarksTrendCountsOccurrences() {
        let trend = Trends.trend(for: "dog", in: [night(1, barks: 7), night(0, barks: 2)])
        XCTAssertEqual(trend.metric, .count)
        XCTAssertEqual(trend.points.map(\.value), [2, 7])
    }

    func testTopSoundsRankBySessionsThenTimes() {
        let sessions = [night(2, barks: 1), night(1, snoreMinutes: 10, barks: 9), night(0, snoreMinutes: 5)]
        // Both in two sessions; barks were heard 10 times, snoring twice.
        XCTAssertEqual(Trends.topSounds(in: sessions), ["dog", "snoring"])
        XCTAssertEqual(Trends.topSounds(in: sessions, limit: 1), ["dog"])
        XCTAssertEqual(Trends.topSounds(in: []), [])
    }

    func testTagComparisonAveragesBothGroupsCountingQuietNightsAsZero() {
        let sessions = [
            night(4, snoreMinutes: 50, tags: ["Alcohol"]),
            night(3, snoreMinutes: 34, tags: ["alcohol", "Cold"]),
            night(2, snoreMinutes: 30),
            night(1, snoreMinutes: 24, tags: ["Cold"]),
            night(0),                                        // no snoring at all: counts as 0
        ]
        let comparison = Trends.comparison(soundID: "snoring", tag: "Alcohol", in: sessions)
        XCTAssertEqual(comparison?.taggedAverage, 42)
        XCTAssertEqual(comparison?.otherAverage, 18)
        XCTAssertEqual(comparison?.taggedSessions, 2)
        XCTAssertEqual(comparison?.otherSessions, 3)
        XCTAssertEqual(comparison?.sentence(soundName: "Snoring"),
                       "Snoring averaged 42 min on nights tagged alcohol vs 18 min otherwise.")
    }

    func testNoComparisonWithoutTwoSessionsOnEachSide() {
        XCTAssertNil(Trends.comparison(soundID: "snoring", tag: "Alcohol", in: []))
        XCTAssertNil(Trends.comparison(soundID: "snoring", tag: "Alcohol", in: [night(0, snoreMinutes: 5)]))
        let oneTagged = [night(3, snoreMinutes: 5, tags: ["Alcohol"]), night(2), night(1), night(0)]
        XCTAssertNil(Trends.comparison(soundID: "snoring", tag: "Alcohol", in: oneTagged))
        let oneOther = [night(3, tags: ["Alcohol"]), night(2, tags: ["Alcohol"]), night(1, tags: ["Alcohol"]), night(0)]
        XCTAssertNil(Trends.comparison(soundID: "snoring", tag: "Alcohol", in: oneOther))
        let twoEach = [night(3, tags: ["Alcohol"]), night(2, tags: ["Alcohol"]), night(1), night(0)]
        XCTAssertNotNil(Trends.comparison(soundID: "snoring", tag: "Alcohol", in: twoEach))
    }

    func testDaytimeSessionsSaySessionsAndCountsReadNaturally() {
        let sessions = [night(3, barks: 6, tags: ["Guests"], overnight: false),
                        night(1, barks: 5, tags: ["Guests"], overnight: false), night(0, barks: 2, overnight: false),
                        night(2, barks: 1, overnight: false)]
        let comparison = Trends.comparison(soundID: "dog", tag: "Guests", in: sessions)
        XCTAssertEqual(comparison?.sentence(soundName: "Dog barking"),
                       "Dog barking averaged 5.5 times on sessions tagged guests vs 1.5 times otherwise.")
    }

    func testComparisonsListEveryTagBiggestDifferenceFirst() {
        let sessions = [night(4, snoreMinutes: 60, tags: ["Alcohol", "Cold"]), night(3, snoreMinutes: 50, tags: ["Alcohol"]),
                        night(2, snoreMinutes: 20, tags: ["Cold"]), night(1, snoreMinutes: 10), night(0),
                        night(5, tags: ["Guests"])]
        let tags = Trends.comparisons(soundID: "snoring", in: sessions).map(\.tag)
        XCTAssertEqual(tags, ["Alcohol", "Cold"])   // 55 vs 7.5 beats 40 vs 15; one "Guests" session isn't enough
        XCTAssertEqual(Trends.tagsInUse(sessions), ["Alcohol", "Cold", "Guests"])
    }

    func testMetricFormatting() {
        XCTAssertEqual(TrendMetric.minutes.format(41.6), "42 min")
        XCTAssertEqual(TrendMetric.minutes.format(72), "1 h 12 min")
        XCTAssertEqual(TrendMetric.count.format(1), "once")
        XCTAssertEqual(TrendMetric.count.format(2.25), "2.3 times")
        XCTAssertEqual(TrendMetric.count.format(0), "0 times")
    }

    // MARK: Tags

    func testTagHelpers() {
        XCTAssertEqual(SessionTags.clean("  window open \n"), "window open")
        XCTAssertNil(SessionTags.clean("   "))
        XCTAssertEqual(SessionTags.merged(["Cold", "Guests"], ["cold", "Hot drink"]), ["Cold", "Guests", "Hot drink"])
        XCTAssertTrue(night(0, tags: ["Alcohol"]).hasTag("alcohol"))
        XCTAssertEqual(night(0).tagList, [])
    }
}
