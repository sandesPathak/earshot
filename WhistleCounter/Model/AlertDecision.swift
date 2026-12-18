import Foundation

/// What to do once a tracker has counted an event: ring, notify, or just count.
/// Applies the tracker's quiet hours and cooldown; the count itself always goes up.
enum AlertDecision: Equatable {
    /// The count reached the target: full alarm.
    case ringAlarm
    /// The count reached the target during quiet hours with "silence alarms too" on.
    /// The alarm is treated as done, so it doesn't go off later in the session.
    case alarmSilenced
    /// A notification (and haptic) for this event.
    case notify
    /// Counted with no sound or notification.
    case countOnly

    /// `lastAlert` is when this tracker last rang or notified; `alarmBusy` is true while
    /// another tracker's alarm is ringing.
    static func decide(for tracker: Tracker, at now: Date, lastAlert: Date?, alarmBusy: Bool,
                       calendar: Calendar = .current) -> AlertDecision {
        let rules = tracker.rules
        let quiet = rules.quietHours?.contains(now, calendar: calendar) ?? false
        if case let .alarmAt(target) = tracker.mode, tracker.count >= target, !tracker.alarmDone, !alarmBusy {
            // The alarm is what the user set this tracker up for, so a cooldown never holds it back.
            if quiet, rules.quietHours?.silenceAlarms == true { return .alarmSilenced }
            return .ringAlarm
        }
        if case .silent = tracker.mode { return .countOnly }
        if quiet { return .countOnly }
        if let lastAlert, rules.cooldownSeconds > 0, now.timeIntervalSince(lastAlert) < rules.cooldownSeconds {
            return .countOnly
        }
        return .notify
    }

    /// Whether this decision starts a new cooldown.
    var alerted: Bool { self == .ringAlarm || self == .notify }
}
