import Foundation

/// 视频 / GIF 下载。X 的动图在 CDN 上其实就是无声 MP4，所以两者走同一条路径。
///
/// 与图片的区别：
/// - 视频只有一个直链（没有 name=orig 这种档位概念），FxTwitter 已给出最高码率 mp4；
///   syndication 通道则从 variants[] 里按 bitrate 选最高的 mp4。
/// - 落到磁盘文件再交给相册，用 addResource(with: .video, fileURL:)，
///   不把几十 MB 的字节转成 UIImage / Data 常驻。
enum VideoDownloader {

    static func fetch(
        url: URL,
        filename: String,
        onProgress: @escaping @Sendable @MainActor (Double) -> Void
    ) async throws -> DownloadedVideo {
        var request = URLRequest(url: url)
        request.setValue("video/mp4,video/*,*/*;q=0.8", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 180

        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            throw XOrigError.videoDownloadFailed
        }
        let mime = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        guard mime.contains("video") || mime.contains("mp4") || mime.contains("octet-stream") else {
            throw XOrigError.videoDownloadFailed
        }

        let expected = Int64(http.value(forHTTPHeaderField: "Content-Length") ?? "") ?? 0
        var data = Data()
        if expected > 0 {
            data.reserveCapacity(Int(min(expected, 300_000_000)))
        }

        var count = 0
        for try await byte in bytes {
            data.append(byte)
            count += 1
            if expected > 0, count % 262_144 == 0 {
                let progress = min(0.99, Double(count) / Double(expected))
                await MainActor.run { onProgress(progress) }
            }
        }
        // 太短基本可以断定是错误页 / 占位内容
        guard data.count > 1024 else { throw XOrigError.videoDownloadFailed }

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("XOrigVideo", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fileURL = dir.appendingPathComponent(filename)
        try? FileManager.default.removeItem(at: fileURL)
        try data.write(to: fileURL, options: .atomic)

        await MainActor.run { onProgress(1) }
        return DownloadedVideo(fileURL: fileURL, url: url, byteCount: data.count)
    }
}
