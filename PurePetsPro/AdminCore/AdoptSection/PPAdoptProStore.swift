//
//  PPAdoptProStore.swift
//  PurePetsPro
//
//  Firecore-only adoption repository. All adoption reads and mutations use
//  authenticated callable contracts; Firestore is used only by the existing
//  Chat V2 thread host after the server creates the canonical thread.
//

import Foundation
import SwiftUI
import UIKit
import CryptoKit
import FirebaseAuth
import FirebaseFirestore
@preconcurrency import FirebaseFunctions
import FirebaseStorage
import ImageIO

private struct PPAdoptProCallableResponse: @unchecked Sendable {
    let value: [String: Any]
}

private final class PPAdoptProCallablePayload: @unchecked Sendable {
    let value: [String: Any]
    init(value: [String: Any]) { self.value = value }
}

private final class PPAdoptProCallableClient: @unchecked Sendable {
    let functions: Functions
    init(functions: Functions) { self.functions = functions }
}

@MainActor
public final class PPAdoptProStore: ObservableObject {
    public static let shared = PPAdoptProStore()

    @Published public private(set) var listings: [PPAdoptListingModel] = []
    @Published public private(set) var applications: [PPAdoptApplicationModel] = []
    @Published public private(set) var eligibleAdoptionKinds: [PPAdoptMainKindOption] = []
    @Published public private(set) var selectedApplications: [PPAdoptApplicationModel] = []
    @Published public private(set) var overviewStats: [String: Int] = [:]
    @Published public private(set) var isLoading = false
    @Published public private(set) var isRefreshing = false
    @Published public private(set) var isLoadingChat = false
    @Published public var errorMessage: String?
    @Published public private(set) var successMessage: String?
    @Published public var statusFilter: String = PPAdoptListingStatus.all.rawValue
    @Published public var speciesFilter: String = PPAdoptSpecies.all.rawValue
    @Published public var searchText: String = ""

    public var totalCount: Int { listings.count }
    public var publishedCount: Int { listings.filter { $0.status == .published }.count }
    public var pendingCount: Int { listings.filter { $0.status == .pendingReview || $0.status == .needsChanges }.count }
    public var adoptedCount: Int { listings.filter { $0.status == .adopted }.count }

    public var filteredListings: [PPAdoptListingModel] {
        listings.filter { listing in
            let matchesStatus = statusFilter.isEmpty || listing.status.rawValue == statusFilter
            let matchesSpecies = speciesFilter.isEmpty || listing.species.rawValue == speciesFilter
            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            let matchesSearch = query.isEmpty ||
                listing.title.localizedCaseInsensitiveContains(query) ||
                listing.breed.localizedCaseInsensitiveContains(query) ||
                listing.locationDisplay.localizedCaseInsensitiveContains(query)
            return matchesStatus && matchesSpecies && matchesSearch
        }
    }

    @Published private(set) var organizationEpoch = UUID()
    private var pendingMedia: [UUID: StorageUploadTask] = [:]

    func invalidateOrganizationScope() {
        organizationEpoch = UUID()
        pendingMedia.values.forEach { $0.cancel() }
        pendingMedia.removeAll()
    }

    private var hasStarted = false
    private var selectedListingID: String?
    private let sessionCoordinatorKey = "PPAdoptProStore.\(UUID().uuidString)"

    public init() {
        PPProSessionCoordinator.shared().registerSessionTeardownHandler({ [weak self] _ in
            Task { @MainActor [weak self] in
                self?.resetForSessionSwitch()
            }
        }, forKey: sessionCoordinatorKey)
    }

    deinit {
        PPProSessionCoordinator.shared().unregisterSessionTeardownHandler(forKey: sessionCoordinatorKey)
    }

    public func resetForSessionSwitch() {
        invalidateOrganizationScope()
        hasStarted = false
        selectedListingID = nil
        listings = []
        applications = []
        eligibleAdoptionKinds = []
        selectedApplications = []
        overviewStats = [:]
        searchText = ""
        statusFilter = PPAdoptListingStatus.all.rawValue
        speciesFilter = PPAdoptSpecies.all.rawValue
        isLoading = false
        isRefreshing = false
        isLoadingChat = false
        errorMessage = nil
        successMessage = nil
    }

