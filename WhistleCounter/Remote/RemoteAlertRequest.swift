import Foundation

/// Where alerts to another phone go. Every option is free and needs no Apple push service.
enum AlertService: String, Codable, CaseIterable, Identifiable {
    case ntfy, telegram, webhook
    var id: String { rawValue }

    var name: String {
        switch self {
        case .ntfy: "ntfy"
        case .telegram: "Telegram"
        case .webhook: "Webhook"
        }
    }
}

/// One text alert. Audio is never sent.
struct RemoteAlert: Equatable {
    enum Kind: String, Codable {
        case alarm, trackedEvent, safetySound, test
    }

    let kind: Kind
    let soundID: String
    let title: String
    let message: String
    let at: Date

    var isUrgent: Bool { kind == .alarm || kind == .safetySound }
}

/// What the user set up for alerts to another phone. The Telegram bot token is not here:
/// it lives in the Keychain.
struct RemoteAlertSettings: Codable, Equatable {
    var isEnabled = false
    var service: AlertService = .ntfy
    var ntfyServer = "https://ntfy.sh"
    var ntfyTopic = ""
    var telegramChatID = ""
    var webhookURL = ""
    var sendAlarms = true
    var sendTrackedEvents = false
    var sendSafetySounds = true

    init() {}

    /// Every field falls back to its default, so settings saved by an older version still load.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = RemoteAlertSettings()
        isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? defaults.isEnabled
        service = (try? c.decodeIfPresent(AlertService.self, forKey: .service)) ?? defaults.service
        ntfyServer = try c.decodeIfPresent(String.self, forKey: .ntfyServer) ?? defaults.ntfyServer
        ntfyTopic = try c.decodeIfPresent(String.self, forKey: .ntfyTopic) ?? defaults.ntfyTopic
        telegramChatID = try c.decodeIfPresent(String.self, forKey: .telegramChatID) ?? defaults.telegramChatID
        webhookURL = try c.decodeIfPresent(String.self, forKey: .webhookURL) ?? defaults.webhookURL
        sendAlarms = try c.decodeIfPresent(Bool.self, forKey: .sendAlarms) ?? defaults.sendAlarms
        sendTrackedEvents = try c.decodeIfPresent(Bool.self, forKey: .sendTrackedEvents) ?? defaults.sendTrackedEvents
        sendSafetySounds = try c.decodeIfPresent(Bool.self, forKey: .sendSafetySounds) ?? defaults.sendSafetySounds
    }

    /// Whether the user chose to send this kind of alert. Tests always go.
    func wants(_ kind: RemoteAlert.Kind) -> Bool {
        switch kind {
        case .alarm: sendAlarms
        case .trackedEvent: sendTrackedEvents
        case .safetySound: sendSafetySounds
        case .test: true
        }
    }
}

enum RemoteAlertError: LocalizedError, Equatable {
    case missingTopic, missingToken, missingChatID, invalidURL
    case badStatus(Int)

    var errorDescription: String? {
        switch self {
        case .missingTopic: "Enter an ntfy topic first."
        case .missingToken: "Enter the Telegram bot token first."
        case .missingChatID: "Enter the Telegram chat ID first."
        case .invalidURL: "The address doesn't look right. It should start with https://"
        case .badStatus(let code): "The service answered with error \(code)."
        }
    }
}

/// Builds the HTTP request for each service. Pure, so it's tested without any network.
enum RemoteAlertRequest {
    static func make(_ alert: RemoteAlert, settings: RemoteAlertSettings, telegramToken: String?) throws -> URLRequest {
        switch settings.service {
        case .ntfy: try ntfy(alert, server: settings.ntfyServer, topic: settings.ntfyTopic)
        case .telegram: try telegram(alert, token: telegramToken ?? "", chatID: settings.telegramChatID)
        case .webhook: try webhook(alert, url: settings.webhookURL)
        }
    }

    /// ntfy's JSON publishing: POST to the server root, with the topic in the body. JSON keeps
    /// titles with accents or emoji intact, which plain HTTP headers can't.
    static func ntfy(_ alert: RemoteAlert, server: String, topic: String) throws -> URLRequest {
        let topic = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !topic.isEmpty else { throw RemoteAlertError.missingTopic }
        let body: [String: Any] = [
            "topic": topic,
            "title": alert.title,
            "message": alert.message,
            "priority": alert.isUrgent ? 5 : 3,
            "tags": [alert.isUrgent ? "rotating_light" : "ear"],
        ]
        return try jsonPost(to: webURL(server), body: body)
    }

    static func telegram(_ alert: RemoteAlert, token: String, chatID: String) throws -> URLRequest {
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let chatID = chatID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw RemoteAlertError.missingToken }
        guard !chatID.isEmpty else { throw RemoteAlertError.missingChatID }
        guard let url = URL(string: "https://api.telegram.org/bot\(token)/sendMessage") else {
            throw RemoteAlertError.invalidURL
        }
        return try jsonPost(to: url, body: ["chat_id": chatID, "text": "\(alert.title)\n\(alert.message)"])
    }

    /// A plain JSON body, easy to use from Home Assistant or any automation tool.
    static func webhook(_ alert: RemoteAlert, url: String) throws -> URLRequest {
        let body: [String: Any] = [
            "app": "Earshot",
            "event": alert.kind.rawValue,
            "sound": alert.soundID,
            "soundName": SoundCatalog.sound(id: alert.soundID).name,
            "title": alert.title,
            "message": alert.message,
            "urgent": alert.isUrgent,
            "time": ISO8601DateFormatter().string(from: alert.at),
        ]
        return try jsonPost(to: webURL(url), body: body)
    }

    /// Accepts http as well as https, for a Home Assistant or ntfy server on the home network.
    static func webURL(_ text: String) throws -> URL {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http", url.host?.isEmpty == false else {
            throw RemoteAlertError.invalidURL
        }
        return url
    }

    private static func jsonPost(to url: URL, body: [String: Any]) throws -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        return request
    }
}
