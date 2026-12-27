//
//  PPAdoptProEditSheet.swift
//  PurePetsPro
//
//  Routes personal listings and the separately authorized organization form.

import SwiftUI
import PhotosUI

public enum PPAdoptEditMode: Sendable {
    case create
    case edit(PPAdoptListingModel)
}

@MainActor
public struct PPAdoptProEditSheet: View {
    let mode: PPAdoptEditMode
    private let organization: PPOrgMembership?
    @State private var session = PPOrgSession()
    @StateObject private var organizationWork = PPOrgOperations()
    @State private var confirmedFacts = false
    @State private var organizationAge = ""
    @Environment(\.scenePhase) private var phase
    @StateObject private var store = PPAdoptProStore.shared
    @Environment(\.dismiss) private var dismiss

    // Form fields
    @State private var draft: PPAdoptListingDraft
    @State private var photoPickerItems: [PhotosPickerItem] = []
    @State private var selectedPhotoData: [Data] = []
    @State private var isLoadingPhotos = false
    @State private var isSubmitting: Bool = false
    @State private var localErrorMessage: String?

    public init(mode: PPAdoptEditMode) {
        self.init(mode: mode, organization: nil)
    }

    init(mode: PPAdoptEditMode, organization: PPOrgMembership?) {
        self.mode = mode
        self.organization = organization
        switch mode {
        case .create:
            var newDraft = PPAdoptListingDraft()
            let stableID = UUID().uuidString.lowercased()
            newDraft.id = stableID
            newDraft.petId = stableID
            if let organization {
                newDraft.organizationID = organization.id
                newDraft.organizationName = organization.name
                newDraft.countryCode = ""
                newDraft.ageMonths = 0
                newDraft.gender = ""
                newDraft.size = ""
                newDraft.species = .all
                newDraft.isVaccinated = false
                newDraft.experienceLevel = "unknown"
            }
            _draft = State(initialValue: newDraft)
        case .edit(let listing):
            _draft = State(initialValue: PPAdoptListingDraft(from: listing))
            if organization != nil {
                _organizationAge = State(initialValue: String(listing.ageMonths))
            }
        }
    }

    public var body: some View {
        if let organization {
            organizationEditor(organization)
        } else if case .edit(let listing) = mode, listing.organizationProtocol == 1 {
            PPOrgProblem(message: orgText("unavailable"))
        } else {
            PPAdoptGuidedEditor(draft: draft, prior: prior)
        }
    }

    private var prior: PPAdoptListingModel? {
        if case .edit(let listing) = mode { return listing }
        return nil
    }

