#if canImport(FFmpeg_Kit)
import FFmpeg_Kit
#endif
#if canImport(ffmpegkit)
import ffmpegkit
#endif
import Foundation
import Photos
import SwiftUI
import UIKit
import WebKit

final class MediaDownloadManager: NSObject, ObservableObject, URLSessionDownloadDelegate {
    enum MediaKind {
        case image
        case video
    }

    struct StatusBanner: Equatable {
        let message: String
        let isError: Bool
        let savedFileURL: URL?
    }

    @Published var isDownloading = false
    @Published var isConverting = false
    @Published var progress: Double = 0
    @Published var activeFileName: String?
    @Published var activeMediaKind: MediaKind = .video
    @Published var statusBanner: StatusBanner?

    private var urlSession: URLSession?
    private let stateLock = NSLock()
    private var pendingFilenames: [Int: String] = [:]
    private var pendingKinds: [Int: MediaKind] = [:]
    private let ffmpegQueue = DispatchQueue(label: "com.custom.wrapper.ofclient.ffmpeg", qos: .userInitiated)
    private var activeURL: URL?
    private var dismissWorkItem: DispatchWorkItem?

    private static let mobileUserAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    override init() {
        super.init()
        let config = URLSessionConfiguration.default
        self.urlSession = URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }

    func download(
        url: URL,
        kind: MediaKind,
        suggestedFilename: String? = nil,
        cookieStore: WKHTTPCookieStore? = nil,
        refererURL: URL? = nil
    ) {
        DispatchQueue.main.async {
            if self.isDownloading && self.activeURL == url {
                return
            }

            let resolvedName = Self.sanitizeFilename(
                suggestedFilename,
                fallbackURL: url,
                kind: kind
            )

            self.dismissWorkItem?.cancel()
            self.activeURL = url
            self.activeMediaKind = kind
            self.isDownloading = true
            self.isConverting = false
            self.progress = 0
            self.activeFileName = resolvedName
            self.statusBanner = nil

            let referer = refererURL?.absoluteString ?? "https://onlyfans.com/"

            if kind == .video && (url.pathExtension.lowercased() == "m3u8" || url.absoluteString.lowercased().contains(".m3u8")) {
                self.downloadHLSStream(
                    url: url,
                    baseName: (resolvedName as NSString).deletingPathExtension,
                    cookieStore: cookieStore,
                    referer: referer
                )
                return
            }

            let startTask: ([HTTPCookie]) -> Void = { [weak self] cookies in
                guard let self, let session = self.urlSession else { return }
                var request = URLRequest(url: url)
                request.setValue(referer, forHTTPHeaderField: "Referer")
                request.setValue("https://onlyfans.com", forHTTPHeaderField: "Origin")
                request.setValue(Self.mobileUserAgent, forHTTPHeaderField: "User-Agent")
                if !cookies.isEmpty {
                    let headers = HTTPCookie.requestHeaderFields(with: cookies)
                    for (key, value) in headers {
                        request.setValue(value, forHTTPHeaderField: key)
                    }
                }
                let task = session.downloadTask(with: request)
                self.setPendingMetadata(name: resolvedName, kind: kind, for: task.taskIdentifier)
                task.resume()
            }

            if let cookieStore {
                cookieStore.getAllCookies { cookies in
                    startTask(cookies)
                }
            } else {
                startTask([])
            }
        }
    }

