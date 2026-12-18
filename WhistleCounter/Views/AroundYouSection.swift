import SwiftUI

/// The timeline: everything heard this session, newest first. Shows the latest six;
/// "See all" opens the full list.
struct AroundYouSection: View {
    let engine: ListeningEngine
    @State private var selected: Happening.ID?

    private var timeline: [Happening] { engine.timeline }
    private var listening: Bool { engine.isListening }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Around you") {
                if timeline.count > 6 {
                    NavigationLink("See all") { FullTimeline(engine: engine) }
                        .font(.subheadline.weight(.semibold))
                }
            }
            Card(padding: 0) {
                if timeline.isEmpty {
                    Text(listening ? "Things Earshot hears will be listed here as they happen."
                                   : "Start listening and everything Earshot hears will be listed here.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(16)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(timeline.prefix(6).enumerated()), id: \.element.id) { index, happening in
                            if index > 0 { Divider().padding(.leading, 120) }
                            Button { selected = happening.id } label: { HappeningRow(happening: happening) }
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
            .animation(.snappy, value: timeline.map(\.id))
        }
        .sheet(item: $selected) { HappeningSheet(engine: engine, id: $0) }
        #if DEBUG
        .task {
            try? await Task.sleep(for: .milliseconds(600))
            if ProcessInfo.processInfo.arguments.contains("-showhappening") {
                selected = engine.timeline.first { $0.soundID == "car_engine" }?.id ?? engine.timeline.first?.id
            }
        }
        #endif
    }
}

struct HappeningRow: View {
    let happening: Happening

    var body: some View {
        let sound = happening.sound
        HStack(spacing: 12) {
            Group {
                if Date().timeIntervalSince(happening.lastHeard) < 8 {
                    Text("Now").fontWeight(.semibold).foregroundStyle(Theme.listening)
                } else {
                    Text(happening.lastHeard, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
                        .foregroundStyle(.secondary)
                }
            }
            .font(.subheadline.monospacedDigit())
            .frame(width: 48, alignment: .leading)
            SoundIcon(symbol: sound.symbol, tint: sound.tint, size: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(sound.name).font(.body.weight(.medium))
                Text([happening.detail, happening.labelLine].filter { !$0.isEmpty }.joined(separator: "\n"))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct FullTimeline: View {
    let engine: ListeningEngine
    @State private var selected: Happening.ID?

    var body: some View {
        List(engine.timeline) { happening in
            Button { selected = happening.id } label: { HappeningRow(happening: happening) }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets())
        }
        .navigationTitle("Around you")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selected) { HappeningSheet(engine: engine, id: $0) }
    }
}

/// Everything about one sound in the timeline: when, how often, how sure, and what the
/// recognizer actually heard. Lets you hide a sound that's wrong.
struct HappeningSheet: View {
    let engine: ListeningEngine
    let id: Happening.ID
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let happening = engine.happening(id) {
                    content(happening)
                } else {
                    ContentUnavailableView("No longer listed", systemImage: "waveform.slash")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func content(_ h: Happening) -> some View {
        let sound = h.sound
        let tracked = engine.trackedSoundIDs.contains(sound.id)
        return List {
            Section {
                HStack(spacing: 14) {
                    SoundIcon(symbol: sound.symbol, tint: sound.tint, size: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sound.name).font(.title2.weight(.bold))
                        Text(summary(h)).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }

            Section("When") {
                LabeledContent("First heard", value: h.started.formatted(date: .omitted, time: .standard))
                LabeledContent("Last heard", value: h.lastHeard.formatted(date: .omitted, time: .standard))
                if h.heardFor >= 1 {
                    LabeledContent("Sounding for", value: SessionSummary.duration(h.heardFor))
                }
                if h.times.count > 1 {
                    LabeledContent("Each time", value: h.times.map {
                        $0.formatted(date: .omitted, time: .standard)
                    }.joined(separator: "\n"))
                }
                if let loudness = h.loudnessLine {
                    LabeledContent("Loudest", value: loudness)
                }
                if h.source != .unknown {
                    LabeledContent("Seemed to come from",
                                   value: h.source == .smallSpeaker ? "A phone or small speaker" : "The room, or a big speaker")
                }
            }

            HappeningClipSection(happeningID: h.id)

            if !h.labels.isEmpty {
                Section {
                    ForEach(h.labels.sorted { $0.value > $1.value }, id: \.key) { label, confidence in
                        LabeledContent(SoundCatalog.labelName(label), value: "\(Int(confidence * 100))%")
                    }
                } header: {
                    Text("What the recognizer heard")
                } footer: {
                    Text("Apple's sound recognizer runs on this phone. Each figure is how sure it was at its surest. Below about 80%, it can mistake music, TV or voices for other sounds.")
                }
            }

            Section {
                if !tracked {
                    Button {
                        engine.addTracker(sound)
                        dismiss()
                    } label: { Label("Count this sound", systemImage: "plus.circle") }
                }
                Button(role: .destructive) {
                    engine.mute(sound.id)
                    dismiss()
                } label: { Label("Wrong, stop showing this sound", systemImage: "eye.slash") }
            } footer: {
                Text("Hidden sounds can be brought back in Settings.")
            }
        }
    }

    /// "Heard 3 times, 82% sure at most"
    private func summary(_ h: Happening) -> String {
        let times = h.occurrences == 1 ? "Heard once" : "Heard \(h.occurrences) times"
        guard h.peak > 0 else { return times }
        return "\(times), \(Int(h.peak * 100))% sure at most"
    }
}
