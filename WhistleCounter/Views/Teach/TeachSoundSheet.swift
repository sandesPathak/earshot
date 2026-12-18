import SwiftUI

/// "Teach a new sound": name it, play it 3 to 5 times, record the room, see how well Earshot
/// learned it, save. Also used to teach an existing sound again ("retraining").
struct TeachSoundSheet: View {
    @Bindable var engine: ListeningEngine
    /// Set when teaching an existing sound again; its name and look are kept.
    var retraining: TaughtSound?
    var onSaved: (TaughtSound) -> Void = { _ in }

    enum Step { case details, examples, background, result }

    static let minExamples = 3
    static let maxExamples = 5
    static let exampleSeconds = 6.0
    static let backgroundSeconds = 5.0

    @Environment(\.dismiss) private var dismiss
    @State private var step: Step
    @State private var name: String
    @State private var symbol: String
    @State private var tint: UInt32
    @State private var examples: [CapturedClip] = []
    /// The clip just recorded, waiting for Keep or Redo.
    @State private var pending: CapturedClip?
    @State private var background: CapturedClip?
    @State private var outcome: TeachingOutcome?
    @State private var saveError: String?
    @State private var recorder: ClipRecorder

    init(engine: ListeningEngine, retraining: TaughtSound? = nil, onSaved: @escaping (TaughtSound) -> Void = { _ in }) {
        self.engine = engine
        self.retraining = retraining
        self.onSaved = onSaved
        _step = State(initialValue: retraining == nil ? .details : .examples)
        _name = State(initialValue: retraining?.name ?? "")
        _symbol = State(initialValue: retraining?.symbol ?? TaughtSound.symbols[0])
        _tint = State(initialValue: retraining?.tint ?? TaughtSound.tints[1])
        _recorder = State(initialValue: ClipRecorder(tap: engine.pipeline.teachTap))
    }

