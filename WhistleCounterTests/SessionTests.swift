import XCTest
@testable import WhistleCounter

final class SessionTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Kathmandu")!
        return c
    }

    private func time(_ hour: Int, _ minute: Int = 0, day: Int = 18) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    func testOvernightWindowEndsTomorrow() {
        let s = ListenSchedule.next(from: time(22), to: time(6), now: time(9), calendar: calendar)
        XCTAssertEqual(s.start, time(22))
        XCTAssertEqual(s.end, time(6, day: 19))
    }

    func testWindowAlreadyUnderwayStartsNow() {
        let s = ListenSchedule.next(from: time(22), to: time(6), now: time(23, 30), calendar: calendar)
        XCTAssertEqual(s.start, time(23, 30))
        XCTAssertEqual(s.end, time(6, day: 19))
    }

    func testWindowFinishedTodayMovesToTomorrow() {
        let s = ListenSchedule.next(from: time(14), to: time(15), now: time(16), calendar: calendar)
        XCTAssertEqual(s.start, time(14, day: 19))
        XCTAssertEqual(s.end, time(15, day: 19))
    }

    func testSummaryAddsUpRepeatsAndDurations() {
        var log = SurroundingsLog()
        let t0 = time(22)
        // Snoring for about 20 minutes, a dog barking twice, the doorbell once.
        for i in 0..<1600 { log.feed(["snoring": 0.9], source: .unknown, at: t0.addingTimeInterval(Double(i) * 0.75)) }
        for s in [3600.0, 3630, 7200] {
            let c = s == 7200 ? ["door_bell": 0.9] : ["dog_bark": 0.9]
            log.feed(c, source: .unknown, at: t0.addingTimeInterval(s))
            log.feed(c, source: .unknown, at: t0.addingTimeInterval(s + 0.75))
        }

        var cooker = Tracker(sound: SoundCatalog.sound(id: SoundCatalog.cookerWhistleID))
        cooker.times = [t0]
        let summary = SessionSummary.make(start: t0, end: time(6, day: 19), timeline: log.entries, trackers: [cooker])

        XCTAssertEqual(summary.items.map(\.sound.name), ["Snoring", "Dog barking", "Doorbell"])
        XCTAssertEqual(summary.items[1].occurrences, 2)
        XCTAssertEqual(summary.headline, "Snoring 19 min, dog barking 2 times, doorbell once.")
        XCTAssertEqual(summary.counters.first?.count, 1)
        XCTAssertEqual(summary.moments.map(\.sound.name), ["Snoring", "Dog barking", "Doorbell"])
        XCTAssertTrue(summary.spanLine.hasSuffix("8 h"))
    }

    func testEmptySessionSaysSo() {
        let s = SessionSummary.make(start: time(1), end: time(2), timeline: [], trackers: [])
        XCTAssertEqual(s.headline, "Nothing notable was heard.")
    }
}
