import SwiftUI

struct DesktopNowPlayingGlassCapsule: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content.glassEffect(
                .clear.interactive(),
                in: .capsule
            )
        } else {
            fallbackCapsule(content)
        }
        #else
        fallbackCapsule(content)
        #endif
    }

    private func fallbackCapsule(_ content: Content) -> some View {
        content
            .overlay {
                Capsule()
                    .stroke(.white.opacity(0.32), lineWidth: 0.75)
                    .allowsHitTesting(false)
            }
    }
}

struct DesktopNowPlayingCircularGlass: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content
                .contentShape(.circle)
                .glassEffect(
                    .clear.interactive(),
                    in: .circle
                )
        } else {
            fallbackCircle(content)
        }
        #else
        fallbackCircle(content)
        #endif
    }

    private func fallbackCircle(_ content: Content) -> some View {
        content
            .overlay {
                Circle()
                    .stroke(.white.opacity(0.32), lineWidth: 0.75)
                    .allowsHitTesting(false)
            }
            .contentShape(.circle)
    }
}
