import Foundation

/// Why the cooker alarm is ringing, so the alarm screen and lock screen say the right thing.
enum CookerRingReason: Equatable {
    case target
    case stillWhistling
    case timerDone
}

/// One cooking run: when it started, the low-flame timer and why the alarm rang.
/// Plain values with the time passed in, so every rule can be tested with a fixed clock.
struct CookerSession: Equatable {
    private(set) var startedAt: Date?
    private(set) var timerStartedAt: Date?
    private(set) var timerEndsAt: Date?
    var ringReason: CookerRingReason?

    mutating func start(at now: Date) {
        self = CookerSession()
        startedAt = now
    }

    mutating func end() { self = CookerSession() }

    // MARK: Low-flame timer

    @discardableResult
    mutating func startTimer(minutes: Int, at now: Date) -> Date {
        let end = now.addingTimeInterval(TimeInterval(max(minutes, 0) * 60))
        timerStartedAt = now
        timerEndsAt = end
        return end
    }

    /// Puts back a timer that was running when Earshot was closed.
    mutating func resumeTimer(startedAt start: Date, endsAt end: Date) {
        timerStartedAt = start
        timerEndsAt = end
    }

    mutating func cancelTimer() {
        timerStartedAt = nil
        timerEndsAt = nil
    }

    func isTimerRunning(at now: Date) -> Bool {
        guard let timerEndsAt else { return false }
        return now < timerEndsAt
    }

    /// Seconds left, or nil when no timer is set.
    func timerRemaining(at now: Date) -> TimeInterval? {
        timerEndsAt.map { max(0, $0.timeIntervalSince(now)) }
    }

    // MARK: Rules

    /// When to warn that no whistle has come: `minutes` after cooking started, unless the
    /// warning is off, a whistle already came, or that moment has passed.
    func noWhistleDeadline(minutes: Int, whistles: Int, now: Date) -> Date? {
        guard minutes > 0, whistles == 0, let startedAt else { return nil }
        let deadline = startedAt.addingTimeInterval(TimeInterval(minutes * 60))
        return deadline > now ? deadline : nil
    }

    /// A whistle after the target alarm was stopped means the stove may still be on, so it
    /// rings again. Not while the low-flame timer runs: whistles then are expected.
    static func ringsAgain(enabled: Bool, countBefore: Int, target: Int, alarmDone: Bool,
                           timerRunning: Bool, alreadyRinging: Bool) -> Bool {
        enabled && alarmDone && countBefore >= target && !timerRunning && !alreadyRinging
    }
}

/// What the cooker says in notifications, on the alarm screen and on the lock screen.
enum CookerText {
    /// "Dal: 3 of 4 whistles"
    static func progress(plan: CookerPlan, count: Int, target: Int) -> String {
        "\(plan.title): \(count) of \(target) \(target == 1 ? "whistle" : "whistles")"
    }

    static func alarmHeadline(_ reason: CookerRingReason, plan: CookerPlan) -> String {
        switch reason {
        case .target: plan.lowFlameMinutes > 0 ? "Lower the flame" : "Turn off the stove"
        case .stillWhistling: "Still whistling"
        case .timerDone: "Timer done"
        }
    }

    static func alarmBody(_ reason: CookerRingReason, plan: CookerPlan) -> String {
        switch reason {
        case .target:
            plan.lowFlameMinutes > 0
                ? "Lower the flame and start the \(plan.lowFlameMinutes)-min timer, or turn off the stove."
                : "Turn off the stove."
        case .stillWhistling: "It whistled again. The stove may still be on."
        case .timerDone: "Timer done. Turn off the stove."
        }
    }

    static func timerButton(minutes: Int) -> String { "Start \(minutes)-min low-flame timer" }

    static let firstWhistleTitle = "First whistle"
    static let firstWhistleBody = "First whistle. Lower the flame if needed."

    static func noWhistleTitle(plan: CookerPlan) -> String { "\(plan.title): no whistle yet" }

    static func noWhistleBody(minutes: Int) -> String {
        "No whistle in \(minutes) min. Check the flame and the lid."
    }
}
