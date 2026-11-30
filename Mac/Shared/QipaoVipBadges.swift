import AppKit
import QipaoCore
import SwiftUI
import TelegramDesignSystem

/// Official Qipao (`汽水音乐`) vector SVGs and VIP / SVIP badges extracted verbatim
/// from `packages/renderers/main/src/main.ts` (`CommentVipLogoUrl`, `CommentSvipLogoUrl`, `VipLogoSvg`, `SvipLogoSvg`, `ThumbUpSolidSvg`, `ThumbUpOutlineSvg`).
enum QipaoNativeSVG {
    /// `24×14` comment author VIP pill (`#012814 -> #028441` capsule + `#50F53D` VIP mark).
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

    /// `31×14` comment author SVIP pill (`#FFD6A7 -> #FFCCBC -> #FFFCE4 -> #54DD00` capsule + `#250800` SVIP mark).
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

    /// `26×10` template `VipLogoSvg` glyph (`main.ts:23306`).
    static let vipWordmark = """
    <svg xmlns="http://www.w3.org/2000/svg" width="26" height="10" fill="none" viewBox="0 0 26 10">
      <path fill="#000000" d="M6.68 0h3.452l-6.16 8.857c-.622.944-1.546 1.316-2.492.995C.522 9.528-.006 8.65 0 7.5.015 4.797.002 2.703.002 0h2.977v5.639C4.32 3.83 5.454 1.885 6.68 0m6.941 10h-2.81V.028h2.811z"/>
      <path fill="#000000" fill-rule="evenodd" clip-rule="evenodd" d="M15.015 10h2.81V7.776h3.524c2.038 0 3.695-1.737 3.695-3.874S23.387.028 21.35.028h-6.334zm2.81-7.057v1.918h3.524c.504 0 .915-.43.915-.959 0-.53-.41-.959-.915-.959z"/>
    </svg>
    """

    /// `29×8` template `SvipLogoSvg` glyph (`main.ts:23310`).
    static let svipWordmark = """
    <svg xmlns="http://www.w3.org/2000/svg" width="29" height="8" fill="none" viewBox="0 0 29 8">
      <path fill="#000000" d="M2.504 4.958C1.12 4.958 0 3.848 0 2.478 0 1.11 1.121 0 2.504 0h4.68l.848 1.967H2.759a.516.516 0 0 0-.519.513c0 .284.232.514.519.514h2.769c1.383 0 2.504 1.11 2.504 2.479S6.91 7.952 5.528 7.952H.388V5.964h4.896c.28 0 .507-.225.507-.503a.505.505 0 0 0-.507-.503zm17.321 2.994H17.57V.022h2.257z"/>
      <path fill="#000000" fill-rule="evenodd" clip-rule="evenodd" d="M20.945 7.952H23.2V6.184h2.831C27.67 6.184 29 4.802 29 3.103S27.67.023 26.032.023h-5.087zm2.257-5.612v1.525h2.83c.405 0 .735-.341.735-.762s-.329-.763-.735-.763z"/>
      <path fill="#000000" d="M7.93 0h2.265l2.347 5.403L14.89 0h2.265l-3.028 6.966A1.73 1.73 0 0 1 12.542 8c-.69 0-1.312-.406-1.585-1.033z"/>
    </svg>
    """

    /// `20×20` `ThumbUpSolidSvg` (`main.ts:28406`).
    static let thumbUpSolid = """
    <svg xmlns="http://www.w3.org/2000/svg" width="20" height="20" fill="none" viewBox="0 0 20 20">
      <path fill="#000000" d="M11.347 2.925a1.65 1.65 0 0 1 .772 1.934q-.128.405-.302.86l-.434 1.132a.205.205 0 0 0 .195.28h3.761a2.16 2.16 0 0 1 2.13 2.527l-.845 4.874a3.326 3.326 0 0 1-3.277 2.76H3.718A1.21 1.21 0 0 1 2.5 16.089V8.876a1.21 1.21 0 0 1 1.218-1.203h2.787a.63.63 0 0 0 .561-.345l.261-.511.676-1.285L9.06 3.547a1.687 1.687 0 0 1 2.286-.622m-5.305 7.364a.62.62 0 0 0-.622.559l-.003.06v3.294c0 .342.28.618.625.618a.62.62 0 0 0 .622-.558l.003-.06v-3.295a.62.62 0 0 0-.625-.618"/>
    </svg>
    """

