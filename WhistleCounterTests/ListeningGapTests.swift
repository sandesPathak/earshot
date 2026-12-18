import XCTest
@testable import WhistleCounter

final class ListeningGapTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)
    private let utc = TimeZone(identifier: "UTC")!
    private let us = Locale(identifier: "en_US")

    private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

    private func clock(_ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: hour, minute: minute,
                                                  second: second))!
    }

    /// Normalises the narrow no-break space newer formatters put before AM/PM.
    private func plain(_ text: String) -> String { text.replacingOccurrences(of: "\u{202F}", with: " ") }

    // MARK: Recording

    func testGapRunsFromLastWorkingMomentToRecovery() {
        var recorder = GapRecorder()
        recorder.begin(.interruption, since: at(0))
        XCTAssertTrue(recorder.isOpen)
        recorder.close(at: at(60))
        XCTAssertFalse(recorder.isOpen)
        XCTAssertEqual(recorder.gaps, [ListeningGap(id: recorder.gaps[0].id, start: at(0), end: at(60),
                                                    reason: .interruption)])
    }

    func testShortBlipsAreDropped() {
        var recorder = GapRecorder()
        recorder.begin(.recognizerRestart, since: at(0))
        recorder.close(at: at(4.9))
        XCTAssertTrue(recorder.gaps.isEmpty)
        recorder.begin(.recognizerRestart, since: at(100))
        recorder.close(at: at(105))
        XCTAssertEqual(recorder.gaps.count, 1, "exactly the minimum is kept")
    }

    func testNearbyGapsMergeAndKeepTheMeaningfulReason() {
        var recorder = GapRecorder()
        recorder.begin(.recognizerRestart, since: at(0))
        recorder.close(at: at(10))
        recorder.begin(.interruption, since: at(25))
        recorder.close(at: at(90))
        XCTAssertEqual(recorder.gaps.count, 1)
        XCTAssertEqual(recorder.gaps[0].start, at(0))
        XCTAssertEqual(recorder.gaps[0].end, at(90))
        XCTAssertEqual(recorder.gaps[0].reason, .interruption)
    }

    func testDistantGapsStaySeparate() {
        var recorder = GapRecorder()
        recorder.begin(.noAudio, since: at(0))
        recorder.close(at: at(20))
        recorder.begin(.micRestart, since: at(50))
        recorder.close(at: at(60))
        XCTAssertEqual(recorder.gaps.map(\.reason), [.noAudio, .micRestart])
    }

    func testSecondProblemDuringAGapKeepsItsStart() {
        var recorder = GapRecorder()
        recorder.begin(.micRestart, since: at(0))
        recorder.begin(.noAudio, since: at(12))
        recorder.begin(.recognizerRestart, since: at(15))
        recorder.close(at: at(30))
        XCTAssertEqual(recorder.gaps.count, 1)
        XCTAssertEqual(recorder.gaps[0].start, at(0))
        XCTAssertEqual(recorder.gaps[0].reason, .noAudio)
    }

    func testFinishClosesAnOpenGapAtTheEnd() {
        var recorder = GapRecorder()
        recorder.close(at: at(5))
        XCTAssertTrue(recorder.gaps.isEmpty, "closing with nothing open does nothing")
        recorder.begin(.noAudio, since: at(0))
        let gaps = recorder.finish(at: at(300))
        XCTAssertEqual(gaps.map(\.duration), [300])
        recorder.reset()
        XCTAssertTrue(recorder.gaps.isEmpty)
        XCTAssertFalse(recorder.isOpen)
    }

    func testKeepsAtMostFiftyGaps() {
        var recorder = GapRecorder()
        for n in 0..<60 {
            recorder.begin(.noAudio, since: at(Double(n) * 100))
            recorder.close(at: at(Double(n) * 100 + 10))
        }
        XCTAssertEqual(recorder.gaps.count, 50)
    }

    // MARK: Text

    func testLineAcrossMinutesSharesAMPM() {
        let gap = ListeningGap(start: clock(2, 13), end: clock(2, 14, 30), reason: .interruption)
        XCTAssertEqual(plain(gap.line(locale: us, timeZone: utc)), "Not listening 2:13–2:14 AM, a phone call or Siri")
    }

    func testLineAcrossNoonKeepsBothMarkers() {
        let gap = ListeningGap(start: clock(11, 58), end: clock(12, 1), reason: .noAudio)
        XCTAssertEqual(plain(gap.line(locale: us, timeZone: utc)),
                       "Not listening 11:58 AM–12:01 PM, no sound from the microphone")
    }

    func testLineWithinOneMinuteGivesTheLength() {
        let gap = ListeningGap(start: clock(2, 13, 5), end: clock(2, 13, 45), reason: .micRestart)
        XCTAssertEqual(plain(gap.line(locale: us, timeZone: utc)),
                       "Not listening at 2:13 AM for 40 s, the microphone restarted")
    }

    func testLineIn24HourTime() {
        let gap = ListeningGap(start: clock(14, 13), end: clock(14, 20), reason: .recognizerRestart)
        XCTAssertEqual(gap.line(locale: Locale(identifier: "en_GB"), timeZone: utc),
                       "Not listening 14:13–14:20, the sound recognizer restarted")
    }

    // MARK: Summary

    private func summary(gaps: [ListeningGap]?) -> SessionSummary {
        var summary = SessionSummary.make(start: at(0), end: at(3600), timeline: [], trackers: [], gaps: gaps ?? [])
        summary.gaps = gaps
        return summary
    }

    func testHeadlineMentionsGapsOverAMinute() {
        let gaps = [ListeningGap(start: at(100), end: at(160), reason: .interruption),
                    ListeningGap(start: at(1000), end: at(1035), reason: .noAudio)]
        XCTAssertEqual(summary(gaps: gaps).gapSeconds, 95)
        XCTAssertEqual(summary(gaps: gaps).headline, "Nothing notable was heard. Earshot wasn't listening for 1 min.")
    }

    func testHeadlineUnchangedForAMinuteOrLess() {
        let gaps = [ListeningGap(start: at(100), end: at(160), reason: .interruption)]
        XCTAssertEqual(summary(gaps: gaps).headline, "Nothing notable was heard.")
        XCTAssertEqual(summary(gaps: nil).headline, "Nothing notable was heard.")
        XCTAssertEqual(summary(gaps: nil).gapSeconds, 0)
    }

    func testShareTextListsGaps() {
        let gap = ListeningGap(start: at(100), end: at(200), reason: .interruption)
        XCTAssertTrue(summary(gaps: [gap]).shareText.hasSuffix("• \(gap.line())"))
        XCTAssertFalse(summary(gaps: []).shareText.contains("Not listening"))
    }
}
