import XCTest
@testable import WhistleCounter

final class CookerSessionTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    // MARK: Low-flame timer

    func testTimerRunsForItsMinutes() {
        var session = CookerSession()
        session.start(at: t0)
        let end = session.startTimer(minutes: 10, at: t0)
        XCTAssertEqual(end, t0.addingTimeInterval(600))
        XCTAssertEqual(session.timerStartedAt, t0)
        XCTAssertTrue(session.isTimerRunning(at: t0.addingTimeInterval(599)))
        XCTAssertFalse(session.isTimerRunning(at: t0.addingTimeInterval(600)))
        XCTAssertEqual(session.timerRemaining(at: t0.addingTimeInterval(150)), 450)
        XCTAssertEqual(session.timerRemaining(at: t0.addingTimeInterval(900)), 0)
    }

    func testCancelledTimerIsGone() {
        var session = CookerSession()
        session.startTimer(minutes: 5, at: t0)
        session.cancelTimer()
        XCTAssertFalse(session.isTimerRunning(at: t0))
        XCTAssertNil(session.timerRemaining(at: t0))
    }

    func testStartingAgainClearsTheLastRun() {
        var session = CookerSession()
        session.start(at: t0)
        session.startTimer(minutes: 5, at: t0)
        session.ringReason = .timerDone
        session.start(at: t0.addingTimeInterval(3600))
        XCTAssertEqual(session.startedAt, t0.addingTimeInterval(3600))
        XCTAssertNil(session.timerEndsAt)
        XCTAssertNil(session.ringReason)
    }

    // MARK: No whistle yet

    func testNoWhistleWarningComesAfterItsMinutes() {
        var session = CookerSession()
        session.start(at: t0)
        XCTAssertEqual(session.noWhistleDeadline(minutes: 15, whistles: 0, now: t0), t0.addingTimeInterval(900))
        // Changed mid-session: still measured from the start.
        XCTAssertEqual(session.noWhistleDeadline(minutes: 20, whistles: 0, now: t0.addingTimeInterval(600)),
                       t0.addingTimeInterval(1200))
    }

    func testNoWarningWhenOffWhistledPassedOrNotStarted() {
        var session = CookerSession()
        XCTAssertNil(session.noWhistleDeadline(minutes: 15, whistles: 0, now: t0), "not cooking")
        session.start(at: t0)
        XCTAssertNil(session.noWhistleDeadline(minutes: 0, whistles: 0, now: t0), "turned off")
        XCTAssertNil(session.noWhistleDeadline(minutes: 15, whistles: 1, now: t0), "already whistled")
        XCTAssertNil(session.noWhistleDeadline(minutes: 15, whistles: 0, now: t0.addingTimeInterval(900)), "passed")
    }

    // MARK: Ring again

    func testRingsAgainAfterTheAlarmWasStopped() {
        XCTAssertTrue(ringsAgain())
        XCTAssertTrue(ringsAgain(countBefore: 6))
    }

    func testDoesNotRingAgainWhenItShouldnt() {
        XCTAssertFalse(ringsAgain(enabled: false), "setting off")
        XCTAssertFalse(ringsAgain(alarmDone: false), "alarm hasn't rung yet")
        XCTAssertFalse(ringsAgain(countBefore: 3), "below the target, the normal alarm handles it")
        XCTAssertFalse(ringsAgain(timerRunning: true), "whistles on low flame are expected")
        XCTAssertFalse(ringsAgain(alreadyRinging: true))
    }

    private func ringsAgain(enabled: Bool = true, countBefore: Int = 4, alarmDone: Bool = true,
                            timerRunning: Bool = false, alreadyRinging: Bool = false) -> Bool {
        CookerSession.ringsAgain(enabled: enabled, countBefore: countBefore, target: 4, alarmDone: alarmDone,
                                 timerRunning: timerRunning, alreadyRinging: alreadyRinging)
    }

    // MARK: Controller with a fixed clock

    @MainActor
    func testControllerTimerAndRingAgainFollowTheClock() {
        let suite = "CookerSessionTests"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var clock = t0
        let cooker = CookerController(now: { clock }, defaults: defaults)
        cooker.plan.useSystemAlarm = false
        cooker.plan.lowFlameMinutes = 0
        XCTAssertFalse(cooker.startTimer(title: "Dal"), "no timer set")

        cooker.plan.lowFlameMinutes = 10
        XCTAssertTrue(cooker.startTimer(title: "Dal"))
        XCTAssertEqual(cooker.session.timerEndsAt, t0.addingTimeInterval(600))
        XCTAssertTrue(cooker.isTimerRunning)
        XCTAssertFalse(cooker.willRingAgain(countBefore: 6, target: 6, alarmDone: true, alreadyRinging: false))

        clock = t0.addingTimeInterval(601)
        XCTAssertFalse(cooker.isTimerRunning)
        XCTAssertTrue(cooker.willRingAgain(countBefore: 6, target: 6, alarmDone: true, alreadyRinging: false))
        cooker.cancelTimer()
        XCTAssertNil(cooker.session.timerEndsAt)
    }

    @MainActor
    func testFirstWhistleNoticeIsGentleAndOptional() {
        let suite = "CookerSessionTests.notice"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let cooker = CookerController(defaults: defaults)
        cooker.plan.choose(.dal)
        let first = cooker.progressNotice(count: 1, target: 4)
        XCTAssertEqual(first.body, "First whistle. Lower the flame if needed.")
        XCTAssertEqual(cooker.progressNotice(count: 2, target: 4).body, "Dal: 2 of 4 whistles")
        cooker.plan.firstWhistleAlert = false
        XCTAssertEqual(cooker.progressNotice(count: 1, target: 4).body, "Dal: 1 of 4 whistles")
    }

    // MARK: Text

    func testProgressAndAlarmText() {
        var plan = CookerPlan()
        XCTAssertEqual(CookerText.progress(plan: plan, count: 1, target: 1), "Cooker: 1 of 1 whistle")
        plan.choose(.dal)
        XCTAssertEqual(CookerText.progress(plan: plan, count: 3, target: 4), "Dal: 3 of 4 whistles")
        XCTAssertEqual(CookerText.alarmHeadline(.target, plan: plan), "Turn off the stove")
        plan.choose(.rajmaChole)
        XCTAssertEqual(CookerText.alarmHeadline(.target, plan: plan), "Lower the flame")
        XCTAssertEqual(CookerText.alarmBody(.target, plan: plan),
                       "Lower the flame and start the 10-min timer, or turn off the stove.")
        XCTAssertEqual(CookerText.alarmBody(.timerDone, plan: plan), "Timer done. Turn off the stove.")
        XCTAssertEqual(CookerText.timerButton(minutes: 10), "Start 10-min low-flame timer")
        XCTAssertEqual(CookerText.noWhistleBody(minutes: 15), "No whistle in 15 min. Check the flame and the lid.")
    }

    // MARK: Speech guard

    func testWhistlesAreHeldWhileThePhoneTalks() {
        var speech = SpeechGuard()
        XCTAssertTrue(speech.isQuiet(at: t0))
        speech.began()
        XCTAssertFalse(speech.isQuiet(at: t0))
        speech.finished(at: t0)
        XCTAssertFalse(speech.isQuiet(at: t0.addingTimeInterval(0.3)), "echo settling")
        XCTAssertTrue(speech.isQuiet(at: t0.addingTimeInterval(SpeechGuard.settleSeconds)))
    }
}
