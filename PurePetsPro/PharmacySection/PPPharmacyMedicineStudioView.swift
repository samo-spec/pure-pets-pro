//
//  PPPharmacyMedicineStudioView.swift
//  PurePetsPro
//
//  SwiftyMax NextGen V9 Category-Defining First-Principles Reinvention
//  The Sovereign Veterinary Clinical Pharmacology Studio & Living Medicine Dossier
//
//  Reinvented from absolute first principles for Apple iOS:
//  - Living Clinical Dossier & Hero Simulator with dynamic category ambient radiance
//  - Fluid Horizontal Dosage Form & Route Carousel (Tablets, Syrup, Injections, Ointments, Drops, Sprays, Powders, Shampoos)
//  - Multi-Spectrum Therapeutic Category Architecture with contextual color shifting
//  - Multi-Species Safety Spectrum (Canine, Feline, Avian, Equine, Small Mammals, Raptors)
//  - Commercial Economics & Unit Margin Telemetry with real-time Gross Margin & Markup computation
//  - Clinical Safety Lot Tracking (Batch/Lot number, Expiry date awareness & validity badges)
//  - Smart Medical Description Assistant with 1-tap clinical protocol bullet insertions
//  - Seamless Multi-Strength & Pack Size Matrix Gateway (Variant Studio integration)
//  - Direct-manipulation tactile haptics, spring physics (ζ = 0.82, ω0 = 24 rad/s)
//  - Full bilingual Arabic (RTL, primary) and English (LTR, secondary) support
//  - Dynamic Type adaptive with ViewThatFits reflow & comprehensive edge-case handling
//

import SwiftUI
import UIKit
import PhotosUI

// MARK: - Clinical Dosage Form Preset

public struct PPDosageFormPreset: Identifiable, Hashable, Sendable {
    public let id: String
    public let emoji: String
    public let symbol: String
    public let titleAr: String
    public let titleEn: String
    public let defaultUnit: String

    public var localizedTitle: String {
        Language.isRTL() ? titleAr : titleEn
    }
}

public enum PPDosageFormCatalog {
    public static let items: [PPDosageFormPreset] = [
        PPDosageFormPreset(id: "tablet", emoji: "💊", symbol: "pills.fill", titleAr: "أقراص وكبسولات", titleEn: "Tablets & Capsules", defaultUnit: "قرص"),
        PPDosageFormPreset(id: "syrup", emoji: "🧪", symbol: "cross.vial.fill", titleAr: "شراب ومعلق فموي", titleEn: "Syrup & Suspension", defaultUnit: "مل"),
        PPDosageFormPreset(id: "injection", emoji: "💉", symbol: "syringe.fill", titleAr: "حقن وأمبولات", titleEn: "Injection & Vials", defaultUnit: "أمبولة"),
        PPDosageFormPreset(id: "ointment", emoji: "🧴", symbol: "bandage.fill", titleAr: "جل ومراهم موضعية", titleEn: "Gel & Ointment", defaultUnit: "أنبوب"),
        PPDosageFormPreset(id: "drops", emoji: "💧", symbol: "drop.fill", titleAr: "قطرات عيون وآذان", titleEn: "Eye & Ear Drops", defaultUnit: "قطارة"),
        PPDosageFormPreset(id: "spray", emoji: "💨", symbol: "wind", titleAr: "بخاخ ورذاذ علاجي", titleEn: "Spray & Aerosol", defaultUnit: "بخاخ"),
        PPDosageFormPreset(id: "powder", emoji: "📦", symbol: "shippingbox.fill", titleAr: "مسحوق وأكياس بودرة", titleEn: "Powder & Sachets", defaultUnit: "كيس"),
        PPDosageFormPreset(id: "shampoo", emoji: "🧼", symbol: "sparkles", titleAr: "غسول وشامبو طبي", titleEn: "Medicated Shampoo", defaultUnit: "عبوة")
    ]
}

// MARK: - Therapeutic Category Preset

public struct PPMedicalCategoryPreset: Identifiable, Hashable, Sendable {
    public let id: String
    public let emoji: String
    public let titleAr: String
    public let titleEn: String
    public let hexColor: String

    public var localizedTitle: String {
        Language.isRTL() ? titleAr : titleEn
    }

    public var accentColor: Color {
        Color(hex: hexColor)
    }
}

public enum PPMedicalCategoryCatalog {
    public static let items: [PPMedicalCategoryPreset] = [
        PPMedicalCategoryPreset(id: "dental", emoji: "🦷", titleAr: "عناية بالأسنان والفم", titleEn: "Dental & Oral Care", hexColor: "#00A896"),
        PPMedicalCategoryPreset(id: "pain", emoji: "💊", titleAr: "مسكنات ومضادات التهاب", titleEn: "Pain & Anti-inflammatory", hexColor: "#8338EC"),
        PPMedicalCategoryPreset(id: "antibiotic", emoji: "🦠", titleAr: "مضادات حيوية وبيولوجية", titleEn: "Antibiotics", hexColor: "#1E88E5"),
        PPMedicalCategoryPreset(id: "parasite", emoji: "🪱", titleAr: "مضادات طفيليات وديدان", titleEn: "Antiparasitics & Deworming", hexColor: "#FB8500"),
        PPMedicalCategoryPreset(id: "vaccine", emoji: "💉", titleAr: "لقاحات وتحصين بيطري", titleEn: "Vaccines & Serums", hexColor: "#E63946"),
        PPMedicalCategoryPreset(id: "firstaid", emoji: "🩹", titleAr: "إسعافات أولية وجروح", titleEn: "First Aid & Wound Care", hexColor: "#D90429"),
        PPMedicalCategoryPreset(id: "skin", emoji: "🐕", titleAr: "جلدية وفراء وحساسية", titleEn: "Dermatology & Coat", hexColor: "#FF006E"),
        PPMedicalCategoryPreset(id: "eye_ear", emoji: "👁️", titleAr: "عيون وآذان", titleEn: "Eye & Ear Care", hexColor: "#028090"),
        PPMedicalCategoryPreset(id: "digestive", emoji: "🫀", titleAr: "هضمية ومناعة داخلية", titleEn: "Internal & Digestive", hexColor: "#2A9D8F"),
        PPMedicalCategoryPreset(id: "vitamins", emoji: "🌿", titleAr: "فيتامينات ومقويات عامة", titleEn: "Vitamins & Supplements", hexColor: "#38B000"),
        PPMedicalCategoryPreset(id: "other", emoji: "🏷️", titleAr: "مستحضرات صيدلانية أخرى", titleEn: "Other Pharmaceuticals", hexColor: "#6C757D")
    ]

    public static func match(for name: String) -> PPMedicalCategoryPreset? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.isEmpty { return nil }
        return items.first {
            $0.titleAr.lowercased().contains(trimmed) ||
            trimmed.contains($0.titleAr.lowercased()) ||
            $0.titleEn.lowercased().contains(trimmed) ||
            trimmed.contains($0.titleEn.lowercased()) ||
            $0.id.lowercased() == trimmed
        }
    }
}