    func downloadMultipleImages(
        urls: [URL],
        cookieStore: WKHTTPCookieStore? = nil,
        refererURL: URL? = nil
    ) {
        let unique = Array(NSOrderedSet(array: urls).compactMap { $0 as? URL }.prefix(15))
        guard let first = unique.first else { return }
        if unique.count == 1 {
            download(url: first, kind: .image, cookieStore: cookieStore, refererURL: refererURL)
            return
        }

        DispatchQueue.main.async {
            self.dismissWorkItem?.cancel()
            self.activeMediaKind = .image
            self.isDownloading = true
            self.isConverting = false
            self.progress = 0
            self.activeFileName = "Guardando \(unique.count) imágenes..."
            self.statusBanner = nil
        }

        let referer = refererURL?.absoluteString ?? "https://onlyfans.com/"
        let fetchWithCookies: ([HTTPCookie]) -> Void = { [weak self] cookies in
            guard let self else { return }
            let cookieHeaders = HTTPCookie.requestHeaderFields(with: cookies)
            Task {
                var savedCount = 0
                var lastSavedURL: URL?
                for (idx, imgURL) in unique.enumerated() {
                    var req = URLRequest(url: imgURL)
                    req.setValue(referer, forHTTPHeaderField: "Referer")
                    req.setValue(Self.mobileUserAgent, forHTTPHeaderField: "User-Agent")
                    for (k, v) in cookieHeaders {
                        req.setValue(v, forHTTPHeaderField: k)
                    }
                    if let (tempURL, _) = try? await URLSession.shared.download(for: req) {
                        let name = Self.sanitizeFilename("of_foto_\(idx + 1)", fallbackURL: imgURL, kind: .image)
                        if let finalURL = try? self.saveFileAndPrepareImage(tempURL: tempURL, suggestedName: name) {
                            lastSavedURL = finalURL
                            _ = await self.saveImageAsyncToPhotos(fileURL: finalURL)
                            savedCount += 1
                        }
                    }
                    await MainActor.run {
                        self.progress = Double(idx + 1) / Double(unique.count)
                    }
                }

                if savedCount > 0 {
                    self.showBanner(
                        message: "\(savedCount) imágenes guardadas en Carrete y Archivos",
                        isError: false,
                        savedFileURL: lastSavedURL
                    )
                } else {
                    self.showBanner(
                        message: "No se pudieron descargar las imágenes",
                        isError: true,
                        savedFileURL: nil
                    )
                }
            }
        }

        if let cookieStore {
            cookieStore.getAllCookies { cookies in
                fetchWithCookies(cookies)
            }
        } else {
            fetchWithCookies([])
        }
    }

    private func downloadHLSStream(
        url: URL,
        baseName: String,
        cookieStore: WKHTTPCookieStore?,
        referer: String
    ) {
        let cleanBase = baseName.isEmpty ? "of_video" : baseName
        let mp4Name = cleanBase + ".mp4"
        let tempMP4URL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + "_" + mp4Name)

        DispatchQueue.main.async {
            self.isDownloading = true
            self.isConverting = true
            self.progress = 0
            self.activeFileName = mp4Name
        }

        let runFFmpeg: ([HTTPCookie]) -> Void = { [weak self] cookies in
            guard let self else { return }
            self.ffmpegQueue.async {
                var headerLines = "Referer: \(referer)\r\nOrigin: https://onlyfans.com\r\nUser-Agent: \(Self.mobileUserAgent)\r\n"
                if !cookies.isEmpty {
                    let cookieHeader = cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
                    headerLines += "Cookie: \(cookieHeader)\r\n"
                }

                #if canImport(FFmpeg_Kit) || canImport(ffmpegkit)
                let remuxArgs = [
                    "-y",
                    "-headers", headerLines,
                    "-i", url.absoluteString,
                    "-c", "copy",
                    "-bsf:a", "aac_adtstoasc",
                    "-movflags", "+faststart",
                    tempMP4URL.path
                ]

                let remuxSession = FFmpegKit.execute(withArguments: remuxArgs)
                var ok = ReturnCode.isSuccess(remuxSession?.getReturnCode())
                    && FileManager.default.fileExists(atPath: tempMP4URL.path)

                if !ok {
                    try? FileManager.default.removeItem(at: tempMP4URL)
                    let reencodeArgs = [
                        "-y",
                        "-headers", headerLines,
                        "-i", url.absoluteString,
                        "-vf", "scale=trunc(iw/2)*2:trunc(ih/2)*2",
                        "-c:v", "h264_videotoolbox",
                        "-allow_sw", "1",
                        "-b:v", "5000k",
                        "-pix_fmt", "yuv420p",
                        "-c:a", "aac",
                        "-b:a", "192k",
                        "-ac", "2",
                        "-movflags", "+faststart",
                        tempMP4URL.path
                    ]
                    let transSession = FFmpegKit.execute(withArguments: reencodeArgs)
                    ok = ReturnCode.isSuccess(transSession?.getReturnCode())
                        && FileManager.default.fileExists(atPath: tempMP4URL.path)
                }

                if ok {
                    self.persistAndSaveVideo(sourceURL: tempMP4URL, filename: mp4Name)
                } else {
                    try? FileManager.default.removeItem(at: tempMP4URL)
                    self.showBanner(
                        message: "No se pudo descargar el stream (posible protección DRM o enlace caducado)",
                        isError: true,
                        savedFileURL: nil
                    )
                }
                #else
                self.showBanner(
                    message: "Conversor HLS no disponible en esta compilación",
                    isError: true,
                    savedFileURL: nil
                )
                #endif
            }
        }

