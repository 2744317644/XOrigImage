import Foundation
import ImageIO
import UniformTypeIdentifiers

/// 下载原图。核心要求：**只搬运字节，不做任何图像编解码**。
/// 用 ImageIO 只读取头部拿宽高，既不解码整图，也不会把 PNG 压成 JPEG。
enum ImageDownloader {

    static func fetch(
        candidates: [URL],
        onProgress: @escaping @Sendable @MainActor (Double) -> Void
    ) async throws -> DownloadedImage {
        for url in candidates {
            do {
                var request = URLRequest(url: url)
                request.setValue("image/avif,image/webp,image/apng,image/*,*/*;q=0.8",
                                 forHTTPHeaderField: "Accept")
                request.timeoutInterval = 30

                let (bytes, response) = try await URLSession.shared.bytes(for: request)
                guard let http = response as? HTTPURLResponse,
                      (200..<300).contains(http.statusCode) else { continue }

                // 404 / 403 时 CDN 常返回 HTML，靠 Content-Type 先挡掉
                let mime = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
                guard mime.hasPrefix("image/") else { continue }

                let expected = Int64(http.value(forHTTPHeaderField: "Content-Length") ?? "") ?? 0
                var data = Data()
                if expected > 0 {
                    data.reserveCapacity(Int(min(expected, 60_000_000)))
                }
                for try await byte in bytes {
                    data.append(byte)
                    if expected > 0, data.count % 65_536 == 0 {
                        let progress = min(0.99, Double(data.count) / Double(expected))
                        await MainActor.run { onProgress(progress) }
                    }
                }

                // 校验确实是图片，同时拿到真实像素尺寸
                guard let info = inspect(data) else { continue }
                await MainActor.run { onProgress(1) }
                return DownloadedImage(data: data,
                                       url: url,
                                       pixelSize: info.size,
                                       utType: info.type,
                                       fileExtension: info.ext)
            } catch {
                continue   // 换下一个候选地址
            }
        }
        throw XOrigError.downloadFailed
    }

    private static func inspect(_ data: Data) -> (size: CGSize, type: UTType?, ext: String)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0,
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let w = props[kCGImagePropertyPixelWidth as String] as? Int,
              let h = props[kCGImagePropertyPixelHeight as String] as? Int,
              w > 0, h > 0 else { return nil }

        var type: UTType?
        if let identifier = CGImageSourceGetType(source) {
            type = UTType(identifier as String)
        }
        let ext = type?.preferredFilenameExtension ?? "jpg"
        return (CGSize(width: w, height: h), type, ext)
    }
}
