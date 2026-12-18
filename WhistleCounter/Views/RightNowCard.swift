import SwiftUI

/// The hero: what Earshot hears at this moment, and where it seems to come from.
struct RightNowCard: View {
    let engine: ListeningEngine
    @AppStorage("showHearing") private var showHearing = false

    var body: some View {
        Card(padding: 18) {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Right now").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer()
                    if engine.isListening { LevelBars(loudness: engine.loudness) }
                }
                content
                if engine.isListening {
                    Divider()
                    Button {
                        withAnimation(.snappy) { showHearing.toggle() }
                    } label: {
                        HStack {
                            Text("Everything it hears")
                            Spacer()
                            Image(systemName: "chevron.down").rotationEffect(.degrees(showHearing ? 180 : 0))
                        }
                        .font(.subheadline.weight(.semibold))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.accent)
                    if showHearing { HearingList(heard: engine.hearingNow) }
                }
            }
        }
        .animation(.snappy, value: engine.rightNow)
    }

    @ViewBuilder private var content: some View {
        if engine.waitingForStart, let schedule = engine.schedule {
            Message(symbol: "clock.fill",
                    title: "Starts at \(schedule.start.formatted(date: .omitted, time: .shortened))",
                    text: "Earshot will listen until \(schedule.end.formatted(date: .omitted, time: .shortened)), then show you a summary. You can lock your phone.")
        } else if !engine.isListening {
            Message(symbol: "ear.trianglebadge.exclamationmark", title: "Not listening",
                    text: "Start listening to hear what's happening around you.")
        } else if engine.level.isWhistling {
            NowRow(sound: SoundCatalog.sound(id: SoundCatalog.cookerWhistleID), headline: true,
                   detail: "Whistling now")
        } else if engine.rightNow.isEmpty {
            Message(symbol: "moon.zzz.fill", title: "Quiet", text: "Nothing notable around you.")
        } else {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(engine.rightNow.enumerated()), id: \.element.id) { index, now in
                    NowRow(sound: now.sound, headline: index == 0, detail: detail(now))
                }
            }
        }
    }

    private func detail(_ now: NowSound) -> String {
        let seconds = Int(Date().timeIntervalSince(now.since))
        let duration = seconds >= 60 ? "for \(seconds / 60) min" : seconds >= 5 ? "for \(seconds) s" : "just started"
        return [now.sourceLine, "\(now.certainty), \(duration)"].compactMap { $0 }.joined(separator: "\n")
    }
}

private struct NowRow: View {
    let sound: CatalogSound
    let headline: Bool
    let detail: String

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            SoundIcon(symbol: sound.symbol, tint: sound.tint, size: headline ? 56 : 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(sound.name)
                    .font(headline ? .title.weight(.bold) : .title3.weight(.semibold))
                Text(detail)
                    .font(headline ? .subheadline : .footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct Message: View {
    let symbol: String
    let title: String
    let text: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.secondary)
                .frame(width: 56, height: 56)
                .background(Color.secondary.opacity(0.1), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.title.weight(.bold))
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}

/// Five small bars that rise with the room's loudness, so you can see it's listening.
private struct LevelBars: View {
    let loudness: Double

    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(0..<5, id: \.self) { i in
                // Each bar lights from the bottom up, so the meter moves smoothly, not in steps.
                let fill = min(max(loudness * 5 - Double(i), 0), 1)
                let height = 7 + CGFloat(i) * 3
                ZStack(alignment: .bottom) {
                    Capsule().fill(Color.primary.opacity(0.09))
                    Capsule()
                        .fill(LinearGradient(colors: [Theme.listening.mix(with: .white, by: 0.25), Theme.listening],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(height: height * fill)
                        .opacity(fill > 0 ? 1 : 0)
                }
                .frame(width: 5, height: height)
            }
        }
        .animation(.easeOut(duration: 0.15), value: loudness)
        .accessibilityHidden(true)
    }
}

/// "Microwave heard nearby. Want Earshot to count it?"
struct SuggestionCard: View {
    let sound: CatalogSound
    let onTrack: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        Card {
            HStack(spacing: 12) {
                SoundIcon(symbol: sound.symbol, tint: sound.tint, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(sound.name) heard nearby").font(.subheadline.weight(.semibold))
                    Text("Want Earshot to count it?").font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Button("Count it", action: onTrack)
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                Button(action: onDismiss) {
                    Image(systemName: "xmark").font(.footnote.weight(.bold)).foregroundStyle(.secondary)
                }
                .accessibilityLabel("Not now")
            }
        }
    }
}

/// Every guess from the recognizer's latest result, with how sure it is. Faint rows are
/// below the bar for being listed above.
private struct HearingList: View {
    let heard: [HeardSound]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if heard.isEmpty {
                Text("Nothing above background noise.").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(heard) { sound in
                let strong = sound.confidence >= 0.6
                HStack(spacing: 10) {
                    Text(SoundCatalog.labelName(sound.label))
                        .font(.subheadline.weight(strong ? .semibold : .regular))
                        .lineLimit(1)
                        .frame(width: 130, alignment: .leading)
                    Meter(value: sound.confidence, tint: strong ? Theme.listening : Color.secondary.opacity(0.5),
                          height: 7)
                    Text("\(Int(sound.confidence * 100))%")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 38, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
            }
            Text("Live guesses from Apple's sound recognizer, updated every second. A sound is listed above once it has been clear for about two seconds.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .animation(.easeOut(duration: 0.2), value: heard)
    }
}