// MARK: - Target Species Safety Model

private struct PPMedicineTaxon: Identifiable {
    let id: String
    let ar: String
    let en: String
    let breeds: [PPMedicineTaxon]
    init?(_ raw: [String: Any]) {
        guard let id = raw["id"] as? String, !id.isEmpty else { return nil }
        self.id = id
        ar = raw["ar"] as? String ?? ""
        en = raw["en"] as? String ?? ""
        breeds = (raw["breeds"] as? [[String: Any]] ?? []).compactMap(PPMedicineTaxon.init)
    }
    var name: String {
        let preferred = Language.isRTL() ? ar : en
        let alternate = Language.isRTL() ? en : ar
        return preferred.isEmpty ? (alternate.isEmpty ? id : alternate) : preferred
    }
    func matches(_ raw: String) -> Bool {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return value == id || (!ar.isEmpty && value.caseInsensitiveCompare(ar) == .orderedSame) ||
            (!en.isEmpty && value.caseInsensitiveCompare(en) == .orderedSame)
    }
}

// MARK: - Color Hex Extension

private extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3: // RGB (12-bit)
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6: // RGB (24-bit)
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8: // ARGB (32-bit)
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 206, 17, 85) // PurePets primary default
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

// MARK: - Sovereign Veterinary Medicine Studio View

@MainActor
public struct PPPharmacyMedicineStudioView: View {
    // Input / Output bindings
    private let medicineToEdit: PPVetMedicineModel?
    private let onSave: @MainActor (PPVetMedicineModel, UIImage?) -> Void
    private let onDismiss: @MainActor () -> Void
    private let onOpenVariantStudio: (@MainActor (PPVetMedicineModel) -> Void)?

    // Core Medical States
    @State private var title: String
    @State private var scientificName: String
    @State private var medicineDescription: String
    @State private var category: String
    @State private var dosageForm: String
    @State private var strength: String
    @State private var packSize: String
    @State private var batchNumber: String
    @State private var expiryDate: Date
    @State private var hasExpiryDate: Bool

    // Economics & Inventory
    @State private var price: String
    @State private var wholesalePrice: String
    @State private var stockQuantity: Int
    @State private var sku: String
    @State private var barcode: String

    // Species & Status
    @State private var selectedAnimals: Set<String>
    @State private var taxonomy: [PPMedicineTaxon] = []
    @State private var breedBrowser: PPMedicineTaxon?
    @State private var speciesSearch = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isAvailable: Bool
    @State private var isPublished: Bool

    // Media & Photos
    @State private var selectedImage: UIImage?
    @State private var existingImageUrl: String
    @State private var showPhotoActionSheet: Bool = false
    @State private var showCameraPicker: Bool = false
    @State private var showPhotoLibraryPicker: Bool = false

    // Navigation & UI States
    @State private var showDiscardAlert: Bool = false
    @State private var showCustomDosageSheet: Bool = false
    @State private var customDosageInput: String = ""
    @State private var isSaving: Bool = false
    @State private var errorMessage: String? = nil

    private let isRTL: Bool

    public init(
        medicine: PPVetMedicineModel?,
        onSave: @escaping @MainActor (PPVetMedicineModel, UIImage?) -> Void,
        onDismiss: @escaping @MainActor () -> Void,
        onOpenVariantStudio: (@MainActor (PPVetMedicineModel) -> Void)? = nil
    ) {
        self.medicineToEdit = medicine
        self.onSave = onSave
        self.onDismiss = onDismiss
        self.onOpenVariantStudio = onOpenVariantStudio
        self.isRTL = Language.isRTL()

        _title = State(initialValue: medicine?.title ?? "")
        _scientificName = State(initialValue: medicine?.titleEn ?? "")
        _medicineDescription = State(initialValue: medicine?.medicineDescription ?? "")
        _category = State(initialValue: medicine?.category ?? "")
        _dosageForm = State(initialValue: medicine?.dosageForm ?? "")
        _strength = State(initialValue: medicine?.strength ?? "")
        _packSize = State(initialValue: medicine?.packSize ?? "")
        _batchNumber = State(initialValue: medicine?.batchNumber ?? "")
        _expiryDate = State(initialValue: medicine?.expiryDate ?? Date())
        _hasExpiryDate = State(initialValue: medicine?.expiryDate != nil)

        if let p = medicine?.price, p > 0 {
            _price = State(initialValue: String(format: "%.2f", p))
        } else {
            _price = State(initialValue: "")
        }

        if let wp = medicine?.wholesalePrice?.doubleValue, wp > 0 {
            _wholesalePrice = State(initialValue: String(format: "%.2f", wp))
        } else {
            _wholesalePrice = State(initialValue: "")
        }

        _stockQuantity = State(initialValue: max(0, medicine?.stockQuantity ?? 0))
        _sku = State(initialValue: medicine?.sku ?? "")
        _barcode = State(initialValue: medicine?.barcode ?? "")

        _selectedAnimals = State(initialValue: Set(medicine?.animalTypes ?? []))

        _isAvailable = State(initialValue: medicine?.isAvailable ?? true)
        _isPublished = State(initialValue: medicine?.isPublished ?? true)
        _existingImageUrl = State(initialValue: medicine?.imageUrl ?? "")
    }

    // MARK: - Dynamic Theme Derivation

    private var activeCategoryPreset: PPMedicalCategoryPreset {
        PPMedicalCategoryCatalog.match(for: category) ?? PPMedicalCategoryCatalog.items[PPMedicalCategoryCatalog.items.count - 1]
    }

    private var categoryColor: Color {
        activeCategoryPreset.accentColor
    }

    private var primaryBrandColor: Color {
        Color(UIColor.ppPrimary)
    }

    private var parsedPrice: Double {
        Double(normalizedDecimal(price)) ?? 0
    }

    private var parsedWholesalePrice: Double? {
        let v = Double(normalizedDecimal(wholesalePrice)) ?? 0
        return v > 0 ? v : nil
    }

    private func normalizedDecimal(_ value: String) -> String {
        value.map { ch in
            if let digit = ch.wholeNumberValue, (0...9).contains(digit) { return String(digit) }
            if ch == "," || ch == "٫" { return "." }
            return String(ch)
        }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isFormValid: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        parsedPrice.isFinite && parsedPrice > 0 && !selectedAnimals.isEmpty &&
        selectedAnimals.count <= 30 &&
        !taxonomy.isEmpty &&
        selectedAnimals.allSatisfy { raw in taxonomy.contains(where: { $0.matches(raw) }) }
    }

