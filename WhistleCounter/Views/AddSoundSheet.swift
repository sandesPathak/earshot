import SwiftUI

/// Pick a sound to listen for: the common ones as tiles, and every sound the phone knows by search.
struct AddSoundSheet: View {
    @Bindable var engine: ListeningEngine
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 10)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if search.isEmpty {
                        TaughtSoundsGroup(engine: engine, columns: columns, tile: { tile($0) }, onSaved: { dismiss() })
                        ForEach(SoundCatalog.groups, id: \.self) { group in
                            VStack(alignment: .leading, spacing: 10) {
                                Text(group).font(.title3.weight(.bold))
                                LazyVGrid(columns: columns, spacing: 10) {
                                    ForEach(SoundCatalog.featured.filter { $0.group == group }) { tile($0) }
                                }
                            }
                        }
                        Text("Search to find any of the \(engine.knownLabels.count) sounds this phone can recognise.")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else {
                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(results) { tile($0) }
                        }
                        if results.isEmpty {
                            Text("No sound called “\(search)”. Try a simpler word, like bell or water.")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(20)
            }
            .background(Theme.background)
            .navigationTitle("Listen for")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, prompt: "Doorbell, kettle, dog…")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
        }
    }

    private var results: [CatalogSound] {
        let featured = SoundCatalog.featured.filter { $0.name.localizedCaseInsensitiveContains(search) }
        let covered = Set(SoundCatalog.featured.flatMap(\.labels))
        let others = engine.knownLabels
            .filter { !covered.contains($0) && $0.replacingOccurrences(of: "_", with: " ").localizedCaseInsensitiveContains(search) }
            .map { SoundCatalog.sound(id: SoundCatalog.customID(for: $0)) }
        return featured + others
    }

    private func tile(_ sound: CatalogSound) -> some View {
        let tracked = engine.trackedSoundIDs.contains(sound.id)
        return Button {
            if !tracked { engine.addTracker(sound) }
            dismiss()
        } label: {
            VStack(spacing: 10) {
                SoundIcon(symbol: sound.symbol, tint: sound.tint, size: 44)
                Text(sound.name)
                    .font(.footnote.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2, reservesSpace: true)
            }
            .padding(.vertical, 14).padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color(hex: sound.tint), lineWidth: tracked ? 2 : 0))
            .overlay(alignment: .topTrailing) {
                if tracked {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color(hex: sound.tint)).padding(8)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tracked ? "\(sound.name), already listening" : "Listen for \(sound.name)")
    }
}
