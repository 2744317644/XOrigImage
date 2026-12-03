import Foundation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 格式策略（仅影响图片）

enum FormatPolicy: String, CaseIterable, Identifiable {
    case auto = "自动"
    case jpeg = "JPEG"
    case png  = "PNG"

    var id: String { rawValue }

    var detail: String {
        switch self {
        case .auto: return "按链接后缀推断，依次尝试 jpg / png / webp，命中率最高"
        case .jpeg: return "只请求 JPEG，兼容性最好，但 PNG 原图可能被转码"
        case .png:  return "只请求 PNG，适合截图、插画等无损原图"
        }
    }
}

// MARK: - 媒体类型

enum MediaKind: String {
    case photo
    case video
    case gif

    var badge: String {
        switch self {
        case .photo: return "ORIG"
        case .video: return "VIDEO"
        case .gif:   return "GIF"
        }
    }

    var isVideo: Bool { self != .photo }

    var saveTitle: String {
        switch self {
        case .photo: return "保存原图"
        case .video: return "保存视频"
        case .gif:   return "保存 GIF"
        }
    }
}

// MARK: - 下载状态

enum DownloadPhase {
    case idle
    case downloading(Double)
    case saving
    case done
    case failed(String)

    var isDone: Bool {
        if case .done = self { return true }
        return false
    }
}

// MARK: - 统一媒体项（图片 / 视频 / GIF）

struct MediaItem: Identifiable {
    let id: String
    let kind: MediaKind
    let media: TwimgURL.Media?      // 仅图片：用于生成 name=orig 候选
    let sourceURL: URL              // 图片原始直链 / 视频 mp4 直链
    let thumbnailURL: URL?          // 视频封面
    let declaredWidth: Int?
    let declaredHeight: Int?
    let duration: Double?           // 秒
    let altText: String?

    var phase: DownloadPhase = .idle
    var actualSize: CGSize?         // 图片：真正下载到的像素尺寸
    var byteCount: Int?
    var usedURL: URL?

    var dimensionText: String {
        if let s = actualSize {
            return "\(Int(s.width)) × \(Int(s.height))"
        }
        if let w = declaredWidth, let h = declaredHeight {
            return "\(w) × \(h)"
        }
        return "尺寸未知"
    }

    var durationText: String? {
        guard let d = duration, d > 0 else { return nil }
        return String(format: "%d:%02d", Int(d) / 60, Int(d) % 60)
    }
}

// MARK: - 解析结果

struct ResolvedPost {
    let authorName: String?
    let authorHandle: String?
    let text: String?
    let items: [MediaItem]
    let source: String
    let tweetID: String?
}

// MARK: - 下载产物

/// 图片：原始字节，绝不再经 UIImage 编码
struct DownloadedImage {
    let data: Data
    let url: URL
    let pixelSize: CGSize?
    let utType: UTType?
    let fileExtension: String
}

/// 视频：落到临时目录的 mp4，写入相册时传 fileURL，避免把大文件读进内存
struct DownloadedVideo {
    let fileURL: URL
    let url: URL
    let byteCount: Int
}

// MARK: - 错误定义

enum XOrigError: LocalizedError {
    case invalidInput
    case statusIDNotFound
    case network(underlying: String)
    case http(status: Int)
    case emptyResponse
    case noSupportedMedia
    case downloadFailed
    case videoDownloadFailed
    case photoLibraryDenied
    case saveFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidInput:
            return "链接格式不正确，请粘贴 X 推文链接或 pbs.twimg.com 图片直链"
        case .statusIDNotFound:
            return "没有找到推文 ID（链接里应包含 /status/一长串数字）"
        case .network(let msg):
            return "解析失败：\(msg)"
        case .http(let code):
            return "接口返回 HTTP \(code)"
        case .emptyResponse:
            return "接口返回了空内容"
        case .noSupportedMedia:
            return "这条推文里没有可下载的图片或视频（可能是纯文字、已删除或受保护内容）"
        case .downloadFailed:
            return "所有原图地址都尝试失败，可能图片已被删除或 CDN 暂时拒绝访问"
        case .videoDownloadFailed:
            return "视频下载失败，可能直链已过期或当前网络无法访问 video.twimg.com"
        case .photoLibraryDenied:
            return "没有写入相册的权限，请在系统设置中允许「添加照片」"
        case .saveFailed(let msg):
            return "保存失败：\(msg)"
        }
    }
}
