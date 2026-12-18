import XCTest
@testable import WhistleCounter

final class AlertRulesTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func clock(_ hour: Int, _ minute: Int = 0) -> Date {
        utc.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: hour, minute: minute))!
    }

    /// Feeds one confidence per classifier result (every 0.75 s); returns when events fired, in seconds.
    private func events(_ confidences: [Double], rules: AlertRules) -> [Double] {
        var gate = EventGate()
        var fired: [Double] = []
        for (n, confidence) in confidences.enumerated() {
            let seconds = Double(n) * 0.75
            gate.apply(rules)
            if gate.feed(confidence, at: t0.addingTimeInterval(seconds)) { fired.append(seconds) }
        }
        return fired
    }

    private func steady(_ confidence: Double, seconds: Double) -> [Double] {
        Array(repeating: confidence, count: Int(seconds / 0.75))
    }

    // MARK: Must last at least

    func testShortSoundDoesNotCountWhenItMustLast() {
        let crying = steady(0.9, seconds: 20) + steady(0, seconds: 5)
        XCTAssertEqual(events(crying, rules: AlertRules(minSeconds: 30)), [])
    }

    func testLongSoundCountsOnceAfterTheMinimum() {
        let crying = steady(0.9, seconds: 60) + steady(0, seconds: 5)
        XCTAssertEqual(events(crying, rules: AlertRules(minSeconds: 30)), [30])
    }

    func testShortPausesDoNotRestartTheClock() {
        // Crying with a 0.75 s breath every 6 s: still one continuous sound.
        let burst = steady(0.9, seconds: 6) + [0.1]
        let crying = Array([[Double]](repeating: burst, count: 6).joined())
        XCTAssertEqual(events(crying, rules: AlertRules(minSeconds: 30)).count, 1)
    }

    func testDoesNotCountDuringAPause() {
        // 30 s is reached while the sound is paused; it counts when the sound is back.
        let crying = steady(0.9, seconds: 30) + [0.1, 0.9]
        XCTAssertEqual(events(crying, rules: AlertRules(minSeconds: 30)), [30.75])
    }

    func testNoMinimumCountsAtTheStart() {
        let ring = [0, 0.9, 0.9, 0.9, 0, 0, 0]
        XCTAssertEqual(events(ring, rules: .standard), [0.75])
    }

    // MARK: Sensitivity

    func testSensitivityThresholds() {
        XCTAssertEqual(Sensitivity.low.threshold, 0.75)
        XCTAssertEqual(Sensitivity.normal.threshold, 0.6)
        XCTAssertEqual(Sensitivity.high.threshold, 0.45)
        let faint = steady(0.5, seconds: 3)
        XCTAssertEqual(events(faint, rules: AlertRules(sensitivity: .high)).count, 1)
        XCTAssertEqual(events(faint, rules: AlertRules(sensitivity: .normal)).count, 0)
        let fair = steady(0.7, seconds: 3)
        XCTAssertEqual(events(fair, rules: AlertRules(sensitivity: .normal)).count, 1)
        XCTAssertEqual(events(fair, rules: AlertRules(sensitivity: .low)).count, 0)
        XCTAssertEqual(events(steady(0.8, seconds: 3), rules: AlertRules(sensitivity: .low)).count, 1)
    }

    // MARK: Quiet hours

    func testQuietHoursAcrossMidnight() {
        let night = QuietHours(startMinute: 22 * 60, endMinute: 7 * 60)
        XCTAssertTrue(night.contains(clock(22), calendar: utc))
        XCTAssertTrue(night.contains(clock(23, 30), calendar: utc))
        XCTAssertTrue(night.contains(clock(0), calendar: utc))
        XCTAssertTrue(night.contains(clock(6, 59), calendar: utc))
        XCTAssertFalse(night.contains(clock(7), calendar: utc))
        XCTAssertFalse(night.contains(clock(12), calendar: utc))
        XCTAssertFalse(night.contains(clock(21, 59), calendar: utc))
    }

    func testQuietHoursWithinADay() {
        let nap = QuietHours(startMinute: 13 * 60, endMinute: 15 * 60)
        XCTAssertFalse(nap.contains(clock(12, 59), calendar: utc))
        XCTAssertTrue(nap.contains(clock(13), calendar: utc))
        XCTAssertTrue(nap.contains(clock(14, 59), calendar: utc))
        XCTAssertFalse(nap.contains(clock(15), calendar: utc))
    }

    func testEqualStartAndEndIsNeverQuiet() {
        let empty = QuietHours(startMinute: 8 * 60, endMinute: 8 * 60)
        XCTAssertFalse(empty.contains(clock(8), calendar: utc))
        XCTAssertFalse(empty.contains(clock(20), calendar: utc))
    }

    // MARK: Decisions

    private func tracker(_ id: String, mode: AlertMode? = nil, count: Int = 1, rules: AlertRules = .standard) -> Tracker {
        var tracker = Tracker(sound: SoundCatalog.sound(id: id))
        if let mode { tracker.mode = mode }
        tracker.times = Array(repeating: t0, count: count)
        tracker.rules = rules
        return tracker
    }

    private func decide(_ tracker: Tracker, at date: Date, lastAlert: Date? = nil, busy: Bool = false) -> AlertDecision {
        AlertDecision.decide(for: tracker, at: date, lastAlert: lastAlert, alarmBusy: busy, calendar: utc)
    }

    func testStandardRulesKeepTodaysBehaviour() {
        let noon = clock(12)
        XCTAssertEqual(decide(tracker("doorbell"), at: noon), .notify)
        XCTAssertEqual(decide(tracker("door"), at: noon), .countOnly, "silent mode")
        XCTAssertEqual(decide(tracker(SoundCatalog.cookerWhistleID, count: 2), at: noon), .notify)
        XCTAssertEqual(decide(tracker(SoundCatalog.cookerWhistleID, count: 3), at: noon), .ringAlarm)
        XCTAssertEqual(decide(tracker(SoundCatalog.cookerWhistleID, count: 3), at: noon, busy: true), .notify)
        var done = tracker(SoundCatalog.cookerWhistleID, count: 4)
        done.alarmDone = true
        XCTAssertEqual(decide(done, at: noon), .notify)
        XCTAssertEqual(decide(tracker("doorbell"), at: noon, lastAlert: noon), .notify, "no cooldown by default")
    }

    func testCooldownHoldsBackNotifications() {
        let bell = tracker("doorbell", rules: AlertRules(cooldownSeconds: 300))
        let noon = clock(12)
        XCTAssertEqual(decide(bell, at: noon), .notify)
        XCTAssertEqual(decide(bell, at: noon, lastAlert: noon.addingTimeInterval(-299)), .countOnly)
        XCTAssertEqual(decide(bell, at: noon, lastAlert: noon.addingTimeInterval(-300)), .notify)
    }

    func testCooldownNeverHoldsBackTheAlarm() {
        let cooker = tracker(SoundCatalog.cookerWhistleID, count: 3, rules: AlertRules(cooldownSeconds: 3600))
        XCTAssertEqual(decide(cooker, at: clock(12), lastAlert: clock(12)), .ringAlarm)
    }

    func testQuietHoursCountWithoutAlerting() {
        let rules = AlertRules(quietHours: .overnight)
        XCTAssertEqual(decide(tracker("baby", rules: rules), at: clock(2)), .countOnly)
        XCTAssertEqual(decide(tracker("baby", rules: rules), at: clock(9)), .notify)
        XCTAssertEqual(decide(tracker(SoundCatalog.cookerWhistleID, count: 1, rules: rules), at: clock(23)), .countOnly)
    }

    func testAlarmRingsInQuietHoursUnlessSilenced() {
        var quiet = QuietHours.overnight
        let ringing = tracker("baby", mode: .alarmAt(2), count: 2, rules: AlertRules(quietHours: quiet))
        XCTAssertEqual(decide(ringing, at: clock(2)), .ringAlarm)
        quiet.silenceAlarms = true
        let silenced = tracker("baby", mode: .alarmAt(2), count: 2, rules: AlertRules(quietHours: quiet))
        XCTAssertEqual(decide(silenced, at: clock(2)), .alarmSilenced)
        XCTAssertEqual(decide(silenced, at: clock(8)), .ringAlarm)
    }

    func testOnlyRealAlertsStartACooldown() {
        XCTAssertTrue(AlertDecision.ringAlarm.alerted)
        XCTAssertTrue(AlertDecision.notify.alerted)
        XCTAssertFalse(AlertDecision.countOnly.alerted)
        XCTAssertFalse(AlertDecision.alarmSilenced.alerted)
    }

    // MARK: Text

    func testSpokenDurations() {
        XCTAssertEqual(AlertRules.spoken(1), "1 second")
        XCTAssertEqual(AlertRules.spoken(30), "30 seconds")
        XCTAssertEqual(AlertRules.spoken(60), "1 minute")
        XCTAssertEqual(AlertRules.spoken(900), "15 minutes")
        XCTAssertEqual(AlertRules.spoken(3600), "1 hour")
    }

    func testExplanation() {
        let utcZone = TimeZone(identifier: "UTC")!
        let us = Locale(identifier: "en_US")
        XCTAssertEqual(AlertRules.standard.explanation(for: tracker("baby")), "Every time it's heard, it counts and alerts.")
        let rules = AlertRules(minSeconds: 30, cooldownSeconds: 300, quietHours: .overnight, sensitivity: .low)
        let text = rules.explanation(for: tracker("baby", mode: .alarmAt(3), rules: rules), timeZone: utcZone, locale: us)
        XCTAssertEqual(text.replacingOccurrences(of: "\u{202F}", with: " "),
                       "Counts after 30 seconds of baby crying. Only clear sounds count. At most one alert every 5 minutes. "
                       + "From 10:00 PM to 7:00 AM it's counted without sound or notification. The alarm still rings.")
        let whistle = rules.explanation(for: tracker(SoundCatalog.cookerWhistleID, rules: rules), timeZone: utcZone,
                                        locale: us)
        XCTAssertFalse(whistle.contains("Counts after"), "length and sensitivity don't apply to the whistle detector")
        XCTAssertTrue(whistle.hasPrefix("At most one alert every 5 minutes."))
    }
}
