import AVFoundation
import CoreTransferable
import UniformTypeIdentifiers
import UIKit
@preconcurrency import FirebaseStorage
@preconcurrency import FirebaseFunctions

// Photos owns the source URL only for the duration of the transfer callback.
// Keep the copy and the exported file alive exactly as long as their users.
final class PPMarketVideoFile: Transferable {
    let url: URL

    fileprivate init(fileExtension: String) {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("pp-market-\(UUID().uuidString)")
            .appendingPathExtension(fileExtension)
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let ext = received.file.pathExtension
            let copy = PPMarketVideoFile(fileExtension: ext.isEmpty ? "mov" : ext)
            try FileManager.default.copyItem(at: received.file, to: copy.url)
            return copy
        }
    }
}

enum PPMarketVideoError: Error {
    case duration, tooLarge, preparation, upload, scopeChanged, mediaLimit

    @MainActor var message: String {
        let key: String
        switch self {
        case .duration: key = "MarketVideo_DurationLimit"
        case .tooLarge: key = "MarketVideo_TooLarge"
        case .preparation: key = "MarketVideo_PreparationFailed"
        case .upload: key = "MarketVideo_UploadFailed"
        case .scopeChanged: key = "MarketVideo_ScopeChanged"
        case .mediaLimit: key = "MarketVideo_MediaLimit"
        }
        return Language.get(key, alter: nil)
    }
}

struct PPMarketCatalogVideo: Sendable {
    let file: PPMarketVideoFile
    let poster: Data
    let duration: Double
    let width: Int
    let height: Int
    let bytes: Int

    // Match Admin's catalog constraints. Export before preview so the clip the
    // seller approves is exactly the MP4 uploaded on Save.
    static func prepare(_ source: PPMarketVideoFile) async throws -> Self {
        defer { withExtendedLifetime(source) {} }
        let asset = AVURLAsset(url: source.url)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0, duration <= 30 else { throw PPMarketVideoError.duration }
        var failure = PPMarketVideoError.preparation
        for preset in [AVAssetExportPreset1280x720, AVAssetExportPreset640x480] {
            try Task.checkCancellation()
            guard let session = AVAssetExportSession(asset: asset, presetName: preset),
                  session.supportedFileTypes.contains(.mp4) else { continue }
            let output = PPMarketVideoFile(fileExtension: "mp4")
            session.shouldOptimizeForNetworkUse = true
            if #available(iOS 18.0, *) {
                do { try await session.export(to: output.url, as: .mp4) }
                catch { continue }
            } else {
                session.outputURL = output.url
                session.outputFileType = .mp4
                await session.export()
                guard session.status == .completed else { continue }
            }
            try Task.checkCancellation()
            let bytes = try output.url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard bytes > 0 else { continue }
            guard bytes <= 18 * 1024 * 1024 else {
                failure = .tooLarge
                continue
            }
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: output.url))
            generator.appliesPreferredTrackTransform = true
            let time = CMTime(seconds: min(0.5, duration * 0.1), preferredTimescale: 600)
            let frame = try await generator.image(at: time).image
            guard let poster = UIImage(cgImage: frame).jpegData(compressionQuality: 0.82),
                  !poster.isEmpty, poster.count < 5 * 1024 * 1024 else {
                throw PPMarketVideoError.preparation
            }
            return Self(file: output, poster: poster, duration: duration, width: frame.width,
                        height: frame.height, bytes: bytes)
        }
        throw failure
    }
}

@MainActor
struct PPMarketMediaScope {
    let uid: String
    let branch: String
    let generation: UInt

    func check() throws {
        let session = PPProSessionCoordinator.shared()
        guard !branch.isEmpty, !uid.isEmpty, session.activeUID == uid,
              !session.isTransitionInProgress, !session.isSuspendedOrLocked,
              session.sessionGeneration == generation,
              PPProviderMarketplaceManager.shared().activeInventoryBranchID == branch else {
            throw PPMarketVideoError.scopeChanged
        }
    }