    /// `20×20` `ThumbUpOutlineSvg` (`main.ts:28410`).
    static let thumbUpOutline = """
    <svg xmlns="http://www.w3.org/2000/svg" width="20" height="20" fill="none" viewBox="0 0 20 20">
      <path fill="#000000" d="M6.042 10.417a.625.625 0 0 0-.625.625v3.333a.625.625 0 1 0 1.25 0v-3.333a.625.625 0 0 0-.625-.625"/>
      <path fill="#000000" fill-rule="evenodd" clip-rule="evenodd" d="M12.234 5.794a2.465 2.465 0 0 0-1.049-2.999 2.15 2.15 0 0 0-2.958.801L7.17 5.604l-.675 1.3-.244.481-.017.036a.63.63 0 0 1-.561.35H3.718c-.673 0-1.218.544-1.218 1.216v7.297c0 .672.545 1.216 1.218 1.216h9.63c1.618 0 3-1.18 3.276-2.791l.844-4.931q.032-.185.032-.373c0-1.204-.965-2.184-2.161-2.184h-3.345a.208.208 0 0 1-.194-.282zM9.333 4.18c.234-.41.787-.56 1.22-.306l.065.04c.457.309.648.906.447 1.437l-.541 1.427a1.25 1.25 0 0 0 1.169 1.693h3.646l.065.002a.925.925 0 0 1 .832 1.094l-.844 4.93-.018.095a2.085 2.085 0 0 1-2.027 1.658h-9.18a.417.417 0 0 1-.417-.417V9.437c0-.23.187-.417.417-.417h1.849c.508 0 .972-.291 1.192-.75l.3-.601.504-.979z"/>
    </svg>
    """

    @MainActor
    private static var cache: [String: NSImage] = [:]

    @MainActor
    static func image(key: String, xml: String, isTemplate: Bool) -> NSImage? {
        if let existing = cache[key] {
            return existing
        }
        guard let img = NSImage(data: Data(xml.utf8)) else {
            return nil
        }
        img.isTemplate = isTemplate
        cache[key] = img
        return img
    }
}

/// Official Qipao `CommentVipBadge` (`24×14` VIP / `30.5×14` SVIP) rendered next to comment & reply authors.
struct QipaoCommentVIPBadge: View, Equatable {
    let tier: QipaoVIPTier

