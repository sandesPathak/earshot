import SwiftUI

/// Tags on a past session ("alcohol", "window open"), so Trends can compare nights.
struct SessionTagsCard: View {
    let summaryID: SessionSummary.ID
    var engine = ListeningEngine.shared
    @State private var addingTag = false
    @State private var typedTag = ""

    var body: some View {
        if let summary = engine.summaries.first(where: { $0.id == summaryID }) {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader("Tags")
                Card {
                    VStack(alignment: .leading, spacing: 12) {
                        FlowLayout(spacing: 8) {
                            ForEach(SessionTags.merged(SessionTags.all, summary.tagList), id: \.self) { tag in
                                TagChip(title: tag, isOn: summary.hasTag(tag)) { toggle(tag, in: summary) }
                            }
                            TagChip(title: "Add your own", symbol: "plus", isOn: false) { addingTag = true }
                        }
                        Text("Tag what was different about this session. Trends compares tagged sessions with the rest.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .alert("Add a tag", isPresented: $addingTag) {
                TextField("Late coffee", text: $typedTag)
                Button("Add") { add(typedTag, to: summary) }
                Button("Cancel", role: .cancel) { typedTag = "" }
            }
        }
    }

    private func toggle(_ tag: String, in summary: SessionSummary) {
        let tags = summary.hasTag(tag)
            ? summary.tagList.filter { $0.caseInsensitiveCompare(tag) != .orderedSame }
            : summary.tagList + [tag]
        engine.setTags(tags, for: summary.id)
    }

    private func add(_ text: String, to summary: SessionSummary) {
        typedTag = ""
        guard let tag = SessionTags.clean(text) else { return }
        SessionTags.remember(tag)
        if !summary.hasTag(tag) { engine.setTags(summary.tagList + [tag], for: summary.id) }
    }
}

/// A rounded tag button, filled when it's on.
private struct TagChip: View {
    let title: String
    var symbol: String?
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol).font(.caption.weight(.bold)) }
                Text(title).font(.subheadline.weight(.semibold))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .foregroundStyle(isOn ? .white : Theme.accent)
            .background(isOn ? Theme.accent : Theme.accent.opacity(0.1), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Lays children out left to right, wrapping onto new lines, like tags in Mail or Reminders.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: rows.map(\.width).max() ?? 0, height: rows.last.map { $0.y + $0.height } ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
        var y: CGFloat = 0
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = rows[rows.count - 1].indices.isEmpty ? size.width : rows[rows.count - 1].width + spacing + size.width
            if needed > width, !rows[rows.count - 1].indices.isEmpty {
                let last = rows[rows.count - 1]
                rows.append(Row(y: last.y + last.height + spacing))
            }
            let current = rows.count - 1
            rows[current].width += (rows[current].indices.isEmpty ? 0 : spacing) + size.width
            rows[current].height = max(rows[current].height, size.height)
            rows[current].indices.append(index)
        }
        return rows
    }
}
