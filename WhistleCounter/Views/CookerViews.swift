import SwiftUI

/// Under the cooker row on the home screen: the dish and the low-flame countdown.
/// Tapping it opens cooker mode.
struct CookerRowAccessory: View {
    let engine: ListeningEngine
    @State private var showSheet = false

    var body: some View {
        let cooker = engine.cooker
        let timing = cooker.session.timerEndsAt != nil
        Button { showSheet = true } label: {
            VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Label(cooker.plan.currentPreset.map { CookerForm.summaryLine($0, short: timing) } ?? "Pick a dish",
                      systemImage: "fork.knife")
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let start = cooker.session.timerStartedAt, let end = cooker.session.timerEndsAt {
                    HStack(spacing: 4) {
                        Image(systemName: "flame.fill")
                        Text(timerInterval: start...end, countsDown: true).monospacedDigit()
                    }
                    .foregroundStyle(Color(hex: 0xFF9500))
                    .fixedSize()
                }
                Image(systemName: "slider.horizontal.3").foregroundStyle(.tertiary)
            }
            if let start = cooker.session.timerStartedAt, let end = cooker.session.timerEndsAt {
                CountdownMeter(start: start, end: end, tint: Color(hex: 0xFF9500), height: 5)
            }
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.leading, 64)
            .padding(.trailing, 16)
            .padding(.bottom, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Cooker mode")
        .sheet(isPresented: $showSheet) { CookerSheet(engine: engine) }
        #if DEBUG
        .task {
            try? await Task.sleep(for: .milliseconds(500))
            if ProcessInfo.processInfo.arguments.contains("-showcooker") { showSheet = true }
        }
        #endif
    }
}

extension CookerForm {
    /// "Dal · 4 whistles"; `short` leaves out the timer, for when its countdown is beside it.
    static func summaryLine(_ preset: CookerPreset, short: Bool) -> String {
        let whistles = "\(preset.whistles) \(preset.whistles == 1 ? "whistle" : "whistles")"
        return "\(preset.name) · \(short ? whistles : summary(preset))"
    }
}

/// In the cooker's detail sheet: the way into cooker mode.
struct CookerLinkSection: View {
    let engine: ListeningEngine

    var body: some View {
        Section {
            NavigationLink {
                CookerForm(engine: engine)
            } label: {
                LabeledContent("Cooker mode", value: engine.cooker.plan.currentPreset?.name ?? "Pick a dish")
            }
        } footer: {
            Text("Dish presets, a low-flame timer, reminders and a spoken count.")
        }
    }
}

/// On the alarm screen at the last whistle: "Start 10-min low-flame timer".
struct CookerTimerOfferButton: View {
    let engine: ListeningEngine

    var body: some View {
        if let minutes = engine.cookerTimerOffer {
            Button { engine.startCookerTimer() } label: {
                Label(CookerText.timerButton(minutes: minutes), systemImage: "flame")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .foregroundStyle(.white)
                    .background(.white.opacity(0.2), in: Capsule())
            }
            .padding(.bottom, 10)
        }
    }
}
