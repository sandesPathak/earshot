import SwiftUI

struct ContentView: View {
    @Bindable var engine: ListeningEngine
    @State private var showAdd = false
    @State private var showSettings = false
    @State private var selected: Tracker.ID?

    var body: some View {
        ZStack {
            NavigationStack {
                HomeView(engine: engine, showAdd: $showAdd, showSettings: $showSettings, selected: $selected)
            }
            if let ringing = engine.tracker(engine.ringing) {
                AlarmTakeover(engine: engine, tracker: ringing)
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: engine.ringing)
        .preferredColorScheme(.light)
        .sheet(isPresented: $showAdd) { AddSoundSheet(engine: engine) }
        .sheet(isPresented: $showSettings) { SettingsSheet(engine: engine) }
        .sheet(item: $selected) { id in TrackerDetailSheet(engine: engine, trackerID: id) }
        .sheet(item: $engine.presentedSummary) { SummarySheet(summary: $0) }
        #if DEBUG
        .task {
            // Debug builds only: open a sheet on launch for screenshots.
            let args = ProcessInfo.processInfo.arguments
            try? await Task.sleep(for: .milliseconds(400))
            if args.contains("-showadd") { showAdd = true }
            if args.contains("-showdetail") { selected = engine.trackers.first?.id }
        }
        #endif
    }
}

/// White rounded card on the grey grouped background, like Apple's own apps.
struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// Section title with an optional trailing control, like Apple Health's summaries.
struct SectionHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.title3.weight(.bold))
            Spacer()
            trailing
        }
        .padding(.horizontal, 4)
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(_ title: String) { self.init(title: title) { EmptyView() } }
}
