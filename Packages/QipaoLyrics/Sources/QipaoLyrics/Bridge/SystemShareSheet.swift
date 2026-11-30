import SwiftUI
import Support

#if os(iOS)
    import UIKit

    struct SystemShareSheet: UIViewControllerRepresentable {
        let activityItems: [Any]
        var onComplete: ((Bool) -> Void)?

        init(
            activityItems: [Any],
            onComplete: ((Bool) -> Void)? = nil
        ) {
            self.activityItems = activityItems
            self.onComplete = onComplete
        }

        func makeUIViewController(
            context: Context
        ) -> UIActivityViewController {
            let viewController = UIActivityViewController(
                activityItems: activityItems,
                applicationActivities: nil
            )
            viewController.completionWithItemsHandler = {
                _, completed, _, _ in
                onComplete?(completed)
            }
            return viewController
        }

        func updateUIViewController(
            _ uiViewController: UIActivityViewController,
            context: Context
        ) {}
    }
#else
    import AppKit

    /// 桌面端系统分享菜单封装，打开原生服务列表且不在菜单弹出瞬间误报分享完成。
    struct SystemShareSheet: NSViewRepresentable {
        let activityItems: [Any]
        var onComplete: ((Bool) -> Void)?

        init(
            activityItems: [Any],
            onComplete: ((Bool) -> Void)? = nil
        ) {
            self.activityItems = activityItems
            self.onComplete = onComplete
        }

        func makeNSView(context: Context) -> NSView {
            let view = NSView()
            let picker = NSSharingServicePicker(items: activityItems)
            // 等待锚点视图挂载至窗口后再弹出系统分享选择器。
            DispatchQueue.main.async {
                picker.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
            }
            return view
        }

        func updateNSView(_ nsView: NSView, context: Context) {}
    }
#endif
