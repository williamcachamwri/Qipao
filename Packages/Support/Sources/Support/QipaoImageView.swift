import SwiftUI

public extension Image {
    // 将跨平台解码图像桥接为视图图像
    init(qipao image: QipaoImage) {
        #if canImport(UIKit)
        self.init(uiImage: image)
        #else
        self.init(nsImage: image)
        #endif
    }
}
