import AppKit
import QipaoCore
import SwiftUI
import TelegramDesignSystem

/// 矢量会员徽标与点赞图标缓存库，按矢量键与目标像素尺寸静态栅格化复用。
enum QipaoNativeSVG {
    /// 评论作者普通会员胶囊矢量定义（24×14）。
    static let commentVIP = """
    <svg width="24" height="14" viewBox="0 0 24 14" fill="none" xmlns="http://www.w3.org/2000/svg">
      <path d="M0 7C0 3.13401 3.13401 0 7 0H17C20.866 0 24 3.13401 24 7C24 10.866 20.866 14 17 14H7C3.13401 14 0 10.866 0 7Z" fill="url(#vip_bg)"/>
      <path d="M8.76778 3.88892H10.9154L7.08225 9.39971C6.69551 9.98718 6.12043 10.2185 5.53191 10.0189C4.93599 9.81721 4.60709 9.27141 4.61112 8.55558C4.62033 6.87362 4.61216 5.57069 4.61216 3.88892H6.4648V7.39751C7.29925 6.27257 8.00483 5.0617 8.76778 3.88892Z" fill="#50F53D"/>
      <path d="M13.0865 10.1111H11.3384V3.90639H13.0872L13.0865 10.1111Z" fill="#50F53D"/>
      <path fill-rule="evenodd" clip-rule="evenodd" d="M13.9535 10.1111H15.7016L15.7023 8.72744H17.8952C19.163 8.72744 20.1941 7.6463 20.1941 6.31691C20.1941 4.98753 19.163 3.90639 17.8952 3.90639H13.9535V10.1111ZM15.7023 5.72027V6.91355H17.8952C18.2086 6.91355 18.4642 6.64626 18.4642 6.31691C18.4642 5.98756 18.2093 5.72027 17.8952 5.72027H15.7023Z" fill="#50F53D"/>
      <defs>
        <linearGradient id="vip_bg" x1="12" y1="14.8917" x2="12" y2="-1.05" gradientUnits="userSpaceOnUse">
          <stop stop-color="#012814"/>
          <stop offset="1" stop-color="#028441"/>
        </linearGradient>
      </defs>
    </svg>
    """

    /// 评论作者超级会员胶囊矢量定义（31×14）。
    static let commentSVIP = """
    <svg width="31" height="14" viewBox="0 0 31 14" fill="none" xmlns="http://www.w3.org/2000/svg">
      <path d="M0 7C0 3.13401 3.13401 0 7 0H23.1111C26.9771 0 30.1111 3.13401 30.1111 7C30.1111 10.866 26.9771 14 23.1111 14H7.00001C3.13401 14 0 10.866 0 7Z" fill="url(#svip_bg)"/>
      <path d="M6.08058 7.87295C5.0236 7.87295 4.16675 7.0246 4.16675 5.97806C4.16675 4.9316 5.0236 4.08325 6.08058 4.08325H9.65863L10.3059 5.58648H6.27566C6.05664 5.58648 5.8791 5.76224 5.8791 5.97908C5.8791 6.19592 6.05664 6.37176 6.27566 6.37176H8.39206C9.44905 6.37176 10.3059 7.22011 10.3059 8.26657C10.3059 9.31302 9.44905 10.1614 8.39206 10.1614H4.46267V8.64173H8.20529C8.41972 8.64173 8.59356 8.46968 8.59356 8.25739C8.59356 8.045 8.41972 7.87295 8.20529 7.87295H6.08058Z" fill="#250800"/>
      <path d="M19.3207 10.1615H17.5959V4.10032H19.3213L19.3207 10.1615Z" fill="#250800"/>
      <path fill-rule="evenodd" clip-rule="evenodd" d="M20.1761 10.1615H21.9009L21.9015 8.80978H24.0652C25.3161 8.80978 26.3334 7.75368 26.3334 6.45505C26.3334 5.15642 25.3161 4.10032 24.0652 4.10032H20.1761V10.1615ZM21.9015 5.87223V7.03787H24.0652C24.3744 7.03787 24.6266 6.77679 24.6266 6.45505C24.6266 6.13331 24.3751 5.87223 24.0652 5.87223H21.9015Z" fill="#250800"/>
      <path d="M10.2282 4.08381H11.9594L13.7537 8.21278L15.548 4.08381H17.2791L14.9653 9.40846C14.757 9.88768 14.2806 10.1982 13.7537 10.1982C13.2267 10.1982 12.7504 9.88768 12.5421 9.40846L10.2282 4.08381Z" fill="#250800"/>
      <defs>
        <linearGradient id="svip_bg" x1="10.9412" y1="-1.39948" x2="17.2261" y2="18.7036" gradientUnits="userSpaceOnUse">
          <stop stop-color="#FFD6A7"/>
          <stop offset="0.197141" stop-color="#FFCCBC"/>
          <stop offset="0.777125" stop-color="#FFFCE4"/>
          <stop offset="1" stop-color="#54DD00"/>
        </linearGradient>
      </defs>
    </svg>
    """

