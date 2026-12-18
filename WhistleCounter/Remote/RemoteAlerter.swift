import Foundation

/// Sends an HTTP request. URLSession in the app; a fake in tests, so no test touches the network.
protocol AlertTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, URLResponse)
}

extension URLSession: AlertTransport {
    func send(_ request: URLRequest) async throws -> (Data, URLResponse) { try await data(for: request) }
}

/// Sends short text alerts to someone else's phone through ntfy, Telegram or a webhook.
/// Off by default. Never sends audio.
@Observable @MainActor
final class RemoteAlerter {
    static let shared = RemoteAlerter(transport: URLSession.shared, defaults: .standard,
                                      keychain: Keychain(service: "com.san.whistlecounter.alerts"))

    /// The same sound isn't sent again within this time, except alarms, which always go.
    static let repeatGap: TimeInterval = 30

    var settings: RemoteAlertSettings {
        didSet { defaults.set(try? JSONEncoder().encode(settings), forKey: Self.settingsKey) }
    }

    var telegramToken: String {
        didSet { keychain.write(telegramToken, for: Self.tokenAccount) }
    }

    /// "Sent at 2:13 AM" or why it failed, shown under "Send test".
    private(set) var status: String?
    private(set) var isSendingTest = false

    /// Writes a line to the app's Activity log.
    @ObservationIgnored var onLog: ((String) -> Void)?
    @ObservationIgnored var retryDelay: Duration = .seconds(2)

    @ObservationIgnored private let transport: AlertTransport
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let keychain: Keychain
    @ObservationIgnored private var lastSent: [String: Date] = [:]

    private static let settingsKey = "remoteAlerts.v1"
    private static let tokenAccount = "telegramBotToken"

    init(transport: AlertTransport, defaults: UserDefaults, keychain: Keychain) {
        self.transport = transport
        self.defaults = defaults
        self.keychain = keychain
        settings = defaults.data(forKey: Self.settingsKey)
            .flatMap { try? JSONDecoder().decode(RemoteAlertSettings.self, from: $0) } ?? RemoteAlertSettings()
        telegramToken = keychain.read(Self.tokenAccount) ?? ""
    }

    /// Sends the alert in the background if alerts are on and the user wants this kind.
    func notify(_ alert: RemoteAlert) {
        guard shouldSend(alert) else { return }
        lastSent[alert.soundID] = alert.at
        Task { await deliver(alert) }
    }

    func shouldSend(_ alert: RemoteAlert) -> Bool {
        guard settings.isEnabled, settings.wants(alert.kind) else { return false }
        guard alert.kind != .alarm, let last = lastSent[alert.soundID] else { return true }
        return alert.at.timeIntervalSince(last) >= Self.repeatGap
    }

    func sendTest() async {
        isSendingTest = true
        defer { isSendingTest = false }
        await deliver(.test(at: Date()))
    }

    /// Tries twice, then gives up and records why. Returns whether it got through.
    @discardableResult
    func deliver(_ alert: RemoteAlert) async -> Bool {
        let request: URLRequest
        do {
            request = try RemoteAlertRequest.make(alert, settings: settings, telegramToken: telegramToken)
        } catch {
            report(alert, failure: error)
            return false
        }
        var lastError: Error = RemoteAlertError.badStatus(0)
        for attempt in 1...2 {
            do {
                try await sendOnce(request)
                status = "Sent at \(Date().formatted(date: .omitted, time: .shortened))"
                EventRecorder.shared.record("remoteAlertSent", ["kind": alert.kind.rawValue, "attempt": attempt])
                return true
            } catch {
                lastError = error
                if attempt == 1 { try? await Task.sleep(for: retryDelay) }
            }
        }
        report(alert, failure: lastError)
        return false
    }

    private func sendOnce(_ request: URLRequest) async throws {
        let (_, response) = try await transport.send(request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw RemoteAlertError.badStatus(code) }
    }

    private func report(_ alert: RemoteAlert, failure: Error) {
        let reason = failure.localizedDescription
        status = "Couldn't send: \(reason)"
        onLog?("Alert to \(settings.service.name) failed: \(reason)")
        EventRecorder.shared.record("remoteAlertFailed", ["kind": alert.kind.rawValue,
                                                          "service": settings.service.rawValue, "message": reason])
    }
}

extension RemoteAlert {
    private static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    /// A counted sound; `alarm` when this count set off the alarm.
    static func tracked(_ tracker: Tracker, alarm: Bool, at date: Date) -> RemoteAlert {
        let name = tracker.sound.name
        if alarm {
            return RemoteAlert(kind: .alarm, soundID: tracker.soundID, title: "Earshot alarm: \(name)",
                               message: "\(tracker.countLine) at \(time(date)). The alarm is ringing on the phone.",
                               at: date)
        }
        return RemoteAlert(kind: .trackedEvent, soundID: tracker.soundID, title: "Earshot heard: \(name.lowercased())",
                           message: "\(tracker.countLine), last at \(time(date)).", at: date)
    }

    static func safety(_ sound: CatalogSound, at date: Date) -> RemoteAlert {
        RemoteAlert(kind: .safetySound, soundID: sound.id, title: "Earshot heard: \(sound.name.lowercased())",
                    message: "Heard at \(time(date)). You may want to check.", at: date)
    }

    static func test(at date: Date) -> RemoteAlert {
        RemoteAlert(kind: .test, soundID: "test", title: "Earshot test",
                    message: "Alerts from Earshot will arrive like this.", at: date)
    }
}
