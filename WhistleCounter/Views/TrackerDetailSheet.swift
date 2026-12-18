import SwiftUI

/// One tracker: its count, what happens when it's heard, and its history this session.
struct TrackerDetailSheet: View {
    @Bindable var engine: ListeningEngine
    let trackerID: Tracker.ID
    @Environment(\.dismiss) private var dismiss

    private enum Choice: String, CaseIterable { case alarm = "Alarm", notify = "Notify", count = "Just count" }

    var body: some View {
        NavigationStack {
            if let index = engine.trackers.firstIndex(where: { $0.id == trackerID }) {
                content(index)
            }
        }
        .presentationDetents([.large])
    }

    private func content(_ i: Int) -> some View {
        let tracker = engine.trackers[i]
        let sound = tracker.sound
        let tint = Color(hex: sound.tint)
        return Form {
            Section {
                VStack(spacing: 14) {
                    ZStack {
                        CountRing(count: tracker.count, target: tracker.mode.target ?? max(tracker.count, 1),
                                  tint: tint, liveFill: sound.usesWhistleDetector ? engine.whistleFill : 0,
                                  lineWidth: 12)
                        Text("\(tracker.count)").font(Theme.number(48))
                    }
                    .frame(width: 140, height: 140)
                    Text(tracker.countLine).font(.title3.weight(.semibold))
                    HStack(spacing: 12) {
                        stepButton("minus", "One fewer") { engine.adjust(trackerID, by: -1) }
                        stepButton("plus", "One more") { engine.adjust(trackerID, by: 1) }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            .listRowBackground(Color.clear)

            Section {
                Picker("When it's heard", selection: choiceBinding(i)) {
                    ForEach(Choice.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented)
                if let target = tracker.mode.target {
                    Stepper("Alarm after \(target) \(sound.units(target))",
                            value: Binding(get: { target }, set: { engine.trackers[i].mode = .alarmAt($0) }),
                            in: 1...30)
                }
            } header: {
                Text("When it's heard")
            } footer: {
                Text(modeExplanation(tracker))
            }

            if sound.usesWhistleDetector, tracker.mode.target != nil { CookerLinkSection(engine: engine) }

            AlertRulesSection(engine: engine, trackerID: trackerID)

            if sound.usesWhistleDetector {
                WhistleTuning(engine: engine)
                LearnCookerSection(engine: engine)
            }
            if sound.isTaught {
                TaughtSoundSection(engine: engine, soundID: sound.id, onDeleted: { dismiss() })
            }

            if sound.id == "dog" {
                CalmingSoundSection(trackerID: trackerID)
            }

            if !tracker.times.isEmpty {
                Section("This session") {
                    ForEach(Array(tracker.times.enumerated().reversed()), id: \.offset) { n, time in
                        LabeledContent("\(sound.unit.one.capitalized) \(n + 1)") {
                            Text(time, style: .time)
                        }
                    }
                }
            }

            Section {
                Button("Stop listening for \(sound.name.lowercased())", role: .destructive) {
                    engine.removeTracker(trackerID)
                    dismiss()
                }
            }
        }
        .navigationTitle(sound.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
        }
        .tint(tint)
    }

    private func choiceBinding(_ i: Int) -> Binding<Choice> {
        Binding {
            switch engine.trackers[i].mode {
            case .alarmAt: .alarm
            case .everyTime: .notify
            case .silent: .count
            }
        } set: { choice in
            switch choice {
            case .alarm: engine.trackers[i].mode = .alarmAt(max(engine.trackers[i].count + 1, 3))
            case .notify: engine.trackers[i].mode = .everyTime
            case .count: engine.trackers[i].mode = .silent
            }
        }
    }

    private func modeExplanation(_ tracker: Tracker) -> String {
        switch tracker.mode {
        case let .alarmAt(n): "A loud alarm rings on the \(Self.ordinal(n)) \(tracker.sound.unit.one), even with the phone locked."
        case .everyTime: "You get a notification each time it's heard."
        case .silent: "Earshot keeps a count without interrupting you."
        }
    }

    static func ordinal(_ n: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .ordinal
        return formatter.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    private func stepButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.headline)
                .foregroundStyle(.primary)
                .frame(width: 52, height: 40)
                .background(Color.secondary.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Sensitivity controls for the cooker whistle detector, with a live meter.
struct WhistleTuning: View {
    @Bindable var engine: ListeningEngine

    var body: some View {
        Section {
            if engine.isListening {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(engine.level.isWhistling ? "Whistle" : "Listening")
                        Spacer()
                        Text("\(Int(engine.level.peakHz)) Hz").foregroundStyle(.secondary).monospacedDigit()
                    }
                    Meter(value: engine.whistleFill, tint: Color(hex: 0xFF9500), height: 8, animated: false)
                }
            }
            VStack(alignment: .leading) {
                LabeledContent("Loudness needed", value: "\(Int(engine.sensitivityDb)) dB")
                Slider(value: $engine.sensitivityDb, in: 6...30, step: 1)
            }
            VStack(alignment: .leading) {
                LabeledContent("Shortest whistle", value: String(format: "%.1f s", engine.minWhistleSeconds))
                Slider(value: $engine.minWhistleSeconds, in: 0.3...2.0, step: 0.1)
            }
        } header: {
            Text("Whistle detection")
        } footer: {
            Text("Missing whistles? Lower both. Counting the mixie or other noise? Raise them.")
        }
    }
}
