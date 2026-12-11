import SwiftUI

/// Screen background. In dark mode (Nocturne) a soft violet glow sits behind the
/// top of the screen and slowly "breathes" (opacity 0.7 → 1 over 4.5 s), unless
/// Reduce Motion is on.
struct GlossBackground: View {
    /// Top of the glow ellipse relative to the top of the screen.
    var glowTop: CGFloat = -290

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bright = false

    var body: some View {
        ZStack(alignment: .top) {
            Theme.background
            if colorScheme == .dark {
                GeometryReader { geo in
                    Ellipse()
                        .fill(EllipticalGradient(colors: [Theme.glow, Theme.glow.opacity(0)],
                                                 center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5))
                        .frame(width: geo.size.width + 280, height: 620)
                        .position(x: geo.size.width / 2, y: glowTop + 310)
                }
                .opacity(reduceMotion ? 1 : (bright ? 1 : 0.7))
                .animation(reduceMotion ? nil : .easeInOut(duration: 2.25).repeatForever(autoreverses: true),
                           value: bright)
                .onAppear { bright = true }
                .allowsHitTesting(false)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}
