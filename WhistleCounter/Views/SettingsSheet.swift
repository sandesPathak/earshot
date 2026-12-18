import SwiftUI

/// App-wide settings and the activity history.
struct SettingsSheet: View {
    @Bindable var engine: ListeningEngine
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                WhistleTuning(engine: engine)

                AlertLightSection()

                Section {
                    LabeledContent("Start listening", value: "“Start Earshot”")
                    LabeledContent("Check a count", value: "“Check Earshot”")
                    LabeledContent("Stop", value: "“Stop Earshot”")
                } header: {
                    Text("Siri")
                } footer: {
                    Text("Say “Hey Siri” first. Handy when your hands are full.")
                }

                if !engine.mutedSounds.isEmpty {
                    Section {
                        ForEach(engine.mutedSounds.sorted(), id: \.self) { id in
                            let sound = SoundCatalog.sound(id: id)
                            HStack(spacing: 12) {
                                SoundIcon(symbol: sound.symbol, tint: sound.tint, size: 30)
                                Text(sound.name)
                                Spacer()
                                Button("Show again") { engine.unmute(id) }
                                    .font(.subheadline.weight(.semibold))
                            }
                        }
                    } header: {
                        Text("Hidden sounds")
                    } footer: {
                        Text("Sounds you marked as wrong. Earshot won't list, count or suggest them.")
                    }
                }

                ClipSettingsSection()
                RemoteAlertsRow()

                Section {
                    Text("Sounds are recognised on this phone. Nothing is recorded or sent anywhere unless you turn on sound clips or alerts to another phone above.")
                        .font(.subheadline)
                } header: {
                    Text("Privacy")
                }

                if !engine.log.isEmpty {
                    Section("Activity") {
                        ForEach(engine.log) { entry in
                            LabeledContent(entry.text) { Text(entry.date, style: .time) }
                                .font(.subheadline)
                        }
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
