import XCTest
@testable import WhistleCounter

/// Closing Earshot mid-session must lose nothing: the saved draft carries the timeline,
/// diary, schedule and timer, and carrying on continues them rather than starting over.
final class SessionDraftTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func draft(savedAfter seconds: TimeInterval = 600, scheduleEnd: Date? = nil) -> SessionDraft {
        var log = SurroundingsLog()
        log.note("dog", at: t0.addingTimeInterval(10))
        log.note("dog", at: t0.addingTimeInterval(40))
        var diary = EventDiary()
        diary.note(["dog"], at: t0.addingTimeInterval(10))
        return SessionDraft(startedAt: t0, savedAt: t0.addingTimeInterval(seconds),
                            scheduleStart: scheduleEnd.map { _ in t0 }, scheduleEnd: scheduleEnd,
                            timeline: log.entries, events: diary.events,
                            cookerTimerStart: t0.addingTimeInterval(500), cookerTimerEnd: t0.addingTimeInterval(1100))
    }

    func testDraftSurvivesSavingAndLoading() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "draft-\(UUID()).json")
        defer { SessionDraftStore.clear(at: url) }
        let saved = draft()
        SessionDraftStore.save(saved, to: url)
        let loaded = try XCTUnwrap(SessionDraftStore.load(from: url))
        XCTAssertEqual(loaded, saved)
        XCTAssertEqual(loaded.timeline.first?.occurrences, 2)
        XCTAssertEqual(loaded.timeline.first?.id, saved.timeline.first?.id)
        SessionDraftStore.clear(at: url)
        XCTAssertNil(SessionDraftStore.load(from: url))
    }

    func testRestoredTimelineKeepsCountingTheSameRow() {
        var log = SurroundingsLog()
        log.restore(draft().timeline)
        log.note("dog", at: t0.addingTimeInterval(70))
        XCTAssertEqual(log.entries.count, 1)
        XCTAssertEqual(log.entries.first?.occurrences, 3)
    }

    func testRestoredDiaryExtendsItsLastEvent() {
        var diary = EventDiary(restoring: draft().events)
        diary.note("dog", at: t0.addingTimeInterval(13))
        XCTAssertEqual(diary.events.count, 1)
        XCTAssertEqual(diary.events.first?.end, t0.addingTimeInterval(13))
        diary.note("dog", at: t0.addingTimeInterval(300))
        XCTAssertEqual(diary.events.count, 2)
    }

    func testFinishedScheduleCanOnlyBeSummedUp() {
        XCTAssertTrue(draft().canCarryOn(now: t0.addingTimeInterval(99_999)))
        let scheduled = draft(scheduleEnd: t0.addingTimeInterval(3600))
        XCTAssertNotNil(scheduled.schedule)
        XCTAssertTrue(scheduled.canCarryOn(now: t0.addingTimeInterval(1800)))
        XCTAssertFalse(scheduled.canCarryOn(now: t0.addingTimeInterval(3601)))
    }

    func testTimeClosedBecomesAGapInTheSummary() throws {
        let saved = draft()
        let gap = try XCTUnwrap(saved.closedGap(until: saved.savedAt.addingTimeInterval(300)))
        XCTAssertEqual(gap.start, saved.savedAt)
        XCTAssertEqual(gap.duration, 300)
        XCTAssertEqual(gap.reason, .appClosed)
        XCTAssertNil(saved.closedGap(until: saved.savedAt.addingTimeInterval(2)), "a quick reopen is not a gap")
    }

    func testCookerTimerResumesWithItsOriginalEnd() {
        var session = CookerSession()
        let start = t0, end = t0.addingTimeInterval(600)
        session.resumeTimer(startedAt: start, endsAt: end)
        XCTAssertEqual(session.timerEndsAt, end)
        XCTAssertTrue(session.isTimerRunning(at: t0.addingTimeInterval(300)))
        XCTAssertFalse(session.isTimerRunning(at: t0.addingTimeInterval(601)))
    }
}
