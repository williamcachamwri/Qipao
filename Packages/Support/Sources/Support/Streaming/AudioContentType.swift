import Foundation

/// 按文件扩展名或媒体类型映射系统音频播放器可流式解码的统一类型标识
public enum AudioContentType {
    /// 根据文件扩展名返回系统原生可解码的容器类型标识，不支持时返回空值
    public static func uti(forExtension extension_: String) -> String? {
        switch extension_.lowercased() {
        case "mp3": return "public.mp3"
        case "m4a": return "com.apple.m4a-audio"
        case "mp4": return "public.mpeg-4"
        case "aac": return "public.aac-audio"
        case "wav": return "com.microsoft.waveform-audio"
        case "aif", "aiff", "aifc": return "public.aiff-audio"
        case "flac": return "public.flac-audio"
        case "caf": return "com.apple.core-audio-format"
        // 系统原生解码器不支持开放容器音频编码，显式返回空值以避免无效流加载
        case "ogg", "oga", "opus": return nil
        default: return nil
        }
    }

    /// 根据媒体类型字符串返回系统原生可解码的容器类型标识
    public static func uti(forMIMEType mimeType: String) -> String? {
        switch mimeType.lowercased() {
        case "audio/mpeg", "audio/mp3": return uti(forExtension: "mp3")
        case "audio/mp4", "audio/m4a", "audio/x-m4a": return uti(forExtension: "m4a")
        case "audio/aac", "audio/x-aac": return uti(forExtension: "aac")
        case "audio/wav", "audio/x-wav", "audio/wave": return uti(forExtension: "wav")
        case "audio/aiff", "audio/x-aiff": return uti(forExtension: "aiff")
        case "audio/flac", "audio/x-flac": return uti(forExtension: "flac")
        case "audio/ogg", "audio/opus", "application/ogg": return nil
        default: return nil
        }
    }

    /// 在挂载流式资源加载器前判断媒体格式是否支持边下边播
    public static func isStreamable(mimeType: String, fileName: String) -> Bool {
        resolve(mimeType: mimeType, fileName: fileName) != nil
    }

    /// 优先按媒体类型回退文件名扩展名解析流式播放所需的类型标识与后缀
    public static func resolve(mimeType: String, fileName: String) -> (uti: String, ext: String)? {
        if let uti = uti(forMIMEType: mimeType), let ext = `extension`(forMIMEType: mimeType) {
            return (uti, ext)
        }
        let named = (fileName as NSString).pathExtension.lowercased()
        if let uti = uti(forExtension: named) {
            return (uti, named)
        }
        return nil
    }

    /// 将可播放的媒体类型字符串映射为标准容器文件扩展名
    private static func `extension`(forMIMEType mimeType: String) -> String? {
        switch mimeType.lowercased() {
        case "audio/mpeg", "audio/mp3": return "mp3"
        case "audio/mp4", "audio/m4a", "audio/x-m4a": return "m4a"
        case "audio/aac", "audio/x-aac": return "aac"
        case "audio/wav", "audio/x-wav", "audio/wave": return "wav"
        case "audio/aiff", "audio/x-aiff": return "aiff"
        case "audio/flac", "audio/x-flac": return "flac"
        default: return nil
        }
    }
}
