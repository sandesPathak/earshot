#if DEBUG
import Foundation

/// Debug builds only: two weeks of made-up nights for screenshots of Trends, tags and the diary
/// (`-demo history`).
enum DemoHistory {
    static func make(now: Date) -> [SessionSummary] {
        let calendar = Calendar.current
        let tonight = calendar.date(bySettingHour: 22, minute: 30, second: 0, of: now)!
        let snoring: [Double] = [18, 46, 12, 22, 51, 15, 9, 40, 20, 14, 38, 25, 11, 17]
        let barks = [3, 0, 5, 2, 7, 1, 0, 4, 6, 2, 3, 0, 8, 2]
        return (1...14).map { night in
            let start = calendar.date(byAdding: .day, value: -night, to: tonight)!
            let end = start.addingTimeInterval(7.5 * 3600)
            let index = night - 1
            var events: [SessionEvent] = []
            for bark in 0..<barks[index] {
                let at = start.addingTimeInterval(Double(3600 + bark * 1700 + night * 60))
                events.append(SessionEvent(soundID: "dog", start: at, end: at.addingTimeInterval(Double(4 + bark % 3 * 5))))
            }
            let snoreStart = start.addingTimeInterval(5400)
            events.append(SessionEvent(soundID: "snoring", start: snoreStart, end: snoreStart.addingTimeInterval(snoring[index] * 60)))
            var items = [SessionSummary.Item(soundID: "snoring", occurrences: 2, seconds: snoring[index] * 60,
                                             first: snoreStart, last: snoreStart.addingTimeInterval(snoring[index] * 60))]
            if let first = events.first(where: { $0.soundID == "dog" }) {
                items.append(.init(soundID: "dog", occurrences: barks[index], seconds: Double(barks[index]) * 8,
                                   first: first.start, last: events.filter { $0.soundID == "dog" }.last!.end))
            }
            let tags: [String] = [[], ["Alcohol"], [], ["Window open"], ["Alcohol", "Late meal"], [], [], ["Alcohol"],
                                  ["Guests"], [], ["Alcohol"], ["Window open"], [], []][index]
            return SessionSummary(start: start, end: end, items: items, counters: [],
                                  moments: events.filter { $0.soundID == "dog" }.prefix(30).map {
                                      .init(soundID: $0.soundID, at: $0.start, detail: "")
                                  },
                                  tags: tags, events: events)
        }
    }
}
#endif
