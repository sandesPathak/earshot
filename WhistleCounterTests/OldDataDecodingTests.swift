import XCTest
@testable import WhistleCounter

/// The phone already has saved summaries and settings. Every new field must load from them.
final class OldDataDecodingTests: XCTestCase {
    /// A summary exactly as the version before clips and loudness saved it.
    private let oldSummaries = """
    [{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","start":787700000,"end":787728800,
      "items":[{"soundID":"dog","occurrences":2,"seconds":0,"first":787705000,"last":787705030}],
      "counters":[{"soundID":"cooker_whistle","name":"Cooker whistle","count":3,"target":3,"unit":"whistles"}],
      "moments":[{"id":"7F9619FF-8B86-D011-B42D-00C04FC964FF","soundID":"dog","at":787705000,"detail":"2 times"}]}]
    """

    func testOldSummariesStillLoad() throws {
        let summaries = try JSONDecoder().decode([SessionSummary].self, from: Data(oldSummaries.utf8))
        XCTAssertEqual(summaries.count, 1)
        XCTAssertNil(summaries[0].loudest)
        XCTAssertNil(summaries[0].moments[0].clipID)
        XCTAssertEqual(summaries[0].moments[0].sound.name, "Dog barking")
        XCTAssertEqual(summaries[0].counters[0].line, "3 of 3 whistles")
    }

    func testNewFieldsRoundTrip() throws {
        let clip = UUID()
        var log = SurroundingsLog()
        let t0 = Date(timeIntervalSinceReferenceDate: 787_700_000)
        log.feed(["dog_bark": 0.9], source: .unknown, at: t0, peakDb: -30)
        log.feed(["dog_bark": 0.9], source: .unknown, at: t0.addingTimeInterval(0.75), peakDb: -30)
        let summary = SessionSummary.make(start: t0, end: t0.addingTimeInterval(60), timeline: log.entries,
                                          trackers: [], clipIDs: [log.entries[0].id: clip])
        let decoded = try JSONDecoder().decode(SessionSummary.self, from: JSONEncoder().encode(summary))
        XCTAssertEqual(decoded, summary)
        XCTAssertEqual(decoded.moments[0].clipID, clip)
        XCTAssertEqual(decoded.loudest?.dbfs, -30)
    }

    func testRemoteAlertSettingsFillInMissingFields() throws {
        let empty = try JSONDecoder().decode(RemoteAlertSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(empty, RemoteAlertSettings())
        let partial = try JSONDecoder().decode(RemoteAlertSettings.self,
                                               from: Data(#"{"isEnabled":true,"service":"carrier-pigeon"}"#.utf8))
        XCTAssertTrue(partial.isEnabled)
        XCTAssertEqual(partial.service, .ntfy, "an unknown service falls back to the default")
        XCTAssertEqual(partial.ntfyServer, "https://ntfy.sh")
    }

    func testClipIndexRoundTrips() throws {
        let clip = ClipInfo(id: UUID(), soundID: "baby", happeningID: nil, at: Date(timeIntervalSince1970: 0), bytes: 42)
        XCTAssertEqual(try JSONDecoder().decode(ClipInfo.self, from: JSONEncoder().encode(clip)), clip)
    }
}
