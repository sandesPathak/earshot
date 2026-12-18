import SwiftUI

/// "Yours" in the Add sound sheet: the sounds the user taught, and the tile to teach a new one.
struct TaughtSoundsGroup<Tile: View>: View {
    @Bindable var engine: ListeningEngine
    let columns: [GridItem]
    let tile: (CatalogSound) -> Tile
    /// Called after a new sound is saved (it's already being listened for).
    let onSaved: () -> Void

    @State private var library = TaughtSoundLibrary.shared
    /// One sheet slot for the group: two sheet modifiers on nested views clash in SwiftUI.
    @State private var presented: Presented?

    private enum Presented: String, Identifiable {
        case teach, demoCooker
        var id: String { rawValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Yours").font(.title3.weight(.bold))
            LazyVGrid(columns: columns, spacing: 10) {
                teachTile
                ForEach(library.sounds) { tile($0.catalogSound) }
            }
        }
        .sheet(item: $presented) { sheet in
            switch sheet {
            case .teach: TeachSoundSheet(engine: engine) { _ in onSaved() }
            case .demoCooker: LearnCookerSheet(engine: engine)
            }
        }
        #if DEBUG
        // Screenshot hooks: `-showadd -showteach <step>`, or `-showadd -showcooker` for Learn my cooker
        // (its own section sits below the fold of a Form, where launch-time tasks don't run).
        .task {
            // Wait for the Add sheet to finish appearing, or the second sheet is dropped.
            try? await Task.sleep(for: .milliseconds(1000))
            let args = ProcessInfo.processInfo.arguments
            if args.contains("-showteach") { presented = .teach }
            if args.contains("-showcooker") { presented = .demoCooker }
        }
        #endif
    }

    private var teachTile: some View {
        Button { presented = .teach } label: {
            VStack(spacing: 10) {
                Image(systemName: "waveform.badge.plus")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 44, height: 44)
                    .background(Theme.accent.opacity(0.14), in: Circle())
                Text("Teach a new sound")
                    .font(.footnote.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2, reservesSpace: true)
            }
            .padding(.vertical, 14).padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Theme.accent.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
        }
        .buttonStyle(.plain)
    }
}

/// In a taught sound's detail sheet: how well it was learned, rename, teach again, delete.
struct TaughtSoundSection: View {
    @Bindable var engine: ListeningEngine
    let soundID: String
    let onDeleted: () -> Void

    @State private var library = TaughtSoundLibrary.shared
    @State private var renaming = false
    @State private var newName = ""
    @State private var retraining = false
    @State private var confirmingDelete = false

    var body: some View {
        if let sound = library.sound(id: soundID) {
            Section {
                LabeledContent("Learned from", value: "\(sound.exampleCount) recordings")
                LabeledContent("Self-test", value: "\(sound.recognised) of \(sound.exampleCount) recognised")
                LabeledContent("Taught", value: sound.trainedAt.formatted(date: .abbreviated, time: .omitted))
                Button("Rename") {
                    newName = sound.name
                    renaming = true
                }
                Button("Teach it again") { retraining = true }
                Button("Delete this sound", role: .destructive) { confirmingDelete = true }
            } header: {
                Text("Your sound")
            } footer: {
                Text("Earshot recognises it on this phone from a fingerprint of your recordings, not the recordings themselves.")
            }
            .alert("Rename", isPresented: $renaming) {
                TextField("Name", text: $newName)
                Button("Cancel", role: .cancel) {}
                Button("Save") { try? library.rename(sound, to: newName, engine: engine) }
            }
            .confirmationDialog("Delete \(sound.name)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    library.delete(sound, engine: engine)
                    onDeleted()
                }
            } message: {
                Text("Earshot will stop listening for it and forget what it learned.")
            }
            .sheet(isPresented: $retraining) { TeachSoundSheet(engine: engine, retraining: sound) }
        }
    }
}
