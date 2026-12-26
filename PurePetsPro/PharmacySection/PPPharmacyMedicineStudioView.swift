import SwiftUI
import UIKit
import PhotosUI

// MARK: - Clinical Dosage Form Preset

public struct PPDosageFormPreset: Identifiable, Hashable, Sendable {
    public let id: String
    public let symbol: String

    public var localizedTitle: String {
        Language.get("Rx_Form_" + id, alter: nil)
    }
}

public enum PPDosageFormCatalog {
    public static let items: [PPDosageFormPreset] = [
        PPDosageFormPreset(id: "tablet", symbol: "pills.fill"),
        PPDosageFormPreset(id: "syrup", symbol: "cross.vial.fill"),
        PPDosageFormPreset(id: "injection", symbol: "syringe.fill"),
        PPDosageFormPreset(id: "ointment", symbol: "bandage.fill"),
        PPDosageFormPreset(id: "drops", symbol: "drop.fill"),
        PPDosageFormPreset(id: "spray", symbol: "wind"),
        PPDosageFormPreset(id: "powder", symbol: "shippingbox.fill"),
        PPDosageFormPreset(id: "shampoo", symbol: "sparkles")
    ]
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

// MARK: - Pharmacy catalog workflow

private func rx(_ key: String) -> String { Language.get(key, alter: nil) }

private enum PharmacyStage: Int, CaseIterable, Identifiable {
    case identity, specifications, pricing, release
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .identity: return rx("CatalogIntake_ShortIdentity")
        case .specifications: return rx("CatalogIntake_ShortSpecs")
        case .pricing: return rx("CatalogIntake_ShortPricing")
        case .release: return rx("CatalogIntake_ShortRelease")
        }
    }
    var symbol: String {
        switch self {
        case .identity: return "photo.on.rectangle.angled"
        case .specifications: return "pills"
        case .pricing: return "tag"
        case .release: return "checkmark.circle"
        }
    }
}

// Canonical Admin group IDs. A legacy label remains intact until explicitly changed.
private enum PharmacyGroups {
    static let therapy = ["dental", "pain", "antibiotic", "parasite", "vaccine", "firstaid", "skin", "eye_ear", "digestive", "vitamins", "other"]
    static let medicine = [
        "med_antibiotics", "med_dewormers", "med_flea_tick", "med_vitamins", "med_anti_inflammatory",
        "med_digestive", "med_eyes_ears", "med_dermatology", "med_respiratory", "med_antiseptic",
        "med_calming", "med_general"
    ]
    static let care = [
        "care_shampoo", "care_dental", "care_paw_nail", "care_grooming", "care_ear_eye",
        "care_deodorant", "care_pads_diapers", "care_habitat_clean", "care_nursing", "care_general"
    ]
    static func title(_ id: String) -> String {
        medicine.contains(id) || care.contains(id) ? rx("Rx_Group_" + id) : id
    }
}

@MainActor
@objc(PPPharmacyEditorState) public final class PPPharmacyEditorState: NSObject, ObservableObject {
    @Published fileprivate var saving = false
    @Published fileprivate var error: String?
    @Published fileprivate var version = 0
    @objc public override init() { super.init() }
    @objc(failWithMessage:) public func fail(_ message: String) {
        saving = false
        error = message
    }
    @objc public func variantChanged() { version += 1 }
}

@MainActor
public struct PPPharmacyMedicineStudioView: View {
    private let item: PPVetMedicineModel
    private let onSave: @MainActor (PPVetMedicineModel, UIImage?) -> Void
    private let onDismiss: @MainActor () -> Void
    private let onOpenVariantStudio: @MainActor (PPVetMedicineModel) -> Void
    @ObservedObject private var state: PPPharmacyEditorState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @AccessibilityFocusState private var messageFocused: Bool
    @State private var stage: PharmacyStage = .identity
    @State private var stageMessage: String?
    @State private var showSteps = false
    @State private var showDiscardAlert = false
    @State private var discardConfirmed = false
    @State private var showPhotoActionSheet = false
    @State private var showPhotoLibraryPicker = false
    @State private var showCameraPicker = false
    @State private var selectedImage: UIImage?
    @State private var existingImageUrl: String
    @State private var editingEnglish = false
    @State private var title: String
    @State private var titleEn: String
    @State private var details: String
    @State private var detailsEn: String
    @State private var sku: String
    @State private var barcode: String
    @State private var categoryID: String
    @State private var category: String
    @State private var care: Bool
    @State private var dosageForm: String
    @State private var strength: String
    @State private var packSize: String
    @State private var volume: String
    @State private var batchNumber: String
    @State private var expiryDate: Date
    @State private var hasExpiryDate: Bool
    @State private var taxonomy: [PPMedicineTaxon] = []
    @State private var loadingTaxonomy = false
    @FocusState private var medicineNameFocused: Bool
    @State private var showTargets = false
    @State private var speciesSearch = ""
    @State private var selectedAnimals: Set<String>
    @State private var selectedBreeds: Set<String>
    @State private var price: String
    @State private var wholesalePrice: String
    @State private var stock: String
    @State private var isAvailable: Bool
    @State private var isPublished: Bool

