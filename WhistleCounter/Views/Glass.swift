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

    func body(content: Content) -> some View {
        if #available(iOS 26, *), !GlassStyle.forceLegacy {
            content.glassEffect(liquidGlass, in: shape)
        } else {
            content
                .background {
                    ZStack {
                        shape.fill(.ultraThinMaterial)
                        if let tint { shape.fill(tint.opacity(0.82)) }
                        // Light falling on the top edge, like a pane of glass.
                        shape.fill(LinearGradient(colors: [.white.opacity(tint == nil ? 0.45 : 0.28), .white.opacity(0.02)],
                                                  startPoint: .top, endPoint: .center))
                    }
                }
                .overlay {
                    shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.95), .white.opacity(0.25), .white.opacity(0.6)],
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

/// Soft colour behind the glass: glass needs something to blur. The blobs drift toward the
/// colours of what's being heard, so the whole screen hints at the room.
struct GlassBackdrop: View {
    var tints: [Color] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let base = Color(hex: 0xEEF1F7)
    private static let defaults = [Theme.accent, Color(hex: 0x5AC8FA), Color(hex: 0xAF52DE)]

    var body: some View {
        let colors = (tints + Self.defaults).prefix(3).map { $0 }
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                Self.base
                blob(colors[0], size: w * 1.1).offset(x: -w * 0.35, y: -h * 0.32)
                blob(colors[1], size: w * 0.9).offset(x: w * 0.42, y: -h * 0.05)
                blob(colors[2], size: w * 1.0).offset(x: -w * 0.15, y: h * 0.38)
            }
            .frame(width: w, height: h)
        }
        .ignoresSafeArea()
        .animation(reduceMotion ? nil : .easeInOut(duration: 1.6), value: colors.map(\.description))
        .accessibilityHidden(true)
    }

    private func blob(_ color: Color, size: CGFloat) -> some View {
        Circle()
            .fill(color.opacity(0.32))
            .frame(width: size, height: size)
            .blur(radius: size * 0.22)
    }
}
