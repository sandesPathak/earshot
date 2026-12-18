import XCTest
@testable import WhistleCounter

final class SoundDiaryTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = utc
        return c
    }

    private func time(_ day: Int, _ hour: Int, _ minute: Int = 0, _ second: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute, second: second))!
    }

    private func summary(_ start: Date, events: [SessionEvent]?, moments: [SessionSummary.Moment] = []) -> SessionSummary {
        SessionSummary(start: start, end: start.addingTimeInterval(3600), items: [], counters: [], moments: moments,
                       events: events)
    }

    // MARK: Event diary

    func testCloseResultsExtendOneEvent() {
        var diary = EventDiary()
        diary.note(["dog"], at: time(1, 22))
        diary.note(["dog"], at: time(1, 22, 0, 3))
        diary.note(["dog"], at: time(1, 22, 0, 9))      // 6 s after the last: still the same event
        diary.note(["dog"], at: time(1, 22, 0, 16))     // 7 s gap: a new event
        XCTAssertEqual(diary.events, [
            SessionEvent(soundID: "dog", start: time(1, 22), end: time(1, 22, 0, 9)),
            SessionEvent(soundID: "dog", start: time(1, 22, 0, 16), end: time(1, 22, 0, 16)),
        ])
    }

    func testSoundsHeardTogetherAreSeparateEvents() {
        var diary = EventDiary()
        diary.note(["dog", "snoring"], at: time(1, 23))
        diary.note(["snoring"], at: time(1, 23, 0, 2))
        XCTAssertEqual(diary.events.map(\.soundID), ["dog", "snoring"])
        XCTAssertEqual(diary.events[1].duration, 2)
    }

    func testDiaryKeepsTheFirstThousandEvents() {
        var diary = EventDiary()
        for i in 0..<(EventDiary.maxEvents + 5) {
            diary.note("dog", at: time(1, 0).addingTimeInterval(Double(i) * 10))
        }
        XCTAssertEqual(diary.events.count, EventDiary.maxEvents)
        XCTAssertEqual(diary.events.last?.start, time(1, 0).addingTimeInterval(Double(EventDiary.maxEvents - 1) * 10))
        // The last kept event can still grow after the cap is reached.
        diary.note("dog", at: time(1, 0).addingTimeInterval(Double(EventDiary.maxEvents - 1) * 10 + 4))
        XCTAssertEqual(diary.events.last?.duration, 4)
    }

    func testMutedSoundsAreLeftOut() {
        var diary = EventDiary()
        diary.note(["dog", "cat"], at: time(1, 1))
        XCTAssertEqual(diary.events(excluding: ["cat"]).map(\.soundID), ["dog"])
    }

    // MARK: Date range

    func testRangeCoversWholeDaysAtBothEnds() {
        let events = [
            SessionEvent(soundID: "dog", start: time(1, 23, 59, 59), end: time(2, 0)),  // day before: out
            SessionEvent(soundID: "dog", start: time(2, 0), end: time(2, 0, 0, 5)),      // first second: in
            SessionEvent(soundID: "cat", start: time(3, 12), end: time(3, 12)),          // other sound: out
            SessionEvent(soundID: "dog", start: time(4, 23, 59, 59), end: time(5, 0)),  // last second: in
            SessionEvent(soundID: "dog", start: time(5, 0), end: time(5, 0)),            // day after: out
        ]
        let found = SoundDiary.entries(for: "dog", from: time(2, 15), to: time(4, 3),
                                       in: [summary(time(1, 22), events: events)], calendar: calendar)
        XCTAssertEqual(found.map(\.start), [time(2, 0), time(4, 23, 59, 59)])
    }

    func testRangeAcrossSessionsIsSortedOldestFirstAndAcceptsReversedDates() {
        let newer = summary(time(3, 22), events: [SessionEvent(soundID: "dog", start: time(3, 22, 5), end: time(3, 22, 6))])
        let older = summary(time(2, 22), events: [SessionEvent(soundID: "dog", start: time(2, 22, 5), end: time(2, 22, 6))])
        let found = SoundDiary.entries(for: "dog", from: time(3, 0), to: time(2, 0), in: [newer, older], calendar: calendar)
        XCTAssertEqual(found.map(\.start), [time(2, 22, 5), time(3, 22, 5)])
    }

    func testOldSessionsFallBackToMomentsWithoutEndTimes() {
        let old = summary(time(2, 22), events: nil,
                          moments: [.init(soundID: "dog", at: time(2, 22, 30), detail: "3 times")])
        let found = SoundDiary.entries(for: "dog", from: time(2, 0), to: time(2, 0), in: [old], calendar: calendar)
        XCTAssertEqual(found, [DiaryEntry(soundID: "dog", start: time(2, 22, 30), end: nil)])
    }

    func testSoundListCountsSessions() {
        let a = summary(time(1, 1), events: [SessionEvent(soundID: "dog", start: time(1, 1), end: time(1, 1))])
        let b = summary(time(2, 1), events: [SessionEvent(soundID: "dog", start: time(2, 1), end: time(2, 1)),
                                             SessionEvent(soundID: "cough", start: time(2, 1), end: time(2, 1))])
        XCTAssertEqual(SoundDiary.sounds(in: [a, b]), ["dog", "cough"])
    }

    // MARK: CSV

    func testCSVExactOutput() {
        let entries = [
            DiaryEntry(soundID: "dog", start: time(2, 22, 5, 3), end: time(2, 22, 5, 15)),
            DiaryEntry(soundID: "dog", start: time(3, 6, 0, 0), end: time(3, 6, 1, 30)),
            DiaryEntry(soundID: "dog", start: time(4, 7, 8, 9), end: nil),
        ]
        let expected = """
        date,start_time,end_time,duration_seconds,sound
        2026-12-02,22:05:03,22:05:15,12,Dog barking
        2026-12-03,06:00:00,06:01:30,90,Dog barking
        2026-12-04,07:08:09,,,Dog barking

        """
        XCTAssertEqual(SoundDiary.csv(entries, timeZone: utc), expected)
    }

    func testCSVWithNoEntriesIsJustTheHeader() {
        XCTAssertEqual(SoundDiary.csv([], timeZone: utc), "date,start_time,end_time,duration_seconds,sound\n")
    }

    func testCSVFieldsAreQuotedOnlyWhenNeeded() {
        XCTAssertEqual(SoundDiary.csvField("Dog barking"), "Dog barking")
        XCTAssertEqual(SoundDiary.csvField("Pots, pans"), "\"Pots, pans\"")
        XCTAssertEqual(SoundDiary.csvField("The \"big\" one"), "\"The \"\"big\"\" one\"")
    }

    func testFileNameIsReadable() {
        XCTAssertEqual(SoundDiary.fileStem(soundID: "dog", from: time(18, 1), to: time(1, 1), timeZone: utc),
                       "earshot-dog-barking-2026-12-01-to-2026-12-18")
    }
}
