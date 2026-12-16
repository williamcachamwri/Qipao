import SwiftUI

/// 将十六进制颜色字面量拆解为独立可测试的 sRGB 归一化通道分量。
public struct SRGBComponents: Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public let alpha: Double

    public init(rgb: UInt32, alpha: Double = 1.0) {
        self.red = Double((rgb >> 16) & 0xff) / 255.0
        self.green = Double((rgb >> 8) & 0xff) / 255.0
        self.blue = Double(rgb & 0xff) / 255.0
        self.alpha = alpha
    }
}

extension Color {
    /// 在标准 sRGB 色彩空间下用十六进制整数构造颜色，避免默认色域偏移。
    public init(rgb: UInt32, alpha: Double = 1.0) {
        let c = SRGBComponents(rgb: rgb, alpha: alpha)
        self.init(.sRGB, red: c.red, green: c.green, blue: c.blue, opacity: c.alpha)
    }
}
