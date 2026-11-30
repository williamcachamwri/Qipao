import CoreGraphics
import Foundation
import ImageIO

// 跨平台统一图像类型别名与硬件降采样工具
#if canImport(UIKit)
    import UIKit

    public typealias QipaoImage = UIImage

    extension QipaoImage {
        // 提取底层位图句柄
        public var coreImage: CGImage? { cgImage }

        // 按指定质量编码为压缩图片数据
        public func encodedJpeg(_ quality: CGFloat) -> Data? {
            jpegData(compressionQuality: quality)
        }
    }
#else
    import AppKit

    public typealias QipaoImage = NSImage

    extension QipaoImage {
        // 按原始像素尺寸包装位图避免二次缩放
        public convenience init(cgImage: CGImage) {
            self.init(cgImage: cgImage,
                      size: NSSize(width: cgImage.width, height: cgImage.height))
        }

        // 提取底层位图句柄
        public var coreImage: CGImage? {
            var rect = NSRect.zero
            return cgImage(forProposedRect: &rect, context: nil, hints: nil)
        }

        // 按指定质量编码为压缩图片数据
        public func encodedJpeg(_ quality: CGFloat) -> Data? {
            guard let tiff = tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) else { return nil }
            return bitmap.representation(using: .jpeg, properties: [.compressionFactor: quality])
        }
    }
#endif

public extension QipaoImage {
    // 计算位图真实内存字节开销（宽 × 高 × 4）
    var pixelByteCost: Int {
        if let cg = coreImage {
            return max(cg.width * cg.height * 4, 1024)
        }
        return max(Int(size.width * size.height * 4), 1024)
    }

    // 使用系统图像框架在后台按目标像素边长直接降采样文件
    nonisolated static func downsampledCGImage(fromFileURL url: URL, maxPixelSize: Int) -> CGImage? {
        let clamped = max(32, maxPixelSize)
        let srcOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let src = CGImageSourceCreateWithURL(url as CFURL, srcOpts as CFDictionary) else {
            return nil
        }
        let thumbOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: clamped
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary)
    }

    // 使用系统图像框架在后台按目标像素边长直接降采样内存数据
    nonisolated static func downsampledCGImage(fromData data: Data, maxPixelSize: Int) -> CGImage? {
        let clamped = max(32, maxPixelSize)
        let srcOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let src = CGImageSourceCreateWithData(data as CFData, srcOpts as CFDictionary) else {
            return nil
        }
        let thumbOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: clamped
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary)
    }

    // 从本地文件同步生成降采样图像
    static func downsampled(fromFileURL url: URL, maxPixelSize: Int) -> QipaoImage? {
        guard let cg = downsampledCGImage(fromFileURL: url, maxPixelSize: maxPixelSize) else { return nil }
        return QipaoImage(cgImage: cg)
    }

    // 从内存数据同步生成降采样图像
    static func downsampled(fromData data: Data, maxPixelSize: Int) -> QipaoImage? {
        guard let cg = downsampledCGImage(fromData: data, maxPixelSize: maxPixelSize) else { return nil }
        return QipaoImage(cgImage: cg)
    }
}

// 跨平台歌词排版字体类型别名
#if canImport(UIKit)
    public typealias QipaoFont = UIFont
#else
    public typealias QipaoFont = NSFont
#endif

public extension QipaoFont {
    // 统一计算歌词排版基准行高
    var qipaoLineHeight: CGFloat {
        #if canImport(UIKit)
        lineHeight
        #else
        ascender - descender + leading
        #endif
    }
}
