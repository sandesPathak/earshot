import AVFoundation
import SwiftUI

/// Spoken counts: on or off, the language, and which voices this phone has.
struct CookerVoiceSection: View {
    @Bindable var cooker: CookerController
    @State private var installed = CookerVoice.installedLanguageCodes()

    var body: some View {
        Section {
            Toggle("Say the count aloud", isOn: $cooker.plan.speakCounts)
            if cooker.plan.speakCounts {
                Picker("Language", selection: $cooker.plan.language) {
                    ForEach(CookerLanguage.allCases) { Text($0.name).tag($0) }
                }
                ForEach(CookerLanguage.allCases) { language in
                    LabeledContent(language.name) {
                        Text(voiceLine(language))
                            .foregroundStyle(hasVoice(language) ? Color.secondary : Theme.alarm)
                    }
                    .font(.subheadline)
                }
                Button("Try the voice") {
                    cooker.voice.speak(CookerPhrases.sample, in: cooker.plan.language)
                }
            }
        } header: {
            Text("Spoken count")
        } footer: {
            Text(footer)
        }
        .onAppear { installed = CookerVoice.installedLanguageCodes() }
    }

    private func hasVoice(_ language: CookerLanguage) -> Bool {
        language.effective(installed: installed) == language
    }

    /// "Lekha", or "No voice, uses English".
    private func voiceLine(_ language: CookerLanguage) -> String {
        let names = CookerVoice.voices(for: language).map(\.name)
        guard hasVoice(language), !names.isEmpty else { return "No voice, uses English" }
        return Array(Set(names)).sorted().prefix(2).joined(separator: ", ")
    }

    private var footer: String {
        var lines = ["“Two whistles. Two more to go.” Spoken counts play even with the phone on silent, because Earshot keeps the microphone on. Alarms ring on silent too; the gentle reminders follow the silent switch."]
        if cooker.plan.speakCounts {
            lines.append("Missing a voice? Add one in Settings › Accessibility › Spoken Content › Voices. Earshot ignores its own voice while it speaks, so it isn't counted as a whistle.")
        }
        return lines.joined(separator: "\n\n")
    }
}
