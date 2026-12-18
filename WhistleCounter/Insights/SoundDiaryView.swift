import SwiftUI

/// Pick a sound and dates, see every time it was heard, and export a CSV or PDF diary,
/// e.g. to back up a complaint about a neighbour's dog.
struct SoundDiaryView: View {
    let engine: ListeningEngine
    @State private var soundID: String?
    @State private var from = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
    @State private var to = Date()
    @State private var files: DiaryFiles?

    private struct DiaryFiles: Equatable {
        let csv: URL
        let pdf: URL
    }

    var body: some View {
        let sounds = SoundDiary.sounds(in: engine.summaries)
        let chosen = soundID.flatMap { sounds.contains($0) ? $0 : nil } ?? sounds.first
        let entries = chosen.map {
            SoundDiary.entries(for: $0, from: from, to: to, in: engine.summaries)
        } ?? []
        Form {
            Section {
                Picker("Sound", selection: Binding(get: { chosen ?? "" }, set: { soundID = $0 })) {
                    ForEach(sounds, id: \.self) { Text(SoundCatalog.sound(id: $0).name).tag($0) }
                }
                DatePicker("From", selection: $from, in: ...to, displayedComponents: .date)
                DatePicker("To", selection: $to, in: from..., displayedComponents: .date)
            } footer: {
                Text("Earshot keeps your last 30 sessions. Export regularly if you need a longer record.")
            }

            Section {
                Text(entries.isEmpty ? "Not heard in these dates." : DiaryPDF.totalLine(entries))
                    .font(.headline)
                ForEach(Array(entries.suffix(50).reversed().enumerated()), id: \.offset) { _, entry in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.start.formatted(.dateTime.weekday(.abbreviated).day().month()))
                                .font(.subheadline.weight(.semibold))
                            Text(DiaryPDF.timeRange(entry)).font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(entry.duration.map(DiaryPDF.durationText) ?? "")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .monospacedDigit()
                }
                if entries.count > 50 {
                    Text("The exports list all \(entries.count).").font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("Times heard")
            } footer: {
                if entries.contains(where: { $0.end == nil }) {
                    Text("Sessions from before this update only kept start times, and only for some sounds.")
                }
            }

            Section {
                if let files, !entries.isEmpty {
                    ShareLink(item: files.pdf) { Label("Share PDF diary", systemImage: "doc.richtext") }
                    ShareLink(item: files.csv) { Label("Share spreadsheet (CSV)", systemImage: "tablecells") }
                } else {
                    Text("Nothing to export yet.").foregroundStyle(.secondary)
                }
            } footer: {
                Text("The files are made on this phone and only leave it if you share them.")
            }
        }
        .navigationTitle("Sound diary")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: ExportKey(soundID: chosen, from: from, to: to, sessions: engine.summaries.count)) {
            files = chosen.flatMap { write(entries: entries, soundID: $0) }
        }
    }

    private struct ExportKey: Equatable {
        let soundID: String?
        let from: Date
        let to: Date
        let sessions: Int
    }

    /// Writes both files into a temporary folder for ShareLink.
    private func write(entries: [DiaryEntry], soundID: String) -> DiaryFiles? {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Diary", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stem = SoundDiary.fileStem(soundID: soundID, from: from, to: to)
        let csv = folder.appendingPathComponent(stem + ".csv")
        let pdf = folder.appendingPathComponent(stem + ".pdf")
        let pdfData = DiaryPDF.render(entries: entries, soundName: SoundCatalog.sound(id: soundID).name, from: from, to: to)
        do {
            try Data(SoundDiary.csv(entries).utf8).write(to: csv)
            try pdfData.write(to: pdf)
        } catch {
            return nil
        }
        return DiaryFiles(csv: csv, pdf: pdf)
    }
}

/// Links to Trends and the sound diary, under Past sessions.
struct InsightsLinks: View {
    let engine: ListeningEngine
    @State private var debugOpen: String?

    var body: some View {
        card
        #if DEBUG
            // Debug builds only: `-showtrends` or `-showdiary` opens the screen for screenshots.
            .navigationDestination(item: $debugOpen) { name in
                if name == "trends" { TrendsView(engine: engine) } else { SoundDiaryView(engine: engine) }
            }
            .task {
                let args = ProcessInfo.processInfo.arguments
                try? await Task.sleep(for: .milliseconds(600))
                if args.contains("-showtrends") { debugOpen = "trends" }
                if args.contains("-showdiary") { debugOpen = "diary" }
            }
        #endif
    }

    private var card: some View {
        Card(padding: 0) {
            VStack(spacing: 0) {
                link("Trends", detail: "Top sounds over your last 14 sessions", symbol: "chart.bar.fill", tint: 0x5856D6) {
                    TrendsView(engine: engine)
                }
                Divider().padding(.leading, 62)
                link("Sound diary", detail: "Export when a sound was heard, as a PDF or CSV", symbol: "doc.text.fill",
                     tint: 0x34C759) {
                    SoundDiaryView(engine: engine)
                }
            }
        }
    }

    private func link<Destination: View>(_ title: String, detail: String, symbol: String, tint: UInt32,
                                         @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink(destination: destination) {
            HStack(spacing: 12) {
                SoundIcon(symbol: symbol, tint: tint, size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.semibold))
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(.vertical, 11).padding(.horizontal, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