    /// 普通会员单色模板字标矢量定义（26×10）。
    static let vipWordmark = """
    <svg xmlns="http://www.w3.org/2000/svg" width="26" height="10" fill="none" viewBox="0 0 26 10">
      <path fill="#000000" d="M6.68 0h3.452l-6.16 8.857c-.622.944-1.546 1.316-2.492.995C.522 9.528-.006 8.65 0 7.5.015 4.797.002 2.703.002 0h2.977v5.639C4.32 3.83 5.454 1.885 6.68 0m6.941 10h-2.81V.028h2.811z"/>
      <path fill="#000000" fill-rule="evenodd" clip-rule="evenodd" d="M15.015 10h2.81V7.776h3.524c2.038 0 3.695-1.737 3.695-3.874S23.387.028 21.35.028h-6.334zm2.81-7.057v1.918h3.524c.504 0 .915-.43.915-.959 0-.53-.41-.959-.915-.959z"/>
    </svg>
    """

    /// 超级会员单色模板字标矢量定义（29×8）。
    static let svipWordmark = """
    <svg xmlns="http://www.w3.org/2000/svg" width="29" height="8" fill="none" viewBox="0 0 29 8">
      <path fill="#000000" d="M2.504 4.958C1.12 4.958 0 3.848 0 2.478 0 1.11 1.121 0 2.504 0h4.68l.848 1.967H2.759a.516.516 0 0 0-.519.513c0 .284.232.514.519.514h2.769c1.383 0 2.504 1.11 2.504 2.479S6.91 7.952 5.528 7.952H.388V5.964h4.896c.28 0 .507-.225.507-.503a.505.505 0 0 0-.507-.503zm17.321 2.994H17.57V.022h2.257z"/>
      <path fill="#000000" fill-rule="evenodd" clip-rule="evenodd" d="M20.945 7.952H23.2V6.184h2.831C27.67 6.184 29 4.802 29 3.103S27.67.023 26.032.023h-5.087zm2.257-5.612v1.525h2.83c.405 0 .735-.341.735-.762s-.329-.763-.735-.763z"/>
      <path fill="#000000" d="M7.93 0h2.265l2.347 5.403L14.89 0h2.265l-3.028 6.966A1.73 1.73 0 0 1 12.542 8c-.69 0-1.312-.406-1.585-1.033z"/>
    </svg>
    """

    /// 已点赞实心拇指矢量定义（20×20）。
    static let thumbUpSolid = """
    <svg xmlns="http://www.w3.org/2000/svg" width="20" height="20" fill="none" viewBox="0 0 20 20">
      <path fill="#000000" d="M11.347 2.925a1.65 1.65 0 0 1 .772 1.934q-.128.405-.302.86l-.434 1.132a.205.205 0 0 0 .195.28h3.761a2.16 2.16 0 0 1 2.13 2.527l-.845 4.874a3.326 3.326 0 0 1-3.277 2.76H3.718A1.21 1.21 0 0 1 2.5 16.089V8.876a1.21 1.21 0 0 1 1.218-1.203h2.787a.63.63 0 0 0 .561-.345l.261-.511.676-1.285L9.06 3.547a1.687 1.687 0 0 1 2.286-.622m-5.305 7.364a.62.62 0 0 0-.622.559l-.003.06v3.294c0 .342.28.618.625.618a.62.62 0 0 0 .622-.558l.003-.06v-3.295a.62.62 0 0 0-.625-.618"/>
    </svg>
    """