        if let cookieStore {
            cookieStore.getAllCookies { cookies in
                runFFmpeg(cookies)
            }
        } else {
            runFFmpeg([])
        }
    }

    // MARK: - URLSessionDownloadDelegate

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let fraction = min(max(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite), 0), 1)
        DispatchQueue.main.async {
            self.progress = fraction
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        let meta = popPendingMetadata(for: downloadTask.taskIdentifier)
        let mime = downloadTask.response?.mimeType?.lowercased() ?? ""
        let kind: MediaKind = meta?.kind ?? (mime.hasPrefix("image/") ? .image : .video)

        var filename = meta?.name ?? Self.sanitizeFilename(
            downloadTask.response?.suggestedFilename,
            fallbackURL: downloadTask.originalRequest?.url,
            kind: kind
        )

        let ext = Self.extensionFromMimeType(mime)
        if !ext.isEmpty && (filename as NSString).pathExtension.lowercased() != ext {
            let base = (filename as NSString).deletingPathExtension
            filename = (base.isEmpty ? "of_media" : base) + "." + ext
        }

        let stagingURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + "_" + filename)
        do {
            try? FileManager.default.removeItem(at: stagingURL)
            try FileManager.default.moveItem(at: location, to: stagingURL)
        } catch {
            showBanner(message: "Error preparando descarga: \(error.localizedDescription)", isError: true, savedFileURL: nil)
            return
        }

        if kind == .image || mime.hasPrefix("image/") {
            do {
                let finalImageURL = try saveFileAndPrepareImage(tempURL: stagingURL, suggestedName: filename)
                saveImageToPhotosLibrary(fileURL: finalImageURL, displayName: finalImageURL.lastPathComponent)
            } catch {
                showBanner(message: "No se pudo guardar la imagen: \(error.localizedDescription)", isError: true, savedFileURL: nil)
            }
            return
        }

        if (filename as NSString).pathExtension.lowercased() == "webm" {
            convertWebMToMP4AndSave(tempWebMURL: stagingURL, originalFilename: filename)
        } else {
            persistAndSaveVideo(sourceURL: stagingURL, filename: filename)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        _ = popPendingMetadata(for: task.taskIdentifier)
        showBanner(message: "Error en descarga: \(error.localizedDescription)", isError: true, savedFileURL: nil)
    }

    // MARK: - Persistence & Photos Library

    private func saveFileAndPrepareImage(tempURL: URL, suggestedName: String) throws -> URL {
        // Convert WebP/obscure formats to JPEG so iOS Photos and Files always accept them smoothly.
        let ext = (suggestedName as NSString).pathExtension.lowercased()
        if let data = try? Data(contentsOf: tempURL),
           let image = UIImage(data: data),
           (ext == "webp" || ext.isEmpty || ext == "bin"),
           let jpegData = image.jpegData(compressionQuality: 0.95) {
            let base = (suggestedName as NSString).deletingPathExtension
            let jpgName = (base.isEmpty ? "of_foto" : base) + ".jpg"
            let convertedTemp = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString + "_" + jpgName)
            try jpegData.write(to: convertedTemp)
            try? FileManager.default.removeItem(at: tempURL)
            return try saveToAppDocuments(from: convertedTemp, filename: jpgName)
        }
        return try saveToAppDocuments(from: tempURL, filename: suggestedName)
    }

    private func convertWebMToMP4AndSave(tempWebMURL: URL, originalFilename: String) {
        let baseName = (originalFilename as NSString).deletingPathExtension
        let mp4Name = (baseName.isEmpty ? "of_video" : baseName) + ".mp4"
        let tempMP4URL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + "_" + mp4Name)

        DispatchQueue.main.async {
            self.isDownloading = true
            self.isConverting = true
            self.activeFileName = mp4Name
        }

        ffmpegQueue.async { [weak self] in
            guard let self else { return }
            #if canImport(FFmpeg_Kit) || canImport(ffmpegkit)
            let args = [
                "-y", "-i", tempWebMURL.path,
                "-vf", "scale=trunc(iw/2)*2:trunc(ih/2)*2",
                "-c:v", "h264_videotoolbox", "-allow_sw", "1", "-b:v", "5000k", "-pix_fmt", "yuv420p",
                "-c:a", "aac", "-b:a", "192k", "-ac", "2", "-movflags", "+faststart",
                tempMP4URL.path
            ]
            let session = FFmpegKit.execute(withArguments: args)
            let ok = ReturnCode.isSuccess(session?.getReturnCode()) && FileManager.default.fileExists(atPath: tempMP4URL.path)
            if ok {
                try? FileManager.default.removeItem(at: tempWebMURL)
                self.persistAndSaveVideo(sourceURL: tempMP4URL, filename: mp4Name)
                return
            }
            try? FileManager.default.removeItem(at: tempMP4URL)
            #endif
            self.persistAndSaveVideo(sourceURL: tempWebMURL, filename: originalFilename)
        }
    }

    private func persistAndSaveVideo(sourceURL: URL, filename: String) {
        let savedURL: URL
        do {
            savedURL = try saveToAppDocuments(from: sourceURL, filename: filename)
        } catch {
            showBanner(message: "No se pudo guardar el video: \(error.localizedDescription)", isError: true, savedFileURL: nil)
            return
        }

        if UIVideoAtPathIsCompatibleWithSavedPhotosAlbum(savedURL.path) {
            saveVideoToPhotosLibrary(fileURL: savedURL, displayName: savedURL.lastPathComponent)
        } else {
            showBanner(
                message: "Guardado en Archivos: \(savedURL.lastPathComponent)",
                isError: false,
                savedFileURL: savedURL
            )
        }
    }

    private func saveImageToPhotosLibrary(fileURL: URL, displayName: String) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { [weak self] status in
            guard status == .authorized || status == .limited else {
                self?.showBanner(
                    message: "Permiso de Fotos denegado; guardado en Archivos: \(displayName)",
                    isError: true,
                    savedFileURL: fileURL
                )
                return
            }
            PHPhotoLibrary.shared().performChanges({
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, fileURL: fileURL, options: nil)
            }) { success, error in
                if success {
                    self?.showBanner(
                        message: "Foto guardada en Carrete y Archivos",
                        isError: false,
                        savedFileURL: fileURL
                    )
                } else {
                    self?.showBanner(
                        message: "Guardada en Archivos (\(error?.localizedDescription ?? "Fotos no disponible"))",
                        isError: false,
                        savedFileURL: fileURL
                    )
                }
            }
        }
    }

    private func saveImageAsyncToPhotos(fileURL: URL) async -> Bool {
        await withCheckedContinuation { continuation in
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                guard status == .authorized || status == .limited else {
                    continuation.resume(returning: false)
                    return
                }
                PHPhotoLibrary.shared().performChanges({
                    let request = PHAssetCreationRequest.forAsset()
                    request.addResource(with: .photo, fileURL: fileURL, options: nil)
                }) { success, _ in
                    continuation.resume(returning: success)
                }
            }
        }
    }

    private func saveVideoToPhotosLibrary(fileURL: URL, displayName: String) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { [weak self] status in
            guard status == .authorized || status == .limited else {
                self?.showBanner(
                    message: "Permiso de Fotos denegado; guardado en Archivos: \(displayName)",
                    isError: true,
                    savedFileURL: fileURL
                )
                return
            }
            PHPhotoLibrary.shared().performChanges({
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .video, fileURL: fileURL, options: nil)
            }) { success, error in
                if success {
                    self?.showBanner(
                        message: "Video guardado en Carrete y Archivos",
                        isError: false,
                        savedFileURL: fileURL
                    )
                } else {
                    self?.showBanner(
                        message: "Guardado en Archivos (\(error?.localizedDescription ?? "Fotos no disponible"))",
                        isError: false,
                        savedFileURL: fileURL
                    )
                }
            }
        }
    }

    private func saveToAppDocuments(from sourceURL: URL, filename: String) throws -> URL {
        let fm = FileManager.default
        let docsDir = fm.urls(for: .documentDirectory, in: .userDomainMask).first!
        let baseName = (filename as NSString).deletingPathExtension
        let ext = (filename as NSString).pathExtension

        var candidate = docsDir.appendingPathComponent(filename)
        var index = 1
        while fm.fileExists(atPath: candidate.path) {
            let suffix = ext.isEmpty ? "\(baseName)_\(index)" : "\(baseName)_\(index).\(ext)"
            candidate = docsDir.appendingPathComponent(suffix)
            index += 1
        }

        if sourceURL.standardizedFileURL == candidate.standardizedFileURL {
            return candidate
        }
        try fm.moveItem(at: sourceURL, to: candidate)
        return candidate
    }

    func dismissBanner() {
        DispatchQueue.main.async {
            self.dismissWorkItem?.cancel()
            self.statusBanner = nil
        }
    }

    func presentShareSheet(for fileURL: URL) {
        DispatchQueue.main.async {
            guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
            let keyWindow = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
                .first(where: \.isKeyWindow)
            guard var topController = keyWindow?.rootViewController else { return }
            while let presented = topController.presentedViewController {
                topController = presented
            }
            guard topController.view.window != nil,
                  !topController.isBeingPresented,
                  !topController.isBeingDismissed,
                  !(topController is UIActivityViewController) else {
                return
            }

            let activityVC = UIActivityViewController(activityItems: [fileURL], applicationActivities: nil)
            if let popover = activityVC.popoverPresentationController {
                popover.sourceView = topController.view
                popover.sourceRect = CGRect(
                    x: topController.view.bounds.midX,
                    y: topController.view.bounds.maxY - 60,
                    width: 0,
                    height: 0
                )
                popover.permittedArrowDirections = []
            }
            topController.present(activityVC, animated: true)
        }
    }

    private func showBanner(message: String, isError: Bool, savedFileURL: URL?) {
        DispatchQueue.main.async {
            self.activeURL = nil
            self.isDownloading = false
            self.isConverting = false
            self.progress = 0
            self.activeFileName = nil
            self.statusBanner = StatusBanner(
                message: message,
                isError: isError,
                savedFileURL: savedFileURL
            )

            self.dismissWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in
                self?.statusBanner = nil
            }
            self.dismissWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 7.0, execute: item)
        }
    }

    private func setPendingMetadata(name: String, kind: MediaKind, for taskId: Int) {
        stateLock.lock()
        pendingFilenames[taskId] = name
        pendingKinds[taskId] = kind
        stateLock.unlock()
    }

    private func popPendingMetadata(for taskId: Int) -> (name: String, kind: MediaKind)? {
        stateLock.lock()
        defer { stateLock.unlock() }
        guard let name = pendingFilenames.removeValue(forKey: taskId) else { return nil }
        let kind = pendingKinds.removeValue(forKey: taskId) ?? .video
        return (name, kind)
    }

    private static func extensionFromMimeType(_ mime: String) -> String {
        if mime.contains("jpeg") || mime.contains("jpg") { return "jpg" }
        if mime.contains("png") { return "png" }
        if mime.contains("webp") { return "webp" }
        if mime.contains("gif") { return "gif" }
        if mime.contains("mp4") { return "mp4" }
        if mime.contains("webm") { return "webm" }
        if mime.contains("quicktime") { return "mov" }
        if mime.contains("m4v") { return "m4v" }
        return ""
    }

    static func sanitizeFilename(_ raw: String?, fallbackURL: URL?, kind: MediaKind) -> String {
        let fallbackRaw = fallbackURL?.lastPathComponent ?? ""
        let defaultFallback = kind == .image ? "of_foto.jpg" : "of_video.mp4"
        let fallbackName = fallbackRaw.isEmpty || fallbackRaw == "/" ? defaultFallback : fallbackRaw
        var urlExt = fallbackURL?.pathExtension.lowercased() ?? ""
        if urlExt == "m3u8" { urlExt = "mp4" }

        let trimmed = (raw ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: "\\", with: "_")

        var chosen = trimmed.isEmpty ? fallbackName : trimmed
        if (chosen as NSString).pathExtension.isEmpty {
            let ext = urlExt.isEmpty ? (kind == .image ? "jpg" : "mp4") : urlExt
            chosen += ".\(ext)"
        }
        return chosen
    }
}
