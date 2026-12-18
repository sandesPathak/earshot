import SwiftUI

/// Cooker mode on its own, opened from the cooker row on the home screen.
struct CookerSheet: View {
    @Bindable var engine: ListeningEngine
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            CookerForm(engine: engine)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
        }
    }
}

/// Dish presets, the low-flame timer, alerts and the spoken count. Also pushed from the
/// cooker's detail sheet.
struct CookerForm: View {
    @Bindable var engine: ListeningEngine

    private var cooker: CookerController { engine.cooker }

    var body: some View {
        Form {
            dishSection
            if let dish = cooker.plan.dish { DishEditor(engine: engine, dish: dish) }
            CookerTimerSection(engine: engine)
            alertsSection
            if SystemAlarm.isSupported { SystemAlarmSection(cooker: cooker) }
            CookerVoiceSection(cooker: cooker)
        }
        .navigationTitle("Cooker")
        .navigationBarTitleDisplayMode(.inline)
        .tint(Color(hex: SoundCatalog.sound(id: SoundCatalog.cookerWhistleID).tint))
        // The lock screen shows the dish, so it follows plan changes straight away.
        .onChange(of: cooker.plan) { engine.syncLiveActivity() }
        .onChange(of: cooker.plan.noWhistleMinutes) {
            guard engine.isListening else { return }
            cooker.scheduleNoWhistleWarning(whistles: engine.cookerTracker?.count ?? 0)
        }
    }

    private var dishSection: some View {
        Section {
            ForEach(cooker.plan.presets) { preset in
                Button { engine.chooseCookerDish(preset.dish) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(preset.name).foregroundStyle(Color.primary)
                            Text(Self.summary(preset)).font(.footnote).foregroundStyle(Color.secondary)
                        }
                        Spacer()
                        if cooker.plan.dish == preset.dish {
                            Image(systemName: "checkmark").font(.body.weight(.semibold))
                        }
                    }
                }
                .accessibilityAddTraits(cooker.plan.dish == preset.dish ? .isSelected : [])
            }
        } header: {
            Text("What's cooking")
        } footer: {
            Text("Picking a dish sets when the alarm rings and the low-flame timer. Change either to suit your cooker.")
        }
    }

    private var alertsSection: some View {
        @Bindable var cooker = engine.cooker
        return Section {
            Toggle("First whistle alert", isOn: $cooker.plan.firstWhistleAlert)
            Picker("Warn if no whistle after", selection: $cooker.plan.noWhistleMinutes) {
                Text("Off").tag(0)
                ForEach([10, 15, 20, 30, 45], id: \.self) { Text("\($0) min").tag($0) }
            }
            Toggle("Ring again if it keeps whistling", isOn: $cooker.plan.ringAgain)
        } header: {
            Text("Alerts")
        } footer: {
            Text("The first whistle sends a gentle reminder to lower the flame. No whistle in time usually means the flame is too low or the lid isn't sealed. Ringing again covers a stove left on after the alarm, but not while the low-flame timer runs.")
        }
    }

    /// "4 whistles, then 10 min on low flame"
    static func summary(_ preset: CookerPreset) -> String {
        let whistles = "\(preset.whistles) \(preset.whistles == 1 ? "whistle" : "whistles")"
        return preset.lowFlameMinutes > 0 ? "\(whistles), then \(preset.lowFlameMinutes) min on low flame" : whistles
    }
}

/// Edits the chosen dish's whistles and timer; the alarm target follows.
private struct DishEditor: View {
    @Bindable var engine: ListeningEngine
    let dish: CookerPreset.Dish

    var body: some View {
        let preset = engine.cooker.plan.preset(dish)
        Section {
            Stepper("Alarm after \(preset.whistles) \(preset.whistles == 1 ? "whistle" : "whistles")",
                    value: Binding(get: { preset.whistles }, set: { engine.editCookerDish(dish, whistles: $0) }),
                    in: CookerPreset.whistleRange)
            Stepper(preset.lowFlameMinutes == 0 ? "No low-flame timer" : "Then \(preset.lowFlameMinutes) min on low flame",
                    value: Binding(get: { preset.lowFlameMinutes }, set: { engine.editCookerDish(dish, lowFlameMinutes: $0) }),
                    in: CookerPreset.minuteRange)
        } header: {
            Text(preset.name)
        } footer: {
            Text(preset.usualLine + ".")
        }
    }
}

/// The low-flame timer: counting down, or ready to start.
struct CookerTimerSection: View {
    let engine: ListeningEngine

    var body: some View {
        let cooker = engine.cooker
        let minutes = cooker.plan.lowFlameMinutes
        if minutes > 0 || cooker.session.timerEndsAt != nil {
            Section {
                if let start = cooker.session.timerStartedAt, let end = cooker.session.timerEndsAt {
                    HStack {
                        Label("Low flame", systemImage: "flame")
                        Spacer()
                        Text(timerInterval: start...end, countsDown: true)
                            .font(Theme.number(22)).monospacedDigit()
                            .multilineTextAlignment(.trailing)
                    }
                    Button("Cancel timer", role: .destructive) { engine.cancelCookerTimer() }
                } else {
                    Button(CookerText.timerButton(minutes: minutes)) { engine.startCookerTimer() }
                        .disabled(!engine.isListening)
                }
            } header: {
                Text("Low-flame timer")
            } footer: {
                Text("The alarm at the last whistle offers this timer. When it ends, the alarm rings again: turn off the stove. Keep Earshot listening while it runs; stopping listening cancels it.")
            }
        }
    }
}

/// iOS 26: also ring through the system alarm, which sounds through silent mode and Focus.
private struct SystemAlarmSection: View {
    @Bindable var cooker: CookerController
    @State private var allowed = SystemAlarm.isAuthorized

    var body: some View {
        Section {
            Toggle("Ring through silent mode and Focus", isOn: $cooker.plan.useSystemAlarm)
            if cooker.plan.useSystemAlarm && !allowed {
                Button("Allow alarms") { Task { allowed = await SystemAlarm.requestAccess() } }
            }
        } header: {
            Text("System alarm")
        } footer: {
            Text(allowed || !cooker.plan.useSystemAlarm
                 ? "The cooker alarm and the timer also ring as a system alarm, like the Clock app's, so they're heard even if Earshot is closed."
                 : "Not allowed yet. If you said no before, turn on Alarms in Settings › Earshot.")
        }
        .onChange(of: cooker.plan.useSystemAlarm) { _, isOn in
            guard isOn else { return }
            Task { allowed = await SystemAlarm.requestAccess() }
        }
    }
}