    init(medicine: PPVetMedicineModel, state: PPPharmacyEditorState,
         onSave: @escaping @MainActor (PPVetMedicineModel, UIImage?) -> Void,
         onDismiss: @escaping @MainActor () -> Void,
         onOpenVariantStudio: @escaping @MainActor (PPVetMedicineModel) -> Void) {
        item = medicine
        self.state = state
        self.onSave = onSave
        self.onDismiss = onDismiss
        self.onOpenVariantStudio = onOpenVariantStudio
        _title = State(initialValue: medicine.title)
        _titleEn = State(initialValue: medicine.titleEn ?? "")
        _details = State(initialValue: medicine.medicineDescription)
        _detailsEn = State(initialValue: medicine.medicineDescriptionEn ?? "")
        _existingImageUrl = State(initialValue: medicine.imageUrl)
        _sku = State(initialValue: medicine.sku ?? "")
        _barcode = State(initialValue: medicine.barcode ?? "")
        _category = State(initialValue: medicine.category)
        _categoryID = State(initialValue: medicine.catalogCategoryID)
        _care = State(initialValue: (medicine.catalogCategoryID.isEmpty ? medicine.category : medicine.catalogCategoryID).hasPrefix("care_"))
        _dosageForm = State(initialValue: medicine.dosageForm ?? "")
        _strength = State(initialValue: medicine.strength ?? "")
        _packSize = State(initialValue: medicine.packSize ?? "")
        _volume = State(initialValue: medicine.volume ?? "")
        _batchNumber = State(initialValue: medicine.batchNumber ?? "")
        _expiryDate = State(initialValue: medicine.expiryDate ?? Date())
        _hasExpiryDate = State(initialValue: medicine.expiryDate != nil)
        _selectedAnimals = State(initialValue: Set(medicine.animalTypes))
        _selectedBreeds = State(initialValue: Set(medicine.targetBreedIDs.map(\.stringValue)))
        _price = State(initialValue: Self.amount(medicine.price))
        _wholesalePrice = State(initialValue: Self.amount(medicine.wholesalePrice?.doubleValue))
        _stock = State(initialValue: String(max(0, medicine.stockQuantity)))
        _isAvailable = State(initialValue: medicine.isAvailable)
        _isPublished = State(initialValue: medicine.isPublished)
    }

    private static func amount(_ value: Double?) -> String {
        guard let value, value > 0 else { return "" }
        return String(format: "%.2f", value)
    }

    private var rtl: Bool { Language.isRTL() }
    private var editing: Bool { !item.medicineID.isEmpty }
    private var primary: Color { Color(uiColor: .ppPrimary) }
    private var muted: Color { Color(uiColor: .ppTextSecondary) }
    private var surface: Color { Color(uiColor: .ppCard) }
    private var fieldColor: Color { Color(uiColor: .ppBackground) }
    private var currencyLocale: Locale { Locale(identifier: rtl ? "ar_QA" : "en_QA") }
    private var allowsQuantity: Bool { !item.usesTrackedStock && !item.stockPaused && !(editing && item.usesBranchStock) }
    private var canList: Bool { !item.isDisabled && ((item.productFamilyId ?? "").isEmpty || item.isDefaultVariant) }
    private var groupLabel: String {
        if !categoryID.isEmpty { return PharmacyGroups.title(categoryID) }
        return editing && item.catalogCategoryID.isEmpty ? PharmacyGroups.title(category) : ""
    }
    private var stockQuantity: Int { Int(normalizedDecimal(stock)) ?? 0 }
    private var parsedPrice: Double { Double(normalizedDecimal(price)) ?? 0 }
    private var parsedWholesalePrice: Double? { Double(normalizedDecimal(wholesalePrice)) }
    private var targetingChanged: Bool {
        selectedAnimals != Set(item.animalTypes) || selectedBreeds != Set(item.targetBreedIDs.map(\.stringValue))
    }
    private var hasUnsavedChanges: Bool {
        if title != item.title || titleEn != (item.titleEn ?? "") || details != item.medicineDescription ||
            detailsEn != (item.medicineDescriptionEn ?? "") || existingImageUrl != item.imageUrl || selectedImage != nil { return true }
        if sku != (item.sku ?? "") || barcode != (item.barcode ?? "") || categoryID != item.catalogCategoryID ||
            category != item.category || dosageForm != (item.dosageForm ?? "") || strength != (item.strength ?? "") ||
            volume != (item.volume ?? "") || packSize != (item.packSize ?? "") || batchNumber != (item.batchNumber ?? "") { return true }
        if targetingChanged || (hasExpiryDate ? expiryDate : nil) != item.expiryDate ||
            price != Self.amount(item.price) || wholesalePrice != Self.amount(item.wholesalePrice?.doubleValue) { return true }
        return stock != String(max(0, item.stockQuantity)) || isAvailable != item.isAvailable || isPublished != item.isPublished
    }

