import SwiftUI

/// Full-screen alarm in the tracker's own colour, readable from across the room.
struct AlarmTakeover: View {
    @Bindable var engine: ListeningEngine
    let tracker: Tracker
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        let sound = tracker.sound
        let tint = Color(hex: sound.tint)
        let text = Color.white
        let cookerLines = sound.usesWhistleDetector ? engine.cookerAlarmLines : nil

        VStack(spacing: 0) {
            Spacer()
            ZStack {
                Circle().fill(text.opacity(0.08))
                    .scaleEffect(pulse ? 1.18 : 0.92)
                    .opacity(pulse ? 0 : 1)
                CountRing(count: tracker.count, target: tracker.mode.target ?? tracker.count, tint: text,
                          lineWidth: 16, emptyColor: text.opacity(0.2))
                VStack(spacing: 4) {
                    Image(systemName: sound.symbol).font(.title2.weight(.semibold))
                    Text("\(tracker.count)").font(Theme.number(88, weight: .heavy))
                }
                .foregroundStyle(text)
            }
            .frame(width: 250, height: 250)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeOut(duration: 1.2).repeatForever(autoreverses: false)) { pulse = true }
            }

            Text(cookerLines?.headline ?? headline(sound))
                .font(.system(size: 32, weight: .bold))
                .multilineTextAlignment(.center)
                .padding(.top, 36)
            Text(cookerLines?.detail ?? "\(sound.name): \(tracker.countLine)")
                .font(.body.weight(.medium))
                .opacity(0.8)
                .padding(.top, 8)
            Spacer()

            CookerTimerOfferButton(engine: engine)
            Button { engine.stopAlarm() } label: {
                Text("Stop alarm")
                    .font(.title2.weight(.bold))
                    .frame(maxWidth: .infinity, minHeight: 72)
                    .foregroundStyle(tint)
                    .background(text, in: Capsule())
            }
            Button("Stop alarm and stop listening") {
                engine.stop()
            }
            .font(.headline)
            .frame(minHeight: 52)
            .padding(.top, 4)
        }
        .foregroundStyle(text)
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(tint.ignoresSafeArea())
        .sensoryFeedback(.warning, trigger: tracker.count)
    }

    private func headline(_ sound: CatalogSound) -> String {
        switch sound.id {
        case SoundCatalog.cookerWhistleID: "Turn off the stove"
        case "smoke": "Check for smoke"
        case "baby": "The baby needs you"
        case "doorbell", "knock": "Someone's at the door"
        default: "\(sound.name) heard"
        }
    }
}
