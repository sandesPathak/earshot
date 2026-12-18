import XCTest
@testable import WhistleCounter

final class ListeningWatchdogTests: XCTestCase {
    /// A clock the test moves by hand.
    private final class Clock {
        var now = Date(timeIntervalSince1970: 1_000_000)
        func advance(_ seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }
    }

    private var clock = Clock()
    private var watchdog = ListeningWatchdog()

    override func setUp() {
        clock = Clock()
        let clock = clock
        watchdog = ListeningWatchdog(now: { clock.now })
    }

    func testStartSchedulesTheNoticeTwoMinutesAhead() {
        XCTAssertEqual(watchdog.start(), clock.now.addingTimeInterval(120))
        XCTAssertTrue(watchdog.isRunning)
    }

    func testNoticeIsPushedBackAboutEveryThirtySecondsWhileAudioFlows() {
        let first = watchdog.start()
        clock.advance(0.1)
        XCTAssertNil(watchdog.audioArrived(), "not yet due")
        clock.advance(29.8)
        XCTAssertNil(watchdog.audioArrived(), "just under 30 s")
        clock.advance(0.1)
        let second = watchdog.audioArrived()
        XCTAssertEqual(second, clock.now.addingTimeInterval(120))
        XCTAssertEqual(second, first.addingTimeInterval(30))
        XCTAssertEqual(watchdog.deadline, second)
    }

    func testWithoutAudioTheNoticeIsNeverPushedBack() {
        let first = watchdog.start()
        clock.advance(119)
        XCTAssertEqual(watchdog.check(), .restartMic)
        XCTAssertEqual(watchdog.deadline, first, "only audio moves the deadline")
    }

    func testRestartsTheMicAfterTenSecondsOfSilence() {
        _ = watchdog.start()
        clock.advance(9.9)
        XCTAssertEqual(watchdog.check(), .none)
        XCTAssertFalse(watchdog.isSilent)
        clock.advance(0.1)
        XCTAssertTrue(watchdog.isSilent)
        XCTAssertEqual(watchdog.check(), .restartMic)
        clock.advance(2)
        XCTAssertEqual(watchdog.check(), .none, "gives the restart time to work")
    }

    func testRetriesEveryTenSecondsUpToThreeTimesThenLeavesItToTheNotice() {
        _ = watchdog.start()
        var restarts = 0
        for _ in 0..<60 {
            clock.advance(2)
            if watchdog.check() == .restartMic { restarts += 1 }
        }
        XCTAssertEqual(restarts, 3)
    }

    func testAudioResetsTheSilenceAndRestartCount() {
        _ = watchdog.start()
        clock.advance(10)
        XCTAssertEqual(watchdog.check(), .restartMic)
        clock.advance(1)
        _ = watchdog.audioArrived()
        clock.advance(9)
        XCTAssertEqual(watchdog.check(), .none)
        clock.advance(1)
        XCTAssertEqual(watchdog.check(), .restartMic, "a new stall gets its own restarts")
    }

    func testDoesNothingWhenStopped() {
        XCTAssertNil(watchdog.audioArrived())
        XCTAssertEqual(watchdog.check(), .none)
        _ = watchdog.start()
        watchdog.stop()
        clock.advance(60)
        XCTAssertNil(watchdog.audioArrived())
        XCTAssertEqual(watchdog.check(), .none)
        XCTAssertNil(watchdog.deadline)
        XCTAssertFalse(watchdog.isSilent)
    }

    func testRestartingResetsTheSchedule() {
        _ = watchdog.start()
        clock.advance(10)
        watchdog.stop()
        let restarted = watchdog.start()
        XCTAssertEqual(restarted, clock.now.addingTimeInterval(120))
        clock.advance(5)
        XCTAssertNil(watchdog.audioArrived(), "the new start counts as the last schedule")
    }

    func testStaleDateOnlyForALiveListeningCard() {
        let now = Date(timeIntervalSince1970: 0)
        var state = ListenActivityAttributes.ContentState(startedAt: now, now: [], recent: [], items: [], alarm: nil)
        XCTAssertEqual(state.staleDate(now: now), now.addingTimeInterval(90))
        state.waitingUntil = now.addingTimeInterval(3600)
        XCTAssertNil(state.staleDate(now: now), "a waiting card isn't updated, so it must not go stale")
        state.waitingUntil = nil
        state.summary = .init(span: "", headline: "", top: [])
        XCTAssertNil(state.staleDate(now: now))
    }

    func testHeartbeatLine() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let checked = calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 0, minute: 3))!
        var state = ListenActivityAttributes.ContentState(startedAt: checked, now: [], recent: [], items: [], alarm: nil)
        XCTAssertNil(state.checkedLine())
        state.checkedAt = checked
        let line = state.checkedLine(timeZone: calendar.timeZone, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(line?.replacingOccurrences(of: "\u{202F}", with: " "), "Checked 12:03 AM")
    }
}
