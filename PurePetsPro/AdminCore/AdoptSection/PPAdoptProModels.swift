//
//  PPAdoptProModels.swift
//  PurePetsPro
//
//  NextGen V10 Category-Defining Data Models for Community Adoption Suite.
//  Matches Pure Pets Admin and Pure Pets Infra canonical contracts.
//

import SwiftUI
import FirebaseFirestore
import FirebaseAuth

// MARK: - Color Hex Extension

fileprivate extension Color {
    init(hex: String) {
        let cleanHex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleanHex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch cleanHex.count {
        case 3: // RGB (12-bit)
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6: // RGB (24-bit)
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8: // ARGB (32-bit)
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 206, 17, 85)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}

// MARK: - Species Options

public enum PPAdoptSpecies: String, CaseIterable, Identifiable, Sendable {
    case all = ""
    case dog = "dog"
    case cat = "cat"
    case bird = "bird"
    case other = "other"

    public var id: String { rawValue }

    public var titleAr: String {
        switch self {
        case .all: return "الكل"
        case .dog: return "كلاب"
        case .cat: return "قطط"
        case .bird: return "طيور"
        case .other: return "أخرى"
        }
    }

    public var titleEn: String {
        switch self {
        case .all: return "All"
        case .dog: return "Dogs"
        case .cat: return "Cats"
        case .bird: return "Birds"
        case .other: return "Other"
        }
    }

    public var localizedTitle: String {
        Language.isRTL() ? titleAr : titleEn
    }

    public var symbol: String {
        switch self {
        case .all: return "pawprint.fill"
        case .dog: return "dog.fill"
        case .cat: return "cat.fill"
        case .bird: return "bird.fill"
        case .other: return "ellipsis.circle.fill"
        }
    }

    public static func from(raw: String) -> PPAdoptSpecies {
        let lowered = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lowered.contains("dog") || lowered.contains("كلب") || lowered.contains("كلاب") { return .dog }
        if lowered.contains("cat") || lowered.contains("قط") { return .cat }
        if lowered.contains("bird") || lowered.contains("طير") || lowered.contains("طيور") || lowered.contains("طائر") { return .bird }
        if lowered.isEmpty { return .all }
        return .other
    }
}

// MARK: - Live Adoption MainKind / SubKind Options (Firestore MainKindsCollection)

public struct PPAdoptSubKindOption: Identifiable, Hashable, Sendable {
    public let id: Int
    public let mainKindId: Int
    public let nameAr: String
    public let nameEn: String

    public var localizedName: String {
        let preferred = Language.isRTL() ? nameAr : nameEn
        let fallback = Language.isRTL() ? nameEn : nameAr
        let trimmedPreferred = preferred.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedPreferred.isEmpty { return trimmedPreferred }
        return fallback.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public init(id: Int, mainKindId: Int, nameAr: String, nameEn: String) {
        self.id = id
        self.mainKindId = mainKindId
        self.nameAr = nameAr
        self.nameEn = nameEn
    }
}

public struct PPAdoptMainKindOption: Identifiable, Hashable, Sendable {
    public let id: Int
    public let sortingKey: Int
    public let nameAr: String
    public let nameEn: String
    public let iconName: String
    public let subKinds: [PPAdoptSubKindOption]

    public var localizedName: String {
        let preferred = Language.isRTL() ? nameAr : nameEn
        let fallback = Language.isRTL() ? nameEn : nameAr
        let trimmedPreferred = preferred.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedPreferred.isEmpty { return trimmedPreferred }
        return fallback.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var derivedSpecies: PPAdoptSpecies {
        let combined = "\(nameEn) \(nameAr)".lowercased()
        if combined.contains("dog") || combined.contains("كلب") || combined.contains("كلاب") { return .dog }
        if combined.contains("cat") || combined.contains("قط") { return .cat }
        if combined.contains("bird") || combined.contains("طير") || combined.contains("طيور") || combined.contains("طائر") { return .bird }
        return .other
    }

    public var symbol: String {
        let combined = "\(nameEn) \(nameAr)".lowercased()
        if combined.contains("dog") || combined.contains("كلب") || combined.contains("كلاب") { return "dog.fill" }
        if combined.contains("cat") || combined.contains("قط") { return "cat.fill" }
        if combined.contains("bird") || combined.contains("طير") || combined.contains("طيور") || combined.contains("طائر") { return "bird.fill" }
        if combined.contains("rabbit") || combined.contains("bunny") || combined.contains("أرنب") || combined.contains("ارانب") { return "hare.fill" }
        if combined.contains("fish") || combined.contains("سمك") || combined.contains("أسماك") { return "fish.fill" }
        if combined.contains("turtle") || combined.contains("tortoise") || combined.contains("سلحف") { return "tortoise.fill" }
        if combined.contains("reptile") || combined.contains("lizard") || combined.contains("زواحف") { return "lizard.fill" }
        return "pawprint.fill"
    }

    public init(
        id: Int,
        sortingKey: Int,
        nameAr: String,
        nameEn: String,
        iconName: String = "",
        subKinds: [PPAdoptSubKindOption] = []
    ) {
        self.id = id
        self.sortingKey = sortingKey
        self.nameAr = nameAr
        self.nameEn = nameEn
        self.iconName = iconName
        self.subKinds = subKinds
    }
}

// MARK: - Listing Status Options

public enum PPAdoptListingStatus: String, CaseIterable, Identifiable, Sendable {
    case all = ""
    case draft = "draft"
    case published = "published"
    case pendingReview = "pending_review"
    case needsChanges = "needs_changes"
    case paused = "paused"
    case applicationsClosed = "applications_closed"
    case matchInProgress = "match_in_progress"
    case adopted = "adopted"
    case rejected = "rejected"
    case archived = "archived"

    public var id: String { rawValue }

    public var titleAr: String {
        switch self {
        case .all: return "كل الحالات"
        case .draft: return orgText("draft")
        case .published: return "منشور نشط"
        case .pendingReview: return "بانتظار المراجعة"
        case .needsChanges: return "يتطلب تعديل"
        case .paused: return "موقوف مؤقتاً"
        case .applicationsClosed: return "الطلبات مغلقة"
        case .matchInProgress: return "مطابقة جارية"
        case .adopted: return "تم التبني"
        case .rejected: return "مرفوض"
        case .archived: return "مؤرشف"
        }
    }

    public var titleEn: String {
        switch self {
        case .all: return "All Statuses"
        case .draft: return orgText("draft")
        case .published: return "Published"
        case .pendingReview: return "Under Review"
        case .needsChanges: return "Needs Changes"
        case .paused: return "Paused"
        case .applicationsClosed: return "Applications Closed"
        case .matchInProgress: return "Match In Progress"
        case .adopted: return "Adopted"
        case .rejected: return "Rejected"
        case .archived: return "Archived"
        }
    }

    public var localizedTitle: String {
        Language.isRTL() ? titleAr : titleEn
    }

    public var symbol: String {
        switch self {
        case .all: return "square.grid.2x2"
        case .draft: return "pencil"
        case .published: return "checkmark.seal.fill"
        case .pendingReview: return "clock.badge.exclamationmark.fill"
        case .needsChanges: return "pencil.and.list.clipboard"
        case .paused: return "pause.circle.fill"
        case .applicationsClosed: return "lock.fill"
        case .matchInProgress: return "heart.circle.fill"
        case .adopted: return "house.and.flag.fill"
        case .rejected: return "xmark.octagon.fill"
        case .archived: return "archivebox.fill"
        }
    }

    public var tone: Color {
        switch self {
        case .all: return AdminSurface.primary
        case .draft: return AdminSurface.secondaryText
        case .published: return Color("#10B981") // Emerald
        case .pendingReview: return Color("#F59E0B") // Amber
        case .needsChanges: return Color("#8B5CF6") // Purple
        case .paused: return Color("#6B7280") // Gray
        case .applicationsClosed: return Color("#3B82F6") // Blue
        case .matchInProgress: return Color("#EC4899") // Pink
        case .adopted: return Color("#059669") // Dark green
        case .rejected: return Color("#EF4444") // Red
        case .archived: return Color("#9CA3AF") // Gray
        }
    }

    public static func from(raw: String) -> PPAdoptListingStatus {
        let lowered = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch lowered {
        case "published", "active", "available": return .published
        case "draft": return .draft
        case "pending_review", "pending": return .pendingReview
        case "needs_changes": return .needsChanges
        case "paused", "hidden": return .paused
        case "applications_closed", "closed": return .applicationsClosed
        case "match_in_progress": return .matchInProgress
        case "adopted": return .adopted
        case "rejected": return .rejected
        case "archived": return .archived
        default: return .published
        }
    }
}

// MARK: - Adoption Listing Model

public struct PPAdoptListingModel: Identifiable, Hashable, Sendable {
    public let id: String
    public var title: String
    public var descriptionText: String
    public var status: PPAdoptListingStatus
    public var moderationStatus: String
    public var species: PPAdoptSpecies
    public var categoryId: Int = 0
    public var categoryName: String = ""
    public var breed: String
    public var breedId: Int = 0
    public var gender: String // "male" or "female"
    public var age: String
    public var ageMonths: Int
    public var city: String
    public var district: String
    public var countryCode: String
    public var petId: String
    public var mediaURLs: [String]
    public var mediaAssetIDs: [String]
    public var adoptionReason: String
    public var requirements: [String]
    public var story: String
    public var medicalNotes: String
    public var childrenCompatibility: String
    public var dogsCompatibility: String
    public var catsCompatibility: String
    public var apartmentCompatibility: String
    public var experienceLevel: String
    public var isVaccinated: Bool
    // Keep missing legacy fields distinct from an explicit negative answer.
    var recordedCare: [String: Bool] = [:]
    public var isNeutered: Bool
    public var hasPassport: Bool
    public var isMicrochipped: Bool
    public var specialNeeds: String
    public var adoptionConditions: String
    public var applicationCount: Int
    public var isFeatured: Bool
    public var ownerUid: String
    public var ownerName: String
    public var ownerPhone: String
    public var organizationName: String
    public var organizationID = ""
    public var organizationProtocol = 0
    public var petName = ""
    public var petSize = ""
    public var petColors: [String] = []
    public var marks = ""
    public var organizationCorrection = ""
    public var selectedApplicationId: String?
    public var version: Int
    public var createdAt: Date?
    public var updatedAt: Date?

    public var primaryMediaURL: URL? {
        guard let first = mediaURLs.first, !first.isEmpty else { return nil }
        return URL(string: first)
    }

    public var locationDisplay: String {
        let trimmedCity = city.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDistrict = district.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedCity.isEmpty && !trimmedDistrict.isEmpty {
            return "\(trimmedCity) · \(trimmedDistrict)"
        }
        return trimmedCity.isEmpty ? trimmedDistrict : trimmedCity
    }

    public var genderDisplay: String {
        let lowered = gender.lowercased()
        if lowered.contains("female") || lowered.contains("أنثى") {
            return Language.isRTL() ? "أنثى ♀" : "Female ♀"
        }
        if lowered.contains("male") || lowered.contains("ذكر") {
            return Language.isRTL() ? "ذكر ♂" : "Male ♂"
        }
        return ""
    }

    public var publisherDisplay: String {
        if !organizationName.isEmpty { return organizationName }
        if !ownerName.isEmpty { return ownerName }
        return Language.isRTL() ? "فريق التبني" : "Adoption Team"
    }

    public init(
        id: String,
        title: String,
        descriptionText: String = "",
        status: PPAdoptListingStatus = .published,
        moderationStatus: String = "",
        species: PPAdoptSpecies = .other,
        categoryId: Int = 0,
        categoryName: String = "",
        breed: String = "",
        breedId: Int = 0,
        gender: String = "",
        age: String = "",
        ageMonths: Int = 0,
        city: String = "",
        district: String = "",
        countryCode: String = "",
        petId: String = "",
        mediaURLs: [String] = [],
        mediaAssetIDs: [String] = [],
        adoptionReason: String = "",
        requirements: [String] = [],
        story: String = "",
        medicalNotes: String = "",
        childrenCompatibility: String = "unknown",
        dogsCompatibility: String = "unknown",
        catsCompatibility: String = "unknown",
        apartmentCompatibility: String = "unknown",
        experienceLevel: String = "any",
        isVaccinated: Bool = false,
        isNeutered: Bool = false,
        hasPassport: Bool = false,
        isMicrochipped: Bool = false,
        specialNeeds: String = "",
        adoptionConditions: String = "",
        applicationCount: Int = 0,
        isFeatured: Bool = false,
        ownerUid: String = "",
        ownerName: String = "",
        ownerPhone: String = "",
        organizationName: String = "",
        selectedApplicationId: String? = nil,
        version: Int = 1,
        createdAt: Date? = nil,
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.descriptionText = descriptionText
        self.status = status
        self.moderationStatus = moderationStatus
        self.species = species
        self.categoryId = categoryId
        self.categoryName = categoryName
        self.breed = breed
        self.breedId = breedId
        self.gender = gender
        self.age = age
        self.ageMonths = ageMonths
        self.city = city
        self.district = district
        self.countryCode = countryCode
        self.petId = petId
        self.mediaURLs = mediaURLs
        self.mediaAssetIDs = mediaAssetIDs
        self.adoptionReason = adoptionReason
        self.requirements = requirements
        self.story = story
        self.medicalNotes = medicalNotes
        self.childrenCompatibility = childrenCompatibility
        self.dogsCompatibility = dogsCompatibility
        self.catsCompatibility = catsCompatibility
        self.apartmentCompatibility = apartmentCompatibility
        self.experienceLevel = experienceLevel
        self.isVaccinated = isVaccinated
        self.isNeutered = isNeutered
        self.hasPassport = hasPassport
        self.isMicrochipped = isMicrochipped
        self.specialNeeds = specialNeeds
        self.adoptionConditions = adoptionConditions
        self.applicationCount = applicationCount
        self.isFeatured = isFeatured
        self.ownerUid = ownerUid
        self.ownerName = ownerName
        self.ownerPhone = ownerPhone
        self.organizationName = organizationName
        self.selectedApplicationId = selectedApplicationId
        self.version = version
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    /// Initializes from canonical Firestore dictionary (supports `adoptionListings` & legacy `adopt_pets`).
    public init?(dict: [String: Any], documentID: String) {
        let snapshot = dict["pet"] as? [String: Any]
        let profile = dict["profile"] as? [String: Any]
        let managed = dict["organizationProtocol"] as? Int == 1
        // Personal edits replace profile. The linked pet snapshot may still be the original.
        let pet: [String: Any]
        if managed {
            pet = snapshot ?? profile ?? [:]
        } else {
            pet = (snapshot ?? [:]).merging(profile ?? [:]) { _, edit in edit }
        }
        let owner = (dict["owner"] as? [String: Any]) ?? [:]
        let area = (dict["location"] as? [String: Any]) ?? (dict["area"] as? [String: Any]) ?? [:]
        let health = (dict["health"] as? [String: Any]) ?? [:]
        let compatibility = (dict["compatibility"] as? [String: Any]) ?? [:]

        let fallbackTitle = (pet["name"] as? String)
            ?? (pet["displayName"] as? String)
            ?? (dict["title"] as? String)
            ?? (dict["name"] as? String)
            ?? ""
        let titleStr = (managed || profile != nil ? dict["title"] as? String : nil) ?? fallbackTitle

        let descStr = (dict["description"] as? String)
            ?? (dict["details"] as? String)
            ?? (pet["description"] as? String)
            ?? ""

        let rawSpecies = (pet["species"] as? String)
            ?? (dict["species"] as? String)
            ?? (dict["kindID"] as? String)
            ?? ""

        let categoryIdVal: Int = {
            if let v = pet["categoryId"] as? Int { return v }
            if let v = pet["categoryId"] as? NSNumber { return v.intValue }
            if let v = dict["categoryId"] as? Int { return v }
            if let v = dict["categoryId"] as? NSNumber { return v.intValue }
            return 0
        }()

        let categoryNameStr = (pet["categoryName"] as? String)
            ?? (dict["categoryName"] as? String)
            ?? ""

        let breedStr = (pet["breed"] as? String)
            ?? (dict["breed"] as? String)
            ?? (dict["breedName"] as? String)
            ?? ""

        let breedIdVal: Int = {
            if let v = pet["breedId"] as? Int { return v }
            if let v = pet["breedId"] as? NSNumber { return v.intValue }
            if let v = dict["breedId"] as? Int { return v }
            if let v = dict["breedId"] as? NSNumber { return v.intValue }
            return 0
        }()

        let genderStr = (pet["gender"] as? String)
            ?? (pet["sex"] as? String)
            ?? (dict["gender"] as? String)
            ?? ""

        let ageStr = (pet["age"] as? String)
            ?? (dict["petAge"] as? String)
            ?? (dict["age"] as? String)
            ?? ""

        let ageMonthsVal = (pet["ageInMonths"] as? Int)
            ?? (pet["ageMonths"] as? Int)
            ?? (dict["ageMonths"] as? Int)
            ?? 0

        let cityStr = (area["city"] as? String)
            ?? (dict["city"] as? String)
            ?? (dict["cityName"] as? String)
            ?? ""

        let districtStr = (area["district"] as? String)
            ?? (dict["district"] as? String)
            ?? ""

        let mediaList = dict["media"] as? [[String: Any]] ?? []
        let assetIDs = (dict["mediaAssetIds"] as? [String])
            ?? mediaList.compactMap { $0["assetId"] as? String }
        var urls: [String] = []
        for item in mediaList {
            let variants = item["variants"] as? [String: Any] ?? [:]
            if let url = (item["url"] as? String)
                ?? (item["previewUrl"] as? String)
                ?? (variants["medium"] as? String)
                ?? (variants["large"] as? String)
                ?? (variants["thumbnail"] as? String)
                ?? (item["thumbnailUrl"] as? String), !url.isEmpty {
                urls.append(url)
            }
        }
        if managed {
            // Keep media indices aligned even when a variant is pending review.
            urls = assetIDs.map { id in
                let item = mediaList.first { $0.orgString("assetId") == id } ?? [:]
                let variants = item.orgMap("variants")
                let url = ["thumbnail", "medium", "large"].map { variants[$0] as? String ?? variants.orgMap($0).orgString("url") }
                    .first { $0.hasPrefix("https://") } ?? item.orgString("url")
                return url.hasPrefix("https://") ? url : ""
            }
        } else if !assetIDs.isEmpty, !mediaList.isEmpty {
            // Never pair the next available URL with a different asset's remove/cover control.
            let keyed = mediaList.contains { !$0.orgString("assetId").isEmpty }
            urls = assetIDs.enumerated().map { index, id in
                let item = keyed ? mediaList.first { $0.orgString("assetId") == id }
                    : (mediaList.indices.contains(index) ? mediaList[index] : nil)
                guard let item else { return "" }
                let variants = item.orgMap("variants")
                let choices = [item.orgString("url"), item.orgString("previewUrl")] +
                    ["medium", "large", "thumbnail"].map { variants[$0] as? String ?? variants.orgMap($0).orgString("url") } +
                    [item.orgString("thumbnailUrl")]
                return choices.first { $0.hasPrefix("https://") } ?? ""
            }
        }
        if urls.isEmpty, let petMedia = pet["media"] as? [[String: Any]] {
            for item in petMedia {
                if let url = (item["url"] as? String) ?? (item["previewUrl"] as? String) ?? (item["thumbnailUrl"] as? String), !url.isEmpty {
                    urls.append(url)
                }
            }
        }
        if urls.isEmpty, let imgArr = dict["imageURLs"] as? [String] {
            urls = imgArr.filter { !$0.isEmpty }
        }
        if urls.isEmpty, let imgArr = dict["imageURLsArray"] as? [String] {
            urls = imgArr.filter { !$0.isEmpty }
        }
        if urls.isEmpty, let single = (dict["imageUrl"] as? String) ?? (dict["imageURL"] as? String), !single.isEmpty {
            urls = [single]
        }

        let rawStatus = (dict["status"] as? String)
            ?? ((dict["isAdopted"] as? Bool == true) ? "adopted" : "published")

        let modStatus = (dict["moderationStatus"] as? String) ?? ""

        let vaccinated = (health["vaccinated"] as? Bool)
            ?? (dict["isVaccinated"] as? Bool)
            ?? (dict["vaccinated"] as? Bool)

        let neutered = (health["neutered"] as? Bool)
            ?? (health["spayed"] as? Bool)
            ?? (dict["isNeutered"] as? Bool)
            ?? (dict["neutered"] as? Bool)

        let passport = (health["passport"] as? Bool)
            ?? (dict["hasPassport"] as? Bool)
            ?? (dict["passport"] as? Bool)

        let microchip = (health["microchipped"] as? Bool)
            ?? (dict["isMicrochipped"] as? Bool)

        let special = (health["specialNeeds"] as? String)
            ?? (dict["specialNeeds"] as? String)
            ?? ""

        let conditions = (dict["adoptionConditions"] as? String)
            ?? (dict["conditions"] as? String)
            ?? ((dict["requirements"] as? [String])?.joined(separator: "\n") ?? "")
        let reason = (dict["adoptionReason"] as? String) ?? ""
        let requirements = (dict["requirements"] as? [String]) ?? []
        let locationCountry = (area["countryCode"] as? String) ?? ""
        let storyText = (dict["story"] as? String) ?? ""
        let medicalNotesText = (dict["medicalNotes"] as? String) ?? ""
        let experience = (compatibility["experienceLevel"] as? String) ?? "any"
        let petID = (dict["petId"] as? String) ?? (pet["petId"] as? String) ?? ""
        let organization = (dict["organization"] as? [String: Any]) ?? [:]

        let appCount = (dict["applicationCount"] as? Int)
            ?? (dict["applicationsCount"] as? Int)
            ?? 0

        let featured = (dict["featured"] as? Bool)
            ?? (dict["isFeatured"] as? Bool)
            ?? false

        let ownerID = (dict["ownerUid"] as? String)
            ?? (dict["ownerId"] as? String)
            ?? (dict["ownerID"] as? String)
            ?? (dict["userID"] as? String)
            ?? ""

        let ownerNameStr = (owner["displayName"] as? String)
            ?? (dict["ownerName"] as? String)
            ?? ""

        let ownerPhoneStr = (owner["phoneNumber"] as? String)
            ?? (dict["ownerPhone"] as? String)
            ?? (dict["adopterContact"] as? String)
            ?? ""

        let orgStr = (organization["name"] as? String) ?? (organization["displayName"] as? String) ?? (dict["organizationName"] as? String) ?? ""
        let selectedApp = dict["selectedApplicationId"] as? String

        let ver = (dict["version"] as? Int) ?? 1

        let createdDate: Date? = {
            if let ts = dict["createdAt"] as? Timestamp { return ts.dateValue() }
            if let ts = dict["createdAt"] as? Double { return Date(timeIntervalSince1970: ts) }
            return nil
        }()

        let updatedDate: Date? = {
            if let ts = dict["updatedAt"] as? Timestamp { return ts.dateValue() }
            if let ts = dict["updatedAt"] as? Double { return Date(timeIntervalSince1970: ts) }
            return nil
        }()

        self.id = documentID
        self.title = titleStr.isEmpty ? (Language.isRTL() ? "أليف لطيف للتبني" : "Pet for Adoption") : titleStr
        self.descriptionText = descStr
        self.status = PPAdoptListingStatus.from(raw: rawStatus)
        self.moderationStatus = modStatus
        self.categoryId = categoryIdVal
        self.categoryName = categoryNameStr
        let speciesHint = rawSpecies.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? categoryNameStr : rawSpecies
        if !speciesHint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self.species = PPAdoptSpecies.from(raw: speciesHint)
        } else if managed && categoryIdVal <= 0 {
            self.species = .all
        } else {
            self.species = .other
        }
        self.breed = breedStr
        self.breedId = breedIdVal
        self.gender = genderStr
        self.age = ageStr
        self.ageMonths = ageMonthsVal
        self.city = cityStr
        self.district = districtStr
        self.countryCode = locationCountry
        self.petId = petID
        self.mediaURLs = urls
        self.mediaAssetIDs = assetIDs
        self.adoptionReason = reason
        self.requirements = requirements
        self.story = storyText
        self.medicalNotes = medicalNotesText
        self.childrenCompatibility = (compatibility["children"] as? String) ?? "unknown"
        self.dogsCompatibility = (compatibility["dogs"] as? String) ?? "unknown"
        self.catsCompatibility = (compatibility["cats"] as? String) ?? "unknown"
        self.apartmentCompatibility = (compatibility["apartment"] as? String) ?? "unknown"
        self.experienceLevel = experience
        self.recordedCare = ["vaccinated": vaccinated, "neutered": neutered, "passport": passport,
                             "microchipped": microchip].compactMapValues { $0 }
        self.isVaccinated = vaccinated ?? false
        self.isNeutered = neutered ?? false
        self.hasPassport = passport ?? false
        self.isMicrochipped = microchip ?? false
        self.specialNeeds = special
        self.adoptionConditions = conditions
        self.applicationCount = appCount
        self.isFeatured = featured
        self.ownerUid = ownerID
        self.ownerName = ownerNameStr
        self.ownerPhone = ownerPhoneStr
        self.organizationName = orgStr
        self.organizationID = dict["organizationId"] as? String ?? organization["organizationId"] as? String ?? ""
        self.organizationProtocol = dict["organizationProtocol"] as? Int ?? 0
        self.petName = pet["name"] as? String ?? ""
        self.petSize = pet["size"] as? String ?? ""
        self.petColors = pet["colors"] as? [String] ?? []
        self.marks = pet["distinctiveMarks"] as? String ?? ""
        self.organizationCorrection = dict.orgString("correction")
        self.selectedApplicationId = selectedApp
        self.version = ver
        self.createdAt = createdDate
        self.updatedAt = updatedDate
    }

    /// Exports to canonical dictionary payload
    public func toDictionary() -> [String: Any] {
        var dict: [String: Any] = [
            "id": id,
            "title": title,
            "description": descriptionText,
            "status": status.rawValue,
            "moderationStatus": moderationStatus,
            "featured": isFeatured,
            "applicationCount": applicationCount,
            "version": version,
            "pet": [
                "name": title,
                "species": species.rawValue,
                "categoryId": categoryId,
                "categoryName": categoryName,
                "breed": breed,
                "breedId": breedId,
                "gender": gender,
                "age": age,
                "ageMonths": ageMonths
            ],
            "health": [
                "vaccinated": isVaccinated,
                "neutered": isNeutered,
                "passport": hasPassport,
                "microchipped": isMicrochipped,
                "specialNeeds": specialNeeds
            ],
            "location": [
                "countryCode": countryCode,
                "city": city,
                "district": district
            ],
            "petId": petId,
            "mediaAssetIds": mediaAssetIDs,
            "adoptionReason": adoptionReason,
            "requirements": requirements,
            "story": story,
            "medicalNotes": medicalNotes,
            "compatibility": [
                "children": childrenCompatibility,
                "dogs": dogsCompatibility,
                "cats": catsCompatibility,
                "apartment": apartmentCompatibility,
                "experienceLevel": experienceLevel
            ],
            "adoptionConditions": adoptionConditions,
            "media": mediaURLs.map { ["url": $0, "previewUrl": $0] },
            "imageURLs": mediaURLs,
            "ownerUid": ownerUid,
            "ownerName": ownerName,
            "ownerPhone": ownerPhone,
            "organizationId": organizationID,
            "organizationProtocol": organizationProtocol,
            "organizationName": organizationName
        ]
        if let selectedApp = selectedApplicationId {
            dict["selectedApplicationId"] = selectedApp
        }
        return dict
    }
}

// MARK: - Adoption Application Question & Answer Item

public struct PPAdoptQuestionAnswer: Hashable, Sendable {
    public let questionId: String
    public let label: String
    public let answer: String

    public init(questionId: String, label: String, answer: String) {
        self.questionId = questionId
        self.label = label
        self.answer = answer
    }
}

// MARK: - Adoption Application Model

public struct PPAdoptApplicationModel: Identifiable, Hashable, Sendable {
    public let id: String
    public let listingId: String
    public let applicantUid: String
    public let listingOwnerUid: String
    public let applicantName: String
    public let applicantPhone: String
    public var status: String
    public let message: String
    public let statusReason: String
    public let statusReasonCode: String
    public let activeQuestionRequestId: String
    public let answers: [String: String]
    public let questionAnswers: [PPAdoptQuestionAnswer]
    public let version: Int
    public let createdAt: Date?
    public let updatedAt: Date?

    public var statusDisplay: String {
        switch status.lowercased() {
        case "unavailable": return orgText("unavailable")
        case "submitted": return Language.isRTL() ? "طلب جديد" : "Submitted"
        case "under_review": return Language.isRTL() ? "قيد المراجعة" : "Under Review"
        case "questions": return Language.isRTL() ? "استفسارات" : "Questions"
        case "meet_and_greet": return Language.isRTL() ? "لقاء تعريفي" : "Meet & Greet"
        case "home_check": return Language.isRTL() ? "فحص المنزل" : "Home Check"
        case "approved": return Language.isRTL() ? "تمت الموافقة" : "Approved"
        case "rejected": return Language.isRTL() ? "مرفوض" : "Rejected"
        case "withdrawn": return orgText("withdrew")
        case "handover": return Language.isRTL() ? "تسليم الأليف" : "Handover"
        case "completed": return Language.isRTL() ? "مكتمل" : "Completed"
        case "not_selected": return Language.isRTL() ? "تم اختيار متقدم آخر" : "Not Selected"
        case "listing_closed": return Language.isRTL() ? "أُغلق الإعلان" : "Listing Closed"
        default: return status
        }
    }

    public var statusTone: Color {
        switch status.lowercased() {
        case "submitted": return Color(hex: "#F59E0B")
        case "under_review": return Color(hex: "#8B5CF6")
        case "approved", "completed": return Color(hex: "#10B981")
        case "not_selected", "listing_closed": return Color(hex: "#6B7280")
        case "rejected", "withdrawn": return Color(hex: "#EF4444")
        case "meet_and_greet", "handover": return Color(hex: "#3B82F6")
        default: return Color(hex: "#6B7280")
        }
    }

    public init?(dict: [String: Any], documentID: String) {
        self.id = documentID
        self.listingId = (dict["listingId"] as? String) ?? ""
        self.applicantUid = (dict["applicantUid"] as? String) ?? (dict["userId"] as? String) ?? ""
        self.listingOwnerUid = (dict["listingOwnerUid"] as? String) ?? ""
        let applicant = dict["applicant"] as? [String: Any] ?? [:]
        self.applicantName = (applicant["displayName"] as? String) ?? (dict["applicantName"] as? String) ?? (dict["name"] as? String) ?? (Language.isRTL() ? "متقدم للتبني" : "Applicant")
        self.applicantPhone = (applicant["phoneNumber"] as? String) ?? (dict["applicantPhone"] as? String) ?? (dict["phone"] as? String) ?? ""
        self.status = (dict["status"] as? String) ?? "submitted"
        self.message = (dict["message"] as? String) ?? (dict["notes"] as? String) ?? ""
        self.statusReason = (dict["statusReason"] as? String) ?? ""
        self.statusReasonCode = (dict["statusReasonCode"] as? String) ?? ""
        self.activeQuestionRequestId = (dict["activeQuestionRequestId"] as? String) ?? ""
        self.answers = (dict["answers"] as? [String: String]) ?? [:]

        var parsedQA: [PPAdoptQuestionAnswer] = []
        if let rawList = dict["questionAnswers"] as? [[String: Any]] {
            for item in rawList {
                let preferredLabel = Language.isRTL() ? item["labelAr"] as? String : item["labelEn"] as? String
                let fallbackLabel = Language.isRTL() ? item["labelEn"] as? String : item["labelAr"] as? String
                let qId = (item["questionId"] as? String) ?? ""
                let label = [preferredLabel, fallbackLabel, qId].compactMap { $0 }.first { !$0.isEmpty } ?? qId

                let val: String
                if let selectedOptions = item["selectedOptions"] as? [[String: Any]], !selectedOptions.isEmpty {
                    let optionLabels = selectedOptions.compactMap { opt -> String? in
                        let optPref = Language.isRTL() ? opt["labelAr"] as? String : opt["labelEn"] as? String
                        let optFall = Language.isRTL() ? opt["labelEn"] as? String : opt["labelAr"] as? String
                        return [optPref, optFall, opt["id"] as? String].compactMap { $0 }.first { !$0.isEmpty }
                    }
                    val = optionLabels.joined(separator: " · ")
                } else if let answerStr = item["answer"] as? String {
                    val = answerStr
                } else if let answerArr = item["answer"] as? [String] {
                    val = answerArr.joined(separator: " · ")
                } else {
                    val = ""
                }

                if !label.isEmpty && !val.isEmpty {
                    parsedQA.append(PPAdoptQuestionAnswer(questionId: qId, label: label, answer: val))
                }
            }
        }
        self.questionAnswers = parsedQA
        self.version = (dict["version"] as? Int) ?? 1

        self.createdAt = {
            if let ts = dict["createdAt"] as? Timestamp { return ts.dateValue() }
            if let ts = dict["createdAt"] as? Double { return Date(timeIntervalSince1970: ts) }
            return nil
        }()

        self.updatedAt = {
            if let ts = dict["updatedAt"] as? Timestamp { return ts.dateValue() }
            if let ts = dict["updatedAt"] as? Double { return Date(timeIntervalSince1970: ts) }
            return nil
        }()
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    public static func == (lhs: PPAdoptApplicationModel, rhs: PPAdoptApplicationModel) -> Bool {
        lhs.id == rhs.id
    }
}

// MARK: - Draft Model for Create / Edit Form

public struct PPAdoptListingDraft: Sendable, Equatable {
    static let defaultCountryCode = "QA"

    public var id: String?
    public var petId: String?
    public var title: String = ""
    public var descriptionText: String = ""
    public var species: PPAdoptSpecies = .dog
    public var categoryId: Int = 0
    public var categoryName: String = ""
    public var breed: String = ""
    public var breedId: Int = 0
    public var gender: String = "male" // "male" or "female"
    public var age: String = ""
    public var ageMonths: Int = 12
    public var city: String = ""
    public var district: String = ""
    public var countryCode: String = PPAdoptListingDraft.defaultCountryCode
    public var mediaURLs: [String] = []
    public var mediaAssetIDs: [String] = []
    // Client-only positions in the final photo strip. Never serialized as listing fields.
    var uploadPositions: [Int] = []
    var includedCare: [String: Bool]?
    public var adoptionReason: String = ""
    public var requirementsText: String = ""
    public var story: String = ""
    public var medicalNotes: String = ""
    public var childrenCompatibility: String = "unknown"
    public var dogsCompatibility: String = "unknown"
    public var catsCompatibility: String = "unknown"
    public var apartmentCompatibility: String = "unknown"
    public var experienceLevel: String = "any"
    public var size: String = "medium"
    public var colors: [String] = []
    public var distinctiveMarks: String = ""
    public var isVaccinated: Bool = false
    public var isNeutered: Bool = false
    public var hasPassport: Bool = false
    public var isMicrochipped: Bool = false
    public var specialNeeds: String = ""
    public var adoptionConditions: String = ""
    public var status: PPAdoptListingStatus = .published
    public var ownerPhone: String = ""
    public var organizationName: String = ""
    public var organizationID = ""
    public var petName = ""

    public init() {}

    public init(from listing: PPAdoptListingModel) {
        self.id = listing.id
        self.petId = listing.petId.isEmpty ? listing.id : listing.petId
        self.title = listing.title
        self.descriptionText = listing.descriptionText
        self.species = listing.species
        self.categoryId = listing.categoryId
        self.categoryName = listing.categoryName
        self.breed = listing.breed
        self.breedId = listing.breedId
        self.gender = listing.gender
        self.age = listing.age
        self.ageMonths = listing.ageMonths
        self.city = listing.city
        self.district = listing.district
        let country = listing.countryCode.trimmingCharacters(in: .whitespacesAndNewlines)
        self.countryCode = country.isEmpty ? Self.defaultCountryCode : country
        self.mediaURLs = listing.mediaURLs
        self.mediaAssetIDs = listing.mediaAssetIDs
        self.adoptionReason = listing.adoptionReason
        self.requirementsText = listing.requirements.joined(separator: "\n")
        self.story = listing.story
        self.medicalNotes = listing.medicalNotes
        self.childrenCompatibility = listing.childrenCompatibility
        self.dogsCompatibility = listing.dogsCompatibility
        self.catsCompatibility = listing.catsCompatibility
        self.apartmentCompatibility = listing.apartmentCompatibility
        self.experienceLevel = listing.experienceLevel
        self.isVaccinated = listing.isVaccinated
        self.isNeutered = listing.isNeutered
        self.hasPassport = listing.hasPassport
        self.isMicrochipped = listing.isMicrochipped
        self.specialNeeds = listing.specialNeeds
        self.adoptionConditions = listing.adoptionConditions
        self.size = "medium"
        self.status = listing.status
        self.ownerPhone = listing.ownerPhone
        self.organizationName = listing.organizationName
        self.organizationID = listing.organizationID
        self.petName = listing.petName
        if listing.organizationProtocol == 1 {
            self.countryCode = listing.countryCode
            self.size = listing.petSize
            self.colors = listing.petColors
            self.distinctiveMarks = listing.marks
        }
    }
}
