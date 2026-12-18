import SwiftUI

/// A captured clip's loudness over time, as rounded bars.
struct WaveformView: View {
    let clip: CapturedClip
    var tint: Color = Theme.accent
    var bars = 48

    var body: some View {
        let levels = clip.envelope(bars: bars)
        HStack(alignment: .center, spacing: 2) {
            ForEach(levels.indices, id: \.self) { index in
                Capsule()
                    .fill(tint.opacity(0.35 + 0.65 * Double(levels[index])))
                    .frame(maxWidth: .infinity)
                    .frame(height: max(3, 40 * CGFloat(levels[index])))
            }
        }
        .frame(height: 44)
        .accessibilityLabel("Recording, \(String(format: "%.1f", clip.duration)) seconds")
    }
}

/// The big record button, or a countdown and Stop while recording.
struct RecordControl: View {
    let recorder: ClipRecorder
    let title: String
    var enabled = true
    let onRecord: () -> Void

    var body: some View {
        if recorder.isRecording {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Recording", systemImage: "record.circle")
                        .foregroundStyle(Theme.alarm)
                        .symbolEffect(.pulse)
                    Spacer()
                    Button("Stop") { recorder.stop() }
                        .buttonStyle(.bordered)
                }
                .font(.headline)
                ProgressView(timerInterval: recorder.startedAt...recorder.startedAt.addingTimeInterval(recorder.maxSeconds),
                             countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                    .tint(Theme.alarm)
            }
            .padding(.vertical, 4)
        } else {
            Button(action: onRecord) {
                Label(title, systemImage: "record.circle")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.alarm)
            .disabled(!enabled)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }
    }
}

/// Shown when the mic is off: teaching records from the listening that's already running.
struct NeedsListeningSection: View {
    let engine: ListeningEngine

    var body: some View {
        if !engine.isListening {
            Section {
                Text(engine.waitingForStart
                     ? "Earshot is waiting for its scheduled start. Cancel the schedule and start listening to record."
                     : "Earshot records through the listening it's already doing. Start listening to record.")
                    .font(.subheadline)
                if !engine.waitingForStart {
                    Button("Start listening") { Task { await engine.start() } }
                        .font(.headline)
                }
            }
        }
    }
}

/// The privacy promise, in the words the user sees while teaching.
enum TeachPrivacy {
    static let note = "Earshot keeps a fingerprint of the sound, how its pitch changes over time, not the recording. "
        + "It stays on this phone."
}