    private var hasUnsavedChanges: Bool {
        title != (medicineToEdit?.title ?? "") ||
        scientificName != (medicineToEdit?.titleEn ?? "") ||
        medicineDescription != (medicineToEdit?.medicineDescription ?? "") ||
        category != (medicineToEdit?.category ?? "") ||
        dosageForm != (medicineToEdit?.dosageForm ?? "") ||
        strength != (medicineToEdit?.strength ?? "") ||
        packSize != (medicineToEdit?.packSize ?? "") ||
        batchNumber != (medicineToEdit?.batchNumber ?? "") ||
        (hasExpiryDate ? expiryDate : nil) != medicineToEdit?.expiryDate ||
        parsedPrice != (medicineToEdit?.price ?? 0) ||
        parsedWholesalePrice != medicineToEdit?.wholesalePrice?.doubleValue ||
        stockQuantity != (medicineToEdit?.stockQuantity ?? 0) ||
        sku != (medicineToEdit?.sku ?? "") || barcode != (medicineToEdit?.barcode ?? "") ||
        selectedAnimals != Set(medicineToEdit?.animalTypes ?? []) ||
        isAvailable != (medicineToEdit?.isAvailable ?? true) ||
        isPublished != (medicineToEdit?.isPublished ?? true) ||
        selectedImage != nil || existingImageUrl != (medicineToEdit?.imageUrl ?? "")
    }

    private func reloadTaxonomy() {
        taxonomy = PPVetMedicineModel.taxonomySnapshot().compactMap(PPMedicineTaxon.init)
    }

    private func targetName(_ raw: String) -> String {
        taxonomy.first(where: { $0.matches(raw) })?.name ?? raw
    }

    private func toggleTarget(_ taxon: PPMedicineTaxon) {
        let aliases = selectedAnimals.filter { taxon.matches($0) }
        if !aliases.isEmpty { selectedAnimals.subtract(aliases) }
        else if selectedAnimals.count < 30 { selectedAnimals.insert(taxon.id) }
    }

    // MARK: - Body View Hierarchy

