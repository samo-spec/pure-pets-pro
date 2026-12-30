//
//  PPAdoptListingGuide.swift
//  PurePetsPro
//

import SwiftUI

func adoptText(_ key: String) -> String {
    Language.get("AdoptGuide_" + key, alter: nil)
}

extension Color {
    static var adoptionInk: Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 1, green: 0.53, blue: 0.65, alpha: 1)
                : UIColor.ppPressedAction.resolvedColor(with: traits)
        })
    }
}

enum PPAdoptEditorPage: Hashable, Codable, Sendable {
    case chapter(PPAdoptChapter), sections, photos, review, sending, sent

    var canResume: Bool {
        switch self {
        case .chapter, .sections, .photos, .review: true
        case .sending, .sent: false
        }
    }
}

enum PPAdoptChapter: Int, CaseIterable, Identifiable, Codable, Sendable {
    case pet, care, home, place
    var id: Int { rawValue }

    var title: String {
        switch self {
        case .pet: adoptText("pet")
        case .care: adoptText("care")
        case .home: adoptText("home")
        case .place: adoptText("place")
        }
    }

    var shortTitle: String {
        switch self {
        case .pet: adoptText("petTab")
        case .care: adoptText("careTab")
        case .home: adoptText("homeTab")
        case .place: adoptText("placeTab")
        }
    }

    var heading: String {
        switch self {
        case .pet: adoptText("introduce")
        case .care: adoptText("careQuestion")
        case .home: adoptText("homeQuestion")
        case .place: adoptText("placeQuestion")
        }
    }

    var icon: String {
        switch self {
        case .pet: "pawprint"
        case .care: "heart.text.square"
        case .home: "house"
        case .place: "mappin.and.ellipse"
        }
    }
}

enum PPAdoptCareFact: String, CaseIterable, Codable, Sendable {
    case vaccinated, neutered, passport, microchipped
    var title: String { adoptText(rawValue) }
    var symbol: String {
        switch self {
        case .vaccinated: "syringe"
        case .neutered: "heart"
        case .passport: "book"
        case .microchipped: "cpu"
        }
    }
}

enum PPAdoptCareAnswer: String, CaseIterable, Codable, Sendable {
    case unsure, yes, no
    var title: String { adoptText(rawValue) }
}

enum PPAdoptHousehold: String, CaseIterable {
    case children, dogs, cats, apartment, experience
    var title: String { adoptText(rawValue) }
    var symbol: String {
        switch self {
        case .children: "figure.child"
        case .dogs: "dog"
        case .cats: "cat"
        case .apartment: "building.2"
        case .experience: "person.2"
        }
    }
    var field: WritableKeyPath<PPAdoptListingDraft, String> {
        switch self {
        case .children: \.childrenCompatibility
        case .dogs: \.dogsCompatibility
        case .cats: \.catsCompatibility
        case .apartment: \.apartmentCompatibility
        case .experience: \.experienceLevel
        }
    }
    var options: [String] {
        self == .experience ? ["any", "first_time", "experienced"] : ["unknown", "yes", "no", "supervised"]
    }
    func label(_ value: String) -> String {
        guard options.contains(value) else { return adoptText("unknown") }
        return adoptText(value == "yes" ? "suitable" : value == "no" ? "unsuitable" : value)
    }
}

extension PPAdoptSpecies {
    var individualName: String {
        switch self {
        case .all: adoptText("unknown")
        case .dog: adoptText("dog")
        case .cat: adoptText("cat")
        case .bird: adoptText("bird")
        case .other: localizedTitle
        }
    }
}

enum PPAdoptField: Hashable {
    case photos, title, species, breed, gender, age, story, additionalStory, notes, reason, requirements, country, city, district
}

struct PPAdoptIssue {
    let chapter: PPAdoptChapter
    let field: PPAdoptField
    let message: String

    init(_ chapter: PPAdoptChapter, _ field: PPAdoptField, _ key: String) {
        self.chapter = chapter
        self.field = field
        message = adoptText(key)
    }
}

// One local, reversible draft. Only submission creates the payload snapshot.
struct PPAdoptListingGuide: Equatable {
    let hasSeparateStory: Bool
    var draft: PPAdoptListingDraft
    var photos: [PPAdoptPhoto]
    var age: String
    var answers: [PPAdoptCareFact: PPAdoptCareAnswer] = [:]
    var includeAnswers = false

    init(draft: PPAdoptListingDraft, prior: PPAdoptListingModel?) {
        self.draft = draft
        hasSeparateStory = prior.map { !$0.story.isEmpty && $0.story != $0.descriptionText } ?? false
        age = draft.ageMonths > 0 ? String(draft.ageMonths) : ""
        var seen = Set<String>()
        photos = draft.mediaAssetIDs.enumerated().compactMap { index, id in
            guard !id.isEmpty, seen.insert(id).inserted else { return nil }
            let url = draft.mediaURLs.indices.contains(index) ? draft.mediaURLs[index] : ""
            return PPAdoptPhoto(assetID: id, url: url)
        }
        if let prior {
            self.draft.size = prior.petSize
            self.draft.colors = prior.petColors
            self.draft.distinctiveMarks = prior.marks
            if self.draft.medicalNotes.isEmpty { self.draft.medicalNotes = draft.specialNeeds }
            if self.draft.requirementsText.isEmpty { self.draft.requirementsText = draft.adoptionConditions }
            for fact in PPAdoptCareFact.allCases {
                if let value = prior.recordedCare[fact.rawValue] {
                    answers[fact] = value ? .yes : .no
                }
            }
        } else {
            self.draft.species = .all
            self.draft.categoryId = 0
            self.draft.categoryName = ""
            self.draft.breedId = 0
            self.draft.breed = ""
            self.draft.gender = ""
            self.draft.size = ""
            age = ""
        }
    }

