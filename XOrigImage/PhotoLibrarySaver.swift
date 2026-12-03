import Foundation
import Photos
import UniformTypeIdentifiers

enum PhotoLibrarySaver {

    /// 只需要「添加照片」权限，不需要读取整个相册，隐私面最小
    static func requestAuthorizationIfNeeded() async throws {
        switch PHPhotoLibrary.authorizationStatus(for: .addOnly) {
        case .authorized, .limited:
            return
        case .notDetermined:
            let granted = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
                PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                    c.resume(returning: status == .authorized || status == .limited)
                }
            }
            if !granted { throw XOrigError.photoLibraryDenied }
        case .denied, .restricted:
            throw XOrigError.photoLibraryDenied
        @unknown default:
            throw XOrigError.photoLibraryDenied
        }
    }

    /// 关键：把下载的 Data 直接作为 PHAssetResource 写入。
    /// 若走 UIImage -> UIImageWriteToSavedPhotosAlbum，系统会重新编码一次，
    /// 「非压缩原图」就名存实亡了。
    static func saveOriginal(data: Data, utType: UTType?, filename: String) async throws {
        try await requestAuthorizationIfNeeded()
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                let options = PHAssetResourceCreationOptions()
                options.originalFilename = filename
                options.shouldMoveFile = false
                if let utType {
                    options.uniformTypeIdentifier = utType.identifier
                }
                request.addResource(with: .photo, data: data, options: options)
            } completionHandler: { success, error in
                if let error {
                    c.resume(throwing: error)
                } else if success {
                    c.resume()
                } else {
                    c.resume(throwing: XOrigError.saveFailed("相册写入未成功"))
                }
            }
        }
    }

    /// 视频：把磁盘上的 mp4 直接交给相册，同样不做任何转码
    static func saveVideo(fileURL: URL, filename: String) async throws {
        try await requestAuthorizationIfNeeded()
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                let options = PHAssetResourceCreationOptions()
                options.originalFilename = filename
                options.shouldMoveFile = false
                request.addResource(with: .video, fileURL: fileURL, options: options)
            } completionHandler: { success, error in
                if let error {
                    c.resume(throwing: error)
                } else if success {
                    c.resume()
                } else {
                    c.resume(throwing: XOrigError.saveFailed("视频写入相册未成功"))
                }
            }
        }
    }

    /// 已下载的视频复制到导出目录，供系统分享面板使用
    static func exportFile(from source: URL, filename: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("XOrigExport", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent(filename)
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.copyItem(at: source, to: dest)
        return dest
    }

    /// 导出到临时目录，交给系统分享面板（存到「文件」App / AirDrop 等）
    static func temporaryFileURL(data: Data, filename: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("XOrigExport", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(filename)
        try data.write(to: url, options: .atomic)
        return url
    }
}
