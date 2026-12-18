import SwiftUI
import WidgetKit

/// Home screen, StandBy and lock screen widget: listening and the cooker count, or the last summary.
struct EarshotStatusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.widgetKind, provider: StatusProvider()) { entry in
            StatusWidgetView(entry: entry)
                .containerBackground(for: .widget) { Color(uiColor: .systemBackground) }
        }
        .configurationDisplayName("Earshot")
        .description("Whether Earshot is listening, the cooker count, or what the last session heard.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct StatusEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

/// The app reloads the widget when something changes. While listening, one entry a minute
/// keeps "Listening, 23 min" current without spending reloads.
struct StatusProvider: TimelineProvider {
    func placeholder(in context: Context) -> StatusEntry { StatusEntry(date: Date(), snapshot: .preview) }

    func getSnapshot(in context: Context, completion: @escaping (StatusEntry) -> Void) {
        let saved = WidgetSnapshot.load()
        let useSample = context.isPreview && saved.lastSummary == nil && !saved.isListening
        completion(StatusEntry(date: Date(), snapshot: useSample ? .preview : saved))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StatusEntry>) -> Void) {
        let snapshot = WidgetSnapshot.load()
        let now = Date()
        guard snapshot.isListening else {
            // "Today" becomes "Yesterday" at midnight.
            let midnight = Calendar.current.startOfDay(for: now).addingTimeInterval(86_400 + 60)
            return completion(Timeline(entries: [StatusEntry(date: now, snapshot: snapshot)], policy: .after(midnight)))
        }
        let minute = Calendar.current.dateInterval(of: .minute, for: now)?.start ?? now
        let entries = (0..<60).map {
            StatusEntry(date: $0 == 0 ? now : minute.addingTimeInterval(Double($0) * 60), snapshot: snapshot)
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

extension WidgetSnapshot {
    /// Shown in the widget gallery before the app has written anything.
    static var preview: WidgetSnapshot {
        WidgetSnapshot(isListening: true, startedAt: Date().addingTimeInterval(-23 * 60),
                       cooker: Counter(name: "Cooker whistle", symbol: "cooktop.fill", tint: 0xFF9500, count: 2,
                                       target: 3, unit: "whistles"),
                       top: [Sound(name: "Dog barking", symbol: "dog.fill", tint: 0x34C759, detail: "3 times"),
                             Sound(name: "Doorbell", symbol: "bell.fill", tint: 0x007AFF, detail: "once")])
    }
}

struct StatusWidgetView: View {
    let entry: StatusEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryCircular: CircularStatus(entry: entry)
        case .accessoryRectangular: RectangularStatus(entry: entry)
        case .accessoryInline: Text(inlineLine)
        case .systemMedium: MediumStatus(entry: entry)
        default: SmallStatus(entry: entry)
        }
    }

    private var inlineLine: String {
        let snapshot = entry.snapshot
        if snapshot.isListening, let cooker = snapshot.cooker, let target = cooker.target {
            return "\(cooker.count) of \(target) \(cooker.unit)"
        }
        if snapshot.isListening { return snapshot.listeningLine(at: entry.date) }
        if let start = snapshot.waitingUntil { return "Earshot at \(start.formatted(date: .omitted, time: .shortened))" }
        return "Earshot"
    }
}

// MARK: Shared pieces

/// "Last night", "Today", "Yesterday" or the weekday, for when the last session ended.
func sessionDayName(_ end: Date, now: Date) -> String {
    let calendar = Calendar.current
    if calendar.isDate(end, inSameDayAs: now) {
        return calendar.component(.hour, from: end) < 12 ? "Last night" : "Today"
    }
    if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(end, inSameDayAs: yesterday) {
        return "Yesterday"
    }
    return end.formatted(.dateTime.weekday(.wide))
}

/// The cooker count ring with the number in the middle.
struct CookerRing: View {
    let cooker: WidgetSnapshot.Counter
    var lineWidth: CGFloat = 9
    var numberSize: CGFloat = 30

    var body: some View {
        ZStack {
            CountRing(count: cooker.count, target: cooker.target ?? max(cooker.count, 1), tint: Color(hex: cooker.tint),
                      lineWidth: lineWidth)
                .widgetAccentable()
            Text("\(cooker.count)").font(Theme.number(numberSize)).minimumScaleFactor(0.6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(cooker.target.map { "\(cooker.count) of \($0) \(cooker.unit)" } ?? "\(cooker.count) \(cooker.unit)")
    }
}

/// Green dot and "Listening, 23 min", or the waiting/idle state.
struct StatusLine: View {
    let snapshot: WidgetSnapshot
    let date: Date

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(dotColor).frame(width: 7, height: 7)
            Text(text).lineLimit(1).minimumScaleFactor(0.8)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
    }

    private var dotColor: Color {
        snapshot.isListening ? Theme.listening : snapshot.waitingUntil != nil ? .orange : .secondary.opacity(0.5)
    }

    private var text: String {
        if snapshot.isListening { return snapshot.listeningLine(at: date) }
        if let start = snapshot.waitingUntil { return "Starts at \(start.formatted(date: .omitted, time: .shortened))" }
        return "Not listening"
    }
}
