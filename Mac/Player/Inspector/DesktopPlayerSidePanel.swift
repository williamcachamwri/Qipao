import SwiftUI
import TelegramDesignSystem

/// 主窗口右侧歌词、评论与待播队列抽屉面板。
struct DesktopPlayerSidePanel: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var renderingSelection: DesktopInspector?

    let selection: DesktopInspector
    let isPresented: Bool

    var body: some View {
        surfacedPanel
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea(.container, edges: .top)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text(localized(selection.title)))
            .task(id: RenderingRequest(selection: selection, isPresented: isPresented)) {
                await updateRenderingSelection()
            }
    }

    @ViewBuilder private var surfacedPanel: some View {
        if isPresented || renderingSelection != nil {
            #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                crossfadingContent.background {
                    Color.clear.glassEffect(.regular, in: .rect(cornerRadius: 0))
                }
            } else {
                crossfadingContent.background {
                    Rectangle().fill(.ultraThinMaterial)
                }
            }
            #else
            crossfadingContent.background {
                Rectangle().fill(.ultraThinMaterial)
            }
            #endif
        } else {
            Color.clear
        }
    }

    private var crossfadingContent: some View {
        ZStack {
            if renderingSelection != nil {
                DesktopPlayerInspector(
                    kind: selection,
                    isActive: isPresented && renderingSelection == selection
                )
                .id(selection)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? nil : DesktopMainWindowMetrics.presentationAnimation, value: selection)
        .clipped()
    }

    private func updateRenderingSelection() async {
        guard isPresented else {
            if !reduceMotion {
                do {
                    try await Task.sleep(for: .seconds(DesktopMainWindowMetrics.presentationDuration))
                } catch {
                    return
                }
            }
            guard !Task.isCancelled else { return }
            commitRenderingSelection(nil)
            return
        }
        commitRenderingSelection(selection)
    }

    private func commitRenderingSelection(_ selection: DesktopInspector?) {
        guard renderingSelection != selection else { return }
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            renderingSelection = selection
        }
    }
}

private struct RenderingRequest: Hashable {
    let selection: DesktopInspector
    let isPresented: Bool
}

struct DesktopPlayerInspector: View {
    let kind: DesktopInspector
    var isActive = true

    var body: some View {
        Group {
            switch kind {
            case .lyrics:
                DesktopLyricsPane(isActive: isActive, allowsLyricBlur: true)
            case .comments:
                DesktopCommentsPane(presentation: .inspector)
            case .queue:
                DesktopQueuePane(presentation: .inspector)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