    private func organizationEditor(_ organization: PPOrgMembership) -> some View {
        NavigationStack {
            Form {
                Section {
                    Text(organization.name).font(PPBrandFont.bold(22, relativeTo: .title3))
                        .accessibilityAddTraits(.isHeader)
                    Text(orgText("petPublic")).foregroundStyle(.secondary)
                    if let prior, !prior.organizationCorrection.isEmpty {
                        Label(prior.organizationCorrection, systemImage: "pencil")
                    }
                    TextField(orgText("petName"), text: $draft.petName)
                    TextField(orgText("listingTitle"), text: $draft.title)
                    Picker(orgText("species"), selection: $draft.species) {
                        Text(orgText("select")).tag(PPAdoptSpecies.all)
                        ForEach(PPAdoptSpecies.allCases.filter { $0 != .all }) { Text($0.localizedTitle).tag($0) }
                    }
                    TextField(orgText("breed"), text: $draft.breed)
                    TextField(orgText("age"), text: $organizationAge).keyboardType(.numberPad)
                    Picker(orgText("sex"), selection: $draft.gender) {
                        Text(orgText("unknown")).tag("")
                        Text(orgText("male")).tag("male")
                        Text(orgText("female")).tag("female")
                    }
                    TextField(orgText("description"), text: $draft.descriptionText, axis: .vertical).lineLimit(3...12)
                    TextField(orgText("story"), text: $draft.story, axis: .vertical).lineLimit(2...10)
                }
                mediaUploadSection.buttonStyle(.plain)
                Section(orgText("publicArea")) {
                    TextField(orgText("country"), text: $draft.countryCode)
                        .textInputAutocapitalization(.characters).autocorrectionDisabled()
                    TextField(orgText("city"), text: $draft.city)
                    TextField(orgText("district"), text: $draft.district)
                }
                Section(orgText("care")) {
                    TextField(orgText("medical"), text: $draft.medicalNotes, axis: .vertical).lineLimit(2...8)
                    TextField(orgText("reason"), text: $draft.adoptionReason, axis: .vertical).lineLimit(2...6)
                    TextField(orgText("requirements"), text: $draft.requirementsText, axis: .vertical).lineLimit(2...10)
                    compatibilityPicker(title: orgText("children"), value: $draft.childrenCompatibility)
                    compatibilityPicker(title: orgText("dogs"), value: $draft.dogsCompatibility)
                    compatibilityPicker(title: orgText("cats"), value: $draft.catsCompatibility)
                    compatibilityPicker(title: orgText("apartment"), value: $draft.apartmentCompatibility)
                }
                Section {
                    Toggle(orgText("confirmFacts"), isOn: $confirmedFacts)
                    if let localErrorMessage { PPOrgProblem(message: localErrorMessage) }
                    PPOrgPrimary(title: orgText("submitPet"), busy: isSubmitting) { submitLinked(false) }
                        .disabled(!confirmedFacts || isLoadingPhotos)
                    if prior == nil || prior?.status == .draft {
                        Button(orgText("saveDraft")) { submitLinked(true) }.frame(minHeight: 44)
                    }
                }
            }
            .font(PPBrandFont.regular(17, relativeTo: .body))
            .disabled(isSubmitting)
            .navigationTitle(orgText("pet")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(orgText("cancel")) { dismiss() }.disabled(isSubmitting)
                }
            }
        }
        .interactiveDismissDisabled(isSubmitting)
        .onDisappear { organizationWork.cancel() }
        .task(id: photoPickerItems) { await loadSelectedPhotos(photoPickerItems) }
        .onChange(of: phase) { _, phase in
            if phase == .active {
                organizationWork.run {
                    let current = try? await PPOrgAccess.load(session)
                    if current?.memberships.contains(where: { $0.id == organization.id && $0.sections.contains("listings") }) != true {
                        selectedPhotoData = []; photoPickerItems = []; dismiss()
                    }
                }
            }
        }
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
    }

    private func submitLinked(_ asDraft: Bool) {
        guard !isSubmitting, !isLoadingPhotos, session.current,
              let organization, organization.sections.contains("listings"), draft.organizationID == organization.id else { return }
        let digits = organizationAge.compactMap(\.wholeNumberValue).map(String.init).joined()
        guard !draft.petName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              draft.species != .all, digits.count == organizationAge.count,
              let months = Int(digits), (0...600).contains(months) else {
            localErrorMessage = orgText(asDraft ? "draftValidation" : "petValidation"); return
        }
        guard asDraft || (confirmedFacts && draft.countryCode.range(of: "^[A-Za-z]{2}$", options: .regularExpression) != nil &&
            !draft.city.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            draft.descriptionText.trimmingCharacters(in: .whitespacesAndNewlines).count >= 10 &&
            draft.adoptionReason.trimmingCharacters(in: .whitespacesAndNewlines).count >= 10) else {
            localErrorMessage = orgText("petValidation"); return
        }
        let requirements = draft.requirementsText.split(whereSeparator: { $0.isNewline })
        guard draft.petName.utf16.count <= 80, draft.title.utf16.count <= 120, draft.breed.utf16.count <= 100,
              draft.descriptionText.utf16.count <= 3000, draft.adoptionReason.utf16.count <= 600,
              draft.story.utf16.count <= 3000, draft.medicalNotes.utf16.count <= 1200,
              draft.city.utf16.count <= 100, draft.district.utf16.count <= 100,
              requirements.count <= 10, requirements.allSatisfy({ $0.utf16.count <= 180 }) else {
            localErrorMessage = orgText("limits"); return
        }
        guard asDraft || !draft.mediaAssetIDs.isEmpty || !selectedPhotoData.isEmpty else {
            localErrorMessage = orgText("photoRequired"); return
        }
        draft.ageMonths = months
        isSubmitting = true
        localErrorMessage = nil
        organizationWork.run {
            defer { isSubmitting = false }
            do {
                try await store.saveOrganizationListing(draft, prior: prior, saveAsDraft: asDraft, media: selectedPhotoData, session: session)
                UIAccessibility.post(notification: .announcement, argument: orgText(asDraft ? "draftSaved" : "saved"))
                dismiss()
            } catch {
                localErrorMessage = orgRecovery(error)
            }
        }
    }

    // MARK: - Media Upload Section

    private var mediaUploadSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Label(Language.isRTL() ? "صور الأليف" : "Pet Photos", systemImage: "photo.stack.fill")
                    .font(AdminType.headlineBold)
                    .foregroundStyle(AdminSurface.primaryText)
                Spacer()
                Text("\(draft.mediaAssetIDs.count + selectedPhotoData.count)/8")
                    .font(AdminType.captionBold.monospacedDigit())
                    .foregroundStyle(AdminSurface.secondaryText)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 10)], spacing: 10) {
                ForEach(Array(draft.mediaURLs.enumerated()), id: \.offset) { index, urlString in
                    ZStack(alignment: .topTrailing) {
                        AsyncImage(url: URL(string: urlString)) { phase in
                            if let image = phase.image {
                                image.resizable().aspectRatio(contentMode: .fill)
                            } else {
                                RoundedRectangle(cornerRadius: 14).fill(AdminSurface.control)
                                    .overlay(Image(systemName: "pawprint").foregroundStyle(AdminSurface.secondaryText))
                            }
                        }
                        .frame(height: 96)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        Button {
                            draft.mediaURLs.remove(at: index)
                            if index < draft.mediaAssetIDs.count {
                                draft.mediaAssetIDs.remove(at: index)
                            }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 20))
                                .foregroundStyle(.white, .black.opacity(0.65))
                        }
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel(Language.isRTL() ? "حذف الصورة" : "Remove photo")
                    }
                }

                ForEach(Array(selectedPhotoData.enumerated()), id: \.offset) { index, data in
                    ZStack(alignment: .topTrailing) {
                        if let image = UIImage(data: data) {
                            Image(uiImage: image)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(height: 96)
                                .frame(maxWidth: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        Button {
                            selectedPhotoData.remove(at: index)
                            if index < photoPickerItems.count { photoPickerItems.remove(at: index) }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 20))
                                .foregroundStyle(.white, .black.opacity(0.65))
                        }
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel(Language.isRTL() ? "حذف الصورة المحددة" : "Remove selected photo")
                    }
                }
            }

            PhotosPicker(
                selection: $photoPickerItems,
                maxSelectionCount: max(1, 8 - draft.mediaAssetIDs.count),
                matching: .images
            ) {
                HStack(spacing: 10) {
                    if isLoadingPhotos {
                        ProgressView().tint(AdminSurface.primary)
                    } else {
                        Image(systemName: "plus.rectangle.on.folder")
                            .font(.system(size: 18, weight: .semibold))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Language.isRTL() ? "اختيار صور من المكتبة" : "Choose photos from library")
                            .font(AdminType.calloutBold)
                            .foregroundStyle(AdminSurface.primaryText)
                        Text(Language.isRTL() ? "تُرفع الصور وتُراجع عبر مسار الرفع الآمن" : "Photos are uploaded and reviewed through the secure media pipeline")
                            .font(AdminType.caption)
                            .foregroundStyle(AdminSurface.secondaryText)
                    }
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AdminSurface.secondaryText)
                }
                .padding(14)
                .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .disabled(isLoadingPhotos || draft.mediaAssetIDs.count + selectedPhotoData.count >= 8)

            if isLoadingPhotos {
                ProgressView(Language.isRTL() ? "جارٍ تجهيز الصور…" : "Preparing photos…")
                    .font(AdminType.caption)
                    .tint(AdminSurface.primary)
            }
            Text(Language.isRTL()
                 ? "يجب إضافة صورة واحدة على الأقل. لا تُقبل روابط الصور الخارجية."
                 : "At least one photo is required. External image URLs are not accepted.")
                .font(AdminType.caption)
                .foregroundStyle(AdminSurface.secondaryText)
        }
        .padding(18)
        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 0.8))
    }

    private func loadSelectedPhotos(_ items: [PhotosPickerItem]) async {
        isLoadingPhotos = true
        defer { if items == photoPickerItems { isLoadingPhotos = false } }
        var loaded: [Data] = []
        for item in items.prefix(max(0, 8 - draft.mediaAssetIDs.count)) {
            if let data = try? await item.loadTransferable(type: Data.self), !data.isEmpty {
                if organization != nil {
                    guard session.current, !Task.isCancelled else { return }
                    do { loaded.append(try await PPAdoptProStore.organizationPhoto(data)) }
                    catch { localErrorMessage = orgText("photoError"); return }
                } else {
                    loaded.append(data)
                }
            }
        }
        guard !Task.isCancelled, items == photoPickerItems else { return }
        selectedPhotoData = loaded
    }

    private func compatibilityPicker(title: String, value: Binding<String>) -> some View {
        HStack {
            Text(title)
                .font(AdminType.callout)
                .foregroundStyle(AdminSurface.primaryText)
            Spacer()
            Picker(title, selection: value) {
                Text(Language.isRTL() ? "غير محدد" : "Not specified").tag("unknown")
                Text(Language.isRTL() ? "مناسب" : "Suitable").tag("yes")
                Text(Language.isRTL() ? "غير مناسب" : "Not suitable").tag("no")
                Text(Language.isRTL() ? "بإشراف" : "Supervised").tag("supervised")
            }
            .labelsHidden()
            .pickerStyle(.menu)
        }
    }
}
