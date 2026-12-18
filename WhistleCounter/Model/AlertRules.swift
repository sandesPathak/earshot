import Foundation

/// How picky the recognizer is for one sound. Higher sensitivity catches quieter or less
/// clear sounds, at the cost of more wrong guesses.
enum Sensitivity: String, Codable, CaseIterable, Identifiable {
    case low, normal, high

    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    /// The recognizer confidence a sound needs before it counts. Normal is EventGate's
    /// original 0.6, so trackers saved before this setting existed behave as they did.
    var threshold: Double {
        switch self {
        case .low: 0.75
        case .normal: 0.6
        case .high: 0.45
        }
    }
}

/// A daily window when a sound is still counted but makes no sound or notification.
struct QuietHours: Codable, Hashable {
    /// Minutes after midnight, so the window is the same every day whatever the date.
    var startMinute: Int
    var endMinute: Int
    /// An alarm-at-N rings even in quiet hours unless this is on.
    var silenceAlarms = false

    static let overnight = QuietHours(startMinute: 22 * 60, endMinute: 7 * 60)

    /// A window whose end is earlier than its start runs past midnight (10 PM to 7 AM).
    /// Equal start and end means an empty window, never "all day".
    func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        if startMinute == endMinute { return false }
        if startMinute < endMinute { return minute >= startMinute && minute < endMinute }
        return minute >= startMinute || minute < endMinute
    }
}

/// Per-sound rules for when a sound counts and when it may alert. The defaults reproduce
/// how every tracker behaved before these rules existed.
struct AlertRules: Codable, Hashable {
    /// The sound must keep going this long before it counts (0 counts it straight away).
    var minSeconds: TimeInterval = 0
    /// After one alert, further ones are held back for this long (0 is no limit).
    var cooldownSeconds: TimeInterval = 0
    var quietHours: QuietHours?
    var sensitivity: Sensitivity = .normal

    static let standard = AlertRules()

    init(minSeconds: TimeInterval = 0, cooldownSeconds: TimeInterval = 0, quietHours: QuietHours? = nil,
         sensitivity: Sensitivity = .normal) {
        self.minSeconds = minSeconds
        self.cooldownSeconds = cooldownSeconds
        self.quietHours = quietHours
        self.sensitivity = sensitivity
    }

    /// Every field is optional in saved data, so rules saved by an older or newer build still load.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        minSeconds = try container.decodeIfPresent(TimeInterval.self, forKey: .minSeconds) ?? 0
        cooldownSeconds = try container.decodeIfPresent(TimeInterval.self, forKey: .cooldownSeconds) ?? 0
        quietHours = try container.decodeIfPresent(QuietHours.self, forKey: .quietHours)
        sensitivity = (try? container.decodeIfPresent(Sensitivity.self, forKey: .sensitivity)) ?? .normal
    }
}

extension Tracker {
    /// The tracker's rules, or the standard ones for trackers saved before rules existed.
    var rules: AlertRules {
        get { alertRules ?? .standard }
        set { alertRules = newValue }
    }
}

extension QuietHours {
    /// `silenceAlarms` is optional in saved data.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        startMinute = try container.decode(Int.self, forKey: .startMinute)
        endMinute = try container.decode(Int.self, forKey: .endMinute)
        silenceAlarms = try container.decodeIfPresent(Bool.self, forKey: .silenceAlarms) ?? false
    }
}

extension EventGate {
    /// Applied on every result, so a change in the sheet takes effect mid-session.
    mutating func apply(_ rules: AlertRules) {
        onThreshold = rules.sensitivity.threshold
        minSeconds = rules.minSeconds
    }
}
