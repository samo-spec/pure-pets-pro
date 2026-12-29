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
        case .specifications: return rx("Rx_DetailsTab")
        case .pricing: return rx("CatalogIntake_ShortPricing")
        case .release: return rx("Rx_ReviewTab")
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

private enum PharmacyPanel: String, Identifiable {
    case photo, heading, group, therapy, form, expiry, strength, guide, targets
    var id: Self { self }
    var title: String {
        switch self {
        case .photo: return rx("Rx_ChangePhoto")
        case .heading: return rx("Rx_Heading")
        case .group: return rx("Rx_GroupLabel")
        case .therapy: return rx("Rx_Therapy")
        case .form: return rx("Rx_CustomForm")
        case .expiry: return rx("Rx_Expiry")
        case .strength: return rx("Rx_Strength")
        case .guide: return rx("Rx_Package")
        case .targets: return rx("Rx_AnimalsAndBreeds")
        }
    }
}

private struct PharmacyPhotoSnapshot {
    let image: UIImage?
    let url: String
    let failed: Bool
}

@MainActor
@objc(PPPharmacyEditorState) public final class PPPharmacyEditorState: NSObject, ObservableObject {
    @Published fileprivate var saving = false
    @Published fileprivate var error: String?
    @Published fileprivate var version = 0
    @Published fileprivate var photoFailed = false
    @Published fileprivate var scopeLost = false
    @objc public var branchDisplayName = ""
    @objc public var variantsAfterSave = false
    @objc public var lotsAfterSave = false
    @objc public var openLots: (() -> Void)?
    @objc public func scopeChanged() {
        saving = false
        scopeLost = true
    }
    @objc public func photoUploadFailed() {
        saving = false
        photoFailed = true
    }
    @objc public override init() { super.init() }
    @objc(failWithMessage:) public func fail(_ message: String) {
        if saving { photoFailed = false }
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
    private let onVariantCommit: @MainActor (PetAccessory) -> Void
    @StateObject private var variantModel = PPAccessoryVariantSectionModel()
    @ObservedObject private var state: PPPharmacyEditorState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @AccessibilityFocusState private var messageFocused: Bool
    private enum LabelRegion { case product, stock }
    @State private var correction: LabelRegion?
    @State private var stage: PharmacyStage = .identity
    @State private var stageMessage: String?
    @State private var showSteps = false
    @State private var variantsAfterSave = false
    @State private var lotsAfterSave = false
    @State private var showDiscardAlert = false
    @State private var discardConfirmed = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scene
    @State private var panel: PharmacyPanel?
    @State private var nextPicker: UIImagePickerController.SourceType?
    @State private var previousPhoto: PharmacyPhotoSnapshot?
    @State private var showRemove = false
    @State private var imageUnavailable = false
    @State private var showCodes = true
    @State private var showPack = false
    @State private var query = ""
    @State private var pendingValue = ""
    @State private var pendingExpiry = Date()
    @State private var pendingAnimals: Set<String> = []
    @State private var pendingBreeds: Set<String> = []
    @State private var retrySave = false
    @State private var movingForward = true
    @FocusState private var editingPrice: Bool
    @AccessibilityFocusState private var photoMessageFocused: Bool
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
         onVariantCommit: @escaping @MainActor (PetAccessory) -> Void) {
        item = medicine
        self.state = state
        self.onSave = onSave
        self.onDismiss = onDismiss
        self.onVariantCommit = onVariantCommit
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
    private var dark: Bool { scheme == .dark }
    private var fieldColor: Color { Color(uiColor: .systemBackground) }
    private var inset: Color { Color(uiColor: .secondarySystemBackground) }
    private var plum: Color { dark ? Color(red: 0.125, green: 0.086, blue: 0.102) : Color(red: 0.188, green: 0.125, blue: 0.157) }
    private var lightRose: Color { Color(red: 1, green: 0.56, blue: 0.69) }
    private var accent: Color { dark ? lightRose : Color(uiColor: .ppPrimaryDarker) }
    private var warning: Color { dark ? Color(red: 1, green: 0.68, blue: 0.57) : Color(red: 0.68, green: 0.14, blue: 0.12) }
    private var teal: Color { dark ? Color(red: 0.51, green: 0.82, blue: 0.79) : Color(red: 0.13, green: 0.40, blue: 0.38) }
    private var stacked: Bool { typeSize >= .xxLarge }
    private var layout: AnyLayout {
        stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) :
            AnyLayout(HStackLayout(alignment: .center, spacing: 12))
    }
    private var name: String {
        let preferred = rtl ? title : titleEn
        return preferred.isEmpty ? (rtl ? titleEn : title) : preferred
    }
    private var branchLabel: String {
        guard item.usesBranchStock else { return rx("Rx_MyPharmacy") }
        guard !state.branchDisplayName.isEmpty else { return rx("Rx_ThisBranch") }
        return String(format: rx("Rx_OnlyBranch"), state.branchDisplayName)
    }
    private var balanceKey: String { editing ? "Rx_CurrentUnits" : "Rx_Opening" }
    private var hasPhoto: Bool { selectedImage != nil || !existingImageUrl.isEmpty }
    private var pastExpiry: Bool { hasExpiryDate && expiryDate < Calendar.current.startOfDay(for: Date()) }
    private var expiryText: String { expiryDate.formatted(.dateTime.day().month().year().locale(currencyLocale)) }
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
            if state.scopeLost {
                ScrollView {
                    card {
                        Label(rx("Rx_BranchChanged"), systemImage: "lock.fill").font(PPFont.bold(21))
                        Text(rx("Rx_ScopeChanged")).foregroundStyle(muted)
                    }.padding(16)
                }
                primaryButton(rx("Rx_ToInventory"), symbol: "storefront", action: onDismiss).padding(16)
            } else {
                content.safeAreaInset(edge: .bottom, spacing: 0) {
                    if stage == .release { labelAction } else { dock.disabled(variantModel.blocksIdentityChanges) }
                }
            }
        }
        .font(PPFont.regular(17))
        .background(fieldColor.ignoresSafeArea())
        .disabled(state.saving)
        .interactiveDismissDisabled(state.saving || ((hasUnsavedChanges || variantModel.blocksIdentityChanges) && !state.scopeLost))
        .onReceive(variantModel.identityUpdates) { saved in onVariantCommit(saved) }
        .onReceive(variantModel.inventoryInvalidations) { _ in state.fail(rx("Rx_BalanceChanged")) }
        .tint(accent)
        .onChange(of: stageMessage == nil ? nil : issue(stage)) { _, current in
            if let stageMessage, stageMessage != current { self.stageMessage = nil }
        }
        .onChange(of: scene) { _, phase in
            if phase == .active && !state.saving && !item.pharmacyScopeIsCurrent { state.scopeChanged() }
        }
        .onChange(of: state.scopeLost) { _, lost in
            if lost {
                endEditing()
                panel = nil
                showSteps = false
                showDiscardAlert = false
                nextPicker = nil
                showCameraPicker = false
                showPhotoLibraryPicker = false
                UIAccessibility.post(notification: .announcement, argument: rx("Rx_ScopeChanged"))
            }
        }
        .onAppear {
            useCachedTaxonomy()
            if taxonomy.isEmpty { fetchTaxonomy() }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("MainKindsUpdatedNotification"))) { _ in
            if !loadingTaxonomy { useCachedTaxonomy() }
        }
        .onChange(of: state.version) { _, _ in
            price = Self.amount(item.price)
            wholesalePrice = Self.amount(item.wholesalePrice?.doubleValue)
            stock = String(max(0, item.stockQuantity))
            isAvailable = item.isAvailable
            existingImageUrl = item.imageUrl
            sku = item.sku ?? ""
            barcode = item.barcode ?? ""
            previousPhoto = nil
        }
        .sheet(isPresented: $showSteps) { stepPicker }
        .sheet(item: $panel, onDismiss: presentPicker) { sheet($0) }
        .fullScreenCover(isPresented: $showCameraPicker) { PPUICameraPicker(image: photoBinding).ignoresSafeArea() }
        .sheet(isPresented: $showPhotoLibraryPicker) {
            PPUIPHPhotoPicker(image: photoBinding) { state.fail(rx("Rx_ImageError")) }
        }
        .sheet(isPresented: $showDiscardAlert, onDismiss: {
            if discardConfirmed {
                discardConfirmed = false
                onDismiss()
            }
        }) { discardConfirmation }
        .environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
    }

    private var content: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Color.clear.frame(height: 1).id("top").accessibilityHidden(true)
                    if let message = state.error ?? stageMessage {
                        notice(message).accessibilityFocused($messageFocused)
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
                    .transition(reduceMotion ? .identity :
                        .asymmetric(insertion: .move(edge: movingForward ? .trailing : .leading).combined(with: .opacity),
                                    removal: .opacity))
                }
                .padding(.horizontal, 20).padding(.bottom, 10)
                .frame(maxWidth: 700).frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: stage) { _, current in
                if current == .release, let region = correction {
                    proxy.scrollTo(region, anchor: region == .stock ? .bottom : .top)
                    correction = nil
                } else { proxy.scrollTo("top", anchor: .top) }
            }
            .onChange(of: state.error ?? stageMessage) { _, message in
                if let message {
                    proxy.scrollTo("top", anchor: .top)
                    if message != rx("Rx_NameRequired") { messageFocused = true }
                }
            }
            .onChange(of: state.photoFailed && !state.saving && !state.scopeLost) { _, failed in
                if failed {
                    proxy.scrollTo("photoIssue", anchor: .center)
                    photoMessageFocused = true
                    UIAccessibility.post(notification: .announcement, argument: rx("Rx_UploadFailed"))
                }
            }
        }
    }

    private func endEditing() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func correctLabel(_ step: PharmacyStage, at region: LabelRegion) {
        correction = region
        move(to: step)
    }

    private func move(to next: PharmacyStage, message: String? = nil) {
        guard !variantModel.blocksIdentityChanges else { return }
        if stage != .release && stage != next && next != .release { correction = nil }
        endEditing()
        state.error = nil
        stageMessage = message
        movingForward = stage.rawValue < next.rawValue
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { stage = next }
        UIAccessibility.post(notification: .announcement, argument: message ?? next.title)
    }

    private var stepNumber: String {
        String(format: rx("Rx_StepCount"), (stage.rawValue + 1).formatted(.number.locale(currencyLocale)))
    }

    private var header: some View {
        VStack(spacing: 0) {
            if state.scopeLost {
                PPInventoryHeader {
                    Button(action: onDismiss) {
                        PPInventoryHeaderIcon(symbol: "chevron.backward")
                    }.accessibilityLabel(rx("Rx_Back"))
                    PPInventoryHeaderTitle(title: rx("Rx_ShelfTitle"), subtitle: rx("Rx_NotSaved"), status: warning)
                }
            } else {
                PPCustomerFirstHeader(
                    title: rx(editing ? "Pharmacy_Edit_Title" : "Pharmacy_Add_Title"),
                    step: stage.title, position: stage.rawValue, count: PharmacyStage.allCases.count,
                    backLabel: rx(stage == .release ? "CatalogIntake_Previous" : "Rx_Back"),
                    stepsLabel: rx("Rx_Steps") + ", " + stepNumber,
                    back: {
                        guard !variantModel.isWriting else { return }
                        endEditing()
                        if stage == .release { move(to: .pricing) }
                        else if hasUnsavedChanges || variantModel.blocksIdentityChanges { showDiscardAlert = true }
                        else { onDismiss() }
                    },
                    showSteps: {
                        guard !variantModel.blocksIdentityChanges else { return }
                        endEditing()
                        showSteps = true
                    }
                )
                if stage != .release && !stacked {
                    HStack(alignment: .center, spacing: 4) {
                        ForEach(PharmacyStage.allCases) { step in
                            let active = stage == step
                            Button { if !active { move(to: step) } } label: {
                                Text(step.title)
                                    .font(active ? PPFont.bold(16, relativeTo: .callout) : PPFont.medium(16, relativeTo: .callout))
                                    .foregroundStyle(active ? Color.primary : muted)
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .contentShape(Rectangle())
                            }.accessibilityAddTraits(active ? .isSelected : [])
                        }
                    }.padding(.horizontal, 16).frame(maxWidth: 700)
                        .disabled(variantModel.blocksIdentityChanges)
                }
            }
        }
        .buttonStyle(.plain).foregroundStyle(Color.primary)
    }

    private func stepSummary(_ step: PharmacyStage) -> String {
        switch step {
        case .identity: return name
        case .specifications: return [groupLabel, targetSummary].filter { !$0.isEmpty }.joined(separator: " · ")
        case .pricing: return [validMoney(price) ? money(parsedPrice) : "—", stock + " " + rx("Rx_ItemsUnits")].joined(separator: " · ")
        case .release: return state.photoFailed ? rx("Rx_PhotoFailed") : rx(isPublished && canList ? "Rx_ListedState" : "Pharmacy_Status_Draft")
        }
    }

    private var stepPicker: some View {
        NavigationStack {
            List(PharmacyStage.allCases) { step in
                Button {
                    showSteps = false
                    move(to: step)
                } label: {
                    HStack(spacing: 12) {
                        let complete = step.rawValue < stage.rawValue && issue(step) == nil
                        Image(systemName: complete ? "checkmark" : step.symbol)
                            .foregroundStyle(complete ? teal : accent).frame(width: 32, height: 32)
                            .background(inset, in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(step.title).font(PPFont.bold(18))
                            Text(stepSummary(step)).font(PPFont.regular(15, relativeTo: .subheadline)).foregroundStyle(muted)
                        }
                        Spacer()
                        Image(systemName: stage == step ? "checkmark.circle.fill" : "chevron.forward").foregroundStyle(accent)
                    }.frame(minHeight: 54).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(stage == step ? .isSelected : [])
            }
            .listStyle(.plain)
            .navigationTitle(rx("Rx_Steps")).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(rx("Cancel")) { showSteps = false } }
        }
        .presentationDetents(stacked ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) { content() }
            .padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) { Divider().accessibilityHidden(true) }
    }

    private func notice(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.circle")
            .foregroundStyle(warning).font(PPFont.medium(16, relativeTo: .callout))
            .fixedSize(horizontal: false, vertical: true)
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(warning.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
    }

    private func primaryButton(_ text: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if state.saving { ProgressView().tint(.white) }
                Text(text).font(PPFont.bold(18, relativeTo: .headline)).multilineTextAlignment(.center)
                if !state.saving { Image(systemName: symbol).accessibilityHidden(true) }
            }
            .foregroundStyle(.white).padding(.horizontal, 10).padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(primary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    // A photo change is local until the existing save callback confirms it.
    private func replacePhoto(_ image: UIImage?) {
        guard !state.saving, !state.scopeLost else { return }
        previousPhoto = PharmacyPhotoSnapshot(image: selectedImage, url: existingImageUrl, failed: state.photoFailed)
        selectedImage = image
        imageUnavailable = false
        existingImageUrl = ""
        state.photoFailed = false
        state.error = nil
    }

    private var photoBinding: Binding<UIImage?> {
        Binding(get: { selectedImage }, set: { image in
            if let image { replacePhoto(image) }
        })
    }

    private func presentPicker() {
        guard let source = nextPicker else { return }
        nextPicker = nil
        guard !state.scopeLost, !state.saving else { return }
        if source == .camera { showCameraPicker = true }
        else { showPhotoLibraryPicker = true }
    }

    private func thumbnail(_ size: CGFloat, flexible: Bool = false) -> some View {
        ZStack {
            inset
            if let selectedImage {
                Image(uiImage: selectedImage).resizable().scaledToFit()
            } else if let url = URL(string: existingImageUrl), !existingImageUrl.isEmpty {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFit()
                            .onAppear { if size >= 88 { imageUnavailable = false } }
                    case .failure:
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(warning)
                            .accessibilityLabel(rx("Rx_ImageError"))
                            .onAppear { if size >= 88 { imageUnavailable = true } }
                    default: ProgressView()
                    }
                }
            } else {
                Image(systemName: "photo.badge.plus").font(.title2).foregroundStyle(accent)
            }
        }
        .frame(width: flexible ? nil : size, height: flexible ? nil : size)
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: min(16, size * 0.23), style: .continuous))
    }

    private func photoButton(_ size: CGFloat) -> some View {
        Button { open(.photo) } label: {
            Group {
                if stage == .release {
                    thumbnail(size, flexible: true)
                        .containerRelativeFrame(.horizontal) { width, _ in
                            min(size, max(96, (width - 88) * 0.45))
                        }
                } else { thumbnail(size) }
            }
            .overlay(alignment: .bottomLeading) {
                if stage != .release {
                    Image(systemName: "camera").font(.body)
                        .frame(width: 34, height: 34).background(surface, in: Circle()).padding(5)
                }
            }
        }
        .accessibilityLabel(rx(hasPhoto ? "Rx_ChangePhoto" : "Rx_AddPhoto"))
        .accessibilityHint(imageUnavailable ? rx("Rx_ImageError") : "")
        .accessibilityIdentifier("pro.pharmacy.photo")
    }

    @ViewBuilder private var photoRecovery: some View {
        if imageUnavailable && !existingImageUrl.isEmpty && selectedImage == nil {
            notice(rx("Rx_ImageError"))
        }
        if state.photoFailed {
            layout {
                VStack(alignment: .leading, spacing: 4) {
                    Label(rx("Rx_PhotoFailed"), systemImage: "exclamationmark.icloud")
                        .font(PPFont.bold(17)).foregroundStyle(warning)
                    Text(rx("Rx_KeepDraft")).font(PPFont.regular(16)).fixedSize(horizontal: false, vertical: true)
                }.accessibilityElement(children: .combine).accessibilityFocused($photoMessageFocused)
                Spacer(minLength: 0)
                Button { open(.photo) } label: {
                    Text(rx("Rx_ChangePhoto")).font(PPFont.bold(16)).foregroundStyle(accent)
                        .padding(.horizontal, 10).frame(minHeight: 44)
                        .background(stage == .release ? Color.clear : surface, in: RoundedRectangle(cornerRadius: 12))
                }
            }.padding(12).background(warning.opacity(0.1), in: RoundedRectangle(cornerRadius: 14)).id("photoIssue")
        }
        if let previousPhoto {
            Button {
                selectedImage = previousPhoto.image
                existingImageUrl = previousPhoto.url
                state.photoFailed = previousPhoto.failed
                self.previousPhoto = nil
            } label: {
                Label(rx("Rx_UndoPhoto"), systemImage: "arrow.uturn.backward")
                    .foregroundStyle(accent).frame(minHeight: 44)
            }
        }
    }

    private var photoChoices: some View {
        VStack(spacing: 6) {
            thumbnail(140).frame(maxWidth: .infinity).padding(.bottom, 8)
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                panelButton("Rx_Camera", "camera") { nextPicker = .camera; panel = nil }
                Divider()
            }
            panelButton("Rx_Library", "photo") { nextPicker = .photoLibrary; panel = nil }
            if hasPhoto {
                Divider()
                Button(role: .destructive) { showRemove = true } label: {
                    Label(rx("Rx_RemovePhoto"), systemImage: "trash").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }.confirmationDialog(rx("Rx_RemovePhoto"), isPresented: $showRemove) {
                    Button(rx("Rx_RemovePhoto"), role: .destructive) { replacePhoto(nil); panel = nil }
                    Button(rx("Cancel"), role: .cancel) {}
                }
            }
        }
    }

    private var discardConfirmation: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(rx("Rx_DiscardTitle")).font(PPFont.bold(22, relativeTo: .title3)).accessibilityAddTraits(.isHeader)
                HStack {
                    thumbnail(62)
                    VStack(alignment: .leading) {
                        Text(name).font(PPFont.bold(18))
                        Text(rx("Rx_NotSaved")).foregroundStyle(muted)
                    }
                }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(inset, in: RoundedRectangle(cornerRadius: 16))
                Text(rx("Rx_DiscardBody")).font(PPFont.regular(17))
                primaryButton(rx("Rx_Keep"), symbol: "checkmark") { showDiscardAlert = false }
                Button(role: .destructive) {
                    discardConfirmed = true
                    showDiscardAlert = false
                } label: {
                    Label(rx("Rx_Discard"), systemImage: "trash").font(PPFont.medium(17))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            }.padding(22).frame(maxWidth: 480).frame(maxWidth: .infinity)
        }
        .presentationDetents(stacked ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func field(_ key: String, _ text: Binding<String>, direction: LayoutDirection? = nil) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(rx(key)).font(PPFont.regular(15, relativeTo: .subheadline)).foregroundStyle(muted)
            TextField("—", text: text)
                .font(PPFont.bold(17)).environment(\.layoutDirection, direction ?? (rtl ? .rightToLeft : .leftToRight))
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .frame(minHeight: 44).accessibilityLabel(rx(key)).accessibilityIdentifier("pro.pharmacy." + key)
            Divider()
        }
    }

    private var identity: some View {
        VStack(spacing: 12) {
            card {
                PPCustomerFirstOutcome(description: customerOutcome)
                Divider()
                layout {
                    photoButton(stacked ? 110 : 100)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(rx("Rx_ArabicName") + " *").font(PPFont.regular(15, relativeTo: .subheadline)).foregroundStyle(muted)
                        TextField(rx("Pharmacy_Field_Title"), text: $title)
                            .focused($medicineNameFocused)
                            .onAppear { if stageMessage == rx("Rx_NameRequired") { medicineNameFocused = true } }
                            .font(PPFont.bold(21, relativeTo: .title3)).frame(minHeight: 44)
                            .environment(\.layoutDirection, .rightToLeft)
                            .accessibilityIdentifier("pro.pharmacy.Pharmacy_Field_Title")
                            .accessibilityLabel(rx("Rx_RequiredArabic"))
                        Divider()
                        field("Rx_NameEnglish", $titleEn, direction: .leftToRight)
                        Button { move(to: .pricing) } label: {
                            Text(validMoney(price) ? money(parsedPrice) : rx("Rx_Sale"))
                                .font(PPFont.bold(23, relativeTo: .title2)).monospacedDigit()
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityHint(rx("CatalogIntake_ShortPricing"))
                    }
                    .autocorrectionDisabled()
                    .padding(.leading, stacked ? 0 : 12)
                    .overlay(alignment: .leading) { photoDivider }
                }
                photoRecovery
                visibility
                Divider()
                labelStock
                Divider()
                labelDetails
            }
            .accessibilityIdentifier("pro.pharmacy.identity.shelfLabel")
            .disabled(variantModel.blocksIdentityChanges)
            stockTools
            card {
                descriptionEditor
                Divider()
                DisclosureGroup(isExpanded: $showCodes) {
                    layout {
                        field("Rx_SKU", $sku, direction: .leftToRight)
                        field("Rx_Barcode", $barcode, direction: .leftToRight)
                    }
                } label: {
                    Label(rx("Rx_Codes"), systemImage: "barcode").font(PPFont.bold(17)).frame(minHeight: 44)
                }
            }
            .disabled(variantModel.blocksIdentityChanges)
        }.buttonStyle(.plain)
    }

    // The branch and SKU are authoritative only after the medicine save is confirmed.
    private var stockTools: some View {
        let canManage = !item.usesOfficialCatalog && !item.isDisabled && PPAccessoryVariantService.shared.canManageVariants
        let openNow = editing && !hasUnsavedChanges && !variantsAfterSave && !lotsAfterSave
        return card {
            if canManage && openNow && item.pharmacyScopeIsCurrent {
                PPIdentityVariantSection(model: variantModel, medicine: true, branchName: state.branchDisplayName,
                                         product: { item.asPetAccessory() }, close: { showDiscardAlert = true })
            } else if canManage && !openNow {
                PPInventoryVariantEntry(medicine: true, afterSave: $variantsAfterSave)
                    .onChange(of: variantsAfterSave) { _, selected in
                        if selected { lotsAfterSave = false }
                    }
            } else {
                Label(rx("Options_ReadOnlyBody"), systemImage: "lock")
                    .font(PPFont.regular(16, relativeTo: .callout)).foregroundStyle(muted)
            }
            Divider()
            if openNow {
                Button {
                    endEditing()
                    state.openLots?()
                } label: {
                    HStack(spacing: 10) {
                        Text(rx("PharmacyAdmin_LotsExpiry")).font(PPFont.bold(17, relativeTo: .headline))
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.forward").foregroundStyle(muted)
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityIdentifier("pro.pharmacy.lots")
                .disabled(variantModel.blocksIdentityChanges || !item.pharmacyScopeIsCurrent)
            } else if canManage && !item.usesTrackedStock {
                Toggle(isOn: $lotsAfterSave) {
                    Text(rx("Rx_LotsAfterSave")).font(PPFont.bold(17, relativeTo: .headline))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .toggleStyle(.switch).tint(primary).frame(minHeight: 44)
                .onChange(of: lotsAfterSave) { _, selected in
                    if selected { variantsAfterSave = false }
                }
                .accessibilityIdentifier("pro.pharmacy.lotsAfterSave")
                Text(rx("Rx_StockToolHint")).font(PPFont.regular(15, relativeTo: .footnote))
                    .foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            }
            if item.usesTrackedStock || !canManage {
                Text(rx(item.usesTrackedStock ? "Rx_Tracked" : "Rx_LotsViewOnly"))
                    .font(PPFont.regular(15, relativeTo: .footnote)).foregroundStyle(muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }.disabled(state.saving || state.scopeLost)
    }

    private var descriptionEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            layout {
                Text(rx("Pharmacy_Field_Description")).font(PPFont.bold(18))
                if !stacked { Spacer(minLength: 0) }
                HStack(spacing: 4) {
                    ForEach([false, true], id: \.self) { english in
                        let active = english == editingEnglish
                        Button {
                            endEditing()
                            editingEnglish = english
                        } label: {
                            Text(rx(english ? "Rx_English" : "Rx_Arabic")).font(PPFont.medium(16))
                                .foregroundStyle(active ? accent : muted).padding(.horizontal, 9)
                                .frame(minWidth: 44, minHeight: 44)
                                .background(active ? accent.opacity(0.09) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                        }.accessibilityAddTraits(active ? .isSelected : [])
                    }
                }.accessibilityElement(children: .contain).accessibilityLabel(rx("Rx_ContentLanguage"))
            }
            VStack(spacing: 0) {
                TextField(rx("Pharmacy_Field_Description_Hint"), text: editingEnglish ? $detailsEn : $details, axis: .vertical)
                    .id(editingEnglish).lineLimit(3...12)
                    .environment(\.layoutDirection, editingEnglish ? .leftToRight : .rightToLeft)
                layout {
                    Button { open(.heading) } label: {
                        Label(rx("Rx_Heading"), systemImage: "text.badge.plus").font(PPFont.bold(16))
                            .foregroundStyle(accent).frame(minHeight: 44)
                    }
                    if !stacked { Spacer(minLength: 0) }
                    let count = (editingEnglish ? detailsEn : details).utf16.count
                    Text(verbatim: "\(count) / 2000").font(PPFont.regular(14, relativeTo: .caption))
                        .foregroundStyle(count > 2000 ? warning : muted).environment(\.layoutDirection, .leftToRight)
                }
            }.padding(.horizontal, 12).padding(.top, 12)
                .background(inset, in: RoundedRectangle(cornerRadius: 14))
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
            let loaded = error == nil ? rows?.compactMap(PPMedicineTaxon.init) : nil
            DispatchQueue.main.async {
                loadingTaxonomy = false
                guard item.pharmacyScopeIsCurrent else { state.scopeChanged(); return }
                guard let loaded else { return }
                taxonomy = loaded
                if !loaded.isEmpty && stageMessage == rx("Rx_TaxonomyUnavailable") {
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

    private func choices(_ label: String, first: String, second: String, selection: Binding<Bool>) -> some View {
        let layout = stacked
            ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
        return layout {
            choice(first, selected: !selection.wrappedValue) { selection.wrappedValue = false }
            choice(second, selected: selection.wrappedValue) { selection.wrappedValue = true }
        }
        .padding(4)
        .background(inset, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(rx(label))
    }

    private func choice(_ key: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(rx(key))
                .font(selected ? PPFont.bold(16, relativeTo: .subheadline) : PPFont.medium(16, relativeTo: .subheadline))
                .multilineTextAlignment(.center)
                .foregroundStyle(selected ? accent : Color.primary)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(selected ? surface : Color.clear, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var specifications: some View {
        VStack(spacing: 12) {
            card {
                Text(rx("Rx_DetailsTab")).font(PPFont.bold(20, relativeTo: .title3))
                    .accessibilityAddTraits(.isHeader)
                choices("MedicineCare_ProductTypeTitle", first: "MedicineCare_TypeMedicineShort",
                        second: "MedicineCare_TypeCareShort", selection: $care)
                    .onChange(of: care) { _, _ in categoryID = ""; category = "" }
                selector(.group, "square.grid.2x2", groupLabel.isEmpty ? rx("Pharmacy_Category_Select") : groupLabel)
                Divider()
                selector(.targets, "pawprint.fill", targetSummary.isEmpty ? rx("Rx_ChooseSpecies") : targetSummary,
                         label: rx("MedicineEditor_TargetSpecies"))
                if !selectedBreeds.isEmpty {
                    let breeds = chosenTaxa.flatMap(\.breeds).filter { selectedBreeds.contains($0.id) }.map(\.name)
                    Text(breeds.joined(separator: rtl ? "، " : ", ")).font(PPFont.regular(15, relativeTo: .footnote)).foregroundStyle(muted)
                }
            }
            card {
                HStack {
                    Text(rx("Rx_Package")).font(PPFont.bold(20, relativeTo: .title3)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button { open(.guide) } label: {
                        Image(systemName: "info.circle").foregroundStyle(accent).frame(width: 44, height: 44)
                    }.accessibilityLabel(rx("Rx_PackageGuide"))
                }
                if item.usesOfficialCatalog {
                    Label(rx("Rx_OfficialSpecs"), systemImage: "lock").font(PPFont.regular(16, relativeTo: .callout)).foregroundStyle(muted)
                    if !dosageForm.isEmpty { summary("Rx_CustomForm", dosageForm) }
                    if !strength.isEmpty { summary("Rx_Strength", strength) }
                    if !packSize.isEmpty { summary("Rx_Pack", packSize) }
                    if !volume.isEmpty { summary("Rx_Volume", volume) }
                    if !batchNumber.isEmpty { summary("Rx_Batch", batchNumber) }
                } else { packageFields }
                Divider()
                expiryControl
            }
        }.buttonStyle(.plain)
    }

    @ViewBuilder private var packageFields: some View {
        if !care && !categoryID.isEmpty {
            selector(.therapy, "cross.case", category.isEmpty || category == groupLabel ? rx("Pharmacy_Category_Select") : category)
            Divider()
        }
        selector(.form, "drop", dosageForm.isEmpty ? rx("Rx_SelectForm") : dosageForm)
        layout {
            field("Rx_Volume", $volume)
            selector(.strength, nil, strength.isEmpty ? rx("Rx_Choose") : strength)
        }
        DisclosureGroup(isExpanded: $showPack) {
            layout {
                field("Rx_Pack", $packSize)
                field("Rx_Batch", $batchNumber, direction: .leftToRight)
            }
        } label: {
            Label(rx("Rx_PackBatch"), systemImage: "shippingbox").font(PPFont.medium(17)).frame(minHeight: 44)
        }
    }

    @ViewBuilder private var expiryControl: some View {
        layout {
            Label(rx("Rx_Expiry"), systemImage: "calendar").font(PPFont.bold(17))
            if !stacked { Spacer(minLength: 0) }
            if hasExpiryDate {
                Button { open(.expiry) } label: {
                    HStack(spacing: 6) {
                        Text(expiryText)
                        Image(systemName: "chevron.down").font(.caption)
                    }.font(PPFont.medium(16)).foregroundStyle(pastExpiry ? warning : accent)
                        .padding(.horizontal, 10).frame(minHeight: 44).background(inset, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            Toggle(rx("Rx_SetExpiry"), isOn: $hasExpiryDate).labelsHidden().tint(primary).frame(minHeight: 44)
        }
        if pastExpiry { notice(rx("Rx_PastDate")) }
    }

    private func selector(_ destination: PharmacyPanel, _ icon: String?, _ value: String, label: String? = nil) -> some View {
        Button { open(destination) } label: {
            HStack(spacing: 10) {
                if let icon { Image(systemName: icon).foregroundStyle(accent).frame(width: 21) }
                VStack(alignment: .leading, spacing: 3) {
                    Text(label ?? destination.title).font(PPFont.regular(15, relativeTo: .footnote)).foregroundStyle(muted)
                    Text(value).font(PPFont.bold(17)).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 2)
                Image(systemName: "chevron.forward").font(.footnote).foregroundStyle(muted)
            }.frame(maxWidth: .infinity, minHeight: 48).multilineTextAlignment(.leading).contentShape(Rectangle())
        }
    }

    private func open(_ destination: PharmacyPanel) {
        endEditing()
        query = ""
        switch destination {
        case .targets:
            pendingAnimals = selectedAnimals
            pendingBreeds = selectedBreeds
            if taxonomy.isEmpty { fetchTaxonomy() }
        case .form: pendingValue = dosageForm
        case .strength: pendingValue = strength
        case .expiry: pendingExpiry = expiryDate
        default: break
        }
        panel = destination
    }

    private func sheet(_ destination: PharmacyPanel) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch destination {
                    case .photo: photoChoices
                    case .heading: headingChoices
                    case .group, .therapy: classifications(therapy: destination == .therapy)
                    case .targets: targets
                    case .strength: strengthField
                    case .form: formField
                    case .expiry:
                        Label(rx("Rx_MatchPack"), systemImage: "calendar").foregroundStyle(muted)
                        DatePicker(rx("Rx_Expiry"), selection: $pendingExpiry, displayedComponents: .date)
                            .datePickerStyle(.graphical).environment(\.locale, currencyLocale)
                    case .guide:
                        Label(rx("Rx_Transcribe"), systemImage: "pills")
                        Divider()
                        Label(rx("MedicineEditor_LabelGuidance"), systemImage: "text.badge.plus")
                        Divider()
                        Label(rx("Rx_MatchPack"), systemImage: "calendar")
                    }
                }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(destination.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { panel = nil } label: {
                        Image(systemName: "xmark").frame(width: 44, height: 44)
                    }.accessibilityLabel(rx("Cancel"))
                }
            }
            .safeAreaInset(edge: .bottom) {
                if [.form, .expiry, .strength, .guide, .targets].contains(destination) {
                    primaryButton(rx("Common_Done"), symbol: "checkmark") {
                        switch destination {
                        case .form: dosageForm = pendingValue
                        case .strength: strength = pendingValue
                        case .expiry:
                            expiryDate = pendingExpiry
                            hasExpiryDate = true
                        case .targets:
                            selectedAnimals = pendingAnimals
                            selectedBreeds = pendingBreeds
                        default: break
                        }
                        panel = nil
                    }.padding(.horizontal, 18).padding(.vertical, 8).background(surface)
                }
            }
        }
        .font(PPFont.regular(17)).tint(accent)
        .presentationDetents(stacked || [.targets, .group, .therapy, .form, .expiry].contains(destination) ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
        .environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
    }

    private func panelButton(_ key: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Image(systemName: icon).foregroundStyle(accent).frame(width: 28)
                Text(rx(key)).font(PPFont.medium(18))
                Spacer()
                Image(systemName: "chevron.forward").font(.caption).foregroundStyle(muted)
            }.multilineTextAlignment(.leading).frame(minHeight: 48).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    @ViewBuilder private var headingChoices: some View {
        Text(rx(editingEnglish ? "Rx_English" : "Rx_Arabic")).foregroundStyle(muted)
        ForEach(["Directions", "Benefits", "Warnings"], id: \.self) { key in
            let heading = "Rx_" + key + (editingEnglish ? "En" : "Ar")
            panelButton(heading, key == "Warnings" ? "exclamationmark.circle" : (key == "Benefits" ? "heart" : "text.badge.plus")) {
                if editingEnglish { detailsEn += (detailsEn.isEmpty ? "" : "\n") + rx(heading) + " " }
                else { details += (details.isEmpty ? "" : "\n") + rx(heading) + " " }
                panel = nil
            }
        }
    }

    private func selectValue(_ title: String, selected: Bool, icon: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                if let icon { Image(systemName: icon).frame(width: 26) }
                Text(title).font(PPFont.medium(18))
                Spacer(minLength: 8)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle").foregroundStyle(selected ? accent : muted)
            }.multilineTextAlignment(.leading).frame(minHeight: 46).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func searchField(_ hint: String) -> some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(muted)
            TextField(rx(hint), text: $query).autocorrectionDisabled()
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44) }
                    .accessibilityLabel(rx("Rx_ClearSearch"))
            }
        }.padding(.horizontal, 12).frame(minHeight: 48).background(inset, in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder private func classifications(therapy: Bool) -> some View {
        let ids = therapy ? PharmacyGroups.therapy : (care ? PharmacyGroups.care : PharmacyGroups.medicine)
        let prefix = therapy ? "Rx_Therapy_" : "Rx_Group_"
        let alternate = Bundle.main.url(forResource: rtl ? "en" : "ar", withExtension: "lproj").flatMap { Bundle(url: $0) }
        let matches = ids.filter { id in
            let key = prefix + id
            return query.isEmpty || rx(key).localizedStandardContains(query) ||
                alternate?.localizedString(forKey: key, value: nil, table: nil).localizedStandardContains(query) == true
        }
        searchField("Rx_SearchClass")
        if matches.isEmpty { Text(rx("PharmacyAdmin_NoResults")).foregroundStyle(muted) }
        ForEach(matches, id: \.self) { id in
            let key = prefix + id
            selectValue(rx(key), selected: therapy ? category == rx(key) : categoryID == id) {
                if !therapy { categoryID = id }
                category = rx(key)
                panel = nil
            }
            Divider()
        }
    }

    @ViewBuilder private var formField: some View {
        field("Rx_PackWording", $pendingValue)
        ForEach(PPDosageFormCatalog.items) { preset in
            selectValue(preset.localizedTitle, selected: pendingValue == preset.localizedTitle, icon: preset.symbol) {
                pendingValue = preset.localizedTitle
            }
            Divider()
        }
    }

    @ViewBuilder private var strengthField: some View {
        field("Rx_Strength", $pendingValue)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: stacked ? 130 : 72))]) {
            ForEach(["50mg", "100mg", "250mg", "500mg", "100g", "100ml", "2%"], id: \.self) { value in
                Button {
                    pendingValue = value
                } label: {
                    Text(value).frame(maxWidth: .infinity, minHeight: 44)
                        .background(pendingValue == value ? accent.opacity(0.12) : inset, in: RoundedRectangle(cornerRadius: 12))
                }.accessibilityAddTraits(pendingValue == value ? .isSelected : [])
            }
        }
        Text(rx("Rx_Transcribe")).font(PPFont.regular(15)).foregroundStyle(muted)
    }

    private func matchesQuery(_ taxon: PPMedicineTaxon) -> Bool {
        query.isEmpty || taxon.en.localizedStandardContains(query) || taxon.ar.localizedStandardContains(query) || taxon.id == query
    }

    @ViewBuilder private var targets: some View {
        if loadingTaxonomy {
            HStack { ProgressView(); Text(rx("Rx_TaxonomyLoading")) }
        } else if taxonomy.isEmpty {
            notice(rx("Rx_TaxonomyUnavailable"))
            Button(action: fetchTaxonomy) {
                Label(rx("PharmacyAdmin_Retry"), systemImage: "arrow.clockwise")
                    .font(PPFont.bold(17)).frame(maxWidth: .infinity, minHeight: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(accent)
            .accessibilityIdentifier("pro.pharmacy.species.retry")
        } else {
            searchField("Rx_FindAnimal")
            let results = taxonomy.filter { matchesQuery($0) || $0.breeds.contains(where: matchesQuery) }
            if results.isEmpty { Text(rx("PharmacyAdmin_NoResults")).foregroundStyle(muted) }
            let known = taxonomy.filter { taxon in pendingAnimals.contains { taxon.matches($0) } }
            let unknown = pendingBreeds.subtracting(known.flatMap { $0.breeds.map(\.id) })
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(pendingAnimals.filter { raw in !taxonomy.contains { $0.matches(raw) } }.sorted(), id: \.self) { raw in
                    Button(role: .destructive) { pendingAnimals.remove(raw) } label: {
                        Label(raw, systemImage: "minus.circle").frame(minHeight: 44)
                    }
                }
                ForEach(unknown.sorted(), id: \.self) { id in
                    Button(role: .destructive) { pendingBreeds.remove(id) } label: {
                        Label(rx("MedicineEditor_TargetBreed") + " " + id, systemImage: "minus.circle").frame(minHeight: 44)
                    }
                }
                ForEach(results) { taxon in targetRow(taxon) }
            }
        }
    }

    private func targetRow(_ taxon: PPMedicineTaxon) -> some View {
        let aliases = pendingAnimals.filter { taxon.matches($0) }
        let selected = !aliases.isEmpty
        return VStack(alignment: .leading, spacing: 4) {
            selectValue(taxon.name, selected: selected, icon: "pawprint") {
                if selected {
                    pendingAnimals.subtract(aliases)
                    pendingBreeds.subtract(taxon.breeds.map(\.id))
                } else if pendingAnimals.count < 30 { pendingAnimals.insert(taxon.id) }
            }.disabled(!selected && pendingAnimals.count >= 30)
            if selected && !taxon.breeds.isEmpty {
                DisclosureGroup {
                    ForEach(taxon.breeds.filter { matchesQuery(taxon) || matchesQuery($0) }) { breed in
                        let active = pendingBreeds.contains(breed.id)
                        selectValue(breed.name, selected: active) {
                            if active { pendingBreeds.remove(breed.id) } else { pendingBreeds.insert(breed.id) }
                        }
                    }
                } label: { Text(rx("MedicineEditor_TargetBreed")).foregroundStyle(muted).frame(minHeight: 44) }
            }
        }.padding(.horizontal, 12).background(selected ? inset : .clear, in: RoundedRectangle(cornerRadius: 14))
    }

    private var pricing: some View {
        card {
            VStack(alignment: .leading, spacing: 0) {
                Button { editingPrice = true } label: {
                    HStack {
                        Text(rx("Rx_Sale")).font(PPFont.bold(18))
                        Spacer()
                        Image(systemName: "pencil").foregroundStyle(muted)
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain)
                HStack(alignment: .firstTextBaseline) {
                    TextField("0.00", text: $price).font(PPFont.bold(48, relativeTo: .largeTitle))
                        .focused($editingPrice).keyboardType(.decimalPad)
                        .environment(\.layoutDirection, .leftToRight)
                        .multilineTextAlignment(rtl ? .trailing : .leading)
                        .accessibilityLabel(rx("Rx_Price")).accessibilityIdentifier("pro.pharmacy.Rx_Price")
                    Text(rx("Rx_Currency")).font(PPFont.bold(19)).fixedSize()
                }
            }
            quickValues([5, 10, 25, 50], plus: true) { price = Self.amount(parsedPrice + Double($0)) }
            Divider()
            layout {
                Text(rx("Rx_BuyPrice")).font(PPFont.medium(17))
                TextField("—", text: $wholesalePrice).font(PPFont.bold(21)).keyboardType(.decimalPad)
                    .frame(minWidth: 80, minHeight: 44).environment(\.layoutDirection, .leftToRight)
                    .multilineTextAlignment(rtl ? .leading : .trailing)
                    .accessibilityLabel(rx("Rx_Wholesale")).accessibilityIdentifier("pro.pharmacy.Rx_Wholesale")
            }
            profit
            Divider().padding(.vertical, 4)
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(rx(item.usesBranchStock && editing ? "Rx_BranchBalance" : balanceKey))
                        .font(PPFont.bold(20, relativeTo: .title3)).accessibilityAddTraits(.isHeader)
                    Label(branchLabel, systemImage: "mappin").font(PPFont.regular(15)).foregroundStyle(muted)
                }
                Spacer()
                Image(systemName: "storefront").font(.title).foregroundStyle(accent).accessibilityHidden(true)
            }
            if allowsQuantity {
                quantityControl
                quickValues([10, 25, 50, 100], plus: false) { stock = String($0) }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Label(stock + " " + rx("Rx_ItemsUnits"), systemImage: "lock").font(PPFont.bold(21))
                    Text(rx(item.usesTrackedStock ? "Rx_Tracked" : (item.stockPaused ? "Rx_Paused" : "Rx_BranchStock")))
                        .font(PPFont.regular(15, relativeTo: .footnote)).foregroundStyle(muted)
                }.padding(12).frame(maxWidth: .infinity, alignment: .leading).background(inset, in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }

    @ViewBuilder private var profit: some View {
        if wholesalePrice.isEmpty {
            Label(rx("Rx_AddWholesale"), systemImage: "tag").font(PPFont.regular(15)).foregroundStyle(muted)
        } else if validMoney(price), validMoney(wholesalePrice), let wholesale = parsedWholesalePrice {
            let amount = parsedPrice - wholesale
            let ratio = amount / parsedPrice
            let tone = amount < 0 ? warning : teal
            layout {
                if !stacked && amount >= 0 {
                    ZStack {
                        Circle().stroke(tone.opacity(0.14), lineWidth: 5)
                        Circle().trim(from: 0, to: CGFloat(min(1, ratio)))
                            .stroke(tone, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
                    }.frame(width: 30, height: 30).accessibilityHidden(true)
                }
                VStack(alignment: .leading) {
                    Text(rx(amount < 0 ? "Rx_Loss" : "Rx_Profit")).font(PPFont.medium(15))
                    Text(money(abs(amount))).font(PPFont.bold(18))
                }
                if !stacked { Spacer(minLength: 0) }
                Text(ratio.formatted(.percent.precision(.fractionLength(1)).locale(currencyLocale)))
                    .font(PPFont.bold(23, relativeTo: .title2)).environment(\.layoutDirection, .leftToRight)
            }.foregroundStyle(tone).padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(tone.opacity(0.10), in: RoundedRectangle(cornerRadius: 16))
                .accessibilityElement(children: .combine)
        } else { notice(rx("Rx_PriceInvalid")) }
    }

    private var quantityControl: some View {
        HStack(spacing: 8) {
            unitButton(increment: true)
            TextField("0", text: $stock)
                .keyboardType(.numberPad).font(PPFont.bold(36, relativeTo: .largeTitle)).multilineTextAlignment(.center)
                .frame(minHeight: 52).environment(\.layoutDirection, .leftToRight)
                .accessibilityLabel(rx("Rx_Units")).accessibilityIdentifier("pro.pharmacy.Rx_Units")
            unitButton(increment: false)
        }
    }

    private func unitButton(increment: Bool) -> some View {
        Button {
            stock = String(stockQuantity + (increment ? 1 : -1))
        } label: {
            Image(systemName: increment ? "plus" : "minus").font(.title3)
                .frame(width: 46, height: 46).overlay(Circle().stroke(muted.opacity(0.3)))
        }.buttonStyle(.plain).accessibilityLabel(rx(increment ? "Rx_PlusOne" : "Rx_MinusOne"))
            .disabled(Int(normalizedDecimal(stock)) == nil || stockQuantity < 0 ||
                      (increment ? stockQuantity >= 9_007_199_254_740_991 : stockQuantity == 0))
    }

    private func quickValues(_ values: [Int], plus: Bool, apply: @escaping (Int) -> Void) -> some View {
        let caption = rx(plus ? "Rx_AddPrice" : "Rx_SetCount")
        let grid = Array(repeating: GridItem(.flexible(minimum: 44), spacing: 5), count: stacked ? 2 : 4)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                Text(caption).fixedSize()
                Spacer(minLength: 0)
                ForEach(values, id: \.self) { value in
                    presetButton(value, plus: plus, caption: caption, apply: apply).fixedSize()
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(caption)
                LazyVGrid(columns: grid) {
                    ForEach(values, id: \.self) { value in
                        presetButton(value, plus: plus, caption: caption, apply: apply)
                    }
                }
            }
        }.font(PPFont.regular(15)).foregroundStyle(muted)
    }

    private func presetButton(_ value: Int, plus: Bool, caption: String, apply: @escaping (Int) -> Void) -> some View {
        let selected = !plus && stockQuantity == value
        let number = value.formatted(.number.locale(currencyLocale))
        return Button { apply(value) } label: {
            Text((plus ? "+" : "") + number).font(PPFont.bold(17))
                .foregroundStyle(selected ? Color.white : (plus ? accent : Color.primary))
                .environment(\.layoutDirection, .leftToRight)
                .padding(.horizontal, 5).frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
                .background(selected ? plum : (plus ? accent.opacity(0.09) : inset), in: RoundedRectangle(cornerRadius: 11))
        }.buttonStyle(.plain).accessibilityLabel(caption + " " + number)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .disabled(plus && !price.isEmpty && normalizedDecimal(price) != "0" && !validMoney(price))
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

    // Describe the current draft without changing listing or branch stock policy.
    private var customerOutcome: String {
        if item.isDisabled { return rx("Rx_Archived") }
        if !canList { return rx("PPFirst_ManagedVariant") }
        if !isPublished { return rx("PPFirst_Hidden") }
        if pastExpiry { return rx("Rx_PastDate") }
        if !validMoney(price) { return rx("PPFirst_NeedsPrice") }
        if item.stockPaused { return rx("PPFirst_Paused") }
        if stockQuantity <= 0 || (!item.usesBranchStock && !isAvailable) {
            return rx(item.usesBranchStock ? "PPFirst_NoStock" : "PPFirst_Unavailable")
        }
        return rx(item.usesBranchStock ? "PPFirst_MedicineListed" : "PPFirst_PharmacyListed")
    }

    @ViewBuilder private var photoDivider: some View {
        if !stacked {
            Rectangle().fill(primary.opacity(0.16)).frame(width: 2).accessibilityHidden(true)
        }
    }

    private var review: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !state.saving && (state.photoFailed || state.error != nil) {
                Label(rx("PPFirst_MedicineUnsaved"), systemImage: "exclamationmark.circle")
                    .font(PPFont.bold(17)).foregroundStyle(warning)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 8)
            }
            PPCustomerFirstOutcome(description: customerOutcome)
                .accessibilityIdentifier("pro.pharmacy.customerFirst")
                .padding(.bottom, 15)
            Divider()
            labelProduct.padding(.vertical, 22)
            visibility
            Divider()
            labelStock.padding(.vertical, 14)
            if state.photoFailed || imageUnavailable || previousPhoto != nil {
                VStack(alignment: .leading, spacing: 5) { photoRecovery }.padding(.vertical, 10)
            }
            if variantsAfterSave || lotsAfterSave {
                Label(rx(variantsAfterSave ? "Rx_OptionsNext" : "Rx_LotsAfterSave"), systemImage: "arrow.forward")
                    .font(PPFont.medium(16)).foregroundStyle(accent)
                    .fixedSize(horizontal: false, vertical: true).padding(.bottom, 12)
            }
            Divider()
            labelHeading.padding(.top, 6)
            labelDetails
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, stacked ? 0 : 12)
        .buttonStyle(.plain)
        .accessibilityIdentifier("pro.pharmacy.shelfLabel")
    }

    private var labelHeading: some View {
        Button { correctLabel(.identity, at: .product) } label: {
            layout {
                HStack(spacing: 7) {
                    Text(rx("Rx_ProductDetails")).font(PPFont.bold(18, relativeTo: .headline))
                    Image(systemName: "pencil").accessibilityHidden(true)
                }.foregroundStyle(accent).layoutPriority(1)
                if !stacked { Spacer(minLength: 0) }
                let code = barcode.isEmpty ? sku : barcode
                if !code.isEmpty {
                    Label(code, systemImage: barcode.isEmpty ? "number" : "barcode")
                        .font(PPFont.medium(15, relativeTo: .footnote)).foregroundStyle(muted)
                        .lineLimit(1).truncationMode(.middle).environment(\.layoutDirection, .leftToRight)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
        }.accessibilityHint(rx("CatalogIntake_StageIdentity"))
    }

    private var labelProduct: some View {
        let columns = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) :
            AnyLayout(HStackLayout(alignment: .center, spacing: 14))
        return columns {
            photoButton(118)
            VStack(alignment: .leading, spacing: 3) {
                Button { correctLabel(.identity, at: .product) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(name.isEmpty ? rx("Pharmacy_Field_Title") : name)
                            .font(PPFont.bold(24, relativeTo: .title2))
                        if !title.isEmpty && !titleEn.isEmpty && title != titleEn {
                            Text(rtl ? titleEn : title).font(PPFont.medium(18)).foregroundStyle(muted)
                                .environment(\.layoutDirection, rtl ? .leftToRight : .rightToLeft)
                        }
                        let details = [targetSummary.isEmpty ? groupLabel : targetSummary, dosageForm, volume.isEmpty ? packSize : volume]
                            .filter { !$0.isEmpty }.joined(separator: " · ")
                        if !details.isEmpty { Text(details).font(PPFont.regular(16)).foregroundStyle(muted) }
                    }
                    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }.accessibilityHint(rx("CatalogIntake_StageIdentity"))
                Button { correctLabel(.pricing, at: .product) } label: {
                    Text(validMoney(price) ? money(parsedPrice) : rx("Rx_Sale"))
                        .font(PPFont.bold(30, relativeTo: .title)).monospacedDigit()
                        .minimumScaleFactor(0.8).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }.accessibilityHint(rx("CatalogIntake_ShortPricing"))
            }
            .padding(.leading, stacked ? 0 : 14)
            .overlay(alignment: .leading) { photoDivider }
        }.id(LabelRegion.product)
    }

    private var labelDetails: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { open(.targets) } label: {
                labelLine("pawprint.fill", "Pharmacy_Field_AnimalTypes", targetSummary.isEmpty ? rx("Rx_ChooseSpecies") : targetSummary)
            }
            Divider()
            Button { open(.expiry) } label: {
                labelLine("calendar", "Rx_Expiry", hasExpiryDate ? expiryText : rx("Rx_NoExpiry"))
            }
            if pastExpiry { notice(rx("Rx_PastDate")).padding(.bottom, 8) }
        }
    }

    private func labelLine(_ icon: String, _ key: String, _ value: String) -> some View {
        layout {
            Label(rx(key), systemImage: icon).foregroundStyle(muted)
            if !stacked { Spacer(minLength: 0) }
            Text(value).font(PPFont.bold(17)).multilineTextAlignment(stacked ? .leading : .trailing)
        }
        .padding(.vertical, 6).frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var labelStock: some View {
        let stackCount = stacked || stockQuantity > 9999
        let row = stackCount ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : layout
        let singleUnit = rtl ? !(3...10).contains(stockQuantity % 100) : stockQuantity == 1
        return VStack(alignment: .leading, spacing: 5) {
            Button {
                if stage == .release {
                    correctLabel(.pricing, at: .stock)
                } else {
                    move(to: .pricing)
                }
            } label: {
                row {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.usesBranchStock && !state.branchDisplayName.isEmpty ? state.branchDisplayName : branchLabel)
                            .font(PPFont.bold(18, relativeTo: .headline))
                        Text(rx(item.usesBranchStock ? "PPFirst_BranchOnly" : balanceKey))
                            .font(PPFont.regular(15, relativeTo: .footnote)).foregroundStyle(muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !stackCount { Spacer(minLength: 0) }
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(stockQuantity.formatted(.number.locale(currencyLocale)))
                            .font(PPFont.bold(18, relativeTo: .headline)).monospacedDigit().minimumScaleFactor(0.7)
                        Text(rx(singleUnit ? "Rx_SingleUnit" : "Rx_ItemsUnits")).font(PPFont.bold(17))
                        Image(systemName: "chevron.forward").font(.footnote).accessibilityHidden(true)
                    }.layoutPriority(1)
                }
                .multilineTextAlignment(.leading).frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                .contentShape(Rectangle())
            }.accessibilityHint(rx("CatalogIntake_ShortPricing"))
            if stockQuantity <= 0 { Text(rx("PharmacyAdmin_Out")).font(PPFont.regular(15)).foregroundStyle(muted) }
        }.id(LabelRegion.stock)
    }

    @ViewBuilder private var visibility: some View {
        if canList {
            Toggle(isOn: $isPublished) {
                Label(rx(item.usesBranchStock ? "Rx_VisibilityAll" : "Pharmacy_Field_Published"), systemImage: "eye")
                    .font(PPFont.bold(17))
            }
            .tint(primary).frame(minHeight: 60)
            .accessibilityHint(customerOutcome)
            .accessibilityIdentifier("pro.pharmacy.visibility")
        } else {
            Label(rx(item.isDisabled ? "Rx_Archived" : "ProInventory_FamilyLifecycleGuidance"), systemImage: "lock")
                .font(PPFont.regular(16)).foregroundStyle(muted).padding(.vertical, 12)
        }
        if !item.usesBranchStock {
            Toggle(rx("Pharmacy_Field_Availability"), isOn: $isAvailable)
                .frame(minHeight: 44).tint(primary).disabled(!isPublished || stockQuantity <= 0 || item.isDisabled || item.stockPaused)
        }
    }

    private var labelAction: some View {
        Button(action: advance) {
            HStack(spacing: 8) {
                if state.saving { ProgressView().tint(.white) }
                else if retrySave { Image(systemName: "arrow.clockwise").accessibilityHidden(true) }
                Text(primaryTitle).font(PPFont.bold(19, relativeTo: .headline)).multilineTextAlignment(.center)
            }
            .foregroundStyle(Color.white)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(primary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain).accessibilityIdentifier("pro.pharmacy.continue")
        .padding(.horizontal, 22).padding(.vertical, 10)
        .frame(maxWidth: 700).frame(maxWidth: .infinity).background(fieldColor)
    }

    private var primaryTitle: String {
        if state.saving { return rx("Rx_Saving") }
        if correction != nil && stage != .release { return rx("Rx_NextReview") }
        switch stage {
        case .identity: return rx("Rx_NextDetails")
        case .specifications: return rx("Rx_NextPrice")
        case .pricing: return rx("Rx_NextReview")
        case .release:
            if !canList { return rx(retrySave ? "Rx_RetryChanges" : "CatalogIntake_SaveChanges") }
            if !isPublished { return rx(retrySave ? "PPFirst_RetryHidden" : "PPFirst_SaveHidden") }
            return rx(retrySave ? "Rx_RetryShow" : "Rx_SaveShow")
        }
    }

    private var dock: some View {
        HStack(spacing: 10) {
            if let previous = PharmacyStage(rawValue: stage.rawValue - 1) {
                Button { move(to: previous) } label: {
                    Image(systemName: "arrow.backward").font(.headline).foregroundStyle(Color.primary)
                        .frame(width: 52, height: 52).background(surface, in: RoundedRectangle(cornerRadius: 16))
                }.accessibilityLabel(rx("CatalogIntake_Previous"))
            }
            primaryButton(primaryTitle, symbol: "arrow.forward", action: advance).accessibilityIdentifier("pro.pharmacy.continue")
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .frame(maxWidth: 700).frame(maxWidth: .infinity).background(fieldColor)
    }

    private func advance() {
        guard !state.saving && !state.scopeLost && !variantModel.blocksIdentityChanges else { return }
        endEditing()
        let stages = stage == .release ? PharmacyStage.allCases : [stage]
        for step in stages {
            if let message = issue(step) {
                if step == .identity && (sku.utf16.count > 40 || barcode.utf16.count > 80) {
                    showCodes = true
                }
                if step == .identity && title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { editingEnglish = false }
                if stage == .release { correction = step == .pricing ? .stock : .product }
                move(to: step, message: message)
                if message == rx("Rx_NameRequired") {
                    medicineNameFocused = true
                } else if message == rx("Rx_TaxonomyUnavailable") {
                    open(.targets)
                }
                return
            }
        }
        if let next = PharmacyStage(rawValue: stage.rawValue + 1) {
            move(to: correction == nil ? next : .release)
            return
        }
        guard item.pharmacyScopeIsCurrent, let model = item.copy() as? PPVetMedicineModel else {
            state.scopeChanged()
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
        // Keep the failed photo and its recovery row in place while a retry is pending.
        state.error = nil
        retrySave = true
        state.saving = true
        state.variantsAfterSave = variantsAfterSave
        state.lotsAfterSave = lotsAfterSave && !variantsAfterSave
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
    let loadFailed: () -> Void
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
            guard let provider = results.first?.itemProvider else {
                parent.presentationMode.wrappedValue.dismiss()
                return
            }
            guard provider.canLoadObject(ofClass: UIImage.self) else {
                parent.loadFailed()
                parent.presentationMode.wrappedValue.dismiss()
                return
            }
            // Keep the sheet up until the selected image has loaded so Save cannot race it.
            picker.isModalInPresentation = true
            provider.loadObject(ofClass: UIImage.self) { object, _ in
                let image = object as? UIImage
                DispatchQueue.main.async {
                    if let image { self.parent.image = image } else { self.parent.loadFailed() }
                    self.parent.presentationMode.wrappedValue.dismiss()
                }
            }
        }
    }
}

// MARK: - UIKit Objective-C Hosting Bridge

@objc(PPPharmacyMedicineStudioHostingBridge)
@MainActor
public final class PPPharmacyMedicineStudioHostingBridge: NSObject {
    @objc(makeViewControllerWithMedicine:state:onSave:onDismiss:onVariantCommit:)
    public static func makeViewController(
        medicine: PPVetMedicineModel,
        state: PPPharmacyEditorState,
        onSave: @escaping @MainActor (PPVetMedicineModel, UIImage?) -> Void,
        onDismiss: @escaping @MainActor () -> Void,
        onVariantCommit: @escaping @MainActor (PetAccessory) -> Void
    ) -> UIViewController {
        UIHostingController(rootView: PPPharmacyMedicineStudioView(
            medicine: medicine, state: state, onSave: onSave, onDismiss: onDismiss, onVariantCommit: onVariantCommit
        ))
    }
}