    /// 未点赞描边拇指矢量定义（20×20）。
    static let thumbUpOutline = """
    <svg xmlns="http://www.w3.org/2000/svg" width="20" height="20" fill="none" viewBox="0 0 20 20">
      <path fill="#000000" d="M6.042 10.417a.625.625 0 0 0-.625.625v3.333a.625.625 0 1 0 1.25 0v-3.333a.625.625 0 0 0-.625-.625"/>
      <path fill="#000000" fill-rule="evenodd" clip-rule="evenodd" d="M12.234 5.794a2.465 2.465 0 0 0-1.049-2.999 2.15 2.15 0 0 0-2.958.801L7.17 5.604l-.675 1.3-.244.481-.017.036a.63.63 0 0 1-.561.35H3.718c-.673 0-1.218.544-1.218 1.216v7.297c0 .672.545 1.216 1.218 1.216h9.63c1.618 0 3-1.18 3.276-2.791l.844-4.931q.032-.185.032-.373c0-1.204-.965-2.184-2.161-2.184h-3.345a.208.208 0 0 1-.194-.282zM9.333 4.18c.234-.41.787-.56 1.22-.306l.065.04c.457.309.648.906.447 1.437l-.541 1.427a1.25 1.25 0 0 0 1.169 1.693h3.646l.065.002a.925.925 0 0 1 .832 1.094l-.844 4.93-.018.095a2.085 2.085 0 0 1-2.027 1.658h-9.18a.417.417 0 0 1-.417-.417V9.437c0-.23.187-.417.417-.417h1.849c.508 0 .972-.291 1.192-.75l.3-.601.504-.979z"/>
    </svg>
    """

    @MainActor
    private static var vectorCache: [String: NSImage] = [:]

    @MainActor
    private static let rasterCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 64
        cache.totalCostLimit = 2 * 1024 * 1024
        return cache
    }()

    /// 获取只解析一次的原始矢量图像。
    @MainActor
    static func image(key: String, xml: String, isTemplate: Bool) -> NSImage? {
        if let existing = vectorCache[key] {
            return existing
        }
        guard let img = NSImage(data: Data(xml.utf8)) else {
            return nil
        }
        img.isTemplate = isTemplate
        vectorCache[key] = img
        return img
    }

    /// 按目标点尺寸与显示器倍率静态栅格化并缓存位图，避免滚动时重复遍历矢量路径。
    @MainActor
    static func rasterizedImage(
        key: String,
        xml: String,
        pointSize: NSSize,
        scale: CGFloat = 2.0,
        isTemplate: Bool
    ) -> NSImage? {
        let clampedScale = min(max(scale, 1.0), 3.0)
        let pixelW = max(1, Int((pointSize.width * clampedScale).rounded(.up)))
        let pixelH = max(1, Int((pointSize.height * clampedScale).rounded(.up)))
        let cacheKey = "\(key)@\(pixelW)x\(pixelH)t\(isTemplate ? 1 : 0)" as NSString
        if let cached = rasterCache.object(forKey: cacheKey) {
            return cached
        }
        guard let source = image(key: key, xml: xml, isTemplate: isTemplate) else {
            return nil
        }
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelW,
            pixelsHigh: pixelH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return source
        }
        rep.size = pointSize
        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = ctx
            ctx.imageInterpolation = .high
            source.draw(
                in: NSRect(origin: .zero, size: pointSize),
                from: .zero,
                operation: .sourceOver,
                fraction: 1.0
            )
        }
        NSGraphicsContext.restoreGraphicsState()

        let bitmapImage = NSImage(size: pointSize)
        bitmapImage.addRepresentation(rep)
        bitmapImage.isTemplate = isTemplate
        rasterCache.setObject(bitmapImage, forKey: cacheKey, cost: pixelW * pixelH * 4)
        return bitmapImage
    }
}

/// 评论区与回复作者昵称旁的官方会员胶囊徽标。
struct QipaoCommentVIPBadge: View, Equatable {
    @Environment(\.displayScale) private var displayScale

    let tier: QipaoVIPTier

    nonisolated static func == (lhs: QipaoCommentVIPBadge, rhs: QipaoCommentVIPBadge) -> Bool {
        lhs.tier == rhs.tier
    }

