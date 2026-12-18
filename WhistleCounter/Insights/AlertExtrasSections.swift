import SwiftUI
import UniformTypeIdentifiers

/// Settings: flash a HomeKit light when an alert goes off.
struct AlertLightSection: View {
    @Bindable var light: AlertLight = .shared

    var body: some View {
        if AlertLight.available {
            Section {
                Toggle("Flash a light on alerts", isOn: $light.isEnabled)
                if light.isEnabled {
                    Picker("Light", selection: $light.lightID) {
                        Text("Choose…").tag(UUID?.none)
                        ForEach(light.lights) { choice in
                            Text(choice.place.isEmpty ? choice.name : "\(choice.name), \(choice.place)")
                                .tag(Optional(choice.id))
                        }
                    }
                    Button(light.isFlashing ? "Flashing…" : "Flash it now") { light.flash() }
                        .disabled(light.lightID == nil || light.isFlashing)
                    if let note = light.note {
                        Text(note).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Home light")
            } footer: {
                Text("When an alarm rings or a sound set to Notify is heard, the light flashes three times and goes "
                     + "back to how it was. Works while Earshot is open: iOS doesn't let apps control Home "
                     + "accessories from the background.")
            }
        }
    }
}

/// A dog-barking tracker's calming sound.
struct CalmingSoundSection: View {
    let trackerID: UUID
    @State private var calming = CalmingSound.shared
    @State private var importing = false
    @State private var importError: String?

    private static let gaps = [2, 5, 10, 15, 30]

    var body: some View {
        let config = calming.settings(for: trackerID)
        Section {
            Toggle("Play a calming sound", isOn: binding(\.isOn))
            if config.isOn {
                Picker("Sound", selection: binding(\.choice)) {
                    ForEach(CalmingChoice.allCases, id: \.self) { Text($0.title) }
                }
                if config.choice == .file {
                    Button(config.fileTitle.map { "File: \($0)" } ?? "Choose an audio file…") { importing = true }
                    if let importError { Text(importError).font(.footnote).foregroundStyle(Theme.alarm) }
                }
                Stepper("Play for \(config.seconds) s", value: binding(\.seconds), in: 10...300, step: 10)
                Picker("At most", selection: binding(\.gapMinutes)) {
                    ForEach(Self.gaps, id: \.self) { Text("Once every \($0) min") }
                }
                Button(calming.playingFor == trackerID ? "Stop" : "Try it") {
                    if calming.playingFor == trackerID { calming.stop() } else { calming.play(config, for: trackerID) }
                }
                .disabled(config.choice == .file && config.fileName == nil)
            }
        } header: {
            Text("Calming sound")
        } footer: {
            Text("When the barking reaches your rule above, Earshot plays this through the phone's speaker to help "
                 + "settle your dog. It never plays while an alarm is ringing.")
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio]) { result in
            importError = nil
            do {
                let url = try result.get()
                var updated = calming.settings(for: trackerID)
                updated.fileName = try CalmingFiles.importFile(url, for: trackerID)
                updated.fileTitle = url.deletingPathExtension().lastPathComponent
                calming.update(updated, for: trackerID)
            } catch {
                importError = "Couldn't use that file: \(error.localizedDescription)"
            }
        }
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<CalmingSettings, Value>) -> Binding<Value> {
        Binding {
            calming.settings(for: trackerID)[keyPath: keyPath]
        } set: { value in
            var updated = calming.settings(for: trackerID)
            updated[keyPath: keyPath] = value
            calming.update(updated, for: trackerID)
        }
    }
}