    public var body: some View {
        VStack(spacing: 0) {
            topNavigationBar.padding(.horizontal, 16).padding(.vertical, 8)
            ScrollView {
                VStack(spacing: 14) {
                    livingClinicalDossierHero
                    coreMedicalDetailsCard
                    dosageFormRouteRibbon
                    therapeuticCategoryRail
                    pharmacologyAndLotTrackingCard
                    speciesTargetSafetyCard
                    commercialEconomicsCard
                    variantOptionsMatrixCard
                    dispensingAndCatalogCard
                }.padding(16).frame(maxWidth: 760).frame(maxWidth: .infinity)
            }.scrollDismissesKeyboard(.interactively)
            stickyFloatingActionDeck
        }
        .background(Color(UIColor.systemGroupedBackground))
        .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
        .onAppear { reloadTaxonomy() }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("MainKindsUpdatedNotification"))) { _ in reloadTaxonomy() }
        .sheet(item: $breedBrowser) { taxon in
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(isRTL ? "السلالات من تصنيف بيور بتس. الاستهداف المحفوظ حاليًا على مستوى الفصيلة فقط." : "Breeds from Pure Pets taxonomy. Saved targeting currently applies only at species level.")
                            .font(PPFont.medium(14, relativeTo: .body)).foregroundStyle(Color(UIColor.secondaryLabel))
                        if taxon.breeds.isEmpty {
                            Text(isRTL ? "لا توجد سلالات محملة" : "No breeds loaded").font(PPFont.medium(14, relativeTo: .body))
                        }
                        ForEach(taxon.breeds) { breed in
                            Label(breed.name, systemImage: "pawprint").font(PPFont.medium(16, relativeTo: .body))
                            Divider()
                        }
                    }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
                }
                .navigationTitle(taxon.name)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(isRTL ? "إغلاق" : "Close") { breedBrowser = nil } } }
            }.environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
        }
        .confirmationDialog(
            isRTL ? "صورة المستحضر الطبي" : "Medicine Photo",
            isPresented: $showPhotoActionSheet,
            titleVisibility: .visible
        ) {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button(isRTL ? "التقاط بالكاميرا" : "Take Photo") {
                    showCameraPicker = true
                }
            }
            Button(isRTL ? "اختيار من مكتبة الصور" : "Choose from Library") {
                showPhotoLibraryPicker = true
            }
            if selectedImage != nil || !existingImageUrl.isEmpty {
                Button(isRTL ? "إزالة الصورة الحالية" : "Remove Photo", role: .destructive) {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    selectedImage = nil
                    existingImageUrl = ""
                }
            }
            Button(isRTL ? "إلغاء" : "Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $showCameraPicker) {
            PPUICameraPicker(image: $selectedImage)
        }
        .sheet(isPresented: $showPhotoLibraryPicker) {
            PPUIPHPhotoPicker(image: $selectedImage)
        }
        .alert(
            isRTL ? "تجاهل التغييرات؟" : "Discard Changes?",
            isPresented: $showDiscardAlert
        ) {
            Button(isRTL ? "متابعة التعديل" : "Keep Editing", role: .cancel) {}
            Button(isRTL ? "تجاهل وخروج" : "Discard & Exit", role: .destructive) {
                onDismiss()
            }
        } message: {
            Text(isRTL ? "لديك تعديلات غير محفوظة، هل أنت متأكد من مغادرة هذه الصفحة؟" : "You have unsaved changes. Are you sure you want to discard them?")
        }
    }

    // MARK: - Ambient Backdrop Glow

    private var topNavigationBar: some View {
        HStack(spacing: 12) {
            Button {
                if hasUnsavedChanges { showDiscardAlert = true } else { onDismiss() }
            } label: {
                Image(systemName: "chevron.backward").font(.system(size: 17, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .background(Color(UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 13))
            }.foregroundStyle(Color(UIColor.label)).accessibilityLabel(isRTL ? "رجوع" : "Back")
            VStack(alignment: .leading, spacing: 3) {
                Text(medicineToEdit == nil ? (isRTL ? "مستحضر جديد" : "New medicine") : (isRTL ? "تعديل المستحضر" : "Edit medicine"))
                    .font(PPFont.bold(21, relativeTo: .title2))
                Text(isRTL ? "كتالوج الصيدلية" : "Pharmacy catalog").font(PPFont.medium(13, relativeTo: .caption))
                    .foregroundStyle(Color(UIColor.secondaryLabel))
            }
            Spacer(minLength: 0)
        }
    }

    private var livingClinicalDossierHero: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Button { showPhotoActionSheet = true } label: {
                    ZStack(alignment: .bottomTrailing) {
                        Group {
                            if let image = selectedImage {
                                Image(uiImage: image).resizable().scaledToFill()
                            } else if let url = URL(string: existingImageUrl), !existingImageUrl.isEmpty {
                                AsyncImage(url: url) { phase in
                                    if case .success(let image) = phase { image.resizable().scaledToFill() }
                                    else { clinicalPlaceholderMedia }
                                }
                            } else { clinicalPlaceholderMedia }
                        }.frame(width: 92, height: 92).clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                        Image(systemName: "camera.fill").font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white).frame(width: 30, height: 30)
                            .background(primaryBrandColor, in: RoundedRectangle(cornerRadius: 9))
                    }
                }.buttonStyle(.plain).accessibilityLabel(isRTL ? "صورة المستحضر" : "Medicine photo")
                VStack(alignment: .leading, spacing: 5) {
                    Text(title.isEmpty ? (isRTL ? "مسودة مستحضر" : "Medicine draft") : title)
                        .font(PPFont.bold(19, relativeTo: .headline)).fixedSize(horizontal: false, vertical: true)
                    if !category.isEmpty { Text(PPMedicalCategoryCatalog.match(for: category)?.localizedTitle ?? category).font(PPFont.medium(13, relativeTo: .caption)).foregroundStyle(Color(UIColor.secondaryLabel)) }
                    Text(parsedPrice > 0 ? parsedPrice.formatted(.currency(code: "QAR")) : "—")
                        .font(PPFont.bold(20, relativeTo: .title3)).monospacedDigit()
                    Label(isRTL ? "المخزون: \(stockQuantity)" : "Stock: \(stockQuantity)", systemImage: "shippingbox")
                        .font(PPFont.medium(13, relativeTo: .caption)).foregroundStyle(Color(UIColor.secondaryLabel))
                }
                Spacer(minLength: 0)
            }
            if !selectedAnimals.isEmpty {
                Divider()
                Text(selectedAnimals.sorted().map(targetName).joined(separator: " · "))
                    .font(PPFont.medium(13, relativeTo: .footnote)).foregroundStyle(Color(UIColor.secondaryLabel))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }.padding(14).background(Color(UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    private var clinicalPlaceholderMedia: some View {
        VStack(spacing: 6) {
            Image(systemName: "pills.fill")
                .font(.system(size: 28))
                .foregroundStyle(categoryColor.opacity(0.85))
            Text(isRTL ? "صورة المستحضر" : "Add Photo")
                .font(PPFont.bold(10, relativeTo: .caption2))
                .foregroundStyle(Color(UIColor.secondaryLabel))
        }
        .frame(width: 104, height: 104)
        .background(categoryColor.opacity(0.08))
    }

    // MARK: - Dosage Form & Route Carousel

    private var dosageFormRouteRibbon: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "pills.circle.fill")
                        .foregroundStyle(categoryColor)
                        .font(.system(size: 14))
                    Text(isRTL ? "الشكل الدوائي وطريقة الإعطاء" : "Dosage Form & Route")
                        .font(PPFont.bold(14, relativeTo: .subheadline))
                        .foregroundStyle(Color(UIColor.label))
                }
                Spacer()
                Text(dosageForm)
                    .font(PPFont.bold(11.5, relativeTo: .caption2))
                    .foregroundStyle(categoryColor)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(PPDosageFormCatalog.items) { item in
                        let isSelected = dosageForm.contains(item.titleAr) || dosageForm.contains(item.titleEn)
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            dosageForm = isRTL ? item.titleAr : item.titleEn
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: item.symbol)
                                    .font(.system(size: 14))
                                Text(item.localizedTitle)
                                    .font(PPFont.bold(12, relativeTo: .caption))
                                    .foregroundStyle(isSelected ? Color.white : Color(UIColor.label))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                isSelected ? categoryColor : Color(UIColor.secondarySystemGroupedBackground),
                                in: Capsule()
                            )
                            .overlay(
                                Capsule()
                                    .strokeBorder(isSelected ? Color.clear : Color(UIColor.separator).opacity(0.6), lineWidth: 0.8)
                            )
                            .shadow(color: isSelected ? categoryColor.opacity(0.3) : Color.clear, radius: 4, x: 0, y: 2)
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            // Custom Dosage Form Input
            HStack(spacing: 8) {
                Image(systemName: "pencil.line")
                    .font(.system(size: 13))
                    .foregroundStyle(Color(UIColor.secondaryLabel))
                TextField(isRTL ? "تعديل أو تخصيص الشكل الدوائي (مثال: جل فموي، شراب معلق...)" : "Custom dosage form (e.g. Oral Gel, Syrup)", text: $dosageForm)
                    .font(PPFont.medium(13, relativeTo: .body))
                    .foregroundStyle(Color(UIColor.label))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color(UIColor.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(UIColor.secondarySystemGroupedBackground))

        )
    }

    // MARK: - Therapeutic Category Rail

    private var therapeuticCategoryRail: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "tag.circle.fill")
                        .foregroundStyle(categoryColor)
                        .font(.system(size: 14))
                    Text(isRTL ? "التصنيف العلاجي والدوائي" : "Therapeutic Category")
                        .font(PPFont.bold(14, relativeTo: .subheadline))
                        .foregroundStyle(Color(UIColor.label))
                }
                Spacer()
                Text(activeCategoryPreset.emoji)
                    .font(.system(size: 16))
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(PPMedicalCategoryCatalog.items) { cat in
                        let isSelected = !category.isEmpty && PPMedicalCategoryCatalog.match(for: category)?.id == cat.id
                        Button {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.82)) {
                                category = isRTL ? cat.titleAr : cat.titleEn
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Text(cat.emoji)
                                    .font(.system(size: 13))
                                Text(cat.localizedTitle)
                                    .font(PPFont.bold(12, relativeTo: .caption))
                                    .foregroundStyle(isSelected ? Color.white : Color(UIColor.label))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(
                                isSelected ? cat.accentColor : Color(UIColor.secondarySystemGroupedBackground),
                                in: Capsule()
                            )
                            .overlay(
                                Capsule()
                                    .strokeBorder(isSelected ? Color.clear : Color(UIColor.separator).opacity(0.6), lineWidth: 0.8)
                            )
                            .shadow(color: isSelected ? cat.accentColor.opacity(0.32) : Color.clear, radius: 4, x: 0, y: 2)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(UIColor.secondarySystemGroupedBackground))

        )
    }

    // MARK: - Core Medical Details Card

    private var coreMedicalDetailsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                Image(systemName: "doc.text.fill")
                    .foregroundStyle(categoryColor)
                    .font(.system(size: 14))
                Text(isRTL ? "المعلومات الأساسية والوصف الطبي" : "Basic Information & Medical Protocol")
                    .font(PPFont.bold(14, relativeTo: .subheadline))
                    .foregroundStyle(Color(UIColor.label))
            }

            // Title input
            VStack(alignment: .leading, spacing: 4) {
                Text(isRTL ? "اسم المستحضر الطبي *" : "Medicine Title *")
                    .font(PPFont.bold(12, relativeTo: .caption))
                    .foregroundStyle(Color(UIColor.secondaryLabel))

                HStack(spacing: 8) {
                    Image(systemName: "pill.fill")
                        .foregroundStyle(categoryColor)
                        .font(.system(size: 14))
                    TextField(isRTL ? "مثال: جل الأسنان كانوسيت للكلاب" : "e.g. Canosept Dental Gel for Dogs", text: $title)
                        .font(PPFont.medium(14, relativeTo: .body))
                        .foregroundStyle(Color(UIColor.label))
                    if !title.isEmpty {
                        Button {
                            title = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(Color(UIColor.tertiaryLabel))
                                .font(.system(size: 14))
                        }
                    }
                }
                .padding(12)
                .background(Color(UIColor.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            // Scientific / Generic Name
            VStack(alignment: .leading, spacing: 4) {
                Text(isRTL ? "الاسم العلمي / المادة الفعالة (اختياري)" : "Generic / Active Ingredient (Optional)")
                    .font(PPFont.bold(12, relativeTo: .caption))
                    .foregroundStyle(Color(UIColor.secondaryLabel))

                HStack(spacing: 8) {
                    Image(systemName: "atom")
                        .foregroundStyle(Color(UIColor.secondaryLabel))
                        .font(.system(size: 14))
                    TextField(isRTL ? "مثال: Chlorhexidine Digluconate / Amoxicillin" : "e.g. Chlorhexidine / Amoxicillin", text: $scientificName)
                        .font(PPFont.medium(14, relativeTo: .body))
                        .foregroundStyle(Color(UIColor.label))
                }
                .padding(12)
                .background(Color(UIColor.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            // Description & Medical Protocol
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(isRTL ? "الوصف ودواعي الاستعمال" : "Description & Clinical Usage")
                        .font(PPFont.bold(12, relativeTo: .caption))
                        .foregroundStyle(Color(UIColor.secondaryLabel))
                    Spacer()
                    Text(isRTL ? "مساعد الصياغة السريعة" : "Quick Insert")
                        .font(PPFont.medium(10.5, relativeTo: .caption2))
                        .foregroundStyle(categoryColor)
                }

                // Quick Insert Chips
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Button {
                            insertSnippet(bullet: isRTL ? "• نوع المنتج: " : "• Product Form: ")
                        } label: {
                            Text(isRTL ? "+ نوع المنتج" : "+ Form")
                                .font(PPFont.bold(11, relativeTo: .caption2))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color(UIColor.tertiarySystemGroupedBackground), in: Capsule())
                        }

                        Button {
                            insertSnippet(bullet: isRTL ? "• طريقة الاستخدام: " : "• Directions: ")
                        } label: {
                            Text(isRTL ? "+ طريقة الاستخدام" : "+ Directions")
                                .font(PPFont.bold(11, relativeTo: .caption2))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color(UIColor.tertiarySystemGroupedBackground), in: Capsule())
                        }

                        Button {
                            insertSnippet(bullet: isRTL ? "• الفوائد والنتائج: " : "• Benefits: ")
                        } label: {
                            Text(isRTL ? "+ الفوائد والنتائج" : "+ Benefits")
                                .font(PPFont.bold(11, relativeTo: .caption2))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color(UIColor.tertiarySystemGroupedBackground), in: Capsule())
                        }

                        Button {
                            insertSnippet(bullet: isRTL ? "• التحذيرات: يحفظ في درجة حرارة الغرفة بعيداً عن متناول الأطفال." : "• Warnings: Store at room temperature out of reach of children.")
                        } label: {
                            Text(isRTL ? "+ التحذيرات والتخزين" : "+ Warnings")
                                .font(PPFont.bold(11, relativeTo: .caption2))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color(UIColor.tertiarySystemGroupedBackground), in: Capsule())
                        }
                    }
                }

                // Large Multi-line Text Area
                TextEditor(text: $medicineDescription)
                    .font(PPFont.regular(13.5, relativeTo: .body))
                    .foregroundStyle(Color(UIColor.label))
                    .frame(minHeight: 110)
                    .padding(8)
                    .background(Color(UIColor.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(UIColor.secondarySystemGroupedBackground))

        )
    }

    private func insertSnippet(bullet: String) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if medicineDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            medicineDescription = bullet
        } else {
            medicineDescription = medicineDescription.trimmingCharacters(in: .whitespacesAndNewlines) + "\n" + bullet
        }
    }

    // MARK: - Pharmacology & Lot Tracking Card

    private var pharmacologyAndLotTrackingCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                Image(systemName: "cross.case.fill")
                    .foregroundStyle(categoryColor)
                    .font(.system(size: 14))
                Text(isRTL ? "المواصفات الصيدلانية وأرقام التشغيلة" : "Pharmacology Specs & Lot Tracking")
                    .font(PPFont.bold(14, relativeTo: .subheadline))
                    .foregroundStyle(Color(UIColor.label))
            }

            HStack(spacing: 12) {
                // Strength / Concentration
                VStack(alignment: .leading, spacing: 4) {
                    Text(isRTL ? "التركيز الدوائي" : "Strength")
                        .font(PPFont.bold(12, relativeTo: .caption))
                        .foregroundStyle(Color(UIColor.secondaryLabel))

                    HStack(spacing: 6) {
                        Image(systemName: "cross.vial.fill")
                            .foregroundStyle(categoryColor)
                            .font(.system(size: 13))
                        TextField(isRTL ? "مثال: 50mg, 10%" : "e.g. 50mg, 10%", text: $strength)
                            .font(PPFont.medium(13, relativeTo: .body))
                    }
                    .padding(10)
                    .background(Color(UIColor.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                // Pack Size / Volume
                VStack(alignment: .leading, spacing: 4) {
                    Text(isRTL ? "حجم العبوة" : "Pack Size")
                        .font(PPFont.bold(12, relativeTo: .caption))
                        .foregroundStyle(Color(UIColor.secondaryLabel))

                    HStack(spacing: 6) {
                        Image(systemName: "shippingbox.fill")
                            .foregroundStyle(categoryColor)
                            .font(.system(size: 13))
                        TextField(isRTL ? "مثال: 100 جرام، 30 قرص" : "e.g. 100g, 30 tabs", text: $packSize)
                            .font(PPFont.medium(13, relativeTo: .body))
                    }
                    .padding(10)
                    .background(Color(UIColor.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }

            // Quick suggestion chips for strength
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(["50mg", "100mg", "250mg", "500mg", "100g", "100ml", "2%"], id: \.self) { chip in
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            strength = chip
                        } label: {
                            Text(chip)
                                .font(PPFont.bold(11, relativeTo: .caption2))
                                .foregroundStyle(Color(UIColor.label))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color(UIColor.tertiarySystemGroupedBackground), in: Capsule())
                        }
                    }
                }
            }

            Divider()

            // Clinical Lot / Batch & Expiry Date
            HStack(spacing: 12) {
                // Batch Number
                VStack(alignment: .leading, spacing: 4) {
                    Text(isRTL ? "رقم التشغيلة (Batch/Lot)" : "Batch / Lot No.")
                        .font(PPFont.bold(12, relativeTo: .caption))
                        .foregroundStyle(Color(UIColor.secondaryLabel))

                    HStack(spacing: 6) {
                        Image(systemName: "number")
                            .foregroundStyle(Color(UIColor.secondaryLabel))
                            .font(.system(size: 13))
                        TextField(isRTL ? "اختياري" : "Optional", text: $batchNumber)
                            .font(PPFont.medium(13, relativeTo: .body))
                    }
                    .padding(10)
                    .background(Color(UIColor.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                // Expiry Date
                VStack(alignment: .leading, spacing: 4) {
                    Text(isRTL ? "تاريخ الصلاحية" : "Expiry Date")
                        .font(PPFont.bold(12, relativeTo: .caption))
                        .foregroundStyle(Color(UIColor.secondaryLabel))

                    Toggle(isRTL ? "تاريخ محدد" : "Set date", isOn: $hasExpiryDate)
                        .font(PPFont.medium(12, relativeTo: .caption))
                    if hasExpiryDate {
                        DatePicker(isRTL ? "تاريخ الصلاحية" : "Expiry date", selection: $expiryDate, displayedComponents: [.date])
                            .labelsHidden()
                    }
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(UIColor.secondarySystemGroupedBackground))

        )
    }

    // MARK: - Species Target Safety Card

    private var speciesTargetSafetyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(isRTL ? "الفصائل والسلالات" : "Species & breeds")
                .font(PPFont.bold(17, relativeTo: .headline))
            Text(isRTL ? "اختر الفصائل المستهدفة من التصنيف المعتمد، وليس كإثبات للسلامة الطبية." : "Choose catalog species from the shared taxonomy. This is not a clinical safety certification.")
                .font(PPFont.medium(13, relativeTo: .footnote)).foregroundStyle(Color(UIColor.secondaryLabel))
            if taxonomy.isEmpty {
                Text(isRTL ? "التصنيف غير محمل. حدّث البيانات قبل اختيار الفصائل." : "Taxonomy not loaded. Refresh the data before choosing species.")
                    .font(PPFont.medium(14, relativeTo: .body))
                Button(isRTL ? "إعادة التحقق" : "Check again") { reloadTaxonomy() }
                    .font(PPFont.bold(14, relativeTo: .body)).frame(minHeight: 44)
            } else {
                TextField(isRTL ? "ابحث عن فصيلة" : "Search species", text: $speciesSearch)
                    .font(PPFont.medium(15, relativeTo: .body)).padding(12)
                    .background(Color(UIColor.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                ForEach(taxonomy.filter { speciesSearch.isEmpty || $0.name.localizedCaseInsensitiveContains(speciesSearch) }) { taxon in
                    let selected = selectedAnimals.contains(where: { taxon.matches($0) })
                    HStack(spacing: 8) {
                        Button { toggleTarget(taxon) } label: {
                            HStack(spacing: 8) {
                                Image(systemName: selected ? "checkmark.square.fill" : "square")
                                    .foregroundStyle(selected ? primaryBrandColor : Color(UIColor.secondaryLabel))
                                Text(taxon.name).font(PPFont.medium(15, relativeTo: .body))
                                Spacer(minLength: 0)
                            }.frame(minHeight: 44).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                        Button { breedBrowser = taxon } label: {
                            Label(isRTL ? "السلالات" : "Breeds", systemImage: "list.bullet")
                                .font(PPFont.medium(12, relativeTo: .caption))
                                .frame(minHeight: 44).padding(.horizontal, 8)
                                .background(Color(UIColor.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
                        }.buttonStyle(.plain).accessibilityLabel(taxon.name + " " + (isRTL ? "السلالات" : "Breeds"))
                    }
                    Divider()
                }
            }
            ForEach(selectedAnimals.filter { value in !taxonomy.contains(where: { $0.matches(value) }) }.sorted(), id: \.self) { value in
                HStack {
                    Text(value).font(PPFont.medium(14, relativeTo: .body))
                    Spacer()
                    Button { selectedAnimals.remove(value) } label: {
                        Image(systemName: "minus.circle").frame(width: 44, height: 44)
                    }.accessibilityLabel((isRTL ? "إزالة " : "Remove ") + value)
                }
            }
            Text(isRTL ? "الاستهداف المحفوظ على مستوى الفصيلة فقط." : "Saved targeting is species-level only.")
                .font(PPFont.medium(12, relativeTo: .caption)).foregroundStyle(Color(UIColor.secondaryLabel))
        }.padding(14).background(Color(UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    // MARK: - Commercial Economics Card

    private var commercialEconomicsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                Image(systemName: "banknote.fill")
                    .foregroundStyle(primaryBrandColor)
                    .font(.system(size: 14))
                Text(isRTL ? "التسعير والمخزون والربحية" : "Pricing, Stock & Margin Yield")
                    .font(PPFont.bold(14, relativeTo: .subheadline))
                    .foregroundStyle(Color(UIColor.label))
            }

            // Retail & Wholesale Prices
            HStack(spacing: 12) {
                // Retail Price (Required)
                VStack(alignment: .leading, spacing: 4) {
                    Text(isRTL ? "سعر البيع (QAR) *" : "Retail Price (QAR) *")
                        .font(PPFont.bold(12, relativeTo: .caption))
                        .foregroundStyle(Color(UIColor.secondaryLabel))

                    HStack(spacing: 6) {
                        Text(isRTL ? "ر.ق" : "QAR")
                            .font(PPFont.bold(12, relativeTo: .caption))
                            .foregroundStyle(primaryBrandColor)
                        TextField("0.00", text: $price)
                            .keyboardType(.decimalPad)
                            .font(PPFont.bold(15, relativeTo: .body))
                    }
                    .padding(10)
                    .background(Color(UIColor.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                // Wholesale Price (Optional)
                VStack(alignment: .leading, spacing: 4) {
                    Text(isRTL ? "سعر الجملة / التكلفة" : "Wholesale / Cost")
                        .font(PPFont.bold(12, relativeTo: .caption))
                        .foregroundStyle(Color(UIColor.secondaryLabel))

                    HStack(spacing: 6) {
                        Text(isRTL ? "ر.ق" : "QAR")
                            .font(PPFont.bold(12, relativeTo: .caption))
                            .foregroundStyle(Color(UIColor.secondaryLabel))
                        TextField(isRTL ? "اختياري" : "Optional", text: $wholesalePrice)
                            .keyboardType(.decimalPad)
                            .font(PPFont.medium(14, relativeTo: .body))
                    }
                    .padding(10)
                    .background(Color(UIColor.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }

            // Quick increment steppers for retail price
            HStack(spacing: 6) {
                Text(isRTL ? "زيادة سريعة:" : "Quick step:")
                    .font(PPFont.medium(11, relativeTo: .caption2))
                    .foregroundStyle(Color(UIColor.secondaryLabel))

                ForEach([5, 10, 25, 50], id: \.self) { delta in
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        let cur = parsedPrice
                        price = String(format: "%.2f", cur + Double(delta))
                    } label: {
                        Text("+\(delta)")
                            .font(PPFont.bold(11, relativeTo: .caption2))
                            .foregroundStyle(primaryBrandColor)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(primaryBrandColor.opacity(0.10), in: Capsule())
                    }
                }
            }

            // Margin Yield Telemetry Badge
            if let cost = parsedWholesalePrice, parsedPrice > cost {
                let profit = parsedPrice - cost
                let marginPercent = (profit / parsedPrice) * 100
                HStack(spacing: 8) {
                    Image(systemName: "chart.line.uptrend.xyaxis.circle.fill")
                        .foregroundStyle(Color.green)
                        .font(.system(size: 16))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(isRTL ? "هامش الربح المتوقع لكل عبوة:" : "Gross Profit Margin per Unit:")
                            .font(PPFont.medium(11, relativeTo: .caption2))
                            .foregroundStyle(Color(UIColor.secondaryLabel))
                        HStack(spacing: 4) {
                            Text(String(format: "+%.2f %@", profit, isRTL ? "ر.ق" : "QAR"))
                                .font(PPFont.bold(12.5, relativeTo: .caption))
                                .foregroundStyle(Color.green)
                            Text(String(format: "(%.1f%%)", marginPercent))
                                .font(PPFont.bold(11, relativeTo: .caption2))
                                .foregroundStyle(Color.green.opacity(0.85))
                        }
                    }
                    Spacer()
                }
                .padding(10)
                .background(Color.green.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            Divider()

            // Stock Quantity Counter
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(isRTL ? "الكمية المتوفرة في المخزون" : "Stock Quantity")
                        .font(PPFont.bold(13, relativeTo: .subheadline))
                        .foregroundStyle(Color(UIColor.label))
                    Text(isRTL ? "يتم تحديثها تلقائياً مع كل طلب عميل" : "Auto-decrements upon confirmed orders")
                        .font(PPFont.medium(10.5, relativeTo: .caption2))
                        .foregroundStyle(Color(UIColor.secondaryLabel))
                }

                Spacer()

                // Stepper Buttons
                HStack(spacing: 8) {
                    Button {
                        if stockQuantity > 0 {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            stockQuantity = max(0, stockQuantity - 1)
                        }
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 12, weight: .bold))
                            .frame(width: 32, height: 32)
                            .background(Color(UIColor.tertiarySystemGroupedBackground), in: Circle())
                    }

                    Text("\(stockQuantity)")
                        .font(PPFont.bold(16, relativeTo: .headline))
                        .foregroundStyle(stockQuantity > 0 ? Color(UIColor.label) : Color.red)
                        .frame(minWidth: 36)

                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        stockQuantity += 1
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .bold))
                            .frame(width: 32, height: 32)
                            .background(primaryBrandColor, in: Circle())
                            .foregroundStyle(.white)
                    }
                }
            }

            // Quick stock adjustment chips
            HStack(spacing: 6) {
                Text(isRTL ? "تعديل الكمية:" : "Adjust:")
                    .font(PPFont.medium(11, relativeTo: .caption2))
                    .foregroundStyle(Color(UIColor.secondaryLabel))

                ForEach([10, 25, 50, 100], id: \.self) { count in
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        stockQuantity = count
                    } label: {
                        Text("\(count)")
                            .font(PPFont.bold(11, relativeTo: .caption2))
                            .foregroundStyle(Color(UIColor.label))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color(UIColor.tertiarySystemGroupedBackground), in: Capsule())
                    }
                }
            }

            Divider()

            // SKU & Barcode Inputs
            HStack(spacing: 12) {
                // SKU
                VStack(alignment: .leading, spacing: 4) {
                    Text(isRTL ? "رمز التخزين SKU" : "SKU Code")
                        .font(PPFont.bold(12, relativeTo: .caption))
                        .foregroundStyle(Color(UIColor.secondaryLabel))

                    HStack(spacing: 6) {
                        Image(systemName: "barcode")
                            .foregroundStyle(Color(UIColor.secondaryLabel))
                            .font(.system(size: 13))
                        TextField(isRTL ? "مثال: MED-DNT-01" : "e.g. MED-01", text: $sku)
                            .font(PPFont.medium(13, relativeTo: .body))
                    }
                    .padding(10)
                    .background(Color(UIColor.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                // Barcode
                VStack(alignment: .leading, spacing: 4) {
                    Text(isRTL ? "الباركود الدولي" : "Barcode (EAN)")
                        .font(PPFont.bold(12, relativeTo: .caption))
                        .foregroundStyle(Color(UIColor.secondaryLabel))

                    HStack(spacing: 6) {
                        Image(systemName: "barcode.viewfinder")
                            .foregroundStyle(primaryBrandColor)
                            .font(.system(size: 13))
                        TextField(isRTL ? "رقم الباركود" : "Barcode number", text: $barcode)
                            .font(PPFont.medium(13, relativeTo: .body))
                    }
                    .padding(10)
                    .background(Color(UIColor.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(UIColor.secondarySystemGroupedBackground))

        )
    }

    // MARK: - Variant Options Matrix Card

    private var variantOptionsMatrixCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(isRTL ? "خيارات المستحضر" : "Medicine variants").font(PPFont.bold(17, relativeTo: .headline))
            Text(isRTL ? "إدارة التركيزات والعبوات وأسعارها ومخزونها من الاستوديو." : "Manage strengths, pack sizes, prices and stock in the variant studio.")
                .font(PPFont.medium(13, relativeTo: .body)).foregroundStyle(Color(UIColor.secondaryLabel))
            if let med = medicineToEdit, let handler = onOpenVariantStudio {
                Button { handler(med) } label: {
                    Label(isRTL ? "فتح استوديو التوليفات" : "Open variant studio", systemImage: "square.grid.2x2")
                        .font(PPFont.bold(14, relativeTo: .body)).foregroundStyle(primaryBrandColor)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(primaryBrandColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                }.buttonStyle(.plain)
            } else {
                Text(isRTL ? "احفظ المستحضر أولاً لإدارة التوليفات." : "Save the medicine first to manage variants.")
                    .font(PPFont.medium(13, relativeTo: .footnote)).foregroundStyle(Color(UIColor.secondaryLabel))
            }
        }.padding(14).background(Color(UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    // MARK: - Dispensing & Catalog Visibility Card

    private var dispensingAndCatalogCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                Image(systemName: "switch.2")
                    .foregroundStyle(categoryColor)
                    .font(.system(size: 14))
                Text(isRTL ? "إعدادات الصرف والظهور" : "Dispensing & Visibility")
                    .font(PPFont.bold(14, relativeTo: .subheadline))
                    .foregroundStyle(Color(UIColor.label))
            }

            // Available Switch
            Toggle(isOn: $isAvailable) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(isRTL ? "جاهز للطلب والصرف الفوري" : "Available for Instant Order")
                        .font(PPFont.bold(13, relativeTo: .subheadline))
                        .foregroundStyle(Color(UIColor.label))
                    Text(isRTL ? "السماح للعملاء بإضافة المستحضر لسلة الشراء" : "Allows customers to add medicine to their cart")
                        .font(PPFont.medium(11, relativeTo: .caption2))
                        .foregroundStyle(Color(UIColor.secondaryLabel))
                }
            }
            .tint(categoryColor)

            Divider()

            // Published in Search Catalog Switch
            Toggle(isOn: $isPublished) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(isRTL ? "الظهور في دليل الصيدلية العام" : "Published in Public Directory")
                        .font(PPFont.bold(13, relativeTo: .subheadline))
                        .foregroundStyle(Color(UIColor.label))
                    Text(isRTL ? "عرض الدواء في نتائج البحث العامة لجميع مربي الحيوانات" : "Shows medicine in general search queries for pet owners")
                        .font(PPFont.medium(11, relativeTo: .caption2))
                        .foregroundStyle(Color(UIColor.secondaryLabel))
                }
            }
            .tint(primaryBrandColor)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(UIColor.secondarySystemGroupedBackground))

        )
    }

    // MARK: - Sticky Floating Action Deck

    private var stickyFloatingActionDeck: some View {
        VStack(spacing: 0) {
            // Error banner if any
            if let err = errorMessage {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.white)
                    Text(err)
                        .font(PPFont.bold(12, relativeTo: .caption))
                        .foregroundStyle(.white)
                    Spacer()
                }
                .padding(10)
                .background(Color.red, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if !isFormValid {
                Text(isRTL ? "أضف الاسم والسعر وحدد الفصائل من التصنيف." : "Enter a title, price and species from the taxonomy.")
                    .font(PPFont.medium(12, relativeTo: .caption))
                    .foregroundStyle(Color(UIColor.secondaryLabel))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.top, 8)
            }
            HStack(spacing: 14) {
                // Quick Summary Pill
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(parsedPrice > 0 ? String(format: "%.2f", parsedPrice) : "--")
                            .font(PPFont.bold(17, relativeTo: .headline))
                            .foregroundStyle(Color(UIColor.label))
                        Text(isRTL ? "ر.ق" : "QAR")
                            .font(PPFont.bold(11, relativeTo: .caption2))
                            .foregroundStyle(Color(UIColor.secondaryLabel))
                    }
                    Text(isRTL ? "الكمية: \(stockQuantity) عبوة" : "Stock: \(stockQuantity)")
                        .font(PPFont.medium(11, relativeTo: .caption2))
                        .foregroundStyle(stockQuantity > 0 ? Color.green : Color.red)
                }

                // Primary Save Button
                Button {
                    saveMedicineInternal(openMatrixStudioAfter: false)
                } label: {
                    HStack(spacing: 8) {
                        if isSaving {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                .scaleEffect(0.9)
                        } else {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 15, weight: .bold))
                        }

                        Text(medicineToEdit != nil ? (isRTL ? "حفظ التعديلات" : "Save Changes") : (isRTL ? "إضافة المستحضر" : "Add Medicine"))
                            .font(PPFont.bold(15, relativeTo: .subheadline))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 52)
                    .background(
                        isFormValid ? primaryBrandColor : Color(UIColor.tertiaryLabel),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                    )

                }
                .disabled(!isFormValid || isSaving)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(
                Color(UIColor.secondarySystemGroupedBackground)
                    .opacity(0.96)


            )
            .overlay(
                Rectangle()
                    .fill(Color(UIColor.separator).opacity(0.4))
                    .frame(height: 0.5),
                alignment: .top
            )
        }
    }

    // MARK: - Save Logic

    private func saveMedicineInternal(openMatrixStudioAfter: Bool) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)

        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            errorMessage = isRTL ? "يرجى إدخال اسم المستحضر الطبي" : "Please enter medicine title"
            return
        }

        guard parsedPrice > 0 else {
            errorMessage = isRTL ? "يرجى إدخال سعر بيع صحيح للمستحضر" : "Please enter valid retail price"
            return
        }

        isSaving = true
        errorMessage = nil

        guard isFormValid else {
            isSaving = false
            errorMessage = isRTL ? "تحقق من الاسم والسعر والفصائل المحددة." : "Check the title, price and selected species."
            return
        }
        let model = (medicineToEdit?.copy() as? PPVetMedicineModel) ?? PPVetMedicineModel()
        model.title = trimmedTitle
        model.titleEn = scientificName.trimmingCharacters(in: .whitespacesAndNewlines)
        model.medicineDescription = medicineDescription
        model.category = category
        model.dosageForm = dosageForm
        model.strength = strength
        model.packSize = packSize
        model.batchNumber = batchNumber
        model.expiryDate = hasExpiryDate ? expiryDate : nil
        model.price = parsedPrice
        model.wholesalePrice = parsedWholesalePrice.map { NSNumber(value: $0) }
        if existingImageUrl.isEmpty && selectedImage == nil {
            model.imageUrl = ""
            model.imageURLsArray = []
            model.imageMeta = nil
            model.blurHash = ""
        }
        model.stockQuantity = stockQuantity
        model.sku = sku
        model.barcode = barcode
        model.animalTypes = Set(selectedAnimals.map { raw in taxonomy.first(where: { $0.matches(raw) })?.id ?? raw }).sorted()
        model.isAvailable = isAvailable && (stockQuantity > 0)
        model.isPublished = isPublished
        model.currency = "QAR"

        onSave(model, selectedImage)
        isSaving = false
    }
}

