import XCTest
@testable import WhistleCounter

final class RemoteAlertRequestTests: XCTestCase {
    private let at = Date(timeIntervalSince1970: 1_800_000_000)   // 2027-01-15T08:00:00Z

    private var smoke: RemoteAlert { .safety(SoundCatalog.sound(id: "smoke"), at: at) }
    private var doorbell: RemoteAlert {
        RemoteAlert(kind: .trackedEvent, soundID: "doorbell", title: "Earshot heard: doorbell",
                    message: "2 rings", at: at)
    }

    private func json(_ request: URLRequest) throws -> [String: Any] {
        let body = try XCTUnwrap(request.httpBody)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
    }

    func testNtfyPostsJSONToTheServerWithTheTopic() throws {
        let request = try RemoteAlertRequest.ntfy(smoke, server: "https://ntfy.sh", topic: " earshot-abc ")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://ntfy.sh")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        let body = try json(request)
        XCTAssertEqual(body["topic"] as? String, "earshot-abc")
        XCTAssertEqual(body["title"] as? String, "Earshot heard: smoke alarm")
        XCTAssertEqual(body["priority"] as? Int, 5, "safety sounds are urgent")
        XCTAssertEqual(body["tags"] as? [String], ["rotating_light"])
    }

    func testNtfyRoutineAlertHasNormalPriority() throws {
        let body = try json(RemoteAlertRequest.ntfy(doorbell, server: "http://192.168.1.5:8080", topic: "t"))
        XCTAssertEqual(body["priority"] as? Int, 3)
        XCTAssertEqual(body["message"] as? String, "2 rings")
    }

    func testNtfyNeedsATopicAndAValidServer() {
        XCTAssertThrowsError(try RemoteAlertRequest.ntfy(smoke, server: "https://ntfy.sh", topic: "  ")) {
            XCTAssertEqual($0 as? RemoteAlertError, .missingTopic)
        }
        for server in ["", "ntfy.sh", "ftp://ntfy.sh", "https://"] {
            XCTAssertThrowsError(try RemoteAlertRequest.ntfy(smoke, server: server, topic: "t"), server) {
                XCTAssertEqual($0 as? RemoteAlertError, .invalidURL)
            }
        }
    }

    func testTelegramSendsTextToTheChat() throws {
        let request = try RemoteAlertRequest.telegram(smoke, token: "123:ABC-def", chatID: "-100200")
        XCTAssertEqual(request.url?.absoluteString, "https://api.telegram.org/bot123:ABC-def/sendMessage")
        XCTAssertEqual(request.httpMethod, "POST")
        let body = try json(request)
        XCTAssertEqual(body["chat_id"] as? String, "-100200")
        XCTAssertEqual(body["text"] as? String, "Earshot heard: smoke alarm\n" + smoke.message)
    }

    func testTelegramNeedsTokenAndChat() {
        XCTAssertThrowsError(try RemoteAlertRequest.telegram(smoke, token: "", chatID: "1")) {
            XCTAssertEqual($0 as? RemoteAlertError, .missingToken)
        }
        XCTAssertThrowsError(try RemoteAlertRequest.telegram(smoke, token: "1:a", chatID: " ")) {
            XCTAssertEqual($0 as? RemoteAlertError, .missingChatID)
        }
    }

    func testWebhookPostsADescriptiveJSONBody() throws {
        let url = "http://homeassistant.local:8123/api/webhook/earshot"
        let request = try RemoteAlertRequest.webhook(smoke, url: url)
        XCTAssertEqual(request.url?.absoluteString, url)
        let body = try json(request)
        XCTAssertEqual(body["app"] as? String, "Earshot")
        XCTAssertEqual(body["event"] as? String, "safetySound")
        XCTAssertEqual(body["sound"] as? String, "smoke")
        XCTAssertEqual(body["soundName"] as? String, "Smoke alarm")
        XCTAssertEqual(body["urgent"] as? Bool, true)
        XCTAssertEqual(body["time"] as? String, "2027-01-15T08:00:00Z")
        XCTAssertNil(body["audio"], "text only, never audio")
    }

    func testMakePicksTheChosenService() throws {
        var settings = RemoteAlertSettings()
        settings.service = .telegram
        settings.telegramChatID = "42"
        let request = try RemoteAlertRequest.make(smoke, settings: settings, telegramToken: "9:x")
        XCTAssertEqual(request.url?.host, "api.telegram.org")
        settings.service = .webhook
        XCTAssertThrowsError(try RemoteAlertRequest.make(smoke, settings: settings, telegramToken: nil))
    }

    func testSettingsAreOffByDefaultAndChooseWhatToSend() {
        var settings = RemoteAlertSettings()
        XCTAssertFalse(settings.isEnabled)
        XCTAssertEqual(settings.ntfyServer, "https://ntfy.sh")
        XCTAssertTrue(settings.wants(.alarm))
        XCTAssertFalse(settings.wants(.trackedEvent))
        XCTAssertTrue(settings.wants(.safetySound))
        settings.sendAlarms = false
        XCTAssertFalse(settings.wants(.alarm))
        XCTAssertTrue(settings.wants(.test), "a test always goes")
    }

