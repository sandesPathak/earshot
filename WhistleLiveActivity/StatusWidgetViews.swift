import SwiftUI
import WidgetKit

/// Small home screen widget, also used in StandBy (where it's shown large, without a background).
struct SmallStatus: View {
    let entry: StatusEntry

    var body: some View {
        let snapshot = entry.snapshot
        VStack(alignment: .leading, spacing: 6) {
            StatusLine(snapshot: snapshot, date: entry.date)
            if snapshot.isListening, let cooker = snapshot.cooker, cooker.target != nil {
                CookerRing(cooker: cooker)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Text(countLine(cooker)).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
            } else if snapshot.isListening {
                Spacer(minLength: 0)
                Image(systemName: "ear").font(.system(size: 34, weight: .semibold)).foregroundStyle(Theme.listening)
                    .widgetAccentable()
                Spacer(minLength: 0)
                Text(snapshot.top.first.map { "\($0.name), \($0.detail)" } ?? "Nothing heard yet")
                    .font(.subheadline.weight(.semibold)).lineLimit(2)
            } else if let summary = snapshot.lastSummary {
                Text(sessionDayName(summary.end, now: entry.date)).font(.headline)
                Text(summary.headline).font(.subheadline).foregroundStyle(.secondary).lineLimit(4)
                Spacer(minLength: 0)
            } else {
                Spacer(minLength: 0)
                Image(systemName: "ear").font(.system(size: 34, weight: .semibold)).foregroundStyle(Theme.accent)
                    .widgetAccentable()
                Spacer(minLength: 0)
                Text("Tap to start listening").font(.subheadline.weight(.semibold)).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func countLine(_ cooker: WidgetSnapshot.Counter) -> String {
        cooker.target.map { "\(cooker.count) of \($0) \(cooker.unit)" } ?? "\(cooker.count) \(cooker.unit)"
    }
}

/// Medium home screen widget: the small widget's status beside the top sounds.
struct MediumStatus: View {
    let entry: StatusEntry

    var body: some View {
        let snapshot = entry.snapshot
        HStack(alignment: .top, spacing: 16) {
            SmallStatus(entry: entry).frame(width: 130)
            VStack(alignment: .leading, spacing: 8) {
                Text(heading(snapshot)).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                if snapshot.top.isEmpty {
                    Text(snapshot.isListening ? "Nothing heard yet." : "Nothing notable was heard.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(Array(snapshot.top.enumerated()), id: \.offset) { _, sound in
                    HStack(spacing: 8) {
                        SoundIcon(symbol: sound.symbol, tint: sound.tint, size: 28)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(sound.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text(sound.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func heading(_ snapshot: WidgetSnapshot) -> String {
        // The left side already names the session, so this side just says what the list is.
        snapshot.isListening ? "HEARD THIS SESSION" : "MOST HEARD"
    }
}

/// Lock screen circle: the cooker ring, or the ear while listening.
struct CircularStatus: View {
    let entry: StatusEntry

    var body: some View {
        let snapshot = entry.snapshot
        if snapshot.isListening, let cooker = snapshot.cooker, let target = cooker.target {
            Gauge(value: Double(min(cooker.count, target)), in: 0...Double(max(target, 1))) {
                Image(systemName: cooker.symbol)
            } currentValueLabel: {
                Text("\(cooker.count)").font(Theme.number(20))
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .accessibilityLabel("\(cooker.count) of \(target) \(cooker.unit)")
        } else {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: snapshot.isListening ? "ear" : "ear.badge.waveform")
                        .font(.system(size: 18, weight: .semibold))
                    if snapshot.isListening, let start = snapshot.startedAt {
                        Text("\(max(0, Int(entry.date.timeIntervalSince(start) / 60)))m")
                            .font(.caption2.weight(.semibold))
                    }
                }
            }
            .accessibilityLabel(snapshot.isListening ? snapshot.listeningLine(at: entry.date) : "Earshot")
        }
    }
}

/// Lock screen rectangle: "Listening, 23 min" with the count or top sound, or the last summary.
struct RectangularStatus: View {
    let entry: StatusEntry

    var body: some View {
        let snapshot = entry.snapshot
        VStack(alignment: .leading, spacing: 1) {
            if snapshot.isListening {
                Text(snapshot.listeningLine(at: entry.date)).font(.headline).widgetAccentable()
                if let cooker = snapshot.cooker, let target = cooker.target {
                    Text("\(cooker.count) of \(target) \(cooker.unit)")
                }
                if let top = snapshot.top.first {
                    Text("\(top.name), \(top.detail)").foregroundStyle(.secondary)
                }
            } else if let start = snapshot.waitingUntil {
                Label("Earshot", systemImage: "clock").font(.headline).widgetAccentable()
                Text("Starts at \(start.formatted(date: .omitted, time: .shortened))")
            } else if let summary = snapshot.lastSummary {
                Text(sessionDayName(summary.end, now: entry.date)).font(.headline).widgetAccentable()
                Text(summary.headline).lineLimit(2).minimumScaleFactor(1)
            } else {
                Label("Earshot", systemImage: "ear").font(.headline).widgetAccentable()
                Text("Not listening")
            }
        }
        .font(.subheadline)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