    var body: some View {
        switch tier {
        case .none:
            EmptyView()
        case .vip:
            if let img = QipaoNativeSVG.rasterizedImage(
                key: "commentVIP",
                xml: QipaoNativeSVG.commentVIP,
                pointSize: NSSize(width: 24, height: 14),
                scale: displayScale,
                isTemplate: false
            ) {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 24, height: 14)
                    .overlay {
                        Capsule()
                            .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
                            .allowsHitTesting(false)
                    }
                    .accessibilityLabel("VIP")
            }
        case .svip:
            if let img = QipaoNativeSVG.rasterizedImage(
                key: "commentSVIP",
                xml: QipaoNativeSVG.commentSVIP,
                pointSize: NSSize(width: 30.5, height: 14),
                scale: displayScale,
                isTemplate: false
            ) {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 30.5, height: 14)
                    .overlay {
                        Capsule()
                            .strokeBorder(Color.white.opacity(0.35), lineWidth: 0.5)
                            .allowsHitTesting(false)
                    }
                    .accessibilityLabel("SVIP")
            }
        }
    }
}

/// 曲目行内指示人工智能创作歌曲的紧凑微标。
struct QipaoTrackAIBadge: View, Equatable {
    var darkBackground: Bool = false

    var body: some View {
        Text("AI")
            .font(.system(size: 8.5, weight: .bold))
            .tracking(0.3)
            .foregroundStyle(darkBackground ? .white.opacity(0.76) : Color.secondary)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 4)
            .frame(height: 13.5)
            .background(
                darkBackground ? Color.white.opacity(0.14) : Color.primary.opacity(0.09),
                in: .rect(cornerRadius: 3, style: .continuous)
            )
            .accessibilityLabel(tr("AI 创作歌曲"))
    }
}

/// 空占位的原唱微标类型，保持曲目行整洁并兼容既有调用点。
struct QipaoTrackOriginalBadge: View, Equatable {
    var body: some View {
        EmptyView()
    }
}

/// 个人主页、侧边栏与音质菜单共用的渐变胶囊会员徽标。
struct QipaoProfileVIPBadge: View, Equatable {
    enum Size: Equatable {
        case compact   // 侧边栏与音质菜单紧凑尺寸
        case small     // 个人主页头部尺寸
        case normal    // 账号详情弹窗标准尺寸
    }

    @Environment(\.displayScale) private var displayScale

