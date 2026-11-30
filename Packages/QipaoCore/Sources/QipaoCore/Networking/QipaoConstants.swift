import Foundation

/// 汽水音乐桌面端核心协议常量集
public enum QipaoConstants {
    public static let appID = "386088"
    public static let appIDNumeric = 386_088
    public static let passportPageID = 24_554
    public static let appName = "luna_pc"
    public static let versionName = "3.7.0"
    public static let versionCode = "30070000"
    public static let channel = "mac_official"
    public static let buildMode = "master"
    public static let userAgent = "LunaPC/3.7.0(452316191)"

    public static let apiOrigin = URL(string: "https://api.qishui.com")!
    public static let bffOrigin = URL(string: "https://bff-pc.qishui.com")!
    public static let douyinShareTrackURL = URL(string: "https://music.douyin.com/qishui/share/track")!

    public static let sdkGlueScriptURL =
        "https://lf-headquarters-speed.yhgfb-cn-static.com/obj/rc-client-security/web/glue/1.0.0.36/sdk-glue.js"

    /// 封面与头像优先使用的全球任播内容分发域名前缀
    public static let preferredCoverCDNPrefix = "https://p3-luna.douyinpic.com/img/"
    public static let preferredAvatarCDNHost = "p3.douyinpic.com"
}
