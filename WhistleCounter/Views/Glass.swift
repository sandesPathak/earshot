import SwiftUI

/// The glass look on every iOS version. iOS 26 and later draw Apple's Liquid Glass; earlier
/// versions (the owner's phone runs iOS 18) get a close imitation built from a blur material,
/// a light sheen, a bright rim and a soft shadow.
enum GlassStyle {
    /// `-legacyglass` forces the iOS 18 look, to check it on a newer simulator.
    static let forceLegacy = ProcessInfo.processInfo.arguments.contains("-legacyglass")
}

extension View {
    /// Puts the view on glass. `tint` colours the glass (for buttons); `interactive` makes
    /// Liquid Glass react to touches.
    func glass<S: InsettableShape>(in shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(GlassSurface(shape: shape, tint: tint, interactive: interactive))
    }
}

private struct GlassSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    let tint: Color?
    let interactive: Bool
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        // In Dark Mode the light rim and sheen are toned down, as Apple's own glass does.
        let light = colorScheme == .dark ? 0.35 : 1.0
        if #available(iOS 26, *), !GlassStyle.forceLegacy {
            content.glassEffect(liquidGlass, in: shape)
        } else {
            content
                .background {
                    ZStack {
                        shape.fill(.ultraThinMaterial)
                        if let tint { shape.fill(tint.opacity(0.82)) }
                        // Light falling on the top edge, like a pane of glass.
                        shape.fill(LinearGradient(colors: [.white.opacity((tint == nil ? 0.45 : 0.28) * light), .white.opacity(0.02)],
                                                  startPoint: .top, endPoint: .center))
                    }
                }
                .overlay {
                    shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.95 * light), .white.opacity(0.25 * light), .white.opacity(0.6 * light)],
                                                      startPoint: .topLeading, endPoint: .bottomTrailing),
                                       lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.07), radius: 18, y: 8)
        }
    }

    @available(iOS 26, *)
    private var liquidGlass: Glass {
        var glass = Glass.regular
        if let tint { glass = glass.tint(tint) }
        if interactive { glass = glass.interactive() }
        return glass
    }
}

extension View {
    /// A glass circle behind a toolbar icon on iOS 18. iOS 26 already draws one there.
    @ViewBuilder func toolbarGlass() -> some View {
        if #available(iOS 26, *), !GlassStyle.forceLegacy {
            self
        } else {
            self.frame(width: 38, height: 38).glass(in: Circle())
        }
    }
}

/// Soft colour behind the glass: glass needs something to blur. A fixed, calm palette of sky
/// blue, aqua and periwinkle, so the sound colours stay on the icons where they mean something.
/// While listening the aqua comes forward a little, a quiet sign the app is awake.
/// The base is the system's own grouped background, so Dark Mode and any future change Apple
/// makes to it carry through.
struct GlassBackdrop: View {
    var listening = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private static let base = Theme.background
    private static let sky = Color(hex: 0x7DB9FF)
    private static let aqua = Color(hex: 0x5FD4D0)
    private static let periwinkle = Color(hex: 0xA9B8FF)

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                Self.base
                blob(Self.sky, size: w * 1.1, opacity: 0.30).offset(x: -w * 0.35, y: -h * 0.32)
                blob(Self.aqua, size: w * 0.95, opacity: listening ? 0.34 : 0.18).offset(x: w * 0.45, y: -h * 0.02)
                blob(Self.periwinkle, size: w * 1.0, opacity: 0.26).offset(x: -w * 0.2, y: h * 0.4)
            }
            .frame(width: w, height: h)
        }
        .ignoresSafeArea()
        .animation(reduceMotion ? nil : .easeInOut(duration: 1.2), value: listening)
        .accessibilityHidden(true)
    }

    private func blob(_ color: Color, size: CGFloat, opacity: Double) -> some View {
        Circle()
            .fill(color.opacity(colorScheme == .dark ? opacity * 0.55 : opacity))
            .frame(width: size, height: size)
            .blur(radius: size * 0.22)
    }
}