    var body: some View {
        switch tier {
        case .none:
            EmptyView()
        case .vip:
            if let img = QipaoNativeSVG.image(key: "commentVIP", xml: QipaoNativeSVG.commentVIP, isTemplate: false) {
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
            if let img = QipaoNativeSVG.image(key: "commentSVIP", xml: QipaoNativeSVG.commentSVIP, isTemplate: false) {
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

/// Official Qipao `TopbarAiSongBadge` / `TrackBadges` AI creation badge (`AI 创作`).
struct QipaoTrackAIBadge: View {
    @Environment(\.colorScheme) private var colorScheme
    var darkBackground: Bool = false

    var body: some View {
        let isDarkSurface = darkBackground || colorScheme == .dark
        HStack(spacing: 2.5) {
            Image(systemName: "sparkles")
                .font(.system(size: 8.5, weight: .bold))
            Text(tr("AI 创作"))
                .font(.system(size: 9.5, weight: .bold))
        }
        .foregroundStyle(isDarkSurface ? Color(red: 0.31, green: 0.96, blue: 0.56) : Color(red: 0.02, green: 0.52, blue: 0.27))
        .padding(.horizontal, 5.5)
        .padding(.vertical, 1.5)
        .background(
            Color(red: 0.31, green: 0.96, blue: 0.56).opacity(isDarkSurface ? 0.16 : 0.13),
            in: .capsule
        )
        .overlay {
            Capsule()
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color(red: 0.31, green: 0.96, blue: 0.56).opacity(0.45),
                            Color(red: 0.31, green: 0.96, blue: 0.56).opacity(0.18)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.65
                )
        }
        .accessibilityLabel(tr("AI 创作歌曲"))
    }
}

/// Official Qipao `TrackBadges` `原唱` pill (`label_info.is_original`).
struct QipaoTrackOriginalBadge: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        Text(tr("原唱"))
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(isDark ? Color(red: 0.31, green: 0.96, blue: 0.56) : Color(red: 0.02, green: 0.52, blue: 0.27))
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(
                Color(red: 0.31, green: 0.96, blue: 0.56).opacity(isDark ? 0.15 : 0.13),
                in: .rect(cornerRadius: 4, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(Color(red: 0.31, green: 0.96, blue: 0.56).opacity(0.32), lineWidth: 0.55)
            }
            .accessibilityLabel(tr("原唱"))
    }
}

/// Official Qipao profile / sidebar / quality `VipBadge` (`[data-v-b395b691]` / `[data-v-f7848ae5]`)
/// with exact Qipao emerald (`#012814 -> #028441`, `#00E041`) and gold-lime SVIP (`#FFD6A7 -> #FFCCBC -> #FFFCE4 -> #54DD00`, `#250800`) gradients.
struct QipaoProfileVIPBadge: View {
    enum Size {
        case compact   // 34 × 14 (sidebar / quality menu)
        case small     // 37 × 16 (Me header)
        case normal    // 46 × 20 (Account sheet)
    }

    let tier: QipaoVIPTier
    var size: Size = .small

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
                        .fill(
                            LinearGradient(
                                stops: [
                                    .init(color: Color(rgb: 0xFFD6A7), location: 0.04),
                                    .init(color: Color(rgb: 0xFFCCBC), location: 0.24),
                                    .init(color: Color(rgb: 0xFFFCE4), location: 0.78),
                                    .init(color: Color(rgb: 0x54DD00), location: 1.00)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay {
                            Capsule()
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [Color.white.opacity(0.62), Color.white.opacity(0.14)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: 0.6
                                )
                        }

                    if let glyph = QipaoNativeSVG.image(key: "svipWordmark", xml: QipaoNativeSVG.svipWordmark, isTemplate: true) {
                        Image(nsImage: glyph)
                            .resizable()
                            .renderingMode(.template)
                            .scaledToFit()
                            .frame(height: dims.logoHeight)
                            .foregroundStyle(Color(rgb: 0x250800))
                    }
                } else {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [Color(rgb: 0x028441), Color(rgb: 0x012814)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay {
                            Capsule()
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [Color(rgb: 0x50F53D).opacity(0.46), Color.white.opacity(0.08)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: 0.6
                                )
                        }

                    if let glyph = QipaoNativeSVG.image(key: "vipWordmark", xml: QipaoNativeSVG.vipWordmark, isTemplate: true) {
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

/// Official Qipao track-row VIP tag (`[data-v-80668455]` + `VipLogoSvg` `#0DF283`).
struct QipaoTrackVIPBadge: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        HStack(spacing: 0) {
            if let glyph = QipaoNativeSVG.image(key: "vipWordmark", xml: QipaoNativeSVG.vipWordmark, isTemplate: true) {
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
                    LinearGradient(
                        colors: [
                            Color(rgb: 0x0DF283).opacity(isDark ? 0.42 : 0.34),
                            Color(rgb: 0x0DF283).opacity(0.14)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.55
                )
        }
        .accessibilityLabel(tr("VIP 专享"))
    }
}

/// Official Qipao comment thumbs-up icon (`ThumbUpSolidSvg` / `ThumbUpOutlineSvg`).
struct QipaoThumbUpIcon: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let isDigged: Bool
    var side: CGFloat = 15

    var body: some View {
        let key = isDigged ? "thumbUpSolid" : "thumbUpOutline"
        let xml = isDigged ? QipaoNativeSVG.thumbUpSolid : QipaoNativeSVG.thumbUpOutline
        Group {
            if let img = QipaoNativeSVG.image(key: key, xml: xml, isTemplate: true) {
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
