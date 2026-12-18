import SwiftUI

/// Shown after Earshot was closed in the middle of a session: carry on from where it
/// stopped, or end it there and see the summary.
struct InterruptedCard: View {
    let engine: ListeningEngine
    let draft: SessionDraft

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 12) {
                    SoundIcon(symbol: "arrow.uturn.backward", tint: 0x007AFF, size: 40)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Pick up where you left off").font(.headline)
                        Text("\(draft.stoppedLine) \(progressLine)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack(spacing: 10) {
                    if draft.canCarryOn() {
                        Button { Task { await engine.carryOn() } } label: {
                            Text("Carry on").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    Button { engine.endInterrupted() } label: {
                        Text("End session").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                .font(.subheadline.weight(.semibold))
                .buttonBorderShape(.capsule)
                .controlSize(.large)
            }
        }
    }

    /// "Cooker whistle 2 of 3, 6 sounds heard since 6:58 PM."
    private var progressLine: String {
        var parts = engine.trackers.filter { $0.count > 0 }.prefix(2).map { tracker in
            tracker.mode.target.map { "\(tracker.sound.name) \(tracker.count) of \($0)" }
                ?? "\(tracker.sound.name) \(tracker.count)"
        }
        let sounds = draft.timeline.count
        let since = draft.startedAt.formatted(date: .omitted, time: .shortened)
        parts.append(sounds == 0 ? "listening since \(since)"
                     : "\(sounds) \(sounds == 1 ? "sound" : "sounds") heard since \(since)")
        return parts.joined(separator: ", ").prefix(1).uppercased() + parts.joined(separator: ", ").dropFirst() + "."
    }
}