    public func start() {
        guard !hasStarted || (overviewStats.isEmpty && !isRefreshing && !isLoading && errorMessage == nil) else { return }
        hasStarted = true
        isLoading = listings.isEmpty
        Task { await refresh() }
    }

    public func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        if listings.isEmpty { isLoading = true }
        defer {
            isLoading = false
            isRefreshing = false
        }

        do {
            try await loadMyActivity()
            errorMessage = nil
        } catch {
            errorMessage = listingError(error)
        }
    }

    public func clearMessages() {
        errorMessage = nil
        successMessage = nil
    }

    public func fetchEligibleAdoptionKinds(forceRefresh: Bool = false) async throws -> [PPAdoptMainKindOption] {
        if !forceRefresh, !eligibleAdoptionKinds.isEmpty {
            return eligibleAdoptionKinds
        }
        let firestore = try requireFirestore()
        let snapshot = try await firestore
            .collection("MainKindsCollection")
            .whereField("is_eligible_for_adoption", isEqualTo: true)
            .getDocuments()

        var parsed: [PPAdoptMainKindOption] = []
        for doc in snapshot.documents {
            let data = doc.data()
            let id = (data["ID"] as? Int)
                ?? (data["ID"] as? NSNumber)?.intValue
                ?? Int(doc.documentID)
                ?? 0
            guard id > 0 else { continue }

            let sortingKey = (data["sortingKey"] as? Int)
                ?? (data["sortingKey"] as? NSNumber)?.intValue
                ?? Int.max
            let nameAr = (data["KindNameAr"] as? String) ?? ""
            let nameEn = (data["KindNameEn"] as? String) ?? ""
            let iconName = (data["KindIconName"] as? String) ?? ""

            var subKinds: [PPAdoptSubKindOption] = []
            if let rawSubs = data["SubKindsArray"] as? [[String: Any]] {
                for sub in rawSubs {
                    let subID = (sub["ID"] as? Int)
                        ?? (sub["ID"] as? NSNumber)?.intValue
                        ?? 0
                    let mainID = (sub["MainKindID"] as? Int)
                        ?? (sub["MainKindID"] as? NSNumber)?.intValue
                        ?? id
                    let subAr = (sub["SubKindNameAr"] as? String) ?? ""
                    let subEn = (sub["SubKindNameEn"] as? String) ?? ""
                    guard subID > 0, (!subAr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !subEn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) else {
                        continue
                    }
                    subKinds.append(PPAdoptSubKindOption(id: subID, mainKindId: mainID, nameAr: subAr, nameEn: subEn))
                }
            }

            parsed.append(PPAdoptMainKindOption(
                id: id,
                sortingKey: sortingKey,
                nameAr: nameAr,
                nameEn: nameEn,
                iconName: iconName,
                subKinds: subKinds
            ))
        }

        parsed.sort {
            if $0.sortingKey != $1.sortingKey { return $0.sortingKey < $1.sortingKey }
            return $0.id < $1.id
        }
        eligibleAdoptionKinds = parsed
        return parsed
    }

    public func observeApplications(for listingID: String) {
        selectedListingID = listingID
        selectedApplications = applications
            .filter { $0.listingId == listingID }
            .sorted { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) }
    }

    public func createListing(
        draft: PPAdoptListingDraft,
        mediaData: [Data] = []
    ) async -> Bool {
        do {
            let listingID = draft.id.flatMap { $0.isEmpty ? nil : $0 } ?? UUID().uuidString.lowercased()
            let petID = draft.petId.flatMap { $0.isEmpty ? nil : $0 } ?? listingID
            let uploadedAssetIDs = try await uploadMedia(mediaData, contextID: listingID, prepared: !draft.uploadPositions.isEmpty)
            let assetIDs = try orderedAssetIDs(draft, uploaded: uploadedAssetIDs)
            guard !assetIDs.isEmpty else {
                throw PPAdoptProStoreError.validation(localized("Add at least one processed pet photo.", "أضف صورة واحدة على الأقل للأليف."))
            }

            var payload = listingPayload(draft, mediaAssetIDs: assetIDs)
            payload["listingId"] = listingID
            payload["petId"] = petID
            payload["commandId"] = stableCommandID(prefix: "pro-adopt-create", payload: payload)

            let result = try await call("createAdoptionListing", payload: payload)
            successMessage = try submissionMessage(result, listingID: listingID, editing: false)
            await refresh()
            return true
        } catch {
            errorMessage = listingError(error)
            return false
        }
    }

    public func updateListing(
        id: String,
        draft: PPAdoptListingDraft,
        expectedVersion: Int,
        mediaData: [Data] = []
    ) async -> Bool {
        do {
            let uploadedAssetIDs = try await uploadMedia(mediaData, contextID: id, prepared: !draft.uploadPositions.isEmpty)
            let assetIDs = try orderedAssetIDs(draft, uploaded: uploadedAssetIDs)
            guard !assetIDs.isEmpty else {
                throw PPAdoptProStoreError.validation(localized("Keep at least one processed pet photo.", "احتفظ بصورة واحدة على الأقل للأليف."))
            }

            var payload = listingPayload(draft, mediaAssetIDs: assetIDs)
            payload["listingId"] = id
            payload["petId"] = draft.petId ?? id
            payload["expectedVersion"] = expectedVersion
            payload["commandId"] = stableCommandID(prefix: "pro-adopt-update", payload: payload)

            let result = try await call("updateAdoptionListing", payload: payload)
            successMessage = try submissionMessage(result, listingID: id, editing: true)
            await refresh()
            return true
        } catch {
            errorMessage = listingError(error)
            return false
        }
    }

    public func transitionListing(
        id: String,
        action: String,
        reason: String = "",
        expectedVersion: Int
    ) async -> Bool {
        do {
            var payload: [String: Any] = [
                "listingId": id,
                "action": action,
                "expectedVersion": expectedVersion
            ]
            if !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                payload["reason"] = reason.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            payload["commandId"] = stableCommandID(prefix: "pro-adopt-listing-transition", payload: payload)
            _ = try await call("transitionAdoptionListing", payload: payload)
            successMessage = localized("Listing status updated.", "تم تحديث حالة الإعلان.")
            await refresh()
            return true
        } catch {
            errorMessage = friendlyError(error)
            return false
        }
    }

    public func transitionApplication(
        id: String,
        action: String,
        reason: String = "",
        expectedVersion: Int,
        additionalPayload: [String: Any] = [:]
    ) async -> Bool {
        do {
            var payload: [String: Any] = [
                "applicationId": id,
                "action": action,
                "expectedVersion": expectedVersion
            ]
            if !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                payload["reason"] = reason.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            for (key, value) in additionalPayload {
                payload[key] = value
            }
            payload["commandId"] = stableCommandID(prefix: "pro-adopt-application-transition", payload: payload)
            _ = try await call("transitionAdoptionApplication", payload: payload)
            successMessage = localized("Application updated.", "تم تحديث طلب التبني.")
            await refresh()
            return true
        } catch {
            errorMessage = friendlyError(error)
            return false
        }
    }

    public func deleteListing(id: String, expectedVersion: Int) async -> Bool {
        // Adoption listings are never hard-deleted; the server owns archival.
        await transitionListing(id: id, action: "archive", expectedVersion: expectedVersion)
    }

    public func loadApplicationDetail(id: String) async throws -> [String: Any] {
        let response = try await call("communityBrowse", payload: [
            "action": "adoption_application_detail", "protocolVersion": 1,
            "id": id
        ])
        return response
    }

    public func createChatThread(for application: PPAdoptApplicationModel) async throws -> ChatThreadModel {
        guard !application.applicantUid.isEmpty else {
            throw PPAdoptProStoreError.validation(localized("Applicant identity is unavailable.", "بيانات المتقدم غير متاحة."))
        }
        guard !["completed", "rejected", "withdrawn", "not_selected", "listing_closed"].contains(application.status.lowercased()) else {
            throw PPAdoptProStoreError.validation(localized("This application is closed for messaging.", "هذا الطلب مغلق ولا يسمح بالمراسلة."))
        }
        isLoadingChat = true
        defer { isLoadingChat = false }

        let response = try await call("chatMessageCommand", payload: [
            "action": "create_or_get",
            "receiverID": application.applicantUid,
            "contextType": "adoption_application",
            "contextID": application.id,
            "sourceApp": "pro_ios",
            "sourcePlatform": "ios"
        ])

        guard let threadID = (response["threadID"] as? String) ?? (response["threadId"] as? String),
              !threadID.isEmpty else {
            throw PPAdoptProStoreError.invalidResponse
        }

        let firestore = try requireFirestore()
        let threadSnapshot = try await firestore.collection("Chats").document(threadID).getDocument()
        guard threadSnapshot.exists, let threadData = threadSnapshot.data() else {
            throw PPAdoptProStoreError.invalidResponse
        }

        let thread = ChatThreadModel(dictionary: threadData)
        thread.id = threadID
        thread.otherUser = UserModel(dict: [
            "ID": application.applicantUid,
            "uid": application.applicantUid,
            "UserName": application.applicantName,
            "displayName": application.applicantName
        ])
        thread.sourcePlatform = "ios"
        return thread
    }

    // MARK: - Server-owned read model

    private func loadMyActivity() async throws {
        let uid = try requireUID()
        let response = try await call("communityBrowse", payload: [
            "action": "my_activity",
            "limit": 100
        ])
        let activity = response["activity"] as? [String: Any] ?? response
        guard let rawListings = activity["adoptionListings"] as? [[String: Any]] else {
            throw PPAdoptProStoreError.invalidResponse
        }
        let rawApplications = activity["adoptionApplications"] as? [[String: Any]] ?? []

        let parsedListings = rawListings.compactMap { item -> PPAdoptListingModel? in
            guard item["organizationProtocol"] as? Int != 1 else { return nil }
            let id = (item["id"] as? String)
                ?? (item["listingId"] as? String)
                ?? ""
            guard !id.isEmpty else { return nil }
            return PPAdoptListingModel(dict: item, documentID: id)
        }

        // my_activity returns both submitted-by-me and received-by-me cases.
        // The provider queue contains only cases where the current UID is not
        // the applicant; organization reviewers are included by the server.
        let receivedApplications = rawApplications.filter {
            let applicantUID = $0["applicantUid"] as? String ?? ""
            return $0["organizationProtocol"] as? Int != 1 && !applicantUID.isEmpty && applicantUID != uid
        }
        let parsedApplications = receivedApplications.compactMap { item -> PPAdoptApplicationModel? in
            let id = (item["id"] as? String)
                ?? (item["applicationId"] as? String)
                ?? ""
            guard !id.isEmpty else { return nil }
            return PPAdoptApplicationModel(dict: item, documentID: id)
        }

        listings = parsedListings.sorted {
            ($0.updatedAt ?? $0.createdAt ?? .distantPast) > ($1.updatedAt ?? $1.createdAt ?? .distantPast)
        }
        applications = parsedApplications.sorted {
            ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast)
        }

        overviewStats = [
            "total": listings.count,
            "published": listings.filter { $0.status == .published }.count,
            "pending": listings.filter { $0.status == .pendingReview || $0.status == .needsChanges }.count,
            "adopted": listings.filter { $0.status == .adopted }.count,
            "applications": applications.filter { !["completed", "rejected", "withdrawn", "not_selected", "listing_closed"].contains($0.status.lowercased()) }.count
        ]

        if let selectedListingID {
            selectedApplications = applications
                .filter { $0.listingId == selectedListingID }
                .sorted { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) }
        } else {
            selectedApplications = []
        }
    }

    // MARK: - Canonical listing payload

    private func listingError(_ error: Error) -> String {
        let failure = error as NSError
        guard failure.domain == FunctionsErrorDomain, let code = FunctionsErrorCode(rawValue: failure.code) else {
            return friendlyError(error)
        }
        switch code {
        case .unauthenticated: return adoptText("unavailable")
        case .permissionDenied: return adoptText("permission")
        // prepareCommunityMediaUpload currently returns this precondition without a details code.
        case .failedPrecondition where failure.localizedDescription.contains(
            "Community media intake is unavailable until moderation is enabled"
        ):
            return adoptText("photoReviewPaused")
        case .aborted, .alreadyExists: return adoptText("conflict")
        case .unavailable, .deadlineExceeded: return adoptText("connection")
        default: return friendlyError(error)
        }
    }

    private func submissionMessage(_ result: [String: Any], listingID: String, editing: Bool) throws -> String {
        guard result["ok"] as? Bool == true, result["listingId"] as? String == listingID else {
            throw PPAdoptProStoreError.invalidResponse
        }
        guard let status = result["status"] as? String else { return adoptText(editing ? "saved" : "submitted") }
        switch status {
        case PPAdoptListingStatus.pendingReview.rawValue: return adoptText("inReview")
        case PPAdoptListingStatus.published.rawValue: return adoptText("live")
        default: return adoptText(editing ? "saved" : "submitted")
        }
    }

    private func orderedAssetIDs(_ draft: PPAdoptListingDraft, uploaded: [String]) throws -> [String] {
        // The server uses the first ID as cover. Insert finalized IDs at the positions
        // the user reviewed, even if the cover was picked during an edit.
        var ids = draft.mediaAssetIDs
        if draft.uploadPositions.isEmpty {
            ids.append(contentsOf: uploaded)
        } else {
            guard draft.uploadPositions.count == uploaded.count else { throw PPAdoptProStoreError.invalidResponse }
            for (position, id) in zip(draft.uploadPositions, uploaded) {
                guard (0...ids.count).contains(position) else { throw PPAdoptProStoreError.invalidResponse }
                ids.insert(id, at: position)
            }
        }
        return uniqueStrings(ids)
    }

    private func listingPayload(_ draft: PPAdoptListingDraft, mediaAssetIDs: [String]) -> [String: Any] {
        let country = draft.countryCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let requirements = draft.requirementsText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .prefix(10)

        let matchedKind: PPAdoptMainKindOption? = {
            if draft.categoryId > 0 {
                return eligibleAdoptionKinds.first { $0.id == draft.categoryId }
            }
            return eligibleAdoptionKinds.first { $0.derivedSpecies == draft.species }
        }()
        let categoryID = draft.categoryId > 0 ? draft.categoryId : (matchedKind?.id ?? 0)
        let trimmedCategoryName = draft.categoryName.trimmingCharacters(in: .whitespacesAndNewlines)
        let categoryName = !trimmedCategoryName.isEmpty
            ? trimmedCategoryName
            : (matchedKind?.localizedName ?? draft.species.localizedTitle)

        let profile: [String: Any] = [
            "name": (draft.organizationID.isEmpty ? draft.title : draft.petName).trimmingCharacters(in: .whitespacesAndNewlines),
            "species": draft.species.rawValue,
            "categoryName": categoryName,
            "categoryId": categoryID,
            "breed": draft.breed.trimmingCharacters(in: .whitespacesAndNewlines),
            "breedId": max(0, draft.breedId),
            "gender": draft.gender,
            "ageInMonths": max(0, draft.ageMonths),
            "size": draft.size,
            "colors": draft.colors,
            "distinctiveMarks": draft.distinctiveMarks
        ]

        var health: [String: Any] = [
            "vaccinated": draft.isVaccinated, "neutered": draft.isNeutered,
            "passport": draft.hasPassport, "microchipped": draft.isMicrochipped
        ]
        if let included = draft.includedCare { health = included }
        health["specialNeeds"] = draft.specialNeeds.trimmingCharacters(in: .whitespacesAndNewlines)
        return [
            "title": draft.title.trimmingCharacters(in: .whitespacesAndNewlines),
            "description": draft.descriptionText.trimmingCharacters(in: .whitespacesAndNewlines),
            "adoptionReason": draft.adoptionReason.trimmingCharacters(in: .whitespacesAndNewlines),
            "requirements": Array(requirements),
            "location": [
                "countryCode": country.isEmpty && draft.organizationID.isEmpty ? PPAdoptListingDraft.defaultCountryCode : country,
                "city": draft.city.trimmingCharacters(in: .whitespacesAndNewlines),
                "district": draft.district.trimmingCharacters(in: .whitespacesAndNewlines)
            ],
            "story": draft.story.trimmingCharacters(in: .whitespacesAndNewlines),
            "medicalNotes": (draft.medicalNotes.isEmpty ? draft.specialNeeds : draft.medicalNotes).trimmingCharacters(in: .whitespacesAndNewlines),
            "compatibility": [
                "children": draft.childrenCompatibility,
                "dogs": draft.dogsCompatibility,
                "cats": draft.catsCompatibility,
                "apartment": draft.apartmentCompatibility,
                "experienceLevel": draft.experienceLevel
            ],
            "health": health,
            "profile": profile,
            "mediaAssetIds": mediaAssetIDs
        ]
    }

    // MARK: - Canonical community media pipeline

    // Decode bounded, orientation-correct images away from the main actor.
    nonisolated static func organizationPhoto(_ data: Data) async throws -> Data {
        try await preparedPhoto(data)
    }

    nonisolated static func preparedPhoto(_ data: Data, maximumPixels: Int = 2048) async throws -> Data {
        guard !data.isEmpty, data.count <= 32 * 1024 * 1024 else { throw PPOrgError.photo }
        try Task.checkCancellation()
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumPixels,
            kCGImageSourceShouldCacheImmediately: true
        ]
        let bytes = NSMutableData()
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let output = CGImageDestinationCreateWithData(bytes, "public.jpeg" as CFString, 1, nil) else {
            throw PPOrgError.photo
        }
        CGImageDestinationAddImage(output, thumbnail, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
        guard CGImageDestinationFinalize(output), bytes.length > 0 && bytes.length <= 10 * 1024 * 1024 else {
            throw PPOrgError.photo
        }
        return bytes as Data
    }

    func uploadMedia(_ rawData: [Data], contextID: String, organizationID: String? = nil,
                     contextType: String = "adoption_listing", prepared alreadyPrepared: Bool = false) async throws -> [String] {
        let scope = PPOrgSession()
        guard !rawData.isEmpty else { return [] }
        guard rawData.count <= 8 else {
            throw PPAdoptProStoreError.validation(localized("Choose up to eight photos.", "اختر حتى ٨ صور."))
        }

        let normalized = try rawData.map { data -> Data in
            if organizationID != nil || alreadyPrepared { return data }
            guard let image = UIImage(data: data),
                  let jpeg = image.jpegData(compressionQuality: 0.88),
                  !jpeg.isEmpty,
                  jpeg.count <= 10 * 1024 * 1024 else {
                throw PPAdoptProStoreError.validation(localized("One selected photo is invalid or too large.", "إحدى الصور غير صالحة أو حجمها كبير."))
            }
            return jpeg
        }

        let uid = try requireUID()
        let storage = try requireStorage()
        let descriptors: [[String: Any]] = normalized.map { data in
            [
                "contentType": "image/jpeg",
                "byteSize": data.count,
                "sha256": sha256(data)
            ]
        }
        var prepare: [String: Any] = ["contextType": contextType, "contextId": contextID, "media": descriptors]
        if let organizationID {
            prepare["organizationId"] = organizationID
            prepare["protocolVersion"] = 1
        }
        prepare["commandId"] = stableCommandID(prefix: "pro-adopt-media-prepare", payload: ["uid": uid, "request": prepare])
        let prepared = try await call("prepareCommunityMediaUpload", payload: prepare)
        try scope.check()

        guard let sessionID = prepared["sessionId"] as? String,
              let remoteAssets = prepared["assets"] as? [[String: Any]],
              remoteAssets.count == normalized.count else {
            throw PPAdoptProStoreError.invalidResponse
        }

        for index in normalized.indices {
            let asset = remoteAssets[index]
            guard let assetID = asset["assetId"] as? String,
                  let storagePath = asset["storagePath"] as? String,
                  storagePath.hasPrefix("community-media-staging/\(uid)/\(sessionID)/\(assetID).") else {
                throw PPAdoptProStoreError.invalidResponse
            }
            let metadata = StorageMetadata()
            metadata.contentType = "image/jpeg"
            metadata.customMetadata = [
                "owner_uid": uid,
                "asset_id": assetID,
                "session_id": sessionID,
                "content_sha256": descriptors[index]["sha256"] as? String ?? ""
            ]
            try scope.check()
            do {
                try await put(normalized[index], at: storage.reference(withPath: storagePath), metadata: metadata)
            } catch {
                try scope.check()
                // Finalized assets reject a second staging write. Only a replay of
                // this exact prepare command can ask the server for its receipt.
                guard prepared["idempotent"] as? Bool == true else { throw error }
                break
            }
            try scope.check()
        }

        var finalize: [String: Any] = ["commandId": "pro-adopt-media-finalize-" + sessionID, "sessionId": sessionID]
        if let organizationID {
            finalize["organizationId"] = organizationID
            finalize["protocolVersion"] = 1
        }
        let finalized = try await call("finalizeCommunityMediaUpload", payload: finalize, timeout: 330)
        try scope.check()

        if finalized["rejected"] as? Bool == true || finalized["requiresManualReview"] as? Bool == true {
            if organizationID != nil { throw PPOrgError.review }
            throw PPAdoptProStoreError.validation(localized("A selected photo needs review before it can be published.", "إحدى الصور تحتاج إلى مراجعة قبل النشر."))
        }

        let assets = finalized["assets"] as? [[String: Any]] ?? []
        let assetIDs = assets.compactMap { $0["assetId"] as? String }
        let expectedIDs = remoteAssets.compactMap { $0["assetId"] as? String }
        guard assetIDs.count == normalized.count, assetIDs == expectedIDs else {
            throw PPAdoptProStoreError.invalidResponse
        }
        return assetIDs
    }

    private func put(_ data: Data, at reference: StorageReference, metadata: StorageMetadata) async throws {
        let key = UUID()
        defer { pendingMedia.removeValue(forKey: key) }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            pendingMedia[key] = reference.putData(data, metadata: metadata) { _, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: ())
                }
            }
        }
    }

    // MARK: - Organization adoption v1

    func organizationRequest(_ function: String, _ fields: [String: Any], session: PPOrgSession,
                             mutation: Bool = false, intent: String? = nil) async throws -> [String: Any] {
        try session.check()
        var request = fields
        request["protocolVersion"] = 1
        if function == "submitProviderApplication" { request["providerType"] = "organization" }
        if mutation {
            // Reconstruct the same id after a restart from immutable command inputs.
            // For repeatable chat sends, bind the persisted compose intent as well.
            guard JSONSerialization.isValidJSONObject(request) else { throw PPOrgError.invalid }
            let key = function == "submitProviderApplication" ? "idempotencyKey" : "commandId"
            request[key] = stableCommandID(prefix: "org-v1", payload: [
                "uid": session.uid, "function": function, "request": request, "intent": intent ?? ""
            ])
        }
        let result = try await call(function, payload: request)
        try session.check()
        guard result["ok"] as? Bool == true, result["featureDisabled"] as? Bool != true else {
            throw PPAdoptProStoreError.invalidResponse
        }
        return result
    }

    func saveOrganizationListing(_ draft: PPAdoptListingDraft, prior: PPAdoptListingModel?,
                                 saveAsDraft: Bool, media: [Data], session: PPOrgSession) async throws {
        try session.check()
        guard let listingID = draft.id, !listingID.isEmpty, let petID = draft.petId, !petID.isEmpty,
              !draft.organizationID.isEmpty, prior == nil || (prior?.organizationID == draft.organizationID &&
                prior?.id == listingID && prior?.organizationProtocol == 1),
              !saveAsDraft || prior == nil || prior?.status == .draft else {
            throw PPAdoptProStoreError.invalidResponse
        }
        let uploaded = try await uploadMedia(media, contextID: listingID, organizationID: draft.organizationID)
        try session.check()
        let assets = uniqueStrings(draft.mediaAssetIDs + uploaded)
        guard assets.count <= 8 && (saveAsDraft || !assets.isEmpty) else {
            throw PPAdoptProStoreError.validation(orgText("photoRequired"))
        }
        var payload = listingPayload(draft, mediaAssetIDs: assets)
        payload["listingId"] = listingID
        payload["petId"] = petID
        payload["organizationId"] = draft.organizationID
        payload["persistToPetProfiles"] = false
        payload["health"] = nil
        payload["expectedVersion"] = prior?.version ?? 0
        let function = saveAsDraft ? "saveAdoptionListingDraft" :
            (prior == nil || prior?.status == .draft ? "createAdoptionListing" : "updateAdoptionListing")
        _ = try await organizationRequest(function, payload, session: session, mutation: true)
    }

    // MARK: - Firebase / command helpers

    private func call(
        _ name: String,
        payload: [String: Any],
        timeout: TimeInterval = 45
    ) async throws -> [String: Any] {
        let uid = try requireUID()
        let generation = PPProSessionCoordinator.shared().sessionGeneration
        let client = PPAdoptProCallableClient(functions: try requireFunctions())
        let request = PPAdoptProCallablePayload(value: payload)
        let response = try await Self.performCallable(client: client, name: name, request: request, timeout: timeout)
        guard generation == PPProSessionCoordinator.shared().sessionGeneration,
              uid == PPProSessionCoordinator.shared().activeUID else { throw CancellationError() }
        try Task.checkCancellation()
        return response.value
    }

    nonisolated private static func performCallable(
        client: PPAdoptProCallableClient,
        name: String,
        request: PPAdoptProCallablePayload,
        timeout: TimeInterval
    ) async throws -> PPAdoptProCallableResponse {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<PPAdoptProCallableResponse, Error>) in
            let callable = client.functions.httpsCallable(name)
            callable.timeoutInterval = timeout
            callable.call(request.value) { result, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let response = result?.data as? [String: Any],
                      response["ok"] as? Bool != false else {
                    continuation.resume(throwing: PPAdoptProStoreError.invalidResponse)
                    return
                }
                continuation.resume(returning: PPAdoptProCallableResponse(value: response))
            }
        }
    }

    private func requireUID() throws -> String {
        guard let uid = PPProSessionCoordinator.shared().activeUID,
              !uid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw PPAdoptProStoreError.validation(localized("Sign in to continue.", "سجّل الدخول للمتابعة."))
        }
        return uid
    }

    private func requireFunctions() throws -> Functions {
        guard let functions = PPProSessionCoordinator.shared().activeFunctions() else {
            throw PPAdoptProStoreError.validation(localized("Your secure session is unavailable. Sign in again.", "جلسة الدخول الآمنة غير متاحة. سجّل الدخول مرة أخرى."))
        }
        return functions
    }

    private func requireFirestore() throws -> Firestore {
        guard let firestore = PPProSessionCoordinator.shared().activeFirestore() else {
            throw PPAdoptProStoreError.validation(localized("Your secure session is unavailable. Sign in again.", "جلسة الدخول الآمنة غير متاحة. سجّل الدخول مرة أخرى."))
        }
        return firestore
    }

    private func requireStorage() throws -> Storage {
        guard let storage = PPProSessionCoordinator.shared().activeStorage() else {
            throw PPAdoptProStoreError.validation(localized("Your secure session is unavailable. Sign in again.", "جلسة الدخول الآمنة غير متاحة. سجّل الدخول مرة أخرى."))
        }
        return storage
    }

    private func stableCommandID(prefix: String, payload: [String: Any]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])) ?? Data()
        return prefix + "-" + String(sha256(data).prefix(40))
    }

    private func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func uniqueStrings(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter {
            let value = $0.trimmingCharacters(in: .whitespacesAndNewlines)
            return !value.isEmpty && seen.insert(value).inserted
        }
    }

    private func localized(_ english: String, _ arabic: String) -> String {
        Language.isRTL() ? arabic : english
    }

    private func friendlyError(_ error: Error) -> String {
        if let storeError = error as? PPAdoptProStoreError {
            return storeError.localizedDescription
        }
        let description = (error as NSError).localizedDescription
        return description.isEmpty
            ? localized("The server could not complete this action. Please retry.", "تعذّر على الخادم إتمام الإجراء. حاول مرة أخرى.")
            : description
    }
}

private enum PPAdoptProStoreError: LocalizedError {
    case validation(String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .validation(let message): return message
        case .invalidResponse:
            return Language.isRTL()
                ? "استجابة غير مكتملة من الخادم. أعد تحميل البيانات."
                : "The server returned an incomplete response. Refresh and retry."
        }
    }
}