    private func clean(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var name: String { clean(draft.title).isEmpty ? adoptText("yourPet") : clean(draft.title) }
    var location: String { [draft.district, draft.city].map(clean).filter { !$0.isEmpty }.joined(separator: " · ") }
    var country: String { clean(draft.countryCode).uppercased() }
    var months: Int? {
        let value = clean(age)
        let digits = value.compactMap(\.wholeNumberValue)
        guard !digits.isEmpty, digits.count == value.count, digits.allSatisfy({ (0...9).contains($0) }) else { return nil }
        return Int(digits.map(String.init).joined())
    }
    var traits: String {
        var values: [String] = []
        let kindLabel = clean(draft.categoryName)
        if !kindLabel.isEmpty {
            values.append(kindLabel)
        } else if draft.species != .all {
            values.append(draft.species.individualName)
        }
        if let months {
            switch months {
            case 1: values.append(adoptText("oneMonth"))
            case 2: values.append(adoptText("twoMonths"))
            case 12: values.append(adoptText("oneYear"))
            default:
                let form = (3...10).contains(months % 100) ? "fewMonths" : "months"
                values.append(String(format: adoptText(form), months))
            }
        }
        if ["male", "female"].contains(draft.gender) { values.append(adoptText(draft.gender)) }
        return values.joined(separator: " · ")
    }

    var careSummary: String {
        PPAdoptCareFact.allCases.compactMap { fact -> String? in
            guard let answer = answers[fact], answer != .unsure else { return nil }
            return fact.title + " — " + answer.title
        }.joined(separator: "\n")
    }

    var notes: String {
        let text = clean(draft.medicalNotes)
        let summary = careSummary
        guard includeAnswers, !summary.isEmpty, !text.hasSuffix(summary) else { return text }
        return text.isEmpty ? summary : text + "\n" + summary
    }

    var homeSummary: String {
        let matches = PPAdoptHousehold.allCases.map { item in
            item.title + " — " + item.label(draft[keyPath: item.field])
        }
        return ([clean(draft.requirementsText)] + matches).filter { !$0.isEmpty }.joined(separator: "\n")
    }

    func summary(_ chapter: PPAdoptChapter) -> String {
        switch chapter {
        case .pet: return traits.isEmpty ? adoptText("petHint") : traits
        case .care: return notes.isEmpty ? adoptText("noNotes") : notes
        case .home: return PPAdoptHousehold.experience.label(draft.experienceLevel)
        case .place: return location.isEmpty ? adoptText("approximate") : location
        }
    }

    func issue(in chapter: PPAdoptChapter) -> PPAdoptIssue? {
        switch chapter {
        case .pet:
            if !(1...8).contains(photos.count) { return PPAdoptIssue(.pet, .photos, "photoRequired") }
            if !(1...80).contains(clean(draft.title).utf16.count) { return PPAdoptIssue(.pet, .title, "checkTitle") }
            if draft.categoryId <= 0 { return PPAdoptIssue(.pet, .species, "checkSpecies") }
            if clean(draft.breed).utf16.count > 100 { return PPAdoptIssue(.pet, .breed, "limit100") }
            if !["male", "female"].contains(draft.gender) { return PPAdoptIssue(.pet, .gender, "checkGender") }
            guard let months, (1...240).contains(months) else { return PPAdoptIssue(.pet, .age, "checkAge") }
            let story = clean(draft.descriptionText)
            if story.count < 10 || story.utf16.count > 3000 { return PPAdoptIssue(.pet, .story, "checkStory") }
            if hasSeparateStory && clean(draft.story).utf16.count > 3000 {
                return PPAdoptIssue(.pet, .additionalStory, "checkAdditional")
            }
        case .care:
            if notes.utf16.count > 1200 { return PPAdoptIssue(.care, .notes, "checkCare") }
        case .home:
            let reason = clean(draft.adoptionReason)
            if reason.count < 10 || reason.utf16.count > 600 { return PPAdoptIssue(.home, .reason, "checkReason") }
            let lines = draft.requirementsText.components(separatedBy: .newlines).map(clean).filter { !$0.isEmpty }
            if lines.count > 10 || lines.contains(where: { $0.utf16.count > 180 }) {
                return PPAdoptIssue(.home, .requirements, "checkRequirements")
            }
        case .place:
            if clean(draft.countryCode).range(of: "^[a-zA-Z]{2}$", options: .regularExpression) == nil {
                return PPAdoptIssue(.place, .country, "checkCountry")
            }
            if clean(draft.city).utf16.count > 100 { return PPAdoptIssue(.place, .city, "limit100") }
            if clean(draft.district).utf16.count > 100 { return PPAdoptIssue(.place, .district, "limit100") }
        }
        return nil
    }

    var firstIssue: PPAdoptIssue? {
        for chapter in PPAdoptChapter.allCases {
            if let issue = issue(in: chapter) { return issue }
        }
        return nil
    }

    func submission() -> PPAdoptListingDraft {
        var result = draft
        result.ageMonths = months ?? 0
        result.countryCode = country
        if !hasSeparateStory { result.story = result.descriptionText }
        result.medicalNotes = notes
        result.specialNeeds = notes
        var included: [String: Bool] = [:]
        if includeAnswers {
            for (key, value) in answers where value != .unsure { included[key.rawValue] = value == .yes }
        }
        result.includedCare = included
        result.mediaAssetIDs = photos.compactMap(\.assetID)
        result.uploadPositions = photos.indices.filter { photos[$0].data != nil }
        return result
    }
}