    func testAlertTextForTrackers() {
        var tracker = Tracker(sound: SoundCatalog.sound(id: SoundCatalog.cookerWhistleID))
        tracker.times = [at, at, at]
        let alarm = RemoteAlert.tracked(tracker, alarm: true, at: at)
        XCTAssertEqual(alarm.kind, .alarm)
        XCTAssertEqual(alarm.title, "Earshot alarm: Cooker whistle")
        XCTAssertTrue(alarm.message.hasPrefix("3 of 3 whistles at "))
        XCTAssertEqual(RemoteAlert.tracked(tracker, alarm: false, at: at).kind, .trackedEvent)
    }
}

/// Answers each request with the next queued status code, or an error for nil.
private final class FakeTransport: AlertTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var replies: [Int?]
    private(set) var requests: [URLRequest] = []

    init(_ replies: [Int?]) { self.replies = replies }

    func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let code: Int? = lock.withLock {
            requests.append(request)
            return replies.isEmpty ? 200 : replies.removeFirst()
        }
        guard let code else { throw URLError(.notConnectedToInternet) }
        return (Data(), HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!)
    }
}

@MainActor
final class RemoteAlerterTests: XCTestCase {
    private let suite = "RemoteAlerterTests"
    private let keychain = Keychain(service: "com.san.whistlecounter.tests")
    private var logged: [String] = []

    override func setUp() async throws {
        UserDefaults(suiteName: suite)!.removePersistentDomain(forName: suite)
        keychain.write("", for: "telegramBotToken")
        logged = []
    }

    override func tearDown() async throws {
        UserDefaults(suiteName: suite)!.removePersistentDomain(forName: suite)
        keychain.write("", for: "telegramBotToken")
    }

    private func alerter(_ transport: FakeTransport) -> RemoteAlerter {
        let alerter = RemoteAlerter(transport: transport, defaults: UserDefaults(suiteName: suite)!, keychain: keychain)
        alerter.retryDelay = .zero
        alerter.settings.isEnabled = true
        alerter.settings.ntfyTopic = "earshot-test"
        alerter.onLog = { self.logged.append($0) }
        return alerter
    }

    private func alert(_ kind: RemoteAlert.Kind, _ sound: String = "smoke", at seconds: Double = 0) -> RemoteAlert {
        RemoteAlert(kind: kind, soundID: sound, title: "t", message: "m", at: Date(timeIntervalSince1970: seconds))
    }

    func testSendsOnceWhenItWorks() async {
        let transport = FakeTransport([200])
        let ok = await alerter(transport).deliver(alert(.safetySound))
        XCTAssertTrue(ok)
        XCTAssertEqual(transport.requests.count, 1)
        XCTAssertTrue(logged.isEmpty)
    }

    func testRetriesOnceAfterAFailure() async {
        let transport = FakeTransport([nil, 200])
        let ok = await alerter(transport).deliver(alert(.alarm))
        XCTAssertTrue(ok)
        XCTAssertEqual(transport.requests.count, 2)
    }

    func testGivesUpAfterTwoFailuresAndLogsIt() async {
        let transport = FakeTransport([500, 503, 200])
        let alerter = alerter(transport)
        let ok = await alerter.deliver(alert(.alarm))
        XCTAssertFalse(ok)
        XCTAssertEqual(transport.requests.count, 2, "one try and one retry")
        XCTAssertEqual(logged.count, 1)
        XCTAssertTrue(logged[0].contains("ntfy"))
        XCTAssertTrue(alerter.status?.hasPrefix("Couldn't send") ?? false)
    }

    func testMissingSetupFailsWithoutTouchingTheNetwork() async {
        let transport = FakeTransport([])
        let alerter = alerter(transport)
        alerter.settings.ntfyTopic = ""
        let ok = await alerter.deliver(alert(.alarm))
        XCTAssertFalse(ok)
        XCTAssertTrue(transport.requests.isEmpty)
        XCTAssertEqual(alerter.status, "Couldn't send: Enter an ntfy topic first.")
    }

    func testOnlySendsWhatTheUserChose() {
        let alerter = alerter(FakeTransport([]))
        XCTAssertTrue(alerter.shouldSend(alert(.alarm)))
        XCTAssertFalse(alerter.shouldSend(alert(.trackedEvent)), "every counted sound is off by default")
        alerter.settings.isEnabled = false
        XCTAssertFalse(alerter.shouldSend(alert(.alarm)), "nothing is sent while off")
    }

    func testTheSameSoundWaitsThirtySecondsButAlarmsAlwaysGo() {
        let alerter = alerter(FakeTransport([]))
        alerter.notify(alert(.safetySound, at: 0))
        XCTAssertFalse(alerter.shouldSend(alert(.safetySound, at: 10)))
        XCTAssertTrue(alerter.shouldSend(alert(.safetySound, "glass", at: 10)))
        XCTAssertTrue(alerter.shouldSend(alert(.alarm, at: 10)))
        XCTAssertTrue(alerter.shouldSend(alert(.safetySound, at: 30)))
    }

    func testSettingsAndTokenAreRemembered() {
        let first = alerter(FakeTransport([]))
        first.settings.service = .telegram
        first.telegramToken = "123:secret"
        let second = RemoteAlerter(transport: FakeTransport([]), defaults: UserDefaults(suiteName: suite)!,
                                   keychain: keychain)
        XCTAssertEqual(second.settings.service, .telegram)
        XCTAssertEqual(second.telegramToken, "123:secret")
        let stored = UserDefaults(suiteName: suite)!.data(forKey: "remoteAlerts.v1").flatMap { String(data: $0, encoding: .utf8) }
        XCTAssertFalse(stored?.contains("secret") ?? true, "the token is not kept in UserDefaults")
    }
}
