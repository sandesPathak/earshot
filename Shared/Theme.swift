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

/// Ring of one segment per expected event, like the cooker's whistles. Done segments fill with
/// the sound's colour in a light gradient with a soft glow; the next one fills with `liveFill`
/// (0...1) as a sound builds toward counting. A full ring glows a little brighter.
struct CountRing: View {
    let count: Int
    let target: Int
    var tint: Color
    var liveFill: Double = 0
    var lineWidth: CGFloat = 10
    var emptyColor: Color = .primary.opacity(0.08)

    var body: some View {
        let segments = max(target, 1)
        // Gaps scale with the line so round caps never touch, however many segments there are.
        let gap = segments == 1 ? 0 : min(0.06, max(0.02, Double(lineWidth) / 220 + 0.012))
        let span = 1.0 / Double(segments)
        let done = count >= target
        ZStack {
            ForEach(0..<segments, id: \.self) { index in
                let start = Double(index) * span + gap / 2
                let end = Double(index + 1) * span - gap / 2
                arc(start, end, AnyShapeStyle(emptyColor))
                if index < count {
                    arc(start, end, AnyShapeStyle(fill))
                        .shadow(color: tint.opacity(done ? 0.55 : 0.3), radius: lineWidth * (done ? 0.6 : 0.35))
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                } else if index == count && liveFill > 0.02 {
                    arc(start, start + (end - start) * min(liveFill, 1), AnyShapeStyle(tint.opacity(0.45)))
                }
            }
        }
        .rotationEffect(.degrees(-90))
        .padding(lineWidth / 2)
        .animation(.snappy(duration: 0.4), value: count)
        .animation(.easeOut(duration: 0.25), value: liveFill)
    }

    private var fill: LinearGradient {
        LinearGradient(colors: [tint.mix(with: .white, by: 0.25), tint], startPoint: .top, endPoint: .bottom)
    }

    private func arc(_ from: Double, _ to: Double, _ style: AnyShapeStyle) -> some View {
        Circle().trim(from: from, to: to)
            .stroke(style, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
    }
}

/// A rounded bar showing how full something is: a soft track, and a fill in the given colour
/// with a light top edge and a faint glow, so it matches the glass cards.
struct Meter: View {
    /// 0...1
    let value: Double
    var tint: Color = Theme.accent
    var height: CGFloat = 8
    /// Off for meters that update many times a second, where animation would lag behind.
    var animated = true

    var body: some View {
        GeometryReader { geo in
            let fraction = min(max(value, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.07))
                if fraction > 0 {
                    Capsule()
                        .fill(LinearGradient(colors: [tint.mix(with: .white, by: 0.2), tint],
                                             startPoint: .leading, endPoint: .trailing))
                        .overlay(alignment: .top) {
                            Capsule().fill(.white.opacity(0.35))
                                .frame(height: max(1, height * 0.3))
                                .padding(.horizontal, height * 0.4)
                                .padding(.top, height * 0.12)
                        }
                        .frame(width: max(height, geo.size.width * fraction))
                        .shadow(color: tint.opacity(0.3), radius: height * 0.5, y: 1)
                }
            }
        }
        .frame(height: height)
        .animation(animated ? .snappy(duration: 0.35) : nil, value: value)
    }
}

/// A countdown as a bar that empties, for the low-flame timer and recording limits.
struct CountdownMeter: View {
    let start: Date
    let end: Date
    var tint: Color = Theme.accent
    var height: CGFloat = 6
    /// True: the bar empties as time runs out. False: it fills up.
    var empties = true

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let total = max(end.timeIntervalSince(start), 1)
            let gone = min(max(context.date.timeIntervalSince(start) / total, 0), 1)
            Meter(value: empties ? 1 - gone : gone, tint: tint, height: height)
        }
        .accessibilityHidden(true)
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
