import XCTest
@testable import WhistleCounter

/// Counts requests; every one succeeds.
private final class CountingTransport: AlertTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var bodies: [[String: Any]] = []
    var sent: [[String: Any]] { lock.withLock { bodies } }

    func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let body = (try? JSONSerialization.jsonObject(with: request.httpBody ?? Data())) as? [String: Any] ?? [:]
        lock.withLock { bodies.append(body) }
        return (Data(), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

@MainActor
final class EventHooksTests: XCTestCase {
    private let suite = "EventHooksTests"
    private var directory: URL!
    private var transport: CountingTransport!
    private var hooks: EventHooks!

    override func setUp() async throws {
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        transport = CountingTransport()
        let alerter = RemoteAlerter(transport: transport, defaults: defaults,
                                    keychain: Keychain(service: "com.san.whistlecounter.tests"))
        alerter.settings.isEnabled = true
        alerter.settings.service = .webhook
        alerter.settings.webhookURL = "https://example.com/hook"
        hooks = EventHooks(clips: ClipLibrary(directory: directory, defaults: defaults), alerter: alerter)
    }

    override func tearDown() async throws {
        UserDefaults(suiteName: suite)!.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: directory)
    }

    /// Lets the alert tasks run.
    private func settle() async { try? await Task.sleep(for: .milliseconds(100)) }

    private func timeline(_ confidences: [String: Double]) -> [Happening] {
        var log = SurroundingsLog()
        log.feed(confidences, source: .unknown, at: Date())
        return log.entries
    }

    func testANewSafetySoundSendsOneAlert() async {
        let smoke = timeline(["smoke_detector": 0.95])
        hooks.timelineUpdated(smoke)
        hooks.timelineUpdated(smoke)   // the same row again: not new
        await settle()
        XCTAssertEqual(transport.sent.count, 1)
        XCTAssertEqual(transport.sent.first?["event"] as? String, "safetySound")
    }

    func testOtherNewSoundsSendNothing() async {
        hooks.timelineUpdated(timeline(["door_bell": 0.95]))
        await settle()
        XCTAssertTrue(transport.sent.isEmpty)
    }

    func testAnAlarmIsSent() async {
        var tracker = Tracker(sound: SoundCatalog.sound(id: SoundCatalog.cookerWhistleID))
        tracker.times = [Date(), Date(), Date()]
        hooks.trackerCounted(tracker, alarm: true, happeningID: nil)
        hooks.trackerCounted(tracker, alarm: false, happeningID: nil)   // every counted sound is off
        await settle()
        XCTAssertEqual(transport.sent.map { $0["event"] as? String }, ["alarm"])
    }

    func testANewSessionForgetsSeenRows() async {
        let smoke = timeline(["smoke_detector": 0.95])
        hooks.timelineUpdated(smoke, at: Date(timeIntervalSinceNow: -60))
        hooks.sessionStarted()
        hooks.timelineUpdated(smoke)
        await settle()
        XCTAssertEqual(transport.sent.count, 2)
    }

    func testPeakComesFromRecentLevels() {
        XCTAssertNil(hooks.recentPeakDb())
        let now = Date()
        hooks.levelChanged(LevelReading(peakTotalDb: -40), at: now.addingTimeInterval(-1))
        hooks.levelChanged(LevelReading(peakTotalDb: -55), at: now)
        XCTAssertEqual(hooks.recentPeakDb(at: now), -40)
        hooks.sessionStarted()
        XCTAssertNil(hooks.recentPeakDb(at: now))
    }
}
