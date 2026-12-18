import SwiftUI

/// Shown when a session ends: what was heard, when, and the counts.
struct SummarySheet: View {
    let summary: SessionSummary
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            SummaryView(summary: summary)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
        }
    }
}

struct SummaryView: View {
    let summary: SessionSummary

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(summary.spanLine)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(summary.headline)
                        .font(.title3.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    if let loudest = summary.loudest {
                        Text("Loudest: \(loudest.line)").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 4)

                if !summary.moments.isEmpty {
                    Card { SessionStrip(summary: summary) }
                }

                if !summary.counters.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeader("Counted")
                        Card(padding: 0) {
                            rows(summary.counters) { counter in
                                row(counter.sound, title: counter.name, detail: counter.line)
                            }
                        }
                    }
                }

                SummaryGapsSection(gaps: summary.gaps ?? [])

                VStack(alignment: .leading, spacing: 10) {
                    SectionHeader("What was heard")
                    Card(padding: 0) {
                        if summary.items.isEmpty {
                            Text("Nothing Earshot recognises was heard.")
                                .font(.subheadline).foregroundStyle(.secondary).padding(16)
                        } else {
                            rows(summary.items) { item in
                                row(item.sound, title: item.sound.name, detail: item.line)
                            }
                        }
                    }
                }

                SessionTagsCard(summaryID: summary.id)

                if !summary.moments.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeader("When")
                        Card(padding: 0) {
                            rows(summary.moments) { moment in
                                HStack(spacing: 12) {
                                    Text(moment.at, format: .dateTime.hour().minute())
                                        .font(.subheadline.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .frame(width: 64, alignment: .leading)
                                    row(moment.sound, title: moment.sound.name, detail: moment.detail, padded: false)
                                    ClipPlayButton(clipID: moment.clipID).padding(.trailing, 16)
                                }
                                .padding(.leading, 16)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Theme.background)
        .navigationTitle(title)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                ShareLink(item: summary.shareText) { Image(systemName: "square.and.arrow.up") }
                    .accessibilityLabel("Share summary")
            }
        }
    }

    /// "Tonight", "Last night", "Today" or the date.
    private var title: String {
        let calendar = Calendar.current
        let overnight = !calendar.isDate(summary.start, inSameDayAs: summary.end)
        if calendar.isDateInToday(summary.end) { return overnight ? "Last night" : "Today" }
        if calendar.isDateInYesterday(summary.end) { return "Yesterday" }
        return summary.end.formatted(.dateTime.weekday(.wide).day().month())
    }

    private func rows<T: Identifiable, Row: View>(_ items: [T], @ViewBuilder _ row: @escaping (T) -> Row) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 { Divider().padding(.leading, 64) }
                row(item)
            }
        }
    }

    private func row(_ sound: CatalogSound, title: String, detail: String, padded: Bool = true) -> some View {
        HStack(spacing: 12) {
            SoundIcon(symbol: sound.symbol, tint: sound.tint, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold))
                if !detail.isEmpty {
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 11)
        .padding(.horizontal, padded ? 16 : 0)
        .padding(.trailing, padded ? 0 : 16)
    }
}

/// The session as one line from start to end, with a coloured mark where each sound happened.
private struct SessionStrip: View {
    let summary: SessionSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.07)).frame(height: 8)
                    ForEach(summary.moments) { moment in
                        Capsule()
                            .fill(Color(hex: moment.sound.tint))
                            .frame(width: 4, height: 26)
                            .offset(x: x(moment.at, width: geo.size.width - 4))
                    }
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 28)
            HStack {
                Text(summary.start, format: .dateTime.hour().minute())
                Spacer()
                Text(summary.end, format: .dateTime.hour().minute())
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(summary.moments.count) sounds between \(summary.spanLine)")
    }

    private func x(_ date: Date, width: CGFloat) -> CGFloat {
        guard summary.length > 0 else { return 0 }
        return width * CGFloat(max(0, min(1, date.timeIntervalSince(summary.start) / summary.length)))
    }
}

/// The last few sessions on the home screen.
struct PastSessionsSection: View {
    let engine: ListeningEngine

    var body: some View {
        if !engine.summaries.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "Past sessions") {
                    if engine.summaries.count > 3 {
                        NavigationLink("See all") { AllSessions(engine: engine) }
                            .font(.subheadline.weight(.semibold))
                    }
                }
                Card(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(engine.summaries.prefix(3).enumerated()), id: \.element.id) { index, summary in
                            if index > 0 { Divider().padding(.leading, 16) }
                            NavigationLink { SummaryView(summary: summary) } label: { SessionRow(summary: summary) }
                                .buttonStyle(.plain)
                        }
                    }
                }
                InsightsLinks(engine: engine)
            }
        }
    }
}

private struct AllSessions: View {
    let engine: ListeningEngine

    var body: some View {
        List {
            ForEach(engine.summaries) { summary in
                NavigationLink { SummaryView(summary: summary) } label: { SessionRow(summary: summary, inList: true) }
            }
            .onDelete { offsets in
                offsets.map { engine.summaries[$0].id }.forEach(engine.deleteSummary)
            }
        }
        .navigationTitle("Past sessions")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct SessionRow: View {
    let summary: SessionSummary
    var inList = false

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(summary.start.formatted(.dateTime.weekday(.abbreviated).day().month()) + ", " + summary.spanLine)
                    .font(.subheadline.weight(.semibold))
                Text(summary.headline)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            if !inList {
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, inList ? 4 : 12)
        .padding(.horizontal, inList ? 0 : 16)
        .contentShape(Rectangle())
    }
}
