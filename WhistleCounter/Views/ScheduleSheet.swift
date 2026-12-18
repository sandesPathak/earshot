import SwiftUI

/// Set a listening window like an alarm: start and stop times, with a summary at the end.
struct ScheduleSheet: View {
    let engine: ListeningEngine
    @Environment(\.dismiss) private var dismiss
    /// Minutes after midnight, remembered between uses.
    @AppStorage("schedule.startMinutes") private var startMinutes = 22 * 60
    @AppStorage("schedule.endMinutes") private var endMinutes = 6 * 60

    private var window: ListenSchedule {
        ListenSchedule.next(from: date(startMinutes), to: date(endMinutes))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Start", selection: minutes($startMinutes), displayedComponents: .hourAndMinute)
                    DatePicker("Stop", selection: minutes($endMinutes), displayedComponents: .hourAndMinute)
                } footer: {
                    Text(explanation)
                }
                Section("Quick picks") {
                    pick("Overnight", detail: "10 PM to 6 AM", start: 22 * 60, end: 6 * 60)
                    pick("Next hour", detail: "Starting now", start: nowMinutes, end: nowMinutes + 60)
                    pick("Next 3 hours", detail: "Starting now", start: nowMinutes, end: nowMinutes + 180)
                }
                Section {
                    Label("Leave Earshot in the background. You can lock the phone, but don't swipe the app away, or listening stops.",
                          systemImage: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Schedule")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Schedule") {
                        let window = window
                        Task { await engine.start(schedule: window) }
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.large])
    }

    /// "Listens from 10:00 PM today to 6:00 AM tomorrow (8 h), then shows you a summary."
    private var explanation: String {
        let w = window
        let from = w.startsLater ? "from \(when(w.start))" : "from now"
        var text = "Listens \(from) to \(when(w.end)) (\(SessionSummary.duration(w.end.timeIntervalSince(w.start)))), "
            + "then shows you a summary of everything it heard."
        if w.startsLater {
            text += " Until it starts, the microphone stays ready (the orange dot shows) but nothing is analysed."
        }
        if w.end.timeIntervalSinceNow > 8 * 3600 {
            text += " The lock-screen card can only stay up for 8 hours; listening carries on after it goes."
        }
        return text
    }

    private func when(_ date: Date) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDateInToday(date) { return "\(time) today" }
        if Calendar.current.isDateInTomorrow(date) { return "\(time) tomorrow" }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    private func pick(_ title: String, detail: String, start: Int, end: Int) -> some View {
        Button {
            startMinutes = start % (24 * 60)
            endMinutes = end % (24 * 60)
        } label: {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer()
                Text(detail).foregroundStyle(.secondary)
            }
        }
    }

    private var nowMinutes: Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    private func date(_ minutes: Int) -> Date {
        Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
    }

    private func minutes(_ value: Binding<Int>) -> Binding<Date> {
        Binding(get: { date(value.wrappedValue) }, set: { newDate in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: newDate)
            value.wrappedValue = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        })
    }
}
