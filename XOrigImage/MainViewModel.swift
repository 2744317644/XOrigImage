import Foundation
import SwiftUI
import UIKit

@MainActor
final class MainViewModel: ObservableObject {
    @Published var input = ""
    @Published var post: ResolvedPost?
    @Published var items: [MediaItem] = []
    @Published var isResolving = false
    @Published var isSavingAll = false
    @Published var errorMessage: String?
    @Published var notice: String?
    @Published var clipboardCandidate: String?
    @Published var exportURLs: [URL] = []
    @Published var showingShare = false

    var formatPolicy: FormatPolicy = .auto
    var includeVideos = true

    private var imageCache: [String: DownloadedImage] = [:]
    private var videoCache: [String: DownloadedVideo] = [:]

    var doneCount: Int { items.filter { $0.phase.isDone }.count }

    // MARK: 解析

    func resolve(text: String? = nil) async {
        let value = (text ?? input).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else {
            errorMessage = "请先粘贴链接"
            return
        }
        input = value
        clipboardCandidate = nil
        errorMessage = nil
        notice = nil
        imageCache.removeAll()
        videoCache.removeAll()
        isResolving = true
        defer { isResolving = false }

        do {
            let result = try await TweetResolver.resolve(input: value)
            let filtered = includeVideos ? result.items : result.items.filter { !$0.kind.isVideo }
            guard !filtered.isEmpty else {
                post = nil
                items = []
                errorMessage = "这条推文只有视频，而设置里关闭了「包含视频 / GIF」"
                return
            }
            post = result
            items = filtered

            let photos = filtered.filter { $0.kind == .photo }.count
            let videos = filtered.count - photos
            var parts: [String] = []
            if photos > 0 { parts.append("\(photos) 张原图") }
            if videos > 0 { parts.append("\(videos) 个视频/GIF") }
            notice = "解析出 " + parts.joined(separator: " + ") + " · 来源 \(result.source)"
        } catch {
            post = nil
            items = []
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    /// 只提示「检测到候选链接」，不自动发起网络请求，避免误触
    func checkClipboard() {
        guard let raw = UIPasteboard.general.string else { return }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        let usable = TwimgURL.isMediaLink(value) || TweetResolver.extractStatusID(from: value) != nil
        if usable, value != input, value != clipboardCandidate {
            clipboardCandidate = value
        }
    }

    // MARK: 保存

    func saveAll() async {
        guard !items.isEmpty else { return }
        isSavingAll = true
        defer { isSavingAll = false }

        let pending = items.filter { !$0.phase.isDone }.map(\.id)
        // 并发限制为 3：4 张 4K 图 + 视频同时下载容易打满内存
        for start in stride(from: 0, to: pending.count, by: 3) {
            let batch = Array(pending[start..<min(start + 3, pending.count)])
            await withTaskGroup(of: Void.self) { group in
                for id in batch {
                    group.addTask { await self.saveOne(id: id) }
                }
            }
        }
        let ok = doneCount
        notice = (ok == items.count)
            ? "全部 \(ok) 项已存入相册"
            : "已保存 \(ok)/\(items.count) 项，失败项可单独重试"
    }

    func saveOne(id: String) async {
        guard let item = items.first(where: { $0.id == id }),
              !item.phase.isDone,
              let index = items.firstIndex(where: { $0.id == id }) else { return }

        setPhase(.downloading(0), for: id)
        do {
            if item.kind == .photo, let media = item.media {
                let candidates = TwimgURL.originalCandidates(for: media, policy: formatPolicy)
                let image = try await ImageDownloader.fetch(candidates: candidates) { [weak self] progress in
                    self?.setPhase(.downloading(progress), for: id)
                }
                imageCache[id] = image
                setPhase(.saving, for: id)

                let name = TwimgURL.filename(for: media, index: index, ext: image.fileExtension)
                try await PhotoLibrarySaver.saveOriginal(data: image.data,
                                                         utType: image.utType,
                                                         filename: name)
                update(id: id) {
                    $0.phase = .done
                    $0.actualSize = image.pixelSize
                    $0.byteCount = image.data.count
                    $0.usedURL = image.url
                }
            } else {
                let name = "X_\(item.id)_\(index + 1).mp4"
                let video = try await VideoDownloader.fetch(url: item.sourceURL,
                                                            filename: name) { [weak self] progress in
                    self?.setPhase(.downloading(progress), for: id)
                }
                videoCache[id] = video
                setPhase(.saving, for: id)

                try await PhotoLibrarySaver.saveVideo(fileURL: video.fileURL, filename: name)
                update(id: id) {
                    $0.phase = .done
                    $0.byteCount = video.byteCount
                    $0.usedURL = video.url
                }
            }
        } catch {
            let msg = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            setPhase(.failed(msg), for: id)
        }
    }

    /// 导出原始文件，交给系统分享面板（存到「文件」App / AirDrop…）
    func prepareShare() async {
        var urls: [URL] = []
        for (index, item) in items.enumerated() {
            if item.kind == .photo, let media = item.media {
                let image: DownloadedImage
                if let cached = imageCache[item.id] {
                    image = cached
                } else {
                    guard let fetched = try? await ImageDownloader.fetch(
                        candidates: TwimgURL.originalCandidates(for: media, policy: formatPolicy),
                        onProgress: { _ in }
                    ) else { continue }
                    imageCache[item.id] = fetched
                    image = fetched
                }
                let name = TwimgURL.filename(for: media, index: index, ext: image.fileExtension)
                if let url = try? PhotoLibrarySaver.temporaryFileURL(data: image.data, filename: name) {
                    urls.append(url)
                }
            } else {
                let video: DownloadedVideo
                if let cached = videoCache[item.id] {
                    video = cached
                } else {
                    let name = "X_\(item.id)_\(index + 1).mp4"
                    guard let fetched = try? await VideoDownloader.fetch(url: item.sourceURL,
                                                                         filename: name,
                                                                         onProgress: { _ in }) else { continue }
                    videoCache[item.id] = fetched
                    video = fetched
                }
                let name = "X_\(item.id)_\(index + 1).mp4"
                if let url = try? PhotoLibrarySaver.exportFile(from: video.fileURL, filename: name) {
                    urls.append(url)
                }
            }
        }
        guard !urls.isEmpty else {
            errorMessage = "没有可导出的媒体文件"
            return
        }
        exportURLs = urls
        showingShare = true
    }

    // MARK: 状态更新

    private func update(id: String, transform: (inout MediaItem) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        transform(&items[index])
    }

    private func setPhase(_ phase: DownloadPhase, for id: String) {
        update(id: id) { $0.phase = phase }
    }
}