    var body: some View {
        NavigationStack {
            Form { content }
                .navigationTitle(retraining == nil ? "Teach a new sound" : "Teach \(name) again")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { nextButton }
                }
                .tint(Color(hex: tint))
                .animation(.snappy, value: step)
        }
        .interactiveDismissDisabled(!examples.isEmpty)
        .onDisappear { recorder.stop() }
        #if DEBUG
        .task { loadDemoIfAsked() }
        #endif
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .details: TeachDetailsForm(name: $name, symbol: $symbol, tint: $tint)
        case .examples: examplesForm
        case .background: backgroundForm
        case .result: resultForm
        }
    }

    @ViewBuilder private var nextButton: some View {
        switch step {
        case .details:
            Button("Next") { step = .examples }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
        case .examples:
            Button("Next") { step = .background }
                .disabled(examples.count < Self.minExamples || recorder.isRecording || pending != nil)
        case .background:
            Button("Test") { runSelfTest() }
                .disabled(background == nil || recorder.isRecording)
        case .result:
            Button("Save") { save() }
                .disabled(outcome == nil)
        }
    }

    // MARK: Examples

    @ViewBuilder private var examplesForm: some View {
        Section {
            Text("Press Record, then play the sound. "
                 + "Do this \(Self.minExamples) to \(Self.maxExamples) times, from where the phone usually sits.")
                .font(.subheadline)
        } footer: {
            Text(TeachPrivacy.note)
        }
        NeedsListeningSection(engine: engine)

        if !examples.isEmpty {
            Section("Kept, \(examples.count) of \(Self.maxExamples)") {
                ForEach(examples.indices, id: \.self) { index in
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Recording \(index + 1)").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                        WaveformView(clip: examples[index], tint: Color(hex: tint))
                    }
                }
                .onDelete { examples.remove(atOffsets: $0) }
            }
        }

        if let pending {
            PendingClipSection(clip: pending, tint: Color(hex: tint),
                               onKeep: { examples.append(pending); self.pending = nil },
                               onRedo: { self.pending = nil; recordExample() })
        } else if examples.count < Self.maxExamples {
            Section {
                RecordControl(recorder: recorder, title: examples.isEmpty ? "Record" : "Record again",
                              enabled: engine.isListening, onRecord: recordExample)
            } footer: {
                Text(examples.count < Self.minExamples
                     ? "\(Self.minExamples - examples.count) more to go. Each recording stops after \(Int(Self.exampleSeconds)) seconds, or press Stop."
                     : "That's enough. One or two more make it surer.")
            }
        }
    }

    private func recordExample() {
        Task { pending = await recorder.record(maxSeconds: Self.exampleSeconds) }
    }

    // MARK: Background

    @ViewBuilder private var backgroundForm: some View {
        Section {
            Text("Now record \(Int(Self.backgroundSeconds)) seconds of the room as it normally sounds, without "
                 + "the sound. This helps Earshot avoid false matches.")
                .font(.subheadline)
        }
        NeedsListeningSection(engine: engine)
        if let background {
            Section("Room sound") {
                WaveformView(clip: background, tint: .secondary)
                Button("Record again") { recordBackground() }
            }
        } else {
            Section {
                RecordControl(recorder: recorder, title: "Record room sound", enabled: engine.isListening,
                              onRecord: recordBackground)
            }
        }
    }

    private func recordBackground() {
        background = nil
        Task { background = await recorder.record(maxSeconds: Self.backgroundSeconds) }
    }

    // MARK: Result

    @ViewBuilder private var resultForm: some View {
        Section {
            VStack(spacing: 12) {
                SoundIcon(symbol: symbol, tint: tint, size: 64)
                Text(name).font(.title2.weight(.bold))
                if let outcome {
                    Text(outcome.summary)
                        .font(.headline)
                        .multilineTextAlignment(.center)
                    Label(outcome.isReliable ? "Ready to listen for" : "Earshot may miss it or mix it up",
                          systemImage: outcome.isReliable ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(outcome.isReliable ? Theme.listening : .orange)
                        .font(.subheadline.weight(.semibold))
                } else {
                    Text("None of the recordings had a clear sound in them.")
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        } footer: {
            if outcome?.isReliable != true {
                Text("Try recording again closer to the sound, at a quieter moment.")
            }
        }
        Section {
            Button("Record again") {
                examples = []
                background = nil
                outcome = nil
                step = .examples
            }
        }
        if let saveError {
            Section { Text(saveError).foregroundStyle(Theme.alarm) }
        }
    }

    private func runSelfTest() {
        outcome = SoundTeacher.learn(examples: examples, background: background)
        step = .result
    }

    private func save() {
        guard let outcome else { return }
        var sound = retraining ?? TaughtSound(name: name, symbol: symbol, tint: tint)
        sound.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        sound.apply(outcome)
        do {
            try TaughtSoundLibrary.shared.save(sound, templates: outcome.templates, engine: engine)
        } catch {
            saveError = "Couldn't save: \(error.localizedDescription)"
            return
        }
        if retraining == nil { engine.addTracker(sound.catalogSound) }
        onSaved(sound)
        dismiss()
    }

    #if DEBUG
    /// Debug builds only: `-showteach examples` or `-showteach result` fills in synthesized
    /// recordings so the screens can be seen in the Simulator, which has no microphone.
    private func loadDemoIfAsked() {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-showteach"), i + 1 < args.count, examples.isEmpty else { return }
        name = "Front doorbell"
        if args[i + 1] == "details" { return }
        examples = TeachDemo.chimeClips()
        background = TeachDemo.roomClip()
        switch args[i + 1] {
        case "result": runSelfTest()
        case "background": step = .background
        default:
            pending = examples.removeLast()
            step = .examples
        }
    }
    #endif
}

/// The clip just recorded, with Keep and Redo.
private struct PendingClipSection: View {
    let clip: CapturedClip
    let tint: Color
    let onKeep: () -> Void
    let onRedo: () -> Void

    var body: some View {
        let clear = FingerprintBuilder.template(from: clip) != nil
        Section {
            WaveformView(clip: clip, tint: tint)
            if !clear {
                Text("Didn't catch a clear sound. Try again closer to it.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            HStack {
                Button("Redo", action: onRedo).buttonStyle(.bordered)
                Spacer()
                Button("Keep", action: onKeep).buttonStyle(.borderedProminent).disabled(!clear)
            }
        } header: {
            Text("Just recorded")
        }
    }
}

/// Name, icon and colour.
private struct TeachDetailsForm: View {
    @Binding var name: String
    @Binding var symbol: String
    @Binding var tint: UInt32

    private let columns = [GridItem(.adaptive(minimum: 44), spacing: 10)]

    var body: some View {
        Section {
            HStack(spacing: 12) {
                SoundIcon(symbol: symbol, tint: tint, size: 44)
                TextField("Name, like Front doorbell", text: $name)
                    .font(.headline)
                    .submitLabel(.done)
            }
        } footer: {
            Text("Teach Earshot a sound of your own, like your doorbell's tune or the washing machine's end beep.")
        }
        Section("Icon") {
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(TaughtSound.symbols, id: \.self) { option in
                    Button { symbol = option } label: {
                        SoundIcon(symbol: option, tint: option == symbol ? tint : 0x8E8E93, size: 40)
                            .overlay(Circle().strokeBorder(Color(hex: tint), lineWidth: option == symbol ? 2 : 0))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(option.replacingOccurrences(of: ".fill", with: "").replacingOccurrences(of: ".", with: " "))
                    .accessibilityAddTraits(option == symbol ? .isSelected : [])
                }
            }
            .padding(.vertical, 4)
        }
        Section("Colour") {
            HStack {
                ForEach(TaughtSound.tints, id: \.self) { option in
                    Button { tint = option } label: {
                        Circle().fill(Color(hex: option))
                            .frame(width: 30, height: 30)
                            .overlay(Circle().strokeBorder(.white, lineWidth: option == tint ? 3 : 0).padding(2))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(TaughtSound.tintNames[TaughtSound.tints.firstIndex(of: option) ?? 0])
                    .accessibilityAddTraits(option == tint ? .isSelected : [])
                }
            }
            .padding(.vertical, 4)
        }
    }
}
