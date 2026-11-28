import SwiftUI

struct DesktopNowPlayingGlassCapsule: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.glassEffect(
                .clear.interactive(),
                in: .capsule
            )
        } else {
            content
                .overlay {
                    Capsule()
                        .stroke(.white.opacity(0.32), lineWidth: 0.75)
                        .allowsHitTesting(false)
                }
        }
    }
}

struct DesktopNowPlayingCircularGlass: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .contentShape(.circle)
                .glassEffect(
                    .clear.interactive(),
                    in: .circle
                )
        } else {
            content
                .overlay {
                    Circle()
                        .stroke(.white.opacity(0.32), lineWidth: 0.75)
                        .allowsHitTesting(false)
                }
                .contentShape(.circle)
        }
    }
}
