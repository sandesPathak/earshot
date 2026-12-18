import AppIntents
import Foundation

/// Cooker mode on the lock screen and in the Dynamic Island.
struct CookerActivityInfo: Codable, Hashable {
    /// "Dal: 3 of 4 whistles"
    var progress: String
    /// The low-flame timer, while it runs. Shown with `Text(timerInterval:)`, so it ticks
    /// without the app sending updates.
    var timerStartedAt: Date?
    var timerEndsAt: Date?
    /// Offered on the alarm at the target: "Start 10-min low-flame timer".
    var timerMinutes: Int = 0
    /// Replaces the alarm card's text: "Timer done", "Turn off the stove."
    var alarmTitle: String?
    var alarmDetail: String?
}

extension Notification.Name {
    /// userInfo["delta"] is +1 or -1.
    static let adjustCookerRequested = Notification.Name("Earshot.adjustCookerRequested")
    static let startCookerTimerRequested = Notification.Name("Earshot.startCookerTimerRequested")
}

/// +1 / −1 on the lock screen. Like `StopAlarmIntent`, it runs in the app's process and
/// just tells the running app.
struct AdjustCookerCountIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Change the whistle count"

    @Parameter(title: "Change")
    var delta: Int

    init() {}

    init(delta: Int) {
        self.delta = delta
    }

    func perform() async throws -> some IntentResult {
        let delta = delta
        await MainActor.run {
            NotificationCenter.default.post(name: .adjustCookerRequested, object: nil, userInfo: ["delta": delta])
        }
        return .result()
    }
}

/// "Start 10-min timer" on the lock screen alarm: stops the alarm and starts the low-flame timer.
struct StartCookerTimerIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Start the low-flame timer"

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            NotificationCenter.default.post(name: .startCookerTimerRequested, object: nil)
        }
        return .result()
    }
}
