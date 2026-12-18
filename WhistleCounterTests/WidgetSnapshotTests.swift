import XCTest
@testable import WhistleCounter

final class WidgetSnapshotTests: XCTestCase {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func cookerTracker(count: Int) -> Tracker {
        var tracker = Tracker(sound: SoundCatalog.sound(id: SoundCatalog.cookerWhistleID))
        tracker.times = (0..<count).map { now.addingTimeInterval(Double(-$0) * 60) }
        return tracker
    }

    func testRoundTrip() throws {
        let snapshot = WidgetSnapshot(isListening: true, startedAt: now, waitingUntil: nil, endsAt: now.addingTimeInterval(60),
                                      cooker: .init(name: "Cooker whistle", symbol: "cooktop.fill", tint: 0xFF9500, count: 2,
                                                    target: 3, unit: "whistles"),
                                      lastSummary: .init(headline: "Snoring 40 min.", end: now),
                                      top: [.init(name: "Dog barking", symbol: "dog.fill", tint: 0x34C759, detail: "3 times")])
        let decoded = try JSONDecoder().decode(WidgetSnapshot.self, from: JSONEncoder().encode(snapshot))
        XCTAssertEqual(decoded, snapshot)
    }

    func testEmptyOrPartialJSONDecodesWithDefaults() throws {
        let empty = try JSONDecoder().decode(WidgetSnapshot.self, from: Data("{}".utf8))
        XCTAssertEqual(empty, WidgetSnapshot())
        // A newer app might add fields or change one the widget can't read: keep the rest.
        let partial = try JSONDecoder().decode(WidgetSnapshot.self,
                                               from: Data(#"{"isListening":true,"top":"oops","extra":1}"#.utf8))
        XCTAssertTrue(partial.isListening)
        XCTAssertEqual(partial.top, [])
    }

    func testFileSaveAndLoad() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertEqual(WidgetSnapshot.load(from: url), WidgetSnapshot())
        let snapshot = WidgetSnapshot(isListening: true, startedAt: now)
        snapshot.save(to: url)
        XCTAssertEqual(WidgetSnapshot.load(from: url), snapshot)
    }

    func testListeningLine() {
        let snapshot = WidgetSnapshot(isListening: true, startedAt: now)
        XCTAssertEqual(snapshot.listeningLine(at: now.addingTimeInterval(23 * 60 + 40)), "Listening, 23 min")
        XCTAssertEqual(snapshot.listeningLine(at: now.addingTimeInterval(2 * 3600)), "Listening, 2 h")
        XCTAssertEqual(snapshot.listeningLine(at: now.addingTimeInterval(65 * 60)), "Listening, 1 h 5 min")
        XCTAssertEqual(WidgetSnapshot().listeningLine(at: now), "Not listening")
    }

    func testMakeWhileListeningUsesTheCookerAndThisSessionsSounds() {
        var log = SurroundingsLog()
        for step in 0..<10 { log.feed(["dog_bark": 0.9], source: .unknown, at: now.addingTimeInterval(-300 + Double(step) * 0.75)) }
        let snapshot = WidgetSnapshot.make(isListening: true, startedAt: now.addingTimeInterval(-600), waitingUntil: nil,
                                           endsAt: nil, trackers: [cookerTracker(count: 2)], timeline: log.entries,
                                           lastSummary: nil, now: now)
        XCTAssertEqual(snapshot.cooker?.count, 2)
        XCTAssertEqual(snapshot.cooker?.target, 3)
        XCTAssertEqual(snapshot.cooker?.unit, "whistles")
        XCTAssertEqual(snapshot.top.map(\.name), ["Dog barking"])
        XCTAssertEqual(snapshot.startedAt, now.addingTimeInterval(-600))
    }

    func testMakeWhenIdleShowsTheLastSummary() {
        let summary = SessionSummary(start: now.addingTimeInterval(-3600), end: now,
                                     items: [.init(soundID: "snoring", occurrences: 2, seconds: 2400, first: now, last: now)],
                                     counters: [], moments: [])
        let snapshot = WidgetSnapshot.make(isListening: false, startedAt: now, waitingUntil: nil, endsAt: nil,
                                           trackers: [], timeline: [], lastSummary: summary, now: now)
        XCTAssertNil(snapshot.cooker)
        XCTAssertNil(snapshot.startedAt)
        XCTAssertEqual(snapshot.lastSummary, .init(headline: summary.headline, end: now))
        XCTAssertEqual(snapshot.top, [.init(name: "Snoring", symbol: "bed.double.fill", tint: 0xFF2D55, detail: "40 min")])
    }

    func testOnlyNoticeableChangesReloadStraightAway() {
        let base = WidgetSnapshot(isListening: true, startedAt: now)
        var moreSounds = base
        moreSounds.top = [.init(name: "Doorbell", symbol: "bell.fill", tint: 0, detail: "once")]
        var stopped = base
        stopped.isListening = false
        var counted = base
        counted.cooker = .init(name: "Cooker whistle", symbol: "", tint: 0, count: 1, target: 3, unit: "whistle")
        XCTAssertTrue(base.differsNoticeably(from: nil))
        XCTAssertFalse(moreSounds.differsNoticeably(from: base))
        XCTAssertTrue(stopped.differsNoticeably(from: base))
        XCTAssertTrue(counted.differsNoticeably(from: base))
    }
}
