import SwiftUI

/// A round play/pause button for a saved clip. Shows nothing if there's no clip (clips off,
/// or already deleted).
struct ClipPlayButton: View {
    let clipID: UUID?
    var size: CGFloat = 34
    private var library: ClipLibrary { .shared }
    private var player: ClipPlayer { .shared }

    var body: some View {
        if let clip = library.clip(id: clipID) {
            let playing = player.playingID == clip.id
            Button {
                player.toggle(clip, listening: ListeningEngine.shared.isActive)
            } label: {
                Image(systemName: playing ? "pause.fill" : "play.fill")
                    .font(.system(size: size * 0.4, weight: .bold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: size, height: size)
                    .background(Theme.accent.opacity(0.12), in: Circle())
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playing ? "Pause clip" : "Play clip of \(clip.sound.name.lowercased())")
        }
    }
}

/// The clip row in a timeline sound's details: "Sound clip, 2:13:05 AM" with a play button.
struct HappeningClipSection: View {
    let happeningID: UUID

    var body: some View {
        if let clip = ClipLibrary.shared.clip(forHappening: happeningID) {
            Section {
                HStack(spacing: 12) {
                    ClipPlayButton(clipID: clip.id, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sound clip").font(.body.weight(.medium))
                        Text("About 10 seconds from \(clip.at.formatted(date: .omitted, time: .standard))")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            } footer: {
                Text("Plays through the speaker. Earshot keeps listening but doesn't count what it hears while a clip plays.")
            }
        }
    }
}

/// Settings › Sound clips: on/off, how long to keep them, storage used and delete all.
struct ClipSettingsSection: View {
    @Bindable private var library = ClipLibrary.shared
    @State private var confirmDelete = false

    var body: some View {
        Section {
            Toggle("Save sound clips", isOn: $library.isEnabled)
            if library.isEnabled || !library.clips.isEmpty {
                Picker("Keep clips for", selection: $library.retentionDays) {
                    ForEach(ClipPolicy.retentionChoices, id: \.self) { days in
                        Text(days == 1 ? "1 day" : "\(days) days").tag(days)
                    }
                }
                LabeledContent("Storage used", value: library.storageLine)
                if !library.clips.isEmpty {
                    Button("Delete all clips", role: .destructive) { confirmDelete = true }
                }
            }
        } header: {
            Text("Sound clips")
        } footer: {
            Text("Off by default. When on, Earshot saves about 10 seconds of audio around each new sound it notices, so you can replay it and hear what it was. Clips stay on this phone and are deleted after \(dayText(library.retentionDays)). They aren't included in backups.")
        }
        .confirmationDialog("Delete all \(library.clips.count) clips?", isPresented: $confirmDelete,
                            titleVisibility: .visible) {
            Button("Delete all clips", role: .destructive) {
                ClipPlayer.shared.stop()
                library.deleteAll()
            }
        }
    }

    private func dayText(_ days: Int) -> String { days == 1 ? "1 day" : "\(days) days" }
}
