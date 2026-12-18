import AppIntents
import SwiftUI
import WidgetKit

private let flameTint = Color(hex: 0xFF9500)

/// Lock screen and expanded Dynamic Island: "Dal: 3 of 4 whistles" with −/+ buttons,
/// or the low-flame countdown while the timer runs.
struct CookerStrip: View {
    let info: CookerActivityInfo

    var body: some View {
        HStack(spacing: 10) {
            if let start = info.timerStartedAt, let end = info.timerEndsAt, end > Date() {
                Image(systemName: "flame.fill").foregroundStyle(flameTint)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Low flame").font(.caption.weight(.semibold))
                    Text(info.progress).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                CookerCountdown(start: start, end: end)
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(flameTint)
            } else {
                Image(systemName: "fork.knife").foregroundStyle(.secondary)
                Text(info.progress).font(.subheadline.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 4)
                AdjustButton(delta: -1)
                AdjustButton(delta: 1)
            }
        }
    }
}

/// Counts down by itself: no updates from the app are needed while it ticks.
struct CookerCountdown: View {
    let start: Date
    let end: Date

    var body: some View {
        Text(timerInterval: start...end, countsDown: true)
            .monospacedDigit()
            .multilineTextAlignment(.trailing)
            .frame(maxWidth: 90, alignment: .trailing)
    }
}

/// "Start 10-min timer", on the alarm at the last whistle.
struct CookerTimerButton: View {
    let minutes: Int

    var body: some View {
        Button(intent: StartCookerTimerIntent()) {
            Label("Start \(minutes)-min timer", systemImage: "flame")
                .font(.subheadline.weight(.bold))
                .frame(maxWidth: .infinity)
        }
        .tint(flameTint)
    }
}

private struct AdjustButton: View {
    let delta: Int

    var body: some View {
        Button(intent: AdjustCookerCountIntent(delta: delta)) {
            Image(systemName: delta > 0 ? "plus" : "minus")
                .font(.subheadline.weight(.bold))
                .frame(width: 30, height: 22)
        }
        .tint(.secondary)
        .accessibilityLabel(delta > 0 ? "One more whistle" : "One fewer whistle")
    }
}
