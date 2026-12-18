import SwiftUI

/// The sounds being counted, as compact rows. Tap one to change how it alerts you.
struct WatchingSection: View {
    let engine: ListeningEngine
    @Binding var showAdd: Bool
    @Binding var selected: Tracker.ID?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Counting") {
                Button { showAdd = true } label: { Label("Add", systemImage: "plus") }
                    .font(.subheadline.weight(.semibold))
            }
            Card(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(engine.trackers.enumerated()), id: \.element.id) { index, tracker in
                        if index > 0 { Divider().padding(.leading, 64) }
                        Button { selected = tracker.id } label: {
                            TrackerRow(tracker: tracker,
                                       liveFill: tracker.sound.usesWhistleDetector ? engine.whistleFill : 0)
                        }
                        .buttonStyle(.plain)
                        if tracker.sound.usesWhistleDetector, tracker.mode.target != nil { CookerRowAccessory(engine: engine) }
                    }
                    if engine.trackers.isEmpty {
                        Text("Add a sound, like the cooker whistle or the doorbell, to count it and get alerts.")
                            .font(.subheadline).foregroundStyle(.secondary).padding(16)
                    }
                }
            }
        }
    }
}

private struct TrackerRow: View {
    let tracker: Tracker
    let liveFill: Double

    var body: some View {
        let sound = tracker.sound
        HStack(spacing: 12) {
            SoundIcon(symbol: sound.symbol, tint: sound.tint, size: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(sound.name).font(.body.weight(.medium))
                Text(subtitle).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if let target = tracker.mode.target {
                ZStack {
                    CountRing(count: tracker.count, target: target, tint: Color(hex: sound.tint),
                              liveFill: liveFill, lineWidth: 5)
                    Text("\(tracker.count)").font(Theme.number(15))
                }
                .frame(width: 44, height: 44)
                .animation(.snappy, value: tracker.count)
            } else {
                Text("\(tracker.count)")
                    .font(Theme.number(22))
                    .contentTransition(.numericText(value: Double(tracker.count)))
            }
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var subtitle: String {
        switch tracker.mode {
        case let .alarmAt(n):
            let left = n - tracker.count
            return tracker.alarmDone || left <= 0 ? "Done" : "Alarm in \(left) more"
        case .everyTime: return tracker.count == 0 ? "Notifies you each time" : tracker.countLine
        case .silent: return tracker.count == 0 ? "Counting quietly" : tracker.countLine
        }
    }
}
