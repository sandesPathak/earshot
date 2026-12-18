import SwiftUI

/// "Not listening" in a summary: the times Earshot couldn't hear, and why, so a quiet
/// stretch is never mistaken for nothing happening. Hidden when there were none.
struct SummaryGapsSection: View {
    let gaps: [ListeningGap]

    var body: some View {
        if !gaps.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader("Not listening")
                Card(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(gaps.enumerated()), id: \.element.id) { index, gap in
                            if index > 0 { Divider().padding(.leading, 64) }
                            row(gap)
                        }
                    }
                }
            }
        }
    }

    private func row(_ gap: ListeningGap) -> some View {
        HStack(spacing: 12) {
            SoundIcon(symbol: "mic.slash.fill", tint: 0x8E8E93, size: 34)
            Text(gap.line()).font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 11)
        .padding(.horizontal, 16)
    }
}