    private func normalizedDecimal(_ value: String) -> String {
        value.map { ch in
            if let digit = ch.wholeNumberValue, (0...9).contains(digit) { return String(digit) }
            if ch == "," || ch == "٫" { return "." }
            return String(ch)
        }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func validMoney(_ value: String) -> Bool {
        let number = normalizedDecimal(value)
        guard number.range(of: #"^[0-9]+(\.[0-9]{1,2})?$"#, options: .regularExpression) != nil,
              let amount = Double(number) else { return false }
        return amount.isFinite && amount > 0
    }

    private func issue(_ step: PharmacyStage) -> String? {
        switch step {
        case .identity:
            if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return rx("Rx_NameRequired") }
            if max(title.utf16.count, titleEn.utf16.count) > 90 { return rx("Inventory_NameLengthGuidance") }
            if max(details.utf16.count, detailsEn.utf16.count) > 2000 || sku.utf16.count > 40 || barcode.utf16.count > 80 {
                return rx("Rx_Length")
            }
        case .specifications:
            if groupLabel.isEmpty { return rx("Validation_MedicineCare_Category_Required") }
            if !editing || targetingChanged {
                if taxonomy.isEmpty { return rx("Rx_TaxonomyUnavailable") }
                if selectedAnimals.isEmpty || selectedAnimals.count > 30 || !selectedAnimals.allSatisfy({ raw in
                    taxonomy.contains { $0.matches(raw) }
                }) { return rx("Rx_ChooseSpecies") }
                let valid = Set(chosenTaxa.flatMap { $0.breeds.map(\.id) })
                if !selectedBreeds.isSubset(of: valid) { return rx("Rx_CheckBreeds") }
            } else if selectedAnimals.isEmpty && !item.targetsAllSpecies { return rx("Rx_ChooseSpecies") }
            if [dosageForm, strength, packSize, volume, batchNumber].contains(where: { $0.utf16.count > 200 }) { return rx("Rx_SpecLength") }
        case .pricing:
            if !validMoney(price) || (!wholesalePrice.isEmpty && !validMoney(wholesalePrice)) { return rx("Rx_PriceInvalid") }
            if allowsQuantity && (Int(normalizedDecimal(stock)) == nil || stockQuantity < 0 || stockQuantity > 9_007_199_254_740_991) { return rx("Rx_QuantityInvalid") }
        case .release: break
        }
        return nil
    }


    public var body: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        progress.id("top")
                        if let message = state.error ?? stageMessage {
                            Label(message, systemImage: "exclamationmark.circle")
                                .foregroundStyle(Color(uiColor: .ppError)).font(PPFont.regular(16, relativeTo: .callout))
                                .accessibilityFocused($messageFocused)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Group {
                            switch stage {
                            case .identity: identity
                            case .specifications: specifications
                            case .pricing: pricing
                            case .release: review
                            }
                        }
                        .id(stage)
                        .transition(reduceMotion ? .identity : .opacity)
                    }
                    .padding(.horizontal, 20).padding(.vertical, 12)
                    .frame(maxWidth: 760).frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: stage) { _, _ in proxy.scrollTo("top", anchor: .top) }
                .onChange(of: state.error ?? stageMessage) { _, message in
                    if message != nil && message != rx("Rx_NameRequired") {
                        proxy.scrollTo("top", anchor: .top)
                        messageFocused = true
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { dock }
        }
        .font(PPFont.regular(17))
        .background(fieldColor.ignoresSafeArea())
        .disabled(state.saving)
        .onChange(of: title) { _, value in
            if !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               stageMessage == rx("Rx_NameRequired") { stageMessage = nil }
        }
        .interactiveDismissDisabled(state.saving || hasUnsavedChanges)
        .tint(primary)
        .environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
        .onAppear {
            useCachedTaxonomy()
            if taxonomy.isEmpty { fetchTaxonomy() }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("MainKindsUpdatedNotification"))) { _ in
            if !loadingTaxonomy { useCachedTaxonomy() }
        }
        .onChange(of: state.version) { _, _ in
            // Variant changes are only opened from a clean, saved product.
            price = Self.amount(item.price)
            wholesalePrice = Self.amount(item.wholesalePrice?.doubleValue)
            stock = String(max(0, item.stockQuantity))
            existingImageUrl = item.imageUrl
            sku = item.sku ?? ""
            barcode = item.barcode ?? ""
        }
        .sheet(isPresented: $showSteps) { stepPicker }
        .sheet(isPresented: $showTargets) { targets }
        .sheet(isPresented: $showCameraPicker) { PPUICameraPicker(image: $selectedImage) }
        .sheet(isPresented: $showPhotoLibraryPicker) { PPUIPHPhotoPicker(image: $selectedImage) }
        .sheet(isPresented: $showDiscardAlert, onDismiss: {
            if discardConfirmed {
                discardConfirmed = false
                onDismiss()
            }
        }) {
            discardConfirmation
        }
    }

    private func endEditing() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func move(to next: PharmacyStage, message: String? = nil) {
        endEditing()
        state.error = nil
        stageMessage = message
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { stage = next }
        if let message { UIAccessibility.post(notification: .announcement, argument: message) }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button {
                endEditing()
                if hasUnsavedChanges { showDiscardAlert = true } else { onDismiss() }
            } label: {
                Image(systemName: "chevron.backward").font(.headline).foregroundStyle(.primary)
                    .frame(width: 44, height: 44).background(surface, in: Circle())
            }.accessibilityLabel(rx("Rx_Back"))
            VStack(alignment: .leading, spacing: 2) {
                Text(rx(editing ? "Pharmacy_Edit_Title" : "Pharmacy_Add_Title"))
                    .font(PPFont.bold(21, relativeTo: .title3)).accessibilityAddTraits(.isHeader)
                Label(rx(isPublished && canList ? "Rx_ListedState" : "Pharmacy_Status_Draft"),
                      systemImage: isPublished && canList ? "eye" : "eye.slash")
                    .font(PPFont.regular(13, relativeTo: .caption)).foregroundStyle(muted)
            }
            Spacer(minLength: 0)
            Button { endEditing(); showSteps = true } label: {
                Image(systemName: "square.grid.2x2").font(.headline)
                    .frame(width: 44, height: 44).background(surface, in: RoundedRectangle(cornerRadius: 14))
            }.accessibilityLabel(rx("Rx_Steps"))
        }
        .padding(.horizontal, 20).padding(.vertical, 8)
        .frame(maxWidth: 760)
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                ForEach(PharmacyStage.allCases) { step in
                    Capsule().fill(step.rawValue <= stage.rawValue ? primary : Color(uiColor: .ppSurfaceBorder)).frame(height: 4)
                }
            }.accessibilityHidden(true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    ForEach(PharmacyStage.allCases) { step in
                        Button { move(to: step) } label: {
                            Label(step.title, systemImage: step.symbol)
                                .font(PPFont.bold(15, relativeTo: .subheadline))
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(stage == step ? Color.white : Color.primary)
                                .padding(.horizontal, 14).frame(minHeight: 44)
                                .background(stage == step ? primary : surface, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(stage == step ? .isSelected : [])
                    }
                }
                Button { endEditing(); showSteps = true } label: {
                    HStack(spacing: 8) {
                        Label(stage.title, systemImage: stage.symbol)
                            .font(PPFont.bold(17, relativeTo: .headline))
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.up.chevron.down").accessibilityHidden(true)
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(surface, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityHint(rx("Rx_Steps"))
            }
        }
    }

    private var stepPicker: some View {
        NavigationStack {
            List(PharmacyStage.allCases) { step in
                Button {
                    showSteps = false
                    move(to: step)
                } label: {
                    HStack {
                        Label(step.title, systemImage: step.symbol)
                        Spacer()
                        if stage == step { Image(systemName: "checkmark") }
                    }.frame(minHeight: 44)
                }
            }
            .navigationTitle(rx("Rx_Steps")).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(rx("Cancel")) { showSteps = false } }
        }
        .presentationDetents([.medium, .large])
        .environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
    }

    private func section<Content: View>(_ key: String, _ symbol: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Label(rx(key), systemImage: symbol)
                .font(PPFont.bold(20, relativeTo: .title3)).accessibilityAddTraits(.isHeader)
            content()
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color(uiColor: .ppSurfaceBorder), lineWidth: 0.75))
    }

    private func choices(_ label: String, first: String, second: String, selection: Binding<Bool>) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
        return layout {
            choice(first, selected: !selection.wrappedValue) { selection.wrappedValue = false }
            choice(second, selected: selection.wrappedValue) { selection.wrappedValue = true }
        }
        .padding(4)
        .background(fieldColor, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(rx(label))
    }

    private func choice(_ key: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(rx(key))
                .font(selected ? PPFont.bold(16, relativeTo: .subheadline) : PPFont.medium(16, relativeTo: .subheadline))
                .multilineTextAlignment(.center)
                .foregroundStyle(selected ? primary : Color.primary)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(selected ? surface : Color.clear, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var discardConfirmation: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(rx("Rx_DiscardTitle"))
                    .font(PPFont.bold(22, relativeTo: .title3))
                    .accessibilityAddTraits(.isHeader)
                Text(rx("Rx_DiscardBody"))
                    .font(PPFont.regular(17))
                    .foregroundStyle(muted)
                Button {
                    showDiscardAlert = false
                } label: {
                    Text(rx("Rx_Keep")).font(PPFont.bold(17))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                Button(role: .destructive) {
                    discardConfirmed = true
                    showDiscardAlert = false
                } label: {
                    Text(rx("Rx_Discard")).font(PPFont.medium(17))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
            }
            .padding(24)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
        .environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
    }

    private func field(_ key: String, _ text: Binding<String>, keyboard: UIKeyboardType = .default,
                       direction: LayoutDirection? = nil) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(rx(key)).font(PPFont.medium(16, relativeTo: .subheadline)).foregroundStyle(muted)
            Group {
                if key == "Pharmacy_Field_Title" {
                    TextField(rx(key), text: text)
                        .focused($medicineNameFocused)
                        .onAppear {
                            if stageMessage == rx("Rx_NameRequired") { medicineNameFocused = true }
                        }
                } else {
                    TextField(rx(key), text: text)
                }
            }
                .font(PPFont.regular(17))
                .keyboardType(keyboard)
                .environment(\.layoutDirection, direction ?? (rtl ? .rightToLeft : .leftToRight))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 12).frame(minHeight: 48)
                .background(fieldColor, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityIdentifier("pro.pharmacy." + key)
        }
    }

    private var identity: some View {
        VStack(spacing: 16) {
            section("CatalogIntake_StageIdentity", "photo.on.rectangle.angled") {
                Button { showPhotoActionSheet = true } label: {
                    VStack(spacing: 10) {
                        Group {
                            if let selectedImage {
                                Image(uiImage: selectedImage).resizable().scaledToFit()
                            } else if !existingImageUrl.isEmpty, let url = URL(string: existingImageUrl) {
                                AsyncImage(url: url) { phase in
                                    switch phase {
                                    case .success(let image): image.resizable().scaledToFit()
                                    case .failure: Label(rx("Rx_ImageError"), systemImage: "photo")
                                    default: ProgressView()
                                    }
                                }
                            } else {
                                Image(systemName: "photo.badge.plus").font(.largeTitle)
                            }
                        }.frame(maxWidth: .infinity).frame(height: 148)
                            .background(fieldColor, in: RoundedRectangle(cornerRadius: 16))
                        Text(rx(selectedImage != nil || !existingImageUrl.isEmpty ? "Rx_ChangePhoto" : "Rx_AddPhoto")).font(PPFont.bold(17, relativeTo: .headline))
                    }
                }
                .confirmationDialog(rx("Rx_ChangePhoto"), isPresented: $showPhotoActionSheet) {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button(rx("Rx_Camera")) { showCameraPicker = true }
                    }
                    Button(rx("Rx_Library")) { showPhotoLibraryPicker = true }
                    if selectedImage != nil || !existingImageUrl.isEmpty {
                        Button(rx("Rx_RemovePhoto"), role: .destructive) { selectedImage = nil; existingImageUrl = "" }
                    }
                    Button(rx("Cancel"), role: .cancel) {}
                }
                choices("Rx_ContentLanguage", first: "Rx_Arabic", second: "Rx_English", selection: $editingEnglish)
                field(editingEnglish ? "Rx_NameEnglish" : "Pharmacy_Field_Title", editingEnglish ? $titleEn : $title,
                      direction: editingEnglish ? .leftToRight : .rightToLeft)
                Text(rx("Pharmacy_Field_Description")).font(PPFont.medium(16, relativeTo: .subheadline)).foregroundStyle(muted)
                TextField(rx("Pharmacy_Field_Description_Hint"), text: editingEnglish ? $detailsEn : $details, axis: .vertical)
                    .lineLimit(4...12).padding(12)
                    .environment(\.layoutDirection, editingEnglish ? .leftToRight : .rightToLeft)
                    .background(fieldColor, in: RoundedRectangle(cornerRadius: 12))
                Menu {
                    ForEach(["Directions", "Benefits", "Warnings"], id: \.self) { name in
                        let heading = rx("Rx_" + name + (editingEnglish ? "En" : "Ar"))
                        Button(heading) {
                            if editingEnglish { detailsEn += (detailsEn.isEmpty ? "" : "\n") + heading + " " }
                            else { details += (details.isEmpty ? "" : "\n") + heading + " " }
                        }
                    }
                } label: {
                    Label(rx("Rx_Heading"), systemImage: "text.badge.plus").frame(minHeight: 44)
                }
            }
            section("Rx_Codes", "barcode") {
                field("Rx_SKU", $sku, direction: .leftToRight)
                field("Rx_Barcode", $barcode, direction: .leftToRight)
            }
            section("Variant_Studio_Title", "square.grid.2x2") {
                if editing {
                    Button { endEditing(); onOpenVariantStudio(item) } label: {
                        Label(rx("Rx_ManageOptions"), systemImage: "square.stack.3d.up")
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }.buttonStyle(.bordered).disabled(hasUnsavedChanges)
                }
                Text(rx(!editing || hasUnsavedChanges ? "Rx_SaveFirst" : "Rx_VariantHint")).font(PPFont.regular(14, relativeTo: .footnote)).foregroundStyle(muted)
            }
        }
    }


    private func useCachedTaxonomy() {
        let cached = PPVetMedicineModel.taxonomySnapshot().compactMap(PPMedicineTaxon.init)
        if !cached.isEmpty { taxonomy = cached }
    }

    private func fetchTaxonomy() {
        guard !loadingTaxonomy, item.pharmacyScopeIsCurrent else { return }
        loadingTaxonomy = true
        PPVetMedicineModel.refreshTaxonomy { rows, error in
            loadingTaxonomy = false
            guard item.pharmacyScopeIsCurrent else { return }
            if let rows, error == nil {
                taxonomy = rows.compactMap(PPMedicineTaxon.init)
                if !taxonomy.isEmpty && stageMessage == rx("Rx_TaxonomyUnavailable") {
                    stageMessage = nil
                }
            }
        }
    }

    private var chosenTaxa: [PPMedicineTaxon] {
        taxonomy.filter { taxon in selectedAnimals.contains { taxon.matches($0) } }
    }

    private var targetSummary: String {
        if item.targetsAllSpecies && !targetingChanged { return rx("Rx_AllSpecies") }
        return selectedAnimals.map { raw in
            taxonomy.first { $0.matches(raw) }?.name ?? raw
        }.sorted().joined(separator: rtl ? "، " : ", ")
    }

    private var specifications: some View {
        VStack(spacing: 16) {
            section("CatalogIntake_StageSpecs", "square.grid.2x2") {
                choices("MedicineCare_ProductTypeTitle", first: "MedicineCare_TypeMedicineShort", second: "MedicineCare_TypeCareShort", selection: $care)
                    .onChange(of: care) { _, _ in
                        categoryID = ""
                        category = ""
                    }
                Menu {
                    ForEach(care ? PharmacyGroups.care : PharmacyGroups.medicine, id: \.self) { id in
                        Button {
                            categoryID = id
                            category = PharmacyGroups.title(id)
                        } label: {
                            if categoryID == id { Label(PharmacyGroups.title(id), systemImage: "checkmark") }
                            else { Text(PharmacyGroups.title(id)) }
                        }
                    }
                } label: {
                    selectionRow(rx(care ? "MedicineCare_CareGroupTitle" : "MedicineCare_MedicineGroupTitle"),
                                 groupLabel.isEmpty ? rx("Pharmacy_Category_Select") : groupLabel)
                }
                Divider()
                Button {
                    endEditing()
                    speciesSearch = ""
                    showTargets = true
                    if taxonomy.isEmpty { fetchTaxonomy() }
                } label: {
                    selectionRow(rx("MedicineEditor_TargetSpecies"), targetSummary.isEmpty ? rx("Rx_ChooseSpecies") : targetSummary)
                }
                if !selectedBreeds.isEmpty {
                    let breeds = chosenTaxa.flatMap(\.breeds).filter { selectedBreeds.contains($0.id) }.map(\.name)
                    Text(breeds.joined(separator: rtl ? "، " : ", ")).font(PPFont.regular(14, relativeTo: .footnote)).foregroundStyle(muted)
                }
            }
            section("MedicineEditor_Details", "pills") {
                if item.usesOfficialCatalog {
                    Text(rx("Rx_OfficialSpecs")).font(PPFont.regular(16, relativeTo: .callout)).foregroundStyle(muted)
                    if !dosageForm.isEmpty { summary("Rx_Form", dosageForm) }
                    if !strength.isEmpty { summary("Rx_Strength", strength) }
                    if !packSize.isEmpty { summary("Rx_Pack", packSize) }
                    if !volume.isEmpty { summary("Rx_Volume", volume) }
                    if !batchNumber.isEmpty { summary("Rx_Batch", batchNumber) }
                } else {
                    Text(rx("MedicineEditor_LabelGuidance")).font(PPFont.regular(14, relativeTo: .footnote)).foregroundStyle(muted)
                    if !care && !categoryID.isEmpty {
                        Menu {
                            ForEach(PharmacyGroups.therapy, id: \.self) { id in
                                Button(rx("Rx_Therapy_" + id)) { category = rx("Rx_Therapy_" + id) }
                            }
                        } label: {
                            selectionRow(rx("Rx_Therapy"), category.isEmpty ? rx("Pharmacy_Category_Select") : category)
                        }
                    }
                    Menu {
                        ForEach(PPDosageFormCatalog.items) { preset in
                            Button { dosageForm = preset.localizedTitle } label: { Label(preset.localizedTitle, systemImage: preset.symbol) }
                        }
                    } label: {
                        selectionRow(rx("Rx_Form"), dosageForm.isEmpty ? rx("Rx_SelectForm") : dosageForm)
                    }
                    field("Rx_CustomForm", $dosageForm)
                    field("Rx_Strength", $strength)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(["50mg", "100mg", "250mg", "500mg", "100g", "100ml", "2%"], id: \.self) { value in
                                Button(value) { strength = value }.buttonStyle(.bordered).frame(minHeight: 44)
                            }
                        }
                    }
                    field("Rx_Pack", $packSize)
                    field("Rx_Volume", $volume)
                    field("Rx_Batch", $batchNumber, direction: .leftToRight)
                }
                Toggle(rx("Rx_SetExpiry"), isOn: $hasExpiryDate).frame(minHeight: 44)
                if hasExpiryDate {
                    DatePicker(rx("Rx_Expiry"), selection: $expiryDate, displayedComponents: .date)
                        .environment(\.locale, currencyLocale)
                    if Calendar.current.startOfDay(for: expiryDate) < Calendar.current.startOfDay(for: Date()) {
                        Label(rx("Rx_Expired"), systemImage: "exclamationmark.triangle").foregroundStyle(Color(uiColor: .ppError))
                    }
                }
            }
        }
    }

    private func selectionRow(_ label: String, _ value: String) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(label).font(PPFont.regular(14, relativeTo: .footnote)).foregroundStyle(muted)
                Text(value).font(PPFont.medium(17, relativeTo: .headline)).foregroundStyle(.primary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.up.chevron.down")
        }
        .frame(minHeight: 48).multilineTextAlignment(.leading).contentShape(Rectangle())
    }

    private func toggleSpecies(_ taxon: PPMedicineTaxon) {
        let aliases = selectedAnimals.filter { taxon.matches($0) }
        if !aliases.isEmpty {
            selectedAnimals.subtract(aliases)
            selectedBreeds.subtract(taxon.breeds.map(\.id))
        } else if selectedAnimals.count < 30 { selectedAnimals.insert(taxon.id) }
    }

    private var filteredTaxonomy: [PPMedicineTaxon] {
        let query = speciesSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        return taxonomy.filter {
            query.isEmpty || $0.name.localizedStandardContains(query) ||
                $0.ar.localizedStandardContains(query) || $0.en.localizedStandardContains(query)
        }
    }

    private var targets: some View {
        NavigationStack {
            List {
                if loadingTaxonomy {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text(rx("Rx_TaxonomyLoading"))
                    }
                } else if taxonomy.isEmpty {
                    Text(rx("Rx_TaxonomyUnavailable"))
                    Button(action: fetchTaxonomy) {
                        Text(rx("PharmacyAdmin_Retry")).frame(minHeight: 44)
                    }
                } else if filteredTaxonomy.isEmpty {
                    Text(rx("PharmacyAdmin_NoResults"))
                }
                ForEach(selectedAnimals.filter { raw in !taxonomy.contains { $0.matches(raw) } }.sorted(), id: \.self) { raw in
                    Button(role: .destructive) { selectedAnimals.remove(raw) } label: {
                        Label(raw, systemImage: "minus.circle").frame(minHeight: 44)
                    }
                }
                let unknown = selectedBreeds.subtracting(chosenTaxa.flatMap { $0.breeds.map(\.id) })
                ForEach(unknown.sorted(), id: \.self) { id in
                    Button(role: .destructive) { selectedBreeds.remove(id) } label: {
                        Label(rx("MedicineEditor_TargetBreed") + " " + id, systemImage: "minus.circle").frame(minHeight: 44)
                    }
                }
                ForEach(filteredTaxonomy) { taxon in
                    let selected = selectedAnimals.contains { taxon.matches($0) }
                    Button { toggleSpecies(taxon) } label: {
                        Label(taxon.name, systemImage: selected ? "checkmark.circle.fill" : "circle")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .disabled(!selected && selectedAnimals.count >= 30)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    if selected && !taxon.breeds.isEmpty {
                        DisclosureGroup(rx("MedicineEditor_TargetBreed")) {
                            ForEach(taxon.breeds) { breed in
                                let active = selectedBreeds.contains(breed.id)
                                Button {
                                    if active { selectedBreeds.remove(breed.id) } else { selectedBreeds.insert(breed.id) }
                                } label: {
                                    Label(breed.name, systemImage: active ? "checkmark.circle.fill" : "circle")
                                        .frame(minHeight: 44)
                                }.accessibilityAddTraits(active ? .isSelected : [])
                            }
                        }
                    }
                }
            }
            .navigationTitle(rx("MedicineEditor_TargetSpecies")).navigationBarTitleDisplayMode(.inline)
            .font(PPFont.regular(17))
            .safeAreaInset(edge: .top, spacing: 0) {
                if !taxonomy.isEmpty {
                    TextField(rx("Rx_SearchSpecies"), text: $speciesSearch)
                        .font(PPFont.regular(17))
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(surface, in: Capsule())
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(fieldColor)
                }
            }
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(rx("MedicineEditor_TargetSpecies"))
                        .font(PPFont.bold(21, relativeTo: .headline))
                        .accessibilityAddTraits(.isHeader)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button { showTargets = false } label: {
                        Text(rx("Common_Done")).font(PPFont.bold(17, relativeTo: .body))
                    }
                }
            }
        }
        .environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
    }

    private var pricing: some View {
        VStack(spacing: 16) {
            section("CatalogIntake_StagePricing", "tag") {
                field("Rx_Price", $price, keyboard: .decimalPad, direction: .leftToRight)
                quickValues([5, 10, 25, 50], plus: true) { price = Self.amount(parsedPrice + Double($0)) }
                field("Rx_Wholesale", $wholesalePrice, keyboard: .decimalPad, direction: .leftToRight)
                if validMoney(price), validMoney(wholesalePrice), let wholesale = parsedWholesalePrice {
                    let profit = parsedPrice - wholesale
                    let margin = (profit / parsedPrice).formatted(.percent.precision(.fractionLength(1)).locale(currencyLocale))
                    summary("Rx_Margin", money(profit) + " · " + margin)
                }
            }
            section("Pharmacy_Field_Quantity", "shippingbox") {
                if allowsQuantity {
                    field("Rx_Units", $stock, keyboard: .numberPad, direction: .leftToRight)
                    Stepper(rx("Rx_Adjust"), onIncrement: {
                        if stockQuantity < Int.max { stock = String(stockQuantity + 1) }
                    }, onDecrement: { stock = String(stockQuantity > 0 ? stockQuantity - 1 : 0) })
                    quickValues([10, 25, 50, 100], plus: false) { stock = String($0) }
                } else {
                    summary("Rx_Units", stock)
                    Text(rx(item.usesTrackedStock ? "Rx_Tracked" : (item.stockPaused ? "Rx_Paused" : "Rx_BranchStock"))).font(PPFont.regular(14, relativeTo: .footnote)).foregroundStyle(muted)
                }
            }
        }
    }

    private func quickValues(_ values: [Int], plus: Bool, apply: @escaping (Int) -> Void) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                ForEach(values, id: \.self) { value in
                    Button((plus ? "+" : "") + value.formatted(.number.locale(currencyLocale))) { apply(value) }
                        .buttonStyle(.bordered).frame(minWidth: 44, minHeight: 44)
                }
            }
        }
    }

    private func money(_ value: Double) -> String {
        value.formatted(.currency(code: "QAR").locale(currencyLocale))
    }

    private func summary(_ key: String, _ value: String) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) :
            AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        return layout {
            Text(rx(key)).foregroundStyle(muted)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            Text(value.isEmpty ? "—" : value).font(PPFont.medium(17, relativeTo: .body)).fixedSize(horizontal: false, vertical: true)
        }.accessibilityElement(children: .combine)
    }

    private var review: some View {
        VStack(spacing: 16) {
            section("CatalogIntake_StageRelease", "checklist") {
                summary("Pharmacy_Field_Title", title)
                if !titleEn.isEmpty { summary("Rx_NameEnglish", titleEn) }
                summary("Pharmacy_Field_Category", groupLabel)
                summary("MedicineEditor_TargetSpecies", targetSummary)
                if hasExpiryDate { summary("Rx_Expiry", expiryDate.formatted(.dateTime.day().month().year().locale(currencyLocale))) }
                Divider()
                summary("Pharmacy_Field_Price", validMoney(price) ? money(parsedPrice) : "—")
                summary("Rx_Units", stock)
            }
            section("Pharmacy_Section_Options", "eye") {
                Text(rx(item.usesBranchStock ? "Rx_OfficialScope" : "Rx_Owner")).font(PPFont.regular(14, relativeTo: .footnote)).foregroundStyle(muted)
                if canList {
                    Toggle(rx("Pharmacy_Field_Published"), isOn: $isPublished).frame(minHeight: 44)
                } else {
                    Text(rx(item.isDisabled ? "Rx_Archived" : "ProInventory_FamilyLifecycleGuidance"))
                }
                if !item.usesBranchStock {
                    Toggle(rx("Pharmacy_Field_Availability"), isOn: $isAvailable)
                        .frame(minHeight: 44).disabled(!isPublished || stockQuantity <= 0 || item.isDisabled || item.stockPaused)
                }
                if stockQuantity <= 0 { Text(rx("PharmacyAdmin_Out")).font(PPFont.regular(14, relativeTo: .footnote)).foregroundStyle(muted) }
            }
        }
    }


    private var primaryTitle: String {
        if state.saving { return rx("Rx_Saving") }
        if stage != .release { return rx("CatalogIntake_Continue") }
        if editing { return rx("CatalogIntake_SaveChanges") }
        return rx(isPublished ? "Pharmacy_Save" : "CatalogIntake_CreateDraft")
    }

    private var dock: some View {
        VStack(alignment: .leading, spacing: 8) {
            if stage != .release, let requirement = issue(stage), stageMessage == nil && state.error == nil && !typeSize.isAccessibilitySize {
                Label(requirement, systemImage: "circle.dashed").font(PPFont.regular(14, relativeTo: .footnote)).foregroundStyle(muted)
            }
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                if let previous = PharmacyStage(rawValue: stage.rawValue - 1) {
                    Button { move(to: previous) } label: {
                        Image(systemName: "arrow.backward").font(.headline)
                            .frame(minWidth: 52, maxWidth: typeSize.isAccessibilitySize ? .infinity : nil, minHeight: 52)
                            .background(surface, in: RoundedRectangle(cornerRadius: 16))
                    }.accessibilityLabel(rx("CatalogIntake_Previous"))
                }
                Button(action: advance) {
                    HStack(spacing: 10) {
                        if state.saving { ProgressView().tint(.white) }
                        Text(primaryTitle).font(PPFont.bold(18, relativeTo: .headline))
                        if !state.saving { Image(systemName: stage == .release ? "checkmark" : "arrow.forward") }
                    }
                    .foregroundStyle(.white).padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(primary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }.accessibilityIdentifier("pro.pharmacy.continue")
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
        .frame(maxWidth: 760).frame(maxWidth: .infinity)
        .background(.regularMaterial).overlay(alignment: .top) { Divider() }
    }

    private func advance() {
        guard !state.saving else { return }
        endEditing()
        let stages = stage == .release ? PharmacyStage.allCases : [stage]
        for step in stages {
            if let message = issue(step) {
                if step == .identity && title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { editingEnglish = false }
                move(to: step, message: message)
                if message == rx("Rx_NameRequired") {
                    medicineNameFocused = true
                } else if message == rx("Rx_TaxonomyUnavailable") {
                    showTargets = true
                    fetchTaxonomy()
                }
                return
            }
        }
        if let next = PharmacyStage(rawValue: stage.rawValue + 1) {
            move(to: next)
            return
        }
        guard item.pharmacyScopeIsCurrent, let model = item.copy() as? PPVetMedicineModel else {
            state.fail(rx("Rx_ScopeChanged"))
            return
        }
        model.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        model.titleEn = titleEn.trimmingCharacters(in: .whitespacesAndNewlines)
        model.medicineDescription = details
        model.medicineDescriptionEn = detailsEn
        model.sku = sku
        model.barcode = barcode
        model.category = category
        model.catalogCategoryID = categoryID
        model.dosageForm = dosageForm
        model.strength = strength
        model.volume = volume
        model.packSize = packSize
        model.batchNumber = batchNumber
        model.expiryDate = hasExpiryDate ? expiryDate : nil
        model.price = parsedPrice
        model.wholesalePrice = parsedWholesalePrice.map { NSNumber(value: $0) }
        if existingImageUrl.isEmpty && selectedImage == nil && !item.imageUrl.isEmpty {
            let remaining = item.imageURLsArray.filter { $0 != item.imageUrl }
            model.imageUrl = remaining.first ?? ""
            model.imageURLsArray = remaining
            model.imageMeta = nil
            model.blurHash = ""
        }
        if allowsQuantity { model.stockQuantity = stockQuantity }
        if targetingChanged || !editing {
            model.animalTypes = chosenTaxa.map(\.id)
            model.targetBreedIDs = selectedBreeds.sorted().compactMap { Int($0).map { NSNumber(value: $0) } }
            model.targetingChanged = true
        }
        model.isAvailable = !item.stockPaused && (item.usesBranchStock || isAvailable) && stockQuantity > 0 && isPublished && !item.isDisabled
        model.isPublished = isPublished
        state.error = nil
        state.saving = true
        onSave(model, selectedImage)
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

    func makeCoordinator() -> CameraDelegate {
        CameraDelegate(self)
    }

    @MainActor
    final class CameraDelegate: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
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

    func makeCoordinator() -> LibraryDelegate {
        LibraryDelegate(self)
    }

    @MainActor
    final class LibraryDelegate: NSObject, PHPickerViewControllerDelegate {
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
    @objc(makeViewControllerWithMedicine:state:onSave:onDismiss:onOpenVariantStudio:)
    public static func makeViewController(
        medicine: PPVetMedicineModel,
        state: PPPharmacyEditorState,
        onSave: @escaping @MainActor (PPVetMedicineModel, UIImage?) -> Void,
        onDismiss: @escaping @MainActor () -> Void,
        onOpenVariantStudio: @escaping @MainActor (PPVetMedicineModel) -> Void
    ) -> UIViewController {
        UIHostingController(rootView: PPPharmacyMedicineStudioView(
            medicine: medicine, state: state, onSave: onSave, onDismiss: onDismiss, onOpenVariantStudio: onOpenVariantStudio
        ))
    }
}
