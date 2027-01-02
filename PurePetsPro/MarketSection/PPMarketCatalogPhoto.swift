import UIKit
import ImageIO
@preconcurrency import FirebaseAuth
@preconcurrency import FirebaseStorage

/// Same image preparation contract as Admin's catalog intake. Keep alpha for cutouts,
/// strip camera metadata and stay well below the strict 20 MiB Storage limit.
struct PPMarketPhotoPayload: Sendable {
    static let maxEdge = 1_800
    let data: Data
    let isPNG: Bool
    let width: Int
    let height: Int

    nonisolated static func prepare(_ sourceData: Data) async -> Self? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxEdge,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard !Task.isCancelled, !sourceData.isEmpty,
              let source = CGImageSourceCreateWithData(sourceData as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return encode(image)
    }

    nonisolated static func hasAlpha(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .first, .last, .premultipliedFirst, .premultipliedLast: return true
        default: return false
        }
    }

    nonisolated static func encode(_ image: CGImage) -> Self? {
        let maxBytes = 8 * 1_024 * 1_024
        func bytes(_ frame: CGImage, quality: CGFloat?) -> Data? {
            let buffer = NSMutableData()
            let type = quality == nil ? "public.png" : "public.jpeg"
            guard let encoder = CGImageDestinationCreateWithData(buffer, type as CFString, 1, nil) else { return nil }
            let properties = quality.map { [kCGImageDestinationLossyCompressionQuality: $0] as CFDictionary }
            CGImageDestinationAddImage(encoder, frame, properties)
            guard CGImageDestinationFinalize(encoder), buffer.length > 0, buffer.length <= maxBytes else { return nil }
            return buffer as Data
        }

        var frame = image
        if hasAlpha(image) {
            if let png = bytes(image, quality: nil) { return Self(data: png, isPNG: true, width: image.width, height: image.height) }
            // An oversized transparent PNG needs a white background before JPEG encoding.
            let bounds = CGRect(x: 0, y: 0, width: CGFloat(image.width), height: CGFloat(image.height))
            guard let context = CGContext(data: nil, width: image.width, height: image.height,
                                          bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(bounds)
            context.draw(image, in: bounds)
            guard let flattened = context.makeImage() else { return nil }
            frame = flattened
        }
        let qualityLadder: [CGFloat] = [0.82, 0.72, 0.62, 0.52, 0.50]
        for quality in qualityLadder {
            if let jpeg = bytes(frame, quality: quality) {
                return Self(data: jpeg, isPNG: false, width: frame.width, height: frame.height)
            }
        }
        return nil
    }
}

/// One receipt per selection. Both product and pharmacy saves use this exact
/// reference, metadata and retry sequence. Existing catalog objects are never replaced.
@MainActor
@objc(PPMarketCatalogPhoto)
public final class PPMarketCatalogPhoto: NSObject {
    private enum Transfer {
        case pending
        case unconfirmed
        case stored
        case ready(String)
    }

    private enum Stage: String {
        case verify, upload, link
    }

    nonisolated let id = UUID()
    @objc public let image: UIImage
    private let payload: PPMarketPhotoPayload
    private var transfer: Transfer = .pending
    private var boundScope: PPMarketMediaScope?

    init?(payload: PPMarketPhotoPayload) {
        guard let preview = UIImage(data: payload.data) else { return nil }
        image = preview
        self.payload = payload
        super.init()
    }