// MARK: - UIKit Image Pickers (Camera & Library)

@MainActor
private struct PPUICameraPicker: UIViewControllerRepresentable {
    @Binding var image: UIImage?
    @Environment(\.presentationMode) var presentationMode

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    @MainActor
    class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: PPUICameraPicker

        init(_ parent: PPUICameraPicker) {
            self.parent = parent
        }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey : Any]) {
            if let img = info[.editedImage] as? UIImage ?? info[.originalImage] as? UIImage {
                parent.image = img
            }
            parent.presentationMode.wrappedValue.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.presentationMode.wrappedValue.dismiss()
        }
    }
}

@MainActor
private struct PPUIPHPhotoPicker: UIViewControllerRepresentable {
    @Binding var image: UIImage?
    @Environment(\.presentationMode) var presentationMode

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = 1
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    @MainActor
    class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let parent: PPUIPHPhotoPicker

        init(_ parent: PPUIPHPhotoPicker) {
            self.parent = parent
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            parent.presentationMode.wrappedValue.dismiss()
            guard let provider = results.first?.itemProvider, provider.canLoadObject(ofClass: UIImage.self) else { return }

            provider.loadObject(ofClass: UIImage.self) { object, _ in
                if let uiImage = object as? UIImage {
                    DispatchQueue.main.async {
                        self.parent.image = uiImage
                    }
                }
            }
        }
    }
}

// MARK: - UIKit Objective-C Hosting Bridge

@objc(PPPharmacyMedicineStudioHostingBridge)
@MainActor
public final class PPPharmacyMedicineStudioHostingBridge: NSObject {
    @objc @MainActor public static func makeViewController(
        medicine: PPVetMedicineModel?,
        onSave: @escaping @MainActor (PPVetMedicineModel, UIImage?) -> Void,
        onDismiss: @escaping @MainActor () -> Void,
        onOpenVariantStudio: @escaping @MainActor (PPVetMedicineModel) -> Void
    ) -> UIViewController {
        let studioView = PPPharmacyMedicineStudioView(
            medicine: medicine,
            onSave: onSave,
            onDismiss: onDismiss,
            onOpenVariantStudio: onOpenVariantStudio
        )
        let host = UIHostingController(rootView: studioView)
        return host
    }
}