    func upload(_ clip: PPMarketCatalogVideo) async throws -> [String: Any] {
        try check()
        guard let storage = PPProSessionCoordinator.shared().activeStorage() else {
            throw PPMarketVideoError.scopeChanged
        }
        let id = UUID().uuidString
        let root = storage.reference().child("petAccessories")
        let movie = root.child("\(id).mp4")
        let poster = root.child("\(id)_poster.jpg")
        let timestamp = String(Int(Date().timeIntervalSince1970))
        let common = ["uploaded_by": uid, "entity_type": "accessory", "media_id": id,
                      "upload_timestamp": timestamp]
        let jpeg = StorageMetadata()
        jpeg.contentType = "image/jpeg"
        jpeg.customMetadata = common.merging(["media_type": "video_thumbnail"]) { _, new in new }
        let mp4 = StorageMetadata()
        mp4.contentType = "video/mp4"
        mp4.customMetadata = common.merging([
            "media_type": "video", "duration": String(clip.duration),
            "file_size": String(clip.bytes), "thumbnail_path": poster.fullPath
        ]) { _, new in new }

        do {
            _ = try await poster.putDataAsync(clip.poster, metadata: jpeg)
            try check()
            _ = try await movie.putFileAsync(from: clip.file.url, metadata: mp4)
            try check()
            let posterURL = try await poster.downloadURL()
            let movieURL = try await movie.downloadURL()
            try check()
            guard posterURL.scheme == "https", movieURL.scheme == "https" else {
                throw PPMarketVideoError.upload
            }
            return [
                "media_type": "video", "url": movieURL.absoluteString, "video_url": movieURL.absoluteString,
                "thumbnail_url": posterURL.absoluteString, "content_type": "video/mp4",
                "duration": clip.duration, "file_size": clip.bytes, "width": clip.width, "height": clip.height,
                "thumbnail_width": clip.width, "thumbnail_height": clip.height, "thumbnail_file_size": clip.poster.count,
                "storage_path": movie.fullPath, "thumbnail_storage_path": poster.fullPath,
                "media_id": id, "uploaded_at": timestamp
            ]
        } catch {
            // Only these fresh, unsubmitted objects are safe to discard. Never
            // delete media from an existing product or an uncertain command.
            if PPProSessionCoordinator.shared().activeUID == uid {
                movie.delete { _ in }
                poster.delete { _ in }
            }
            throw (error as? PPMarketVideoError) ?? .upload
        }
    }

    // Verify the same one-item branch projection that the editor reopens.
    // Official branch reads carry their scope on the row, partner reads also
    // carry it on the response envelope.
    func confirms(productID: String, videos: [[String: Any]]) async -> Bool {
        guard !productID.isEmpty, !productID.contains("/"),
              let functions = PPProSessionCoordinator.shared().activeFunctions() else { return false }
        do {
            try check()
            let callable = functions.httpsCallable("providerListInventoryV1")
            callable.timeoutInterval = 30
            let response = try await callable.call(["branchId": branch, "itemIDs": [productID]] as [String: Any])
            try check()
            guard let payload = response.data as? [String: Any], payload["ok"] as? Bool == true,
                  payload["schemaVersion"] as? Int == 1,
                  let items = payload["items"] as? [[String: Any]], items.count == 1,
                  let data = items.first, data["itemID"] as? String == productID,
                  data["ownerID"] as? String == uid, data["branchId"] as? String == branch,
                  data["branchStockConfirmed"] as? Bool == true,
                  let media = data["imageMeta"] as? [[String: Any]],
                  let images = data["imageURLsArray"] as? [String] else { return false }
            if !PPProviderMarketplaceManager.shared().isOfficialSuperAdminSession() {
                guard payload["branchStockVersion"] as? Int == 1,
                      payload["branchId"] as? String == branch else { return false }
            }
            let saved = media.filter { $0["media_type"] as? String == "video" }
            let photos = Set(images)
            guard saved.count == videos.count else { return false }
            return videos.allSatisfy { expected in
                guard let url = expected["url"] as? String, !photos.contains(url) else { return false }
                let poster = expected["thumbnail_url"] as? String
                if let poster, photos.contains(poster) { return false }
                return saved.contains { record in
                    record["url"] as? String == url && (poster == nil || record["thumbnail_url"] as? String == poster)
                }
            }
        } catch {
            return false
        }
    }
}
