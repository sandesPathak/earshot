import SwiftUI

/// In the cooker whistle's detail sheet: tune the whistle detector to this cooker, or undo it.
struct LearnCookerSection: View {
    @Bindable var engine: ListeningEngine
    @State private var calibration = CookerCalibrationStore.load()
    @State private var learning = false

    var body: some View {
        Section {
            if let calibration {
                LabeledContent("Tuned to your cooker", value: LearnCookerSheet.pitchText(calibration.pitchHz))
                Button("Reset to standard settings", role: .destructive) { reset() }
            }
            Button(calibration == nil ? "Learn my cooker" : "Learn my cooker again") { learning = true }
        } header: {
            Text("Your cooker")
        } footer: {
            Text("Record a real whistle or two, and Earshot tunes itself to your cooker's pitch and whistle length.")
        }
        .sheet(isPresented: $learning, onDismiss: { calibration = CookerCalibrationStore.load() }) {
            LearnCookerSheet(engine: engine)
        }
    }

    private func reset() {
        CookerCalibrationStore.clear()
        let standard = DetectorSettings()
        // Setting these pushes fresh settings to the detector, without the saved band.
        engine.sensitivityDb = Double(standard.sensitivityDb)
        engine.minWhistleSeconds = standard.minWhistleSeconds
        calibration = nil
    }
}

/// Records 1–2 real whistles and shows the settings they lead to before applying them.
struct LearnCookerSheet: View {
    @Bindable var engine: ListeningEngine

    static let maxRecordings = 2
    static let recordingSeconds = 30.0

    @Environment(\.dismiss) private var dismiss
    @State private var takes: [Take] = []
    @State private var recorder: ClipRecorder

    struct Take: Identifiable {
        let id = UUID()
        let clip: CapturedClip
        let measurement: WhistleMeasurement?
    }

    init(engine: ListeningEngine) {
        self.engine = engine
        _recorder = State(initialValue: ClipRecorder(tap: engine.pipeline.teachTap))
    }

    private var calibration: CookerCalibration? {
        CookerCalibrator.calibrate(takes.compactMap(\.measurement))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Press Record when your cooker is about to whistle, and Stop after it. "
                         + "Record one or two whistles.")
                        .font(.subheadline)
                } footer: {
                    Text("Only the whistle's pitch, length and loudness are kept, not the recording.")
                }
                NeedsListeningSection(engine: engine)
                ForEach(Array(takes.enumerated()), id: \.element.id) { index, take in
                    Section("Whistle \(index + 1)") {
                        WaveformView(clip: take.clip, tint: Color(hex: 0xFF9500))
                        Text(Self.describe(take.measurement)).font(.subheadline)
                        Button("Remove", role: .destructive) { takes.remove(at: index) }
                    }
                }
                if takes.count < Self.maxRecordings {
                    Section {
                        RecordControl(recorder: recorder, title: takes.isEmpty ? "Record" : "Record another",
                                      enabled: engine.isListening, onRecord: record)
                    }
                }
                resultSection
            }
            .navigationTitle("Learn my cooker")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Use") { apply() }.disabled(calibration == nil || recorder.isRecording)
                }
            }
            .tint(Color(hex: 0xFF9500))
        }
        .onDisappear { recorder.stop() }
        #if DEBUG
        .task {
            if ProcessInfo.processInfo.arguments.contains("-showcooker"), takes.isEmpty {
                let clip = TeachDemo.whistleClip()
                takes = [Take(clip: clip, measurement: CookerCalibrator.measure(clip))]
            }
        }
        #endif
    }

    @ViewBuilder private var resultSection: some View {
        if let calibration {
            Section {
                LabeledContent("Whistle pitch", value: Self.pitchText(calibration.pitchHz))
                LabeledContent("Shortest whistle", value: String(format: "%.1f s", calibration.minWhistleSeconds))
                LabeledContent("Loudness needed", value: "\(Int(calibration.sensitivityDb)) dB")
            } header: {
                Text("New settings")
            } footer: {
                Text("You can still adjust these with the sliders, or reset to the standard settings.")
            }
        } else if takes.contains(where: { $0.measurement != nil }) {
            Section {
                Text("That doesn't sound like a cooker whistle. Try recording closer to the cooker.")
            }
        }
    }

    private func record() {
        Task {
            let clip = await recorder.record(maxSeconds: Self.recordingSeconds)
            takes.append(Take(clip: clip, measurement: CookerCalibrator.measure(clip)))
        }
    }

    private func apply() {
        guard let calibration else { return }
        CookerCalibrationStore.save(calibration)
        // Setting the sliders' values also pushes the saved band and pitch tolerance to the detector.
        engine.sensitivityDb = calibration.sensitivityDb
        engine.minWhistleSeconds = calibration.minWhistleSeconds
        dismiss()
    }

    static func describe(_ measurement: WhistleMeasurement?) -> String {
        guard let measurement else { return "No whistle heard in this recording." }
        return "\(pitchText(measurement.pitchHz)) whistle, \(String(format: "%.1f", measurement.seconds)) s long"
    }

    /// "2.9 kHz"
    static func pitchText(_ hz: Double) -> String { String(format: "%.1f kHz", hz / 1000) }
}
