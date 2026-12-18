import Charts
import SwiftUI

/// The top sounds across the last 14 sessions, and how tagged sessions compare.
struct TrendsView: View {
    let engine: ListeningEngine
    @State private var chosen: String?

    var body: some View {
        let summaries = engine.summaries
        let top = Trends.topSounds(in: summaries)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if summaries.count < 2 || top.isEmpty {
                    ContentUnavailableView("Not enough sessions yet", systemImage: "chart.bar",
                                           description: Text("Trends show up once Earshot has listened at least twice."))
                        .padding(.top, 60)
                } else {
                    let soundID = chosen.flatMap { top.contains($0) ? $0 : nil } ?? top[0]
                    SoundPicker(sounds: top, selected: soundID) { chosen = $0 }
                    TrendChartCard(trend: Trends.trend(for: soundID, in: summaries))
                    TagComparisonCard(soundID: soundID, summaries: summaries)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Theme.background)
        .navigationTitle("Trends")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// A row of the top sounds to choose from.
private struct SoundPicker: View {
    let sounds: [String]
    let selected: String
    let choose: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(sounds, id: \.self) { id in
                    let sound = SoundCatalog.sound(id: id)
                    let isOn = id == selected
                    Button { choose(id) } label: {
                        Label(sound.name, systemImage: sound.symbol)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .foregroundStyle(isOn ? .white : Color(hex: sound.tint))
                            .background(isOn ? Color(hex: sound.tint) : Color(hex: sound.tint).opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .padding(.horizontal, 4)
        }
    }
}

private struct TrendChartCard: View {
    let trend: SoundTrend

    var body: some View {
        let sound = SoundCatalog.sound(id: trend.soundID)
        let heard = trend.points.filter { $0.value > 0 }
        let average = trend.points.isEmpty ? 0 : trend.points.map(\.value).reduce(0, +) / Double(trend.points.count)
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(trend.metric == .minutes ? "\(sound.name), minutes" : "\(sound.name), times heard")
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Average \(trend.metric.format(average))").font(Theme.number(22))
                        Text("Heard in \(heard.count) of the last \(trend.points.count) sessions")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Chart(trend.points) { point in
                        BarMark(x: .value("Day", point.date, unit: .day),
                                y: .value(trend.metric.axisTitle, point.value))
                            .foregroundStyle(Color(hex: sound.tint))
                            .cornerRadius(4)
                    }
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: 5)) {
                            AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                        }
                    }
                    .frame(height: 200)
                    .accessibilityLabel("\(sound.name) over the last \(trend.points.count) sessions")
                }
            }
        }
    }
}

private struct TagComparisonCard: View {
    let soundID: String
    let summaries: [SessionSummary]

    var body: some View {
        let sound = SoundCatalog.sound(id: soundID)
        let comparisons = Trends.comparisons(soundID: soundID, in: summaries)
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader("Tags")
            Card(padding: 0) {
                if comparisons.isEmpty {
                    Text("Tag your sessions, like “alcohol” or “window open”, from each session’s page. "
                         + "Once two sessions share a tag, Earshot compares them with the rest.")
                        .font(.subheadline).foregroundStyle(.secondary).padding(16)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(comparisons.enumerated()), id: \.element.tag) { index, comparison in
                            if index > 0 { Divider().padding(.leading, 16) }
                            VStack(alignment: .leading, spacing: 4) {
                                Text(comparison.sentence(soundName: sound.name)).font(.body)
                                Text("\(comparison.taggedSessions) tagged, \(comparison.otherSessions) not")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 12).padding(.horizontal, 16)
                        }
                    }
                }
            }
            Text("A pattern over a few nights is a hint, not proof.")
                .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4)
        }
    }
}
