//
//  PPAdoptEditorDraft.swift
//  PurePetsPro
//

import CryptoKit
import UIKit

/// A local copy of the editable answers, before submission validation or normalization.
/// Ownership, contact fields and remote photo URLs stay with the original listing.
struct PPAdoptEditorDraft: Codable, Sendable {
    enum DraftError: Error, Equatable { case stale, invalid }

    private enum Photo: Codable, Sendable {
        case existing(String)
        case added(Data)
    }

    private let listingID: String
    private let version: Int?
    let page: PPAdoptEditorPage
    let history: [PPAdoptEditorPage]
    let selectedPhotoIndex: Int?
    private let species: String
    private let categoryId: Int?
    private let categoryName: String?
    private let breedId: Int?
    private let age: String
    private let text: [String: String]
    private let answers: [PPAdoptCareFact: PPAdoptCareAnswer]
    private let includeAnswers: Bool
    private let photos: [Photo]

    // Use the same allowlist in both directions. Never replace an entire server model on resume.
    @MainActor private static let fields: [String: WritableKeyPath<PPAdoptListingDraft, String>] = [
        "title": \.title, "description": \.descriptionText, "story": \.story,
        "breed": \.breed, "gender": \.gender, "notes": \.medicalNotes,
        "reason": \.adoptionReason, "requirements": \.requirementsText,
        "children": \.childrenCompatibility, "dogs": \.dogsCompatibility,
        "cats": \.catsCompatibility, "apartment": \.apartmentCompatibility,
        "experience": \.experienceLevel, "country": \.countryCode,
        "city": \.city, "district": \.district
    ]

    @MainActor
    init(guide: PPAdoptListingGuide, version: Int?, page: PPAdoptEditorPage,
         history: [PPAdoptEditorPage], selectedPhoto: String?) throws {
        guard let id = guide.draft.id, !id.isEmpty, guide.photos.count <= 8,
              page.canResume, history.allSatisfy(\.canResume) else {
            throw DraftError.invalid
        }
        listingID = id
        self.version = version
        self.page = page
        self.history = history
        selectedPhotoIndex = guide.photos.firstIndex { $0.id == selectedPhoto }
        species = guide.draft.species.rawValue
        categoryId = guide.draft.categoryId
        categoryName = guide.draft.categoryName
        breedId = guide.draft.breedId
        age = guide.age
        text = Self.fields.mapValues { guide.draft[keyPath: $0] }
        answers = guide.answers
        includeAnswers = guide.includeAnswers
        photos = try guide.photos.map { photo in
            if let id = photo.assetID { return .existing(id) }
            guard let data = photo.data, !data.isEmpty else { throw DraftError.invalid }
            return .added(data)
        }
    }

    @MainActor
    func restore(over original: PPAdoptListingGuide, prior: PPAdoptListingModel?) async throws -> PPAdoptListingGuide {
        guard version == prior?.version, prior == nil || listingID == prior?.id else {
            throw DraftError.stale
        }
        // A decoded file must never trigger a submission or manufacture a receipt, even via Back.
        guard page.canResume, history.allSatisfy(\.canResume),
              (history.first ?? page) == .chapter(.pet),
              let species = PPAdoptSpecies(rawValue: self.species), photos.count <= 8 else {
            throw DraftError.invalid
        }
        var result = original
        if prior == nil {
            // Preserve the identity used by upload retries, even after reopening the sheet.
            guard UUID(uuidString: listingID) != nil else { throw DraftError.invalid }
            result.draft.id = listingID
            result.draft.petId = listingID
        }
        for (name, field) in Self.fields {
            guard let value = text[name] else { throw DraftError.invalid }
            result.draft[keyPath: field] = value
        }
        result.draft.species = species
        if let categoryId { result.draft.categoryId = categoryId }
        if let categoryName { result.draft.categoryName = categoryName }
        if let breedId { result.draft.breedId = breedId }
        result.age = age
        result.answers = answers
        result.includeAnswers = includeAnswers
        result.photos = []
        var remaining = original.photos
        for photo in photos {
            try Task.checkCancellation()
            switch photo {
            case .existing(let id):
                guard let index = remaining.firstIndex(where: { $0.assetID == id }) else {
                    throw DraftError.stale
                }
                result.photos.append(remaining.remove(at: index))
            case .added(let data):
                let thumbnail = try await PPAdoptProStore.preparedPhoto(data, maximumPixels: 840)
                guard let preview = UIImage(data: thumbnail) else { throw DraftError.invalid }
                result.photos.append(PPAdoptPhoto(data: data, preview: preview))
            }
        }
        return result
    }
}

/// Serialize file I/O away from the editor. There is one new draft per account
/// and a separate working copy for each of that account's existing listings.
actor PPAdoptDraftStore {
    static let shared = PPAdoptDraftStore()

    struct Key: Sendable {
        let uid: String
        let listingID: String?
    }

    private func location(for key: Key, create: Bool = false) throws -> URL {
        guard !key.uid.isEmpty else { throw PPAdoptEditorDraft.DraftError.invalid }
        var folder = URL.applicationSupportDirectory.appending(path: "AdoptionDrafts", directoryHint: .isDirectory)
        if create {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
        }
        let target = key.listingID.map { "edit:" + $0 } ?? "new"
        let scope = "\(key.uid.utf8.count):\(key.uid):\(target)"
        let name = SHA256.hash(data: Data(scope.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appending(path: name + ".plist")
    }

    func read(_ key: Key) throws -> PPAdoptEditorDraft? {
        do {
            let data = try Data(contentsOf: location(for: key), options: .mappedIfSafe)
            return try PropertyListDecoder().decode(PPAdoptEditorDraft.self, from: data)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return nil
        }
    }

    func save(_ draft: PPAdoptEditorDraft, for key: Key) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let data = try encoder.encode(draft)
        try Task.checkCancellation()
        try data.write(to: location(for: key, create: true), options: [.atomic, .completeFileProtection])
    }

    func remove(_ key: Key) throws {
        do {
            try FileManager.default.removeItem(at: location(for: key))
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            // The desired end state already holds.
        }
    }
}
