import ActivityKit
import AppIntents
import Foundation

/// Data shown on the lock screen and in the Dynamic Island while listening.
/// Kept small: Live Activity updates must stay under 4 KB.
struct ListenActivityAttributes: ActivityAttributes {
    /// A sound heard around you.
    struct Heard: Codable, Hashable {
        var name: String
        var symbol: String
        var tint: UInt32
        /// "from a phone speaker", "3 times", "for 4 min" or "".
        var detail: String
        var at: Date
        /// How sure the recognizer is, 0–100 (0 when it isn't from the recognizer).
        var sure: Int = 0
        /// What exactly it heard when that differs from the name: "Engine idling".
        var kind: String = ""

        /// "Engine idling, 84% sure"
        var sureLine: String {
            let sureText = sure > 0 ? "\(sure)% sure" : ""
            return [kind, sureText].filter { !$0.isEmpty }.joined(separator: ", ")
        }
    }

    /// A sound being counted.
    struct Item: Codable, Hashable {
        var name: String
        var symbol: String
        var tint: UInt32
        var count: Int
        var target: Int?
        var unit: String
        var lastHeard: Date?
    }

    struct ContentState: Codable, Hashable {
        var startedAt: Date
        /// What's being heard right now, surest first (at most 3).
        var now: [Heard]
        /// The last few things heard (at most 3).
        var recent: [Heard]
        /// Sounds being counted (at most 4).
        var items: [Item]
        /// Set while an alarm is ringing.
        var alarm: Item?
        /// A scheduled session that hasn't started yet: "Starts at 10:00 PM".
        var waitingUntil: Date? = nil
        /// When a scheduled session stops by itself.
        var endsAt: Date? = nil
        /// Set on the final card, after listening stops.
        var summary: Wrap? = nil
        /// When listening was last confirmed working: the lock screen's "Checked 12:03".
        var checkedAt: Date? = nil
        /// Cooker mode: dish, progress, low-flame timer (CookerActivity.swift).
        var cooker: CookerActivityInfo? = nil
    }

    /// What a finished session heard, left on the lock screen.
    struct Wrap: Codable, Hashable {
        /// "10:02 PM – 6:00 AM, 7 h 58 min"
        var span: String
        /// "Nothing notable was heard." when `top` is empty.
        var headline: String
        /// The most heard sounds (at most 3); `detail` is "4 times" or "1 h 12 min".
        var top: [Heard]
    }
}

extension Notification.Name {
    static let stopAlarmRequested = Notification.Name("Earshot.stopAlarmRequested")
}

/// "Stop alarm" button on the lock screen. Live Activity intents run inside the app's
/// process, so this just tells the running app to stop the alarm.
struct StopAlarmIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Stop alarm"

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            NotificationCenter.default.post(name: .stopAlarmRequested, object: nil)
        }
        return .result()
    }
}
