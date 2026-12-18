import XCTest
@testable import WhistleCounter

/// Summaries already saved on the phone were written before tags and event lists existed.
final class SummaryTagsSavedDataTests: XCTestCase {
    /// summaries.json exactly as the previous version of the app wrote it.
    private let oldJSON = """
    [{"id":"7D2B1C3E-0F7A-4E5B-9C1D-2A3B4C5D6E7F","start":787700000,"end":787728000,
      "items":[{"soundID":"snoring","occurrences":3,"seconds":2520,"first":787704200,"last":787716000}],
      "counters":[{"soundID":"cooker_whistle","name":"Cooker whistle","count":2,"target":3,"unit":"whistles"}],
      "moments":[{"id":"1A2B3C4D-0F7A-4E5B-9C1D-2A3B4C5D6E7F","soundID":"dog","at":787710000,"detail":"3 times"}]}]
    """

    func testOldSummariesDecodeWithoutTagsOrEvents() throws {
        let summaries = try JSONDecoder().decode([SessionSummary].self, from: Data(oldJSON.utf8))
        XCTAssertEqual(summaries.count, 1)
        XCTAssertNil(summaries[0].tags)
        XCTAssertNil(summaries[0].events)
        XCTAssertEqual(summaries[0].tagList, [])
        XCTAssertEqual(summaries[0].items.first?.seconds, 2520)
        XCTAssertEqual(summaries[0].moments.first?.soundID, "dog")
    }

    func testNewFieldsRoundTrip() throws {
        var summary = try JSONDecoder().decode([SessionSummary].self, from: Data(oldJSON.utf8))[0]
        summary.tags = ["Alcohol", "Window open"]
        summary.events = [SessionEvent(soundID: "dog", start: summary.start, end: summary.start.addingTimeInterval(4))]
        let decoded = try JSONDecoder().decode(SessionSummary.self, from: JSONEncoder().encode(summary))
        XCTAssertEqual(decoded, summary)
    }

    func testEventsUseShortKeys() throws {
        let event = SessionEvent(soundID: "dog", start: Date(timeIntervalSinceReferenceDate: 1),
                                 end: Date(timeIntervalSinceReferenceDate: 2))
        let json = String(decoding: try JSONEncoder().encode(event), as: UTF8.self)
        XCTAssertTrue(json.contains("\"s\":1"), json)
        XCTAssertFalse(json.contains("soundID"), json)
    }
}
