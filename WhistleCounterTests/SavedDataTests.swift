import XCTest
@testable import WhistleCounter

/// The phone has trackers and summaries saved by earlier builds; they must keep loading.
final class SavedDataTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    /// Exactly what the build before alert rules wrote to "trackers.v2".
    private let oldTrackers = """
    [{"id":"0B5C1C1E-6A8B-4F8E-9A43-0D6A0A7C1E01","soundID":"cooker_whistle","mode":{"alarmAt":{"_0":3}},
      "times":[787000000],"alarmDone":false},
     {"id":"0B5C1C1E-6A8B-4F8E-9A43-0D6A0A7C1E02","soundID":"baby","mode":{"everyTime":{}},
      "times":[],"alarmDone":true}]
    """

    func testOldTrackersLoadWithTodaysBehaviour() throws {
        let trackers = try decode([Tracker].self, oldTrackers)
        XCTAssertEqual(trackers.map(\.soundID), ["cooker_whistle", "baby"])
        XCTAssertEqual(trackers[0].mode, .alarmAt(3))
        XCTAssertEqual(trackers[0].count, 1)
        XCTAssertTrue(trackers[1].alarmDone)
        for tracker in trackers {
            XCTAssertNil(tracker.alertRules)
            XCTAssertEqual(tracker.rules, AlertRules.standard)
        }
    }

    func testStandardRulesMatchTheOldGate() {
        let rules = AlertRules.standard
        XCTAssertEqual(rules.minSeconds, 0)
        XCTAssertEqual(rules.cooldownSeconds, 0)
        XCTAssertNil(rules.quietHours)
        XCTAssertEqual(rules.sensitivity.threshold, EventGate().onThreshold)
    }

    func testTrackerWithRulesRoundTrips() throws {
        var tracker = Tracker(sound: SoundCatalog.sound(id: "baby"))
        tracker.rules = AlertRules(minSeconds: 30, cooldownSeconds: 300,
                                   quietHours: QuietHours(startMinute: 1320, endMinute: 420, silenceAlarms: true),
                                   sensitivity: .high)
        let decoded = try JSONDecoder().decode(Tracker.self, from: JSONEncoder().encode(tracker))
        XCTAssertEqual(decoded, tracker)
        XCTAssertEqual(decoded.rules.quietHours?.silenceAlarms, true)
    }

    func testPartialRulesFillInDefaults() throws {
        let json = """
        {"id":"0B5C1C1E-6A8B-4F8E-9A43-0D6A0A7C1E03","soundID":"dog","mode":{"silent":{}},"times":[],
         "alarmDone":false,"alertRules":{"cooldownSeconds":300,"quietHours":{"startMinute":60,"endMinute":120},
         "sensitivity":"extreme"}}
        """
        let rules = try decode(Tracker.self, json).rules
        XCTAssertEqual(rules.cooldownSeconds, 300)
        XCTAssertEqual(rules.minSeconds, 0)
        XCTAssertEqual(rules.quietHours, QuietHours(startMinute: 60, endMinute: 120, silenceAlarms: false))
        XCTAssertEqual(rules.sensitivity, .normal, "an unknown value falls back instead of losing the tracker")
    }

    /// Exactly what the build before gaps wrote to summaries.json.
    private let oldSummaries = """
    [{"id":"0B5C1C1E-6A8B-4F8E-9A43-0D6A0A7C1E04","start":787000000,"end":787028800,
      "items":[{"soundID":"dog","occurrences":3,"seconds":0,"first":787001000,"last":787002000}],
      "counters":[{"soundID":"cooker_whistle","name":"Cooker whistle","count":3,"target":3,"unit":"whistles"}],
      "moments":[{"id":"0B5C1C1E-6A8B-4F8E-9A43-0D6A0A7C1E05","soundID":"dog","at":787001000,"detail":"3 times"}]}]
    """

    func testOldSummariesLoadWithoutGaps() throws {
        let summaries = try decode([SessionSummary].self, oldSummaries)
        XCTAssertEqual(summaries.count, 1)
        XCTAssertNil(summaries[0].gaps)
        XCTAssertEqual(summaries[0].gapSeconds, 0)
        XCTAssertEqual(summaries[0].headline, "Dog barking 3 times.")
        XCTAssertEqual(summaries[0].counters.first?.line, "3 of 3 whistles")
    }

    func testSummaryWithGapsRoundTrips() throws {
        let start = Date(timeIntervalSince1970: 1_000_000)
        let gap = ListeningGap(start: start.addingTimeInterval(60), end: start.addingTimeInterval(200),
                               reason: .interruption)
        let summary = SessionSummary.make(start: start, end: start.addingTimeInterval(3600), timeline: [],
                                          trackers: [], gaps: [gap])
        let decoded = try JSONDecoder().decode(SessionSummary.self, from: JSONEncoder().encode(summary))
        XCTAssertEqual(decoded, summary)
        XCTAssertEqual(decoded.gaps, [gap])
    }
}