    // The medicine editor already owns an oriented UIImage, including camera captures.
    @objc(initWithImage:)
    public init?(image: UIImage) {
        let size = image.size
        guard size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite else { return nil }
        let scale = min(1, CGFloat(PPMarketPhotoPayload.maxEdge) / max(size.width, size.height))
        let target = CGSize(width: max(1, (size.width * scale).rounded()),
                            height: max(1, (size.height * scale).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = !(image.cgImage.map(PPMarketPhotoPayload.hasAlpha) ?? true)
        let normalized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        guard let frame = normalized.cgImage, let encoded = PPMarketPhotoPayload.encode(frame) else { return nil }
        self.image = image
        payload = encoded
        super.init()
    }

    // The URL array is image-only. Rebuild the ordered mixed gallery from it
    // so the backend cannot retain a previous cover after replacement or removal.
    @objc(metadataForPhotos:originals:videos:uploads:)
    public static func metadata(for photos: [String], originals: [[String: Any]],
                                videos: [[String: Any]], uploads: [PPMarketCatalogPhoto]) -> [[String: Any]] {
        let images = photos.map { url -> [String: Any] in
            var record = originals.first { $0["url"] as? String == url && $0["media_type"] as? String != "video" } ?? [:]
            for photo in uploads {
                guard case let .ready(storedURL) = photo.transfer, storedURL == url else { continue }
                record["width"] = photo.payload.width
                record["height"] = photo.payload.height
                break
            }
            record["url"] = url
            record["media_type"] = "image"
            return record
        }
        return (images + videos).enumerated().map { index, record in
            var metadata = record
            metadata["order"] = index
            metadata["is_primary"] = index == 0
            return metadata
        }
    }

    private func check(_ scope: PPMarketMediaScope) throws {
        try scope.check()
        guard PPProSessionCoordinator.shared().currentUser()?.uid == scope.uid else {
            throw PPMarketVideoError.scopeChanged
        }
        if let boundScope {
            guard boundScope.uid == scope.uid, boundScope.branch == scope.branch,
                  boundScope.generation == scope.generation else { throw PPMarketVideoError.scopeChanged }
        } else {
            boundScope = scope
        }
    }

    func upload(in scope: PPMarketMediaScope, refreshed: inout Bool,
                status: (String) -> Void) async throws -> String {
        let suffix = payload.isPNG ? "png" : "jpg"
        let filename = "\(id.uuidString).\(suffix)"
        let contentType = payload.isPNG ? "image/png" : "image/jpeg"
        let tags = ["uploaded_by": scope.uid, "entity_type": "accessory", "media_type": "image"]
        while true {
            try check(scope)
            if case let .ready(url) = transfer { return url }
            guard let storage = PPProSessionCoordinator.shared().activeStorage() else {
                throw PPMarketVideoError.scopeChanged
            }
            let object = storage.reference().child("petAccessories").child(filename)
            var stage: Stage = .verify
            do {
                // A lost response can leave a complete object in Storage. A second PUT
                // is an update, so read the original receipt before attempting a write.
                if case .unconfirmed = transfer {
                    status("MarketPhoto_Confirming")
                    do {
                        let receipt = try await object.getMetadata()
                        try check(scope)
                        guard receipt.path == object.fullPath, receipt.contentType == contentType,
                              receipt.size == Int64(payload.data.count),
                              tags.allSatisfy({ receipt.customMetadata?[$0.key] == $0.value }) else {
                            throw PPMarketPhotoFailure.upload
                        }
                        transfer = .stored
                    } catch let error as NSError where error.domain == StorageErrorDomain &&
                                error.code == StorageErrorCode.objectNotFound.rawValue {
                        try check(scope)
                        transfer = .pending
                    }
                }
                if case .pending = transfer {
                    stage = .upload
                    status("MarketPhoto_Uploading")
                    let metadata = StorageMetadata()
                    metadata.contentType = contentType
                    metadata.customMetadata = tags
                    transfer = .unconfirmed
                    _ = try await object.putDataAsync(payload.data, metadata: metadata)
                    try check(scope)
                    transfer = .stored
                }
                stage = .link
                status("MarketPhoto_Confirming")
                let url = try await object.downloadURL()
                try check(scope)
                guard url.scheme == "https", url.host?.isEmpty == false else { throw PPMarketPhotoFailure.link }
                transfer = .ready(url.absoluteString)
                return url.absoluteString
            } catch {
                try check(scope)
                let failure = PPMarketPhotoFailure.classify(error, retrievingLink: stage == .link)
                #if DEBUG
                print("[PPCatalogPhoto] stage=\(stage.rawValue) code=\((error as NSError).code) reason=\(failure) refreshed=\(refreshed)")
                #endif
                if !refreshed && (failure == .authentication || failure == .denied) {
                    refreshed = true
                    status("MarketPhoto_CheckingSession")
                    let recovered: Bool = await withCheckedContinuation { continuation in
                        PPProviderApplicationManager.shared().refreshActiveAuthSession { success in
                            continuation.resume(returning: success)
                        }
                    }
                    try check(scope)
                    if recovered { continue }
                }
                if failure == .missing { transfer = .pending }
                throw failure
            }
        }
    }

    @objc(uploadForOwner:branch:generation:completion:)
    public func uploadForMedicine(owner: String, branch: String, generation: UInt,
                                  completion: @escaping (String) -> Void) {
        uploadForMedicine(owner: owner, branch: branch, generation: generation, result: { url, _ in
            completion(url)
        })
    }

    // Only pass localized recovery guidance to the editor. An empty URL with
    // no message means the session changed and the draft must not be submitted.
    @objc(uploadForOwner:branch:generation:result:)
    public func uploadForMedicine(owner: String, branch: String, generation: UInt,
                                  result: @escaping (String, String?) -> Void) {
        let scope = PPMarketMediaScope(uid: owner, branch: branch, generation: generation)
        Task { @MainActor in
            var refreshed = false
            do {
                let url = try await upload(in: scope, refreshed: &refreshed) { _ in }
                result(url, nil)
            } catch PPMarketVideoError.scopeChanged {
                result("", nil)
            } catch {
                result("", PPMarketPhotoFailure.classify(error, retrievingLink: false).message)
            }
        }
    }
}

enum PPMarketPhotoFailure: Error {
    case authentication, denied, connection, quota, missing, upload, link

    private static func storageCode(_ failure: NSError) -> StorageErrorCode? {
        guard failure.domain == StorageErrorDomain else { return nil }
        return StorageErrorCode(rawValue: failure.code)
    }

    static func classify(_ error: Error, retrievingLink: Bool) -> Self {
        if let failure = error as? Self { return failure }
        let failure = error as NSError
        let cause = failure.userInfo[NSUnderlyingErrorKey] as? NSError
        let outer = storageCode(failure)
        // The Storage fetcher can wrap a token error as an unknown transport error.
        let code = outer == .unknown || outer == nil ? cause.flatMap(storageCode) : outer
        switch code {
        case .unauthenticated: return .authentication
        case .unauthorized: return .denied
        case .quotaExceeded: return .quota
        case .retryLimitExceeded: return .connection
        case .objectNotFound where retrievingLink: return .missing
        default:
            if failure.domain == NSURLErrorDomain || cause?.domain == NSURLErrorDomain { return .connection }
            return retrievingLink ? .link : .upload
        }
    }

    @MainActor var message: String {
        switch self {
        case .authentication: return marketText("MarketPhoto_Session")
        case .denied: return marketText("MarketPhoto_Denied")
        case .connection: return marketText("MarketPhoto_Connection")
        case .quota: return marketText("MarketPhoto_Quota")
        case .missing: return marketText("MarketPhoto_Missing")
        case .link: return marketText("MarketPhoto_LinkFailed")
        case .upload: return marketText("MarketPhoto_UploadFailed")
        }
    }
}
