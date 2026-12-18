import SwiftUI
import WidgetKit

/// "Listening · Checked 12:03 AM" in the lock screen card's header, so a glance shows the
/// app is alive and when it last confirmed it.
struct HeartbeatLabel: View {
    let state: ListenActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 4) {
            Text("Listening").font(.caption.weight(.semibold))
            if let checked = state.checkedLine() {
                Text("· \(checked)").font(.caption).lineLimit(1)
            }
        }
    }
}

/// Shown instead of the listening card once updates have stopped (`context.isStale`):
/// the app was killed, hung, or lost the mic, and the card can no longer be trusted.
struct StaleCard: View {
    let state: ListenActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Circle().fill(Color.orange).frame(width: 7, height: 7)
                Text("Earshot").font(.caption.weight(.semibold))
                Spacer()
                if let time = state.checkedTime() { Text("Last checked \(time)").font(.caption) }
            }
            .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                SoundIcon(symbol: "exclamationmark.triangle.fill", tint: 0xFF9500, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Not updating").font(.title3.weight(.bold))
                    Text("Open Earshot. It may have stopped listening.")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(16)
    }
}
