import SwiftUI

/// Surroundings first: what's happening right now, what happened, then what's being watched for.
struct HomeView: View {
    @Bindable var engine: ListeningEngine
    @Binding var showAdd: Bool
    @Binding var showSettings: Bool
    @Binding var selected: Tracker.ID?
    @State private var showSchedule = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                ListeningStatus(engine: engine).padding(.horizontal, 4).padding(.top, -8)
                if let error = engine.errorMessage {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.alarm)
                }
                VStack(spacing: 12) {
                    if let draft = engine.interrupted, !engine.isActive {
                        InterruptedCard(engine: engine, draft: draft)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    RightNowCard(engine: engine)
                    if let suggestion = engine.suggestion {
                        SuggestionCard(sound: suggestion,
                                       onTrack: { selected = engine.addTracker(suggestion).id },
                                       onDismiss: { engine.dismissSuggestion() })
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                AroundYouSection(engine: engine)
                WatchingSection(engine: engine, showAdd: $showAdd, selected: $selected)
                PastSessionsSection(engine: engine)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
            .animation(.snappy, value: engine.suggestion)
            .animation(.snappy, value: engine.interrupted)
        }
        .background(GlassBackdrop(listening: engine.isListening))
        .navigationTitle("Earshot")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showSettings = true } label: { Image(systemName: "gearshape").toolbarGlass() }
                    .accessibilityLabel("Settings")
            }
        }
        .safeAreaInset(edge: .bottom) { ListenButton(engine: engine, showSchedule: $showSchedule) }
        .sheet(isPresented: $showSchedule) { ScheduleSheet(engine: engine) }
        #if DEBUG
        .task {
            try? await Task.sleep(for: .milliseconds(400))
            if ProcessInfo.processInfo.arguments.contains("-showschedule") { showSchedule = true }
        }
        #endif
    }
}

/// Green dot and timer while listening; the start time while a schedule waits.
private struct ListeningStatus: View {
    let engine: ListeningEngine

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(engine.isListening ? Theme.listening : engine.waitingForStart ? Color.orange
                      : Color.secondary.opacity(0.4))
                .frame(width: 8, height: 8)
            if engine.isListening, let start = engine.startedAt {
                if let end = engine.schedule?.end {
                    Text("Listening until \(end.formatted(date: .omitted, time: .shortened))")
                } else {
                    Text("Listening for ") + Text(start, style: .timer).monospacedDigit()
                }
            } else if let schedule = engine.schedule, engine.waitingForStart {
                Text("Starts at \(schedule.start.formatted(date: .omitted, time: .shortened))")
            } else {
                Text("Not listening")
            }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }
}

/// Big start button with a schedule button beside it when idle; a quieter stop button while
/// listening (or cancel, while a schedule waits).
private struct ListenButton: View {
    let engine: ListeningEngine
    @Binding var showSchedule: Bool

    var body: some View {
        HStack(spacing: 10) {
            Button {
                if engine.isActive { engine.stop() } else { Task { await engine.start() } }
            } label: {
                Label(engine.waitingForStart ? "Cancel schedule" : engine.isListening ? "Stop listening" : "Start listening",
                      systemImage: engine.waitingForStart ? "xmark" : engine.isListening ? "stop.fill" : "ear")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .foregroundStyle(engine.isActive ? Theme.alarm : .white)
                    .glass(in: RoundedRectangle(cornerRadius: 18, style: .continuous),
                           tint: engine.isActive ? nil : Theme.accent, interactive: true)
            }
            .buttonStyle(.plain)
            if !engine.isActive {
                Button { showSchedule = true } label: {
                    Image(systemName: "clock")
                        .font(.title3.weight(.semibold))
                        .frame(width: 54, height: 54)
                        .foregroundStyle(Theme.accent)
                        .glass(in: RoundedRectangle(cornerRadius: 18, style: .continuous), interactive: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Schedule listening")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .sensoryFeedback(.impact, trigger: engine.isListening)
    }
}