    private static let svipFillGradient = LinearGradient(
        stops: [
            .init(color: Color(rgb: 0xFFD6A7), location: 0.04),
            .init(color: Color(rgb: 0xFFCCBC), location: 0.24),
            .init(color: Color(rgb: 0xFFFCE4), location: 0.78),
            .init(color: Color(rgb: 0x54DD00), location: 1.00)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    private static let svipBorderGradient = LinearGradient(
        colors: [Color.white.opacity(0.62), Color.black.opacity(0.10)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    private static let vipFillGradient = LinearGradient(
        colors: [Color(rgb: 0x028441), Color(rgb: 0x012814)],
        startPoint: .top,
        endPoint: .bottom
    )

    private static let vipBorderGradient = LinearGradient(
        colors: [Color(rgb: 0x50F53D).opacity(0.46), Color.white.opacity(0.08)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    let tier: QipaoVIPTier
    var size: Size = .small

    nonisolated static func == (lhs: QipaoProfileVIPBadge, rhs: QipaoProfileVIPBadge) -> Bool {
        lhs.tier == rhs.tier && lhs.size == rhs.size
    }

    private var dimensions: (width: CGFloat, height: CGFloat, logoHeight: CGFloat) {
        switch (tier, size) {
        case (.svip, .compact): return (36, 14, 5.8)
        case (.svip, .small):   return (39, 16, 6.4)
        case (.svip, .normal):  return (48, 20, 8.0)
        case (_, .compact):     return (32, 14, 6.0)
        case (_, .small):       return (36.8, 16, 6.6)
        case (_, .normal):      return (46, 20, 8.2)
        }
    }

    var body: some View {
        if tier != .none {
            let dims = dimensions
            ZStack {
                if tier == .svip {
                    Capsule()
                        .fill(Self.svipFillGradient)
                        .overlay {
                            Capsule()
                                .strokeBorder(Self.svipBorderGradient, lineWidth: 0.6)
                        }

                    let logoWidth = (dims.logoHeight * (29.0 / 8.0)).rounded(.up)
                    if let glyph = QipaoNativeSVG.rasterizedImage(
                        key: "svipWordmark",
                        xml: QipaoNativeSVG.svipWordmark,
                        pointSize: NSSize(width: logoWidth, height: dims.logoHeight),
                        scale: displayScale,
                        isTemplate: true
                    ) {
                        Image(nsImage: glyph)
                            .resizable()
                            .renderingMode(.template)
                            .scaledToFit()
                            .frame(height: dims.logoHeight)
                            .foregroundStyle(Color(rgb: 0x250800))
                    }
                } else {
                    Capsule()
                        .fill(Self.vipFillGradient)
                        .overlay {
                            Capsule()
                                .strokeBorder(Self.vipBorderGradient, lineWidth: 0.6)
                        }

                    let logoWidth = (dims.logoHeight * (26.0 / 10.0)).rounded(.up)
                    if let glyph = QipaoNativeSVG.rasterizedImage(
                        key: "vipWordmark",
                        xml: QipaoNativeSVG.vipWordmark,
                        pointSize: NSSize(width: logoWidth, height: dims.logoHeight),
                        scale: displayScale,
                        isTemplate: true
                    ) {
                        Image(nsImage: glyph)
                            .resizable()
                            .renderingMode(.template)
                            .scaledToFit()
                            .frame(height: dims.logoHeight)
                            .foregroundStyle(Color(rgb: 0x50F53D))
                    }
                }
            }
            .frame(width: dims.width, height: dims.height)
            .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
            .accessibilityLabel(tr(tier == .svip ? "超级会员 SVIP" : "会员 VIP"))
        }
    }
}

/// 曲目列表行内的翠绿边框会员专享微标。
struct QipaoTrackVIPBadge: View, Equatable {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale

    private static let darkBorderGradient = LinearGradient(
        colors: [
            Color(rgb: 0x0DF283).opacity(0.42),
            Color(rgb: 0x0DF283).opacity(0.14)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    private static let lightBorderGradient = LinearGradient(
        colors: [
            Color(rgb: 0x0DF283).opacity(0.34),
            Color(rgb: 0x0DF283).opacity(0.14)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    nonisolated static func == (lhs: QipaoTrackVIPBadge, rhs: QipaoTrackVIPBadge) -> Bool {
        true
    }

    var body: some View {
        let isDark = colorScheme == .dark
        HStack(spacing: 0) {
            if let glyph = QipaoNativeSVG.rasterizedImage(
                key: "vipWordmark",
                xml: QipaoNativeSVG.vipWordmark,
                pointSize: NSSize(width: 17, height: 6.5),
                scale: displayScale,
                isTemplate: true
            ) {
                Image(nsImage: glyph)
                    .resizable()
                    .renderingMode(.template)
                    .scaledToFit()
                    .frame(height: 6.5)
                    .foregroundStyle(isDark ? Color(rgb: 0x0DF283) : Color(rgb: 0x027A3C))
            }
        }
        .padding(.horizontal, 4.5)
        .frame(height: 15)
        .background(Color(rgb: 0x028441).opacity(isDark ? 0.22 : 0.14), in: .rect(cornerRadius: 4, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(
                    isDark ? Self.darkBorderGradient : Self.lightBorderGradient,
                    lineWidth: 0.55
                )
        }
        .accessibilityLabel(tr("VIP 专享"))
    }
}

/// 评论点赞实心与描边拇指图标视图。
struct QipaoThumbUpIcon: View, Equatable {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale

    let isDigged: Bool
    var side: CGFloat = 15

    nonisolated static func == (lhs: QipaoThumbUpIcon, rhs: QipaoThumbUpIcon) -> Bool {
        lhs.isDigged == rhs.isDigged && lhs.side == rhs.side
    }

    var body: some View {
        let key = isDigged ? "thumbUpSolid" : "thumbUpOutline"
        let xml = isDigged ? QipaoNativeSVG.thumbUpSolid : QipaoNativeSVG.thumbUpOutline
        Group {
            if let img = QipaoNativeSVG.rasterizedImage(
                key: key,
                xml: xml,
                pointSize: NSSize(width: side, height: side),
                scale: displayScale,
                isTemplate: true
            ) {
                Image(nsImage: img)
                    .resizable()
                    .renderingMode(.template)
                    .frame(width: side, height: side)
            } else {
                Image(systemName: isDigged ? "hand.thumbsup.fill" : "hand.thumbsup")
                    .font(.system(size: side * 0.8))
            }
        }
        .scaleEffect(isDigged && !reduceMotion ? 1.04 : 1.0)
        .animation(QipaoGlassMotion.resolve(QipaoGlassMotion.pressSpring, reduceMotion: reduceMotion), value: isDigged)
    }
}
