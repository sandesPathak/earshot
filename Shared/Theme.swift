import SwiftUI

/// Clean and light, like Apple's own apps: grouped grey background, white cards,
/// and colour only where it means something (each sound group has an Apple system colour).
enum Theme {
    static let background = Color(uiColor: .systemGroupedBackground)
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
    static let listening = Color(hex: 0x34C759)
    static let accent = Color(hex: 0x007AFF)
    static let alarm = Color(hex: 0xFF3B30)

    /// Numbers use the rounded face, like Apple's Fitness and Clock apps.
    static func number(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// Ring of one segment per expected event; filled segments take the sound's colour.
/// The next one fills with `liveFill` (0...1) as a sound builds toward counting.
struct CountRing: View {
    let count: Int
    let target: Int
    var tint: Color
    var liveFill: Double = 0
    var lineWidth: CGFloat = 10
    var emptyColor: Color = .primary.opacity(0.08)

    var body: some View {
        let segments = max(target, 1)
        let gap = segments == 1 ? 0 : min(0.035, 0.3 / Double(segments))
        let span = 1.0 / Double(segments)
        ZStack {
            ForEach(0..<segments, id: \.self) { index in
                let start = Double(index) * span + gap / 2
                let end = Double(index + 1) * span - gap / 2
                arc(start, end, emptyColor)
                if index < count {
                    arc(start, end, tint)
                } else if index == count && liveFill > 0.02 {
                    arc(start, start + (end - start) * min(liveFill, 1), tint.opacity(0.45))
                }
            }
        }
        .rotationEffect(.degrees(-90))
        .padding(lineWidth / 2)
    }

    private func arc(_ from: Double, _ to: Double, _ color: Color) -> some View {
        Circle().trim(from: from, to: to)
            .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
    }
}

/// A sound's symbol in a soft circle of its colour.
struct SoundIcon: View {
    let symbol: String
    let tint: UInt32
    var size: CGFloat = 36

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(Color(hex: tint))
            .frame(width: size, height: size)
            .background(Color(hex: tint).opacity(0.14), in: Circle())
            .accessibilityHidden(true)
    }
}
