//
//  PPAdoptProEditSheet.swift
//  PurePetsPro
//
//  NextGen V10 Category-Defining Listing Creation & Editing Sheet for Pure Pets Pro.
//  Provides comprehensive traits authoring, photo gallery, health passport toggles, and server validation.
//

import SwiftUI
import PhotosUI

public enum PPAdoptEditMode: Sendable {
    case create
    case edit(PPAdoptListingModel)
}

@MainActor
public struct PPAdoptProEditSheet: View {
    let mode: PPAdoptEditMode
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
        self.mode = mode
        switch mode {
        case .create:
            var newDraft = PPAdoptListingDraft()
            let stableID = UUID().uuidString.lowercased()
            newDraft.id = stableID
            newDraft.petId = stableID
            _draft = State(initialValue: newDraft)
        case .edit(let listing):
            _draft = State(initialValue: PPAdoptListingDraft(from: listing))
        }
    }

    private var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                AdminSurface.background.ignoresSafeArea()

                ScrollView {
                    LazyVStack(spacing: 20) {
                        heroNotice
                        mediaUploadSection
                        basicInfoSection
                        healthPassportSection
                        adoptionConditionsSection
                        locationAndContactSection
                        actionFooter
                    }
                    .padding(16)
                    .padding(.bottom, 40)
                }
            }
            .navigationTitle(isEditing ? (Language.isRTL() ? "تعديل قائمة التبني" : "Edit Adoption Listing") : (Language.isRTL() ? "إضافة أليف للتبني" : "New Adoption Pet"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(Language.isRTL() ? "إلغاء" : "Cancel") {
                        dismiss()
                    }
                    .font(AdminType.callout)
                    .foregroundStyle(AdminSurface.secondaryText)
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        submitForm()
                    } label: {
                        if isSubmitting {
                            ProgressView()
                                .tint(.white)
                                .frame(width: 20, height: 20)
                        } else {
                            Text(isEditing ? (Language.isRTL() ? "حفظ" : "Save") : (Language.isRTL() ? "نشر" : "Publish"))
                                .font(AdminType.calloutBold)
                        }
                    }
                    .disabled(isSubmitting || draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(
                        draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? Color.gray.opacity(0.4)
                            : Color(hex: "#E11D48"),
                        in: Capsule()
                    )
                }
            }
            .overlay(alignment: .top) {
                if let error = localErrorMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(AdminSurface.crimson)
                        Text(error)
                            .font(AdminType.calloutBold)
                            .foregroundStyle(AdminSurface.primaryText)
                        Spacer()
                        Button { localErrorMessage = nil } label: {
                            Image(systemName: "xmark").font(.system(size: 11, weight: .bold))
                        }
                    }
                    .padding(14)
                    .background(AdminSurface.crimson.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(16)
                }
            }
        }
        .onChange(of: photoPickerItems) { newItems in
            Task { await loadSelectedPhotos(newItems) }
        }
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
    }

    // MARK: - Hero Notice

    private var heroNotice: some View {
        HStack(spacing: 12) {
            Image(systemName: "heart.circle.fill")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(Color(hex: "#E11D48"))
            VStack(alignment: .leading, spacing: 3) {
                Text(isEditing ? (Language.isRTL() ? "تحديث بيانات الأليف" : "Update Pet Details") : (Language.isRTL() ? "إنشاء إعلان تبني موثق" : "Create Verified Pet Profile"))
                    .font(AdminType.calloutBold)
                    .foregroundStyle(AdminSurface.primaryText)
                Text(Language.isRTL()
                     ? "املأ التفاصيل بدقة لتمكين العائلات من اتخاذ قرار التبني المسؤول."
                     : "Provide complete details to help families adopt responsibly.")
                    .font(AdminType.caption)
                    .foregroundStyle(AdminSurface.secondaryText)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Color(hex: "#E11D48").opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color(hex: "#E11D48").opacity(0.18), lineWidth: 0.8))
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
                        .padding(5)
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
                        .padding(5)
                        .accessibilityLabel(Language.isRTL() ? "حذف الصورة المحددة" : "Remove selected photo")
                    }
                }
            }

            PhotosPicker(
                selection: $photoPickerItems,
                maxSelectionCount: max(0, 8 - draft.mediaAssetIDs.count),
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
        defer { isLoadingPhotos = false }
        var loaded: [Data] = []
        for item in items.prefix(max(0, 8 - draft.mediaAssetIDs.count)) {
            if let data = try? await item.loadTransferable(type: Data.self), !data.isEmpty {
                loaded.append(data)
            }
        }
        selectedPhotoData = loaded
    }

    // MARK: - Basic Information Section

    private var basicInfoSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(Language.isRTL() ? "البيانات الأساسية للأليف" : "Basic Information", systemImage: "pawprint.fill")
                .font(AdminType.headlineBold)
                .foregroundStyle(AdminSurface.primaryText)

            // Title / Name Field
            VStack(alignment: .leading, spacing: 5) {
                Text(Language.isRTL() ? "اسم أو عنوان القائمة *" : "Pet Name / Title *")
                    .font(AdminType.captionBold)
                    .foregroundStyle(AdminSurface.secondaryText)
                TextField(Language.isRTL() ? "مثال: ميمي - قط شيرازي لطيف" : "e.g. Luna - Gentle Persian Cat", text: $draft.title)
                    .font(AdminType.callout)
                    .padding(12)
                    .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            // Species Picker
            VStack(alignment: .leading, spacing: 5) {
                Text(Language.isRTL() ? "فصيلة الأليف" : "Species")
                    .font(AdminType.captionBold)
                    .foregroundStyle(AdminSurface.secondaryText)
                HStack(spacing: 8) {
                    ForEach([PPAdoptSpecies.dog, PPAdoptSpecies.cat, PPAdoptSpecies.bird, PPAdoptSpecies.other]) { sp in
                        let isSelected = draft.species == sp
                        Button {
                            draft.species = sp
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: sp.symbol)
                                Text(sp.localizedTitle)
                            }
                            .font(isSelected ? AdminType.captionBold : AdminType.caption)
                            .foregroundStyle(isSelected ? Color.white : AdminSurface.secondaryText)
                            .padding(.horizontal, 10)
                            .frame(height: 34)
                            .background(isSelected ? Color(hex: "#E11D48") : AdminSurface.control, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Breed & Gender
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(Language.isRTL() ? "السلالة" : "Breed")
                        .font(AdminType.captionBold)
                        .foregroundStyle(AdminSurface.secondaryText)
                    TextField(Language.isRTL() ? "مثال: جولدن ريتريفر" : "e.g. Golden Retriever", text: $draft.breed)
                        .font(AdminType.callout)
                        .padding(12)
                        .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text(Language.isRTL() ? "الجنس" : "Gender")
                        .font(AdminType.captionBold)
                        .foregroundStyle(AdminSurface.secondaryText)
                    HStack(spacing: 6) {
                        genderOption(value: "male", title: Language.isRTL() ? "ذكر ♂" : "Male ♂", color: .blue)
                        genderOption(value: "female", title: Language.isRTL() ? "أنثى ♀" : "Female ♀", color: .pink)
                    }
                }
            }

            // Age In Months
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(Language.isRTL() ? "العمر التقريبي:" : "Approximate Age:")
                        .font(AdminType.captionBold)
                        .foregroundStyle(AdminSurface.secondaryText)
                    Spacer()
                    Text(String(format: Language.isRTL() ? "%d شهر (%g سنة)" : "%d mo (%g yrs)", draft.ageMonths, Double(draft.ageMonths) / 12.0))
                        .font(AdminType.captionBold.monospacedDigit())
                        .foregroundStyle(AdminSurface.primary)
                }
                Stepper(value: $draft.ageMonths, in: 1...240) {
                    Text(String(format: Language.isRTL() ? "%d شهر" : "%d months", draft.ageMonths))
                        .font(AdminType.callout)
                }
                .padding(8)
                .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            // Story / Description
            VStack(alignment: .leading, spacing: 5) {
                Text(Language.isRTL() ? "قصة الأليف وسلوكه" : "Pet Story & Temperament")
                    .font(AdminType.captionBold)
                    .foregroundStyle(AdminSurface.secondaryText)
                TextEditor(text: $draft.descriptionText)
                    .frame(minHeight: 90)
                    .padding(8)
                    .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(18)
        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 0.8))
    }

    private func genderOption(value: String, title: String, color: Color) -> some View {
        let isSelected = draft.gender.lowercased() == value
        return Button {
            draft.gender = value
        } label: {
            Text(title)
                .font(isSelected ? AdminType.captionBold : AdminType.caption)
                .foregroundStyle(isSelected ? Color.white : AdminSurface.secondaryText)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(isSelected ? color : AdminSurface.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Health Passport Section

    private var healthPassportSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(Language.isRTL() ? "الجواز الصحي والرعاية الطبية" : "Health & Medical Status", systemImage: "cross.case.fill")
                .font(AdminType.headlineBold)
                .foregroundStyle(Color(hex: "#10B981"))

            Toggle(isOn: $draft.isVaccinated) {
                Label(Language.isRTL() ? "تطعيمات مكتملة وموثقة" : "Vaccinations Up-To-Date", systemImage: "checkmark.shield.fill")
                    .font(AdminType.callout)
            }
            .tint(Color(hex: "#10B981"))

            Divider().overlay(AdminSurface.hairline)

            Toggle(isOn: $draft.isNeutered) {
                Label(Language.isRTL() ? "معقم / مخصي" : "Neutered / Spayed", systemImage: "heart.slash.fill")
                    .font(AdminType.callout)
            }
            .tint(Color(hex: "#10B981"))

            Divider().overlay(AdminSurface.hairline)

            Toggle(isOn: $draft.hasPassport) {
                Label(Language.isRTL() ? "يملك دفتر / جواز صحي" : "Pet Passport / Card", systemImage: "book.closed.fill")
                    .font(AdminType.callout)
            }
            .tint(Color(hex: "#10B981"))

            Divider().overlay(AdminSurface.hairline)

            Toggle(isOn: $draft.isMicrochipped) {
                Label(Language.isRTL() ? "مركب له شريحة إلكترونية" : "Microchipped", systemImage: "cpu.fill")
                    .font(AdminType.callout)
            }
            .tint(Color(hex: "#10B981"))

            // Special needs
            VStack(alignment: .leading, spacing: 5) {
                Text(Language.isRTL() ? "ملاحظات طبية أو حمية خاصة (اختياري)" : "Medical Notes / Diet (Optional)")
                    .font(AdminType.captionBold)
                    .foregroundStyle(AdminSurface.secondaryText)
                TextField(Language.isRTL() ? "مثال: يحتاج طعاماً خاصاً بالحساسية" : "e.g. Hypoallergenic diet required", text: $draft.specialNeeds)
                    .font(AdminType.callout)
                    .padding(12)
                    .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(18)
        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 0.8))
    }

    // MARK: - Adoption Conditions Section

    private var adoptionConditionsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(Language.isRTL() ? "سبب التبني ومتطلبات الأسرة" : "Adoption Reason & Requirements", systemImage: "checklist")
                .font(AdminType.headlineBold)
                .foregroundStyle(AdminSurface.primaryText)

            VStack(alignment: .leading, spacing: 5) {
                Text(Language.isRTL() ? "لماذا يحتاج الأليف إلى التبني؟ *" : "Why does this pet need adoption? *")
                    .font(AdminType.captionBold)
                    .foregroundStyle(AdminSurface.secondaryText)
                TextEditor(text: $draft.adoptionReason)
                    .frame(minHeight: 72)
                    .padding(8)
                    .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(Language.isRTL() ? "متطلبات الأسرة (كل شرط في سطر)" : "Family requirements (one per line)")
                    .font(AdminType.captionBold)
                    .foregroundStyle(AdminSurface.secondaryText)
                TextEditor(text: $draft.requirementsText)
                    .frame(minHeight: 80)
                    .padding(8)
                    .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(Language.isRTL() ? "التوافق مع المنزل" : "Home Compatibility")
                    .font(AdminType.calloutBold)
                    .foregroundStyle(AdminSurface.primaryText)
                compatibilityPicker(title: Language.isRTL() ? "الأطفال" : "Children", value: $draft.childrenCompatibility)
                compatibilityPicker(title: Language.isRTL() ? "الكلاب" : "Dogs", value: $draft.dogsCompatibility)
                compatibilityPicker(title: Language.isRTL() ? "القطط" : "Cats", value: $draft.catsCompatibility)
                compatibilityPicker(title: Language.isRTL() ? "الشقق" : "Apartment living", value: $draft.apartmentCompatibility)
                Picker(Language.isRTL() ? "خبرة الأسرة" : "Family experience", selection: $draft.experienceLevel) {
                    Text(Language.isRTL() ? "أي مستوى" : "Any experience").tag("any")
                    Text(Language.isRTL() ? "مبتدئة" : "First-time").tag("first_time")
                    Text(Language.isRTL() ? "ذات خبرة" : "Experienced").tag("experienced")
                }
                .font(AdminType.callout)
            }
        }
        .padding(18)
        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 0.8))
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

    // MARK: - Location & Contact Section

    private var locationAndContactSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(Language.isRTL() ? "موقع الأليف" : "Pet Location", systemImage: "mappin.and.ellipse")
                .font(AdminType.headlineBold)
                .foregroundStyle(AdminSurface.primaryText)

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(Language.isRTL() ? "كود الدولة" : "Country code")
                        .font(AdminType.captionBold)
                        .foregroundStyle(AdminSurface.secondaryText)
                    TextField("EG", text: $draft.countryCode)
                        .font(AdminType.callout)
                        .textInputAutocapitalization(.characters)
                        .padding(12)
                        .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .frame(maxWidth: 92)

                VStack(alignment: .leading, spacing: 5) {
                    Text(Language.isRTL() ? "المدينة" : "City")
                        .font(AdminType.captionBold)
                        .foregroundStyle(AdminSurface.secondaryText)
                    TextField(Language.isRTL() ? "مثال: القاهرة" : "e.g. Cairo", text: $draft.city)
                        .font(AdminType.callout)
                        .padding(12)
                        .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(Language.isRTL() ? "الحي / المنطقة" : "District")
                    .font(AdminType.captionBold)
                    .foregroundStyle(AdminSurface.secondaryText)
                TextField(Language.isRTL() ? "مثال: المعادي" : "e.g. Maadi", text: $draft.district)
                    .font(AdminType.callout)
                    .padding(12)
                    .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            Text(Language.isRTL()
                 ? "تتم مشاركة بيانات التواصل من خلال محادثة طلب التبني الآمنة، ولا تُنشر أرقام الهواتف في الإعلان."
                 : "Contact stays inside the secure adoption case chat; phone numbers are not published in the listing.")
                .font(AdminType.caption)
                .foregroundStyle(AdminSurface.secondaryText)
        }
        .padding(18)
        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 0.8))
    }

    // MARK: - Action Footer

    private var actionFooter: some View {
        Button {
            submitForm()
        } label: {
            HStack(spacing: 8) {
                if isSubmitting {
                    ProgressView().tint(.white)
                }
                Text(isEditing ? (Language.isRTL() ? "حفظ التغييرات" : "Save Changes") : (Language.isRTL() ? "نشر قائمة التبني" : "Publish Adoption Listing"))
                    .font(AdminType.calloutBold)
            }
            .foregroundStyle(Color.white)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(
                LinearGradient(
                    colors: [Color(hex: "#E11D48"), Color(hex: "#BE123C")],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .shadow(color: Color(hex: "#E11D48").opacity(0.3), radius: 8, x: 0, y: 4)
        }
        .disabled(isSubmitting || draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    // MARK: - Submission Logic

    private func submitForm() {
        let trimmedTitle = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            localErrorMessage = Language.isRTL() ? "عنوان القائمة مطلوب." : "Title is required."
            return
        }
        guard draft.adoptionReason.trimmingCharacters(in: .whitespacesAndNewlines).count >= 10 else {
            localErrorMessage = Language.isRTL() ? "اكتب سبباً واضحاً للتبني (10 أحرف على الأقل)." : "Add a clear adoption reason (at least 10 characters)."
            return
        }
        guard draft.descriptionText.trimmingCharacters(in: .whitespacesAndNewlines).count >= 10 else {
            localErrorMessage = Language.isRTL() ? "أضف وصفاً واضحاً للأليف." : "Add a clear pet description."
            return
        }
        guard !draft.mediaAssetIDs.isEmpty || !selectedPhotoData.isEmpty else {
            localErrorMessage = Language.isRTL() ? "أضف صورة واحدة على الأقل." : "Add at least one pet photo."
            return
        }

        draft.story = draft.descriptionText
        draft.medicalNotes = draft.specialNeeds

        isSubmitting = true
        localErrorMessage = nil
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()

        Task {
            switch mode {
            case .create:
                let success = await store.createListing(draft: draft, mediaData: selectedPhotoData)
                isSubmitting = false
                if success { dismiss() }
            case .edit(let existing):
                let success = await store.updateListing(id: existing.id, draft: draft, expectedVersion: existing.version, mediaData: selectedPhotoData)
                isSubmitting = false
                if success { dismiss() }
            }
        }
    }
}

fileprivate extension Color {
    init(hex: String) {
        let cleanHex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleanHex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch cleanHex.count {
        case 3:
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6:
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8:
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
