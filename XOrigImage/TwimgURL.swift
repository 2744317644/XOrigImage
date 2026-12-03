import Foundation

/// X（Twitter）图片 CDN 的原图地址规则。
///
/// 默认链接（不带 name 参数、或 name=large / 4096x4096）返回的是长边约 1200px 的展示副本。
/// 把 name 改成 orig 才会返回上传时的原始文件：
///   https://pbs.twimg.com/media/{MEDIA_ID}.jpg?name=orig
///
/// 注意两个实测细节：
/// 1. `.jpg?name=orig`（不写 format）比 `?format=jpg&name=orig` 更安全：
///    当原图其实是 PNG/WebP 时，指定错误的 format 可能直接拿不到文件。
/// 2. `/status/123/photo/1` 这类带后缀的链接不能直接换域名调 API，
///    必须先抽出纯数字 ID 再重新构造请求（见 TweetResolver）。
enum TwimgURL {

    struct Media: Equatable, Hashable {
        let id: String
        let ext: String   // jpg / png / webp
    }

    private static let base = "https://pbs.twimg.com/media/"

    static func isMediaLink(_ string: String) -> Bool {
        guard let comps = URLComponents(string: string.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = comps.host?.lowercased(), host == "pbs.twimg.com" else { return false }
        return comps.path.hasPrefix("/media/")
    }

    /// 兼容这些常见形式，统一抽出 media id + 扩展名：
    ///   /media/ABC.jpg
    ///   /media/ABC?format=jpg&name=large
    ///   /media/ABC.jpg:large   /media/ABC.jpg:orig   （旧式）
    ///   /media/ABC.png?format=png&name=900x900
    static func parse(_ string: String) -> Media? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let comps = URLComponents(string: trimmed),
              let host = comps.host?.lowercased(), host == "pbs.twimg.com",
              comps.path.hasPrefix("/media/") else { return nil }

        var last = (comps.path as NSString).lastPathComponent

        // 去掉旧的 ":large" / ":orig" 尺寸后缀
        if let colon = last.range(of: ":", options: .backwards) {
            last = String(last[..<colon.lowerBound])
        }

        var ext = (last as NSString).pathExtension.lowercased()
        let id = ext.isEmpty ? last : (last as NSString).deletingPathExtension

        // query 里的 format= 是更可靠的格式提示
        if let format = comps.queryItems?.first(where: { $0.name == "format" })?.value?.lowercased(),
           ["jpg", "jpeg", "png", "webp"].contains(format) {
            ext = (format == "jpeg") ? "jpg" : format
        }
        if ext.isEmpty { ext = "jpg" }

        guard !id.isEmpty, id.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil else {
            return nil
        }
        return Media(id: id, ext: ext)
    }

    /// 按优先级生成候选地址，下载器会逐个尝试直到拿到有效图片。
    /// 最后一项是 name=large 兜底：拿不到原图时至少保住一张大图，而不是空手而归。
    static func originalCandidates(for media: Media, policy: FormatPolicy) -> [URL] {
        let b = base + media.id
        let exts: [String]
        switch policy {
        case .auto:
            var seen = Set<String>()
            exts = [media.ext, "jpg", "png", "webp"].filter { seen.insert($0).inserted }
        case .jpeg:
            exts = ["jpg"]
        case .png:
            exts = ["png"]
        }

        var strings: [String] = []
        for e in exts {
            strings.append("\(b).\(e)?name=orig")            // 首选：不指定 format
            strings.append("\(b)?format=\(e)&name=orig")      // 备选：无扩展名形式
        }
        strings.append("\(b).\(media.ext):orig")              // 旧式 :orig
        strings.append("\(b).\(media.ext)?name=large")        // 降级保底
        return strings.compactMap { URL(string: $0) }.removingDuplicates()
    }

    /// 列表缩略图走压缩版，避免为了看一眼就把 4 张 4K 原图全拉下来
    static func previewURL(for media: Media) -> URL? {
        URL(string: "\(base)\(media.id).\(media.ext)?format=\(media.ext)&name=medium")
    }

    /// 支持一次粘贴多条图片直链
    static func allMediaLinks(in text: String) -> [Media] {
        let pattern = #"https?://pbs\.twimg\.com/media/[^\s"'<>]+"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return []
        }
        let range = NSRange(text.startIndex..., in: text)
        var result: [Media] = []
        var seen = Set<String>()
        for match in regex.matches(in: text, range: range) {
            guard let r = Range(match.range, in: text) else { continue }
            if let media = parse(String(text[r])), seen.insert(media.id).inserted {
                result.append(media)
            }
        }
        return result
    }

    /// 不带尺寸参数的图片直链，用作 MediaItem.sourceURL
    static func sourceURL(for media: Media) -> URL? {
        URL(string: "\(base)\(media.id).\(media.ext)")
    }

    static func filename(for media: Media, index: Int, ext: String) -> String {
        "X_\(media.id)_\(index + 1)_orig.\(ext)"
    }
}

private extension Array where Element: Hashable {
    func removingDuplicates() -> [Element] {
        var seen = Set<Element>()
        var out: [Element] = []
        for element in self where seen.insert(element).inserted {
            out.append(element)
        }
        return out
    }
}
