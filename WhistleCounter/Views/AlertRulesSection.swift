import SwiftUI

/// "Alert rules" in a tracker's sheet: how long a sound must last, how often it may alert,
/// quiet hours and sensitivity. The cooker whistle has its own detector with its own
/// tuning, so only quiet hours and the time between alerts are offered for it.
struct AlertRulesSection: View {
    @Bindable var engine: ListeningEngine
    let trackerID: Tracker.ID

    var body: some View {
        if let index = engine.trackers.firstIndex(where: { $0.id == trackerID }) {
            content(index)
        }
    }

    private func content(_ i: Int) -> some View {
        let tracker = engine.trackers[i]
        let rules = tracker.rules
        return Section {
            if !tracker.sound.usesWhistleDetector {
                Picker("Must last at least", selection: rule(i, \.minSeconds)) {
                    ForEach(AlertRules.durationChoices, id: \.self) { seconds in
                        Text(seconds == 0 ? "Any length" : AlertRules.spoken(seconds)).tag(seconds)
                    }
                }
                LabeledContent("Sensitivity") {
                    Picker("Sensitivity", selection: rule(i, \.sensitivity)) {
                        ForEach(Sensitivity.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
            }
            Picker("Time between alerts", selection: rule(i, \.cooldownSeconds)) {
                ForEach(AlertRules.cooldownChoices, id: \.self) { seconds in
                    Text(seconds == 0 ? "No limit" : AlertRules.spoken(seconds)).tag(seconds)
                }
            }
            Toggle("Quiet hours", isOn: quietHoursOn(i))
            if rules.quietHours != nil {
                DatePicker("From", selection: quietTime(i, \.startMinute), displayedComponents: .hourAndMinute)
                DatePicker("To", selection: quietTime(i, \.endMinute), displayedComponents: .hourAndMinute)
                if tracker.mode.target != nil {
                    Toggle("Silence the alarm too", isOn: quietRule(i, \.silenceAlarms))
                }
            }
        } header: {
            Text("Alert rules")
        } footer: {
            Text(rules.explanation(for: tracker))
        }
    }

    private func rule<Value>(_ i: Int, _ path: WritableKeyPath<AlertRules, Value>) -> Binding<Value> {
        Binding {
            engine.trackers[i].rules[keyPath: path]
        } set: {
            engine.trackers[i].rules[keyPath: path] = $0
        }
    }

    private func quietHoursOn(_ i: Int) -> Binding<Bool> {
        Binding {
            engine.trackers[i].rules.quietHours != nil
        } set: { on in
            engine.trackers[i].rules.quietHours = on ? .overnight : nil
        }
    }

    private func quietRule<Value>(_ i: Int, _ path: WritableKeyPath<QuietHours, Value>) -> Binding<Value> {
        Binding {
            (engine.trackers[i].rules.quietHours ?? .overnight)[keyPath: path]
        } set: {
            engine.trackers[i].rules.quietHours?[keyPath: path] = $0
        }
    }

    /// Quiet hours are stored as minutes after midnight; the picker works in dates.
    private func quietTime(_ i: Int, _ path: WritableKeyPath<QuietHours, Int>) -> Binding<Date> {
        let minutes = quietRule(i, path)
        return Binding {
            Calendar.current.date(bySettingHour: minutes.wrappedValue / 60, minute: minutes.wrappedValue % 60,
                                  second: 0, of: Date()) ?? Date()
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            minutes.wrappedValue = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        }
    }
}
