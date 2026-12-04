import Foundation

/// 把「用户粘贴的东西」变成一组可下载的媒体（图片 / 视频 / GIF）。
///
/// 两条免鉴权通道：
///  1. FxTwitter  https://api.fxtwitter.com/status/{ID}
///     tweet.media.photos[]（已带 ?name=orig）、tweet.media.videos[]（最高码率 mp4）
///  2. Syndication https://cdn.syndication.twimg.com/tweet-result?id={ID}&lang=en&token=...
///     mediaDetails[] / photos[] / video_info.variants[]
///
/// 实测坑：api.fxtwitter.com/NASA/status/123/photo/1?s=20 会 404，
/// 必须先抽出纯数字 ID 再重新拼 URL，不能整条路径换域名。
///
/// 两个接口都是非官方公开面，字段会悄悄增减，所以用 JSONSerialization
/// 手写宽松提取，并对同一含义的多个字段名做兜底，而不是严格 Codable。
enum TweetResolver {

    static func extractStatusID(from raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)

        if text.allSatisfy({ $0.isNumber }), (15...20).contains(text.count) {
            return text
        }

        // 注意：/status(es)?/ 里的 es 整体可选；写成 /statuses?/ 会把 e 变成必选，
        // 导致正常的 /status/数字 链接匹配不到。
        let pattern = #"/status(?:es)?/(\d{10,25})"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              match.numberOfRanges >= 2,
              let r = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[r])
    }

    static func resolve(input: String) async throws -> ResolvedPost {
        // 情况 A：输入里就有图片直链（可一次粘多条）
        let links = TwimgURL.allMediaLinks(in: input)
        if !links.isEmpty {
            let items: [MediaItem] = links.compactMap { media in
                guard let url = TwimgURL.sourceURL(for: media) else { return nil }
                return MediaItem(id: media.id, kind: .photo, media: media,
                                 sourceURL: url, thumbnailURL: nil,
                                 declaredWidth: nil, declaredHeight: nil,
                                 duration: nil, altText: nil)
            }
            guard !items.isEmpty else { throw XOrigError.invalidInput }
            return ResolvedPost(authorName: nil, authorHandle: nil, text: nil,
                                items: items, source: "图片直链", tweetID: nil)
        }

        // 情况 B：推文链接
        guard let id = extractStatusID(from: input) else {
            throw XOrigError.statusIDNotFound
        }

        do {
            return try await viaFxTwitter(id: id)
        } catch let primaryError {
            do {
                return try await viaSyndication(id: id)
            } catch {
                throw primaryError
            }
        }
    }

    // MARK: - 主通道：FxTwitter

    private static func viaFxTwitter(id: String) async throws -> ResolvedPost {
        guard let url = URL(string: "https://api.fxtwitter.com/status/\(id)") else {
            throw XOrigError.invalidInput
        }
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse else { throw XOrigError.emptyResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw XOrigError.http(status: http.statusCode)
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw XOrigError.emptyResponse
        }
        guard let code = json["code"] as? Int, code == 200,
              let tweet = json["tweet"] as? [String: Any] else {
            let msg = json["message"] as? String ?? "未知错误"
            throw XOrigError.network(underlying: "FxTwitter \(msg)")
        }

        var items = extractMedia(from: tweet)
        if items.isEmpty, let quote = tweet["quote"] as? [String: Any] {
            items = extractMedia(from: quote)
        }
        guard !items.isEmpty else { throw XOrigError.noSupportedMedia }

        let author = tweet["author"] as? [String: Any]
        return ResolvedPost(authorName: author?["name"] as? String,
                            authorHandle: author?["screen_name"] as? String,
                            text: tweet["text"] as? String,
                            items: items, source: "FxTwitter", tweetID: id)
    }

    private static func extractMedia(from tweet: [String: Any]) -> [MediaItem] {
        let media = tweet["media"] as? [String: Any] ?? [:]
        let photos = media["photos"] as? [[String: Any]] ?? []
        let videos = media["videos"] as? [[String: Any]] ?? []
        let all = media["all"] as? [[String: Any]] ?? []

        var result: [MediaItem] = []
        var seen = Set<String>()

        for d in photos {
            if let item = makePhotoItem(d, seen: &seen) { result.append(item) }
        }
        for d in videos {
            if let item = makeVideoItem(d, seen: &seen) { result.append(item) }
        }
        // all 常用于混合媒体推文；seen 负责去掉与上面重复的条目
        for d in all {
            let type = (d["type"] as? String)?.lowercased() ?? ""
            if type == "photo" {
                if let item = makePhotoItem(d, seen: &seen) { result.append(item) }
            } else if type.contains("video") || type.contains("gif") {
                if let item = makeVideoItem(d, seen: &seen) { result.append(item) }
            }
        }
        return result
    }

    private static func makePhotoItem(_ d: [String: Any], seen: inout Set<String>) -> MediaItem? {
        guard let link = d["url"] as? String,
              let media = TwimgURL.parse(link),
              let url = URL(string: link) else { return nil }
        guard seen.insert(media.id).inserted else { return nil }
        return MediaItem(id: media.id, kind: .photo, media: media,
                         sourceURL: url, thumbnailURL: nil,
                         declaredWidth: d["width"] as? Int,
                         declaredHeight: d["height"] as? Int,
                         duration: nil,
                         altText: d["altText"] as? String)
    }

    /// 视频对象字段名在不同通道/版本里不统一，这里做宽松兜底：
    /// url / video_url -> variants[] -> video_info.variants[]（选最高码率的 mp4）
    private static func makeVideoItem(_ d: [String: Any], seen: inout Set<String>) -> MediaItem? {
        let type = (d["type"] as? String)?.lowercased() ?? "video"
        guard type.contains("video") || type.contains("gif") else { return nil }
        let kind: MediaKind = type.contains("gif") ? .gif : .video

        var link = d["url"] as? String
        if (link ?? "").isEmpty { link = d["video_url"] as? String }
        if (link ?? "").isEmpty, let variants = d["variants"] as? [[String: Any]] {
            link = bestVariant(variants)
        }
        if (link ?? "").isEmpty,
           let info = d["video_info"] as? [String: Any],
           let variants = info["variants"] as? [[String: Any]] {
            link = bestVariant(variants)
        }
        // 防止误把封面图或网页链接当成视频直链
        guard let raw = link, !raw.isEmpty,
              raw.contains(".mp4") || raw.contains("video.twimg.com"),
              let url = URL(string: raw) else { return nil }

        let idStr: String
        if let any = d["id"] { idStr = "\(any)" } else { idStr = String(raw.hashValue) }
        guard seen.insert("v_" + idStr).inserted else { return nil }

        let thumbStr = (d["thumbnail_url"] as? String)
            ?? (d["thumbnail"] as? String)
            ?? (d["preview_image_url"] as? String)
            ?? (d["media_url_https"] as? String)

        let duration: Double?
        if let sec = d["duration"] as? Double { duration = sec }
        else if let ms = d["duration_millis"] as? Double { duration = ms / 1000 }
        else { duration = nil }

        return MediaItem(id: idStr, kind: kind, media: nil,
                         sourceURL: url,
                         thumbnailURL: thumbStr.flatMap { URL(string: $0) },
                         declaredWidth: d["width"] as? Int,
                         declaredHeight: d["height"] as? Int,
                         duration: duration,
                         altText: d["altText"] as? String)
    }

    private static func bestVariant(_ variants: [[String: Any]]) -> String? {
        let mp4 = variants.filter {
            let ct = (($0["content_type"] as? String) ?? ($0["contentType"] as? String) ?? "").lowercased()
            return ct.contains("mp4") || ct.isEmpty
        }
        let pool = mp4.isEmpty ? variants : mp4
        let sorted = pool.sorted { a, b in
            ((a["bitrate"] as? Int) ?? 0) > ((b["bitrate"] as? Int) ?? 0)
        }
        for v in sorted {
            if let u = v["url"] as? String, !u.isEmpty { return u }
        }
        return nil
    }

    // MARK: - 备用通道：Syndication

    private static func viaSyndication(id: String) async throws -> ResolvedPost {
        let token = syndicationToken(id: id)
        guard let url = URL(string:
            "https://cdn.syndication.twimg.com/tweet-result?id=\(id)&lang=en&token=\(token)") else {
            throw XOrigError.invalidInput
        }
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS like Mac OS X)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw XOrigError.http(status: (response as? HTTPURLResponse)?.statusCode ?? -1)
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw XOrigError.emptyResponse
        }

        let items = extractSyndicationMedia(from: json)
        guard !items.isEmpty else { throw XOrigError.noSupportedMedia }

        let user = json["user"] as? [String: Any]
        return ResolvedPost(authorName: user?["name"] as? String,
                            authorHandle: user?["screen_name"] as? String,
                            text: json["text"] as? String,
                            items: items, source: "Syndication", tweetID: id)
    }

    private static func extractSyndicationMedia(from json: [String: Any]) -> [MediaItem] {
        var items: [MediaItem] = []
        var seen = Set<String>()

        let details = json["mediaDetails"] as? [[String: Any]] ?? []
        for var d in details {
            let type = (d["type"] as? String)?.lowercased() ?? ""
            if type == "photo" {
                // 只有图片才把 media_url_https 当作图片地址；视频的它是封面，不能当直链
                if let link = (d["url"] as? String) ?? (d["media_url_https"] as? String) {
                    d["url"] = link
                }
                let info = d["original_info"] as? [String: Any]
                var normalized = d
                if let w = (d["width"] as? Int) ?? (info?["width"] as? Int) { normalized["width"] = w }
                if let h = (d["height"] as? Int) ?? (info?["height"] as? Int) { normalized["height"] = h }
                if let item = makePhotoItem(normalized, seen: &seen) { items.append(item) }
            } else if type.contains("video") || type.contains("gif") {
                if let item = makeVideoItem(d, seen: &seen) { items.append(item) }
            }
        }

        for d in (json["photos"] as? [[String: Any]] ?? []) {
            if let item = makePhotoItem(d, seen: &seen) { items.append(item) }
        }

        // 单视频推文有时把视频放在顶层 video 对象里，而不是 mediaDetails
        if items.isEmpty, var video = json["video"] as? [String: Any] {
            video["type"] = "video"
            if let item = makeVideoItem(video, seen: &seen) { items.append(item) }
        }
        return items
    }

    /// 复刻 widgets.js 里的 token：((id / 1e15) * PI).toString(36) 再去掉 0 和小数点。
    /// 该接口对 token 校验宽松，个别时期任意随机串也能过。
    private static func syndicationToken(id: String) -> String {
        guard let value = Double(id), value > 0 else { return "a" }
        let x = (value / 1e15) * Double.pi
        let integerPart = UInt64(x)
        let fractionPart = UInt64((x - Double(integerPart)) * 1_000_000_000)
        let raw = base36(integerPart) + "." + base36(fractionPart)
        return raw.replacingOccurrences(of: "0", with: "")
                  .replacingOccurrences(of: ".", with: "")
    }

    private static func base36(_ value: UInt64) -> String {
        let digits = Array("0123456789abcdefghijklmnopqrstuvwxyz")
        if value == 0 { return "0" }
        var v = value
        var out = ""
        while v > 0 {
            out.insert(digits[Int(v % 36)], at: out.startIndex)
            v /= 36
        }
        return out
    }
}
