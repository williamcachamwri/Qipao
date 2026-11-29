import SwiftUI

struct DesktopNowPlayingGlassCapsule: ViewModifier {
    @State private var isHovered = false

    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content
                .onHover { isHovered = $0 }
                .background(
                    .white.opacity(isHovered ? 0.11 : 0.0),
                    in: .capsule
                )
                .glassEffect(.clear, in: .capsule)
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
    @State private var isHovered = false

    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content
                .contentShape(.circle)
                .onHover { isHovered = $0 }
                .background(
                    .white.opacity(isHovered ? 0.11 : 0.0),
                    in: .circle
                )
                .glassEffect(.clear, in: .circle)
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
