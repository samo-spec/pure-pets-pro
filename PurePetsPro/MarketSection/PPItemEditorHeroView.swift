//
//  PPItemEditorHeroView.swift
//  PurePetsPro
//
//  Exact Pure Pets Admin 4-Step Accessory Wizard Parity (إضافة ملحق / تعديل ملحق)
//  - Top bar: Back chevron, Title + status dot, Cube stage-overview button
//  - Stage Progress Header Card: Step N, title/subtitle, X of 4 completed pill, 4 horizontal stage pills
//  - Step 1 (الهوية والوسائط): Up to 9 catalog photos (primary badge + dashed add tile), video slot,
//    Inline product options for saved items, after-save setup for drafts, bilingual Name & Description
//    with عربي/EN pill switcher & completion dots, Barcode (scanner + PP auto-gen), SKU
//  - Step 2 (التصنيف والمواصفات): Target Animals, Breed (optional), Accessory Category, Condition cards
//    (جديد / مستعمل + live status pill), Physical Specs (optional: W×H, Size, Weight/Volume)
//  - Step 3 (السعر والمخزون): Base Price, Cost Price, Discount % & Fixed Discount, Final Price summary card,
//    Wholesale toggle + price, Stock Quantity stepper
//  - Step 4 (الإتاحة والمراجعة): Storefront visibility toggle & pre-save review summary
//  - Sticky Bottom Action Bar: Amber validation hint, crimson Continue/Save button, Back arrow button
//

import SwiftUI
import UIKit
import PhotosUI
import ImageIO
import AVKit
import FirebaseFirestore
@preconcurrency import FirebaseStorage

// MARK: - Species Catalog Item (Preserved Public API)

public struct PPMarketSpeciesItem: Identifiable, Hashable, Sendable {
    public let id: Int
    public let emoji: String
    public let titleAr: String
    public let titleEn: String

    public var localizedTitle: String {
        Language.isRTL() ? titleAr : titleEn
    }
}

public enum PPMarketSpeciesCatalog {
    public static let items: [PPMarketSpeciesItem] = [
        PPMarketSpeciesItem(id: 1, emoji: "🐶", titleAr: "الكلاب", titleEn: "Dogs"),
        PPMarketSpeciesItem(id: 2, emoji: "🐱", titleAr: "القطط", titleEn: "Cats"),
        PPMarketSpeciesItem(id: 3, emoji: "🦜", titleAr: "الطيور", titleEn: "Birds"),
        PPMarketSpeciesItem(id: 4, emoji: "🐰", titleAr: "الأرانب والقوارض", titleEn: "Small Pets"),
        PPMarketSpeciesItem(id: 5, emoji: "🐠", titleAr: "الأسماك والبحريات", titleEn: "Aquatics"),
        PPMarketSpeciesItem(id: 6, emoji: "🐎", titleAr: "الخيول والفروسية", titleEn: "Equine")
    ]
}

// MARK: - Wizard Enums & Palette

private enum PPEditorWizardStage: Int, CaseIterable, Identifiable {
    case identity = 0
    case specifications = 1
    case pricing = 2
    case release = 3

    var id: Int { rawValue }

    func shortPillTitle(ar: Bool) -> String {
        switch self {
        case .identity: return ar ? "الهوية" : "Identity"
        case .specifications: return ar ? "المواصفات" : "Specs"
        case .pricing: return ar ? "التسعير" : "Pricing"
        case .release: return ar ? "الإتاحة" : "Release"
        }
    }

    func stageTitle(ar: Bool) -> String {
        switch self {
        case .identity: return ar ? "الهوية والوسائط" : "Identity & Media"
        case .specifications: return ar ? "التصنيف والمواصفات" : "Category & Specs"
        case .pricing: return ar ? "السعر والمخزون" : "Pricing & Stock"
        case .release: return ar ? "المراجعة والإتاحة" : "Review & Release"
        }
    }

    func stageSubtitle(ar: Bool) -> String {
        switch self {
        case .identity: return ar ? "كيف سيجد الفريق والعملاء هذا الصنف؟" : "How will your team and customers find this item?"
        case .specifications: return ar ? "ما فئته ومواصفاته التشغيلية؟" : "What are its category and operational specs?"
        case .pricing: return ar ? "ما السعر والخصم والكمية المتاحة؟" : "What are the price, discount, and stock?"
        case .release: return ar ? "تأكيد الظهور وحفظ الصنف في الكتالوج" : "Confirm visibility and save to catalog"
        }
    }

    var pillSymbol: String {
        switch self {
        case .identity: return "photo.badge.plus"
        case .specifications: return "list.bullet.rectangle.portrait"
        case .pricing: return "tag.fill"
        case .release: return "checkmark.shield.fill"
        }
    }
}

private enum PPPhysicalSpecMode: String, CaseIterable, Identifiable {
    case dimensions
    case size
    case weight

    var id: String { rawValue }

    func title(ar: Bool) -> String {
        switch self {
        case .dimensions: return ar ? "الأبعاد W×H" : "Dimensions W×H"
        case .size: return ar ? "المقاس المطلوب" : "Size"
        case .weight: return ar ? "الوزن أو الحجم" : "Weight / Volume"
        }
    }

    var symbol: String {
        switch self {
        case .dimensions: return "arrow.up.left.and.arrow.down.right.rectangle"
        case .size: return "tshirt.fill"
        case .weight: return "scalemass.fill"
        }
    }
}

private struct PPAccessoryCategoryOption: Identifiable, Hashable {
    let id: String
    let titleAr: String
    let titleEn: String
    let kindType: Int

    var localizedTitle: String { Language.isRTL() ? titleAr : titleEn }

    static let defaults: [PPAccessoryCategoryOption] = [
        .init(id: "general_accessories", titleAr: "إكسسوارات عامة", titleEn: "General Accessories", kindType: 1),
        .init(id: "perches_stands", titleAr: "مجثم وحوامل", titleEn: "Perches & Stands", kindType: 1),
        .init(id: "cages_houses", titleAr: "أقفاص وبيوت", titleEn: "Cages & Houses", kindType: 1),
        .init(id: "toys_enrichment", titleAr: "ألعاب وتسلية", titleEn: "Toys & Enrichment", kindType: 1),
        .init(id: "bowls_feeders", titleAr: "أطباق ومعالف", titleEn: "Bowls & Feeders", kindType: 1),
        .init(id: "leashes_collars", titleAr: "أطواق ومقاود", titleEn: "Collars & Leashes", kindType: 1),
        .init(id: "grooming_care", titleAr: "العناية والنظافة", titleEn: "Grooming & Care", kindType: 1),
        .init(id: "pet_food", titleAr: "طعام ومكافآت", titleEn: "Food & Treats", kindType: 2),
        .init(id: "medicine_vitamins", titleAr: "أدوية وفيتامينات", titleEn: "Medicine & Vitamins", kindType: 4)
    ]
}

private enum PPEditorPalette {
    static let background = Color(uiColor: .systemGroupedBackground)
    static let surface = Color(uiColor: .secondarySystemGroupedBackground)
    static let control = Color(uiColor: .tertiarySystemGroupedBackground)
    static let primaryText = Color(uiColor: .label)
    static let secondaryText = Color(uiColor: .secondaryLabel)
    static let tertiaryText = Color(uiColor: .tertiaryLabel)
    static let hairline = Color(uiColor: .separator).opacity(0.35)
    static let crimson = Color(red: 0.78, green: 0.12, blue: 0.30)
    static let crimsonPressed = Color(red: 0.66, green: 0.09, blue: 0.24)
    static let crimsonSoft = Color(red: 0.78, green: 0.12, blue: 0.30).opacity(0.10)
    static let blushFill = Color(red: 0.78, green: 0.12, blue: 0.30).opacity(0.05)
    static let success = Color(red: 0.14, green: 0.72, blue: 0.38)
    static let warning = Color(red: 0.94, green: 0.56, blue: 0.12)
    static let error = Color(red: 0.88, green: 0.22, blue: 0.26)
}

private enum PPEditorNumericParser {
    static func normalize(_ raw: String) -> String {
        let map: [Character: Character] = [
            "٠": "0", "١": "1", "٢": "2", "٣": "3", "٤": "4",
            "٥": "5", "٦": "6", "٧": "7", "٨": "8", "٩": "9",
            "۰": "0", "۱": "1", "۲": "2", "۳": "3", "۴": "4",
            "۵": "5", "۶": "6", "۷": "7", "۸": "8", "۹": "9",
            "٫": ".", ",": "."
        ]
        return String(raw.map { map[$0] ?? $0 }).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func parse(_ raw: String) -> Double? {
        let cleaned = normalize(raw)
        guard !cleaned.isEmpty else { return nil }
        return Double(cleaned)
    }
}

private final class PPMarketImmediateNumericTextField: UITextField {
    func enforceLTRAppearance() {
        semanticContentAttribute = .forceLeftToRight
        textAlignment = .left
        for subview in subviews {
            subview.semanticContentAttribute = .forceLeftToRight
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        enforceLTRAppearance()
    }

    override func didAddSubview(_ subview: UIView) {
        super.didAddSubview(subview)
        subview.semanticContentAttribute = .forceLeftToRight
    }

    override func becomeFirstResponder() -> Bool {
        enforceLTRAppearance()
        let became = super.becomeFirstResponder()
        enforceLTRAppearance()
        if let font {
            typingAttributes = [
                .font: font,
                .foregroundColor: UIColor.ppTextPrimary
            ]
        }
        return became
    }

    override var intrinsicContentSize: CGSize {
        let lineHeight = font?.lineHeight ?? 20
        return CGSize(width: UIView.noIntrinsicMetric, height: max(24, ceil(lineHeight + 4)))
    }
}

private struct PPMarketNumericField: UIViewRepresentable {
    let placeholder: String
    @Binding var text: String
    let accessibilityName: String
    var fontSize: CGFloat = 16
    var bold: Bool = true
    var onEditingChanged: ((String) -> Void)? = nil
    @Environment(\.isEnabled) private var isEnabled

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, onEditingChanged: onEditingChanged)
    }

    func makeUIView(context: Context) -> UITextField {
        let field = PPMarketImmediateNumericTextField(frame: .zero)
        field.keyboardType = .decimalPad
        field.semanticContentAttribute = .forceLeftToRight
        field.textAlignment = .left
        field.borderStyle = .none
        field.backgroundColor = .clear
        field.textColor = UIColor.ppTextPrimary
        field.tintColor = UIColor.ppPrimary
        let baseFont = UIFont.monospacedDigitSystemFont(ofSize: fontSize, weight: bold ? .semibold : .medium)
        let scaledFont = UIFontMetrics(forTextStyle: .body).scaledFont(for: baseFont)
        field.font = scaledFont
        field.defaultTextAttributes = [
            .font: scaledFont,
            .foregroundColor: UIColor.ppTextPrimary
        ]
        field.typingAttributes = [
            .font: scaledFont,
            .foregroundColor: UIColor.ppTextPrimary
        ]
        field.adjustsFontForContentSizeCategory = true
        field.attributedPlaceholder = NSAttributedString(
            string: placeholder,
            attributes: [
                .foregroundColor: UIColor.ppTextSecondary,
                .font: scaledFont
            ]
        )
        field.accessibilityLabel = accessibilityName
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.addTarget(context.coordinator, action: #selector(Coordinator.textDidChange(_:)), for: .editingChanged)
        field.text = text
        return field
    }

    func updateUIView(_ uiView: UITextField, context: Context) {
        context.coordinator.text = $text
        context.coordinator.onEditingChanged = onEditingChanged
        uiView.isEnabled = isEnabled
        uiView.accessibilityLabel = accessibilityName
        (uiView as? PPMarketImmediateNumericTextField)?.enforceLTRAppearance()
        if uiView.text != text, uiView.markedTextRange == nil { uiView.text = text }
    }

    @MainActor
    final class Coordinator: NSObject {
        var text: Binding<String>
        var onEditingChanged: ((String) -> Void)?

        init(text: Binding<String>, onEditingChanged: ((String) -> Void)?) {
            self.text = text
            self.onEditingChanged = onEditingChanged
        }

        @objc func textDidChange(_ sender: UITextField) {
            let value = sender.text ?? ""
            if text.wrappedValue != value {
                text.wrappedValue = value
                onEditingChanged?(value)
            }
        }
    }
}

// MARK: - Product photos

/// The receipt belongs to the selected photo, even when the user changes the cover or order.
private struct PPMarketDraftPhoto: Identifiable {
    enum Transfer {
        case pending
        case stored
        case ready(String)
    }

    let id = UUID()
    let image: UIImage
    let jpeg: Data
    var transfer: Transfer = .pending

    /// Decode at the catalog resolution, apply orientation and strip source metadata.
    /// Only the bounded JPEG is kept for the preview and subsequent save attempts.
    nonisolated static func prepare(_ sourceData: Data) async -> Data? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2048,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard !Task.isCancelled, !sourceData.isEmpty,
              let source = CGImageSourceCreateWithData(sourceData as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let bytes = NSMutableData()
        guard let encoder = CGImageDestinationCreateWithData(bytes, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(encoder, image, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
        guard CGImageDestinationFinalize(encoder), bytes.length > 0, bytes.length < 20 * 1024 * 1024 else { return nil }
        return bytes as Data
    }
}

private enum PPMarketPhotoFailure: Error {
    case authentication, denied, connection, quota, missing, upload, link

    private static func storageCode(_ failure: NSError) -> StorageErrorCode? {
        guard failure.domain == StorageErrorDomain else { return nil }
        return StorageErrorCode(rawValue: failure.code)
    }

    static func classify(_ error: Error, retrievingLink: Bool) -> Self {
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

// MARK: - Main 4-Step Wizard Screen

public struct PPProviderMarketItemStudioScreen: View {
    let initialItem: PPProviderMarketItem?
    let opensAtPricing: Bool
    @State private var confirmedItem: PPProviderMarketItem?
    @StateObject private var variantModel = PPAccessoryVariantSectionModel()
    private var itemToEdit: PPProviderMarketItem? { confirmedItem ?? initialItem }
    let initialAccessKindType: Int
    let inventoryBranchID: String
    let inventoryBranchTitle: String
    let inventoryOwner: String
    let inventoryGeneration: UInt
    let onDismiss: () -> Void
    let onSaved: () -> Void
    let presentVariants: (PetAccessory, Bool) -> Bool
    let presentLots: (PetAccessory, Bool) -> Bool

    @State private var activeStage: PPEditorWizardStage = .identity
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var reviewTypeSize
    @Environment(\.colorScheme) private var reviewScheme
    @State private var reviewingCorrection: PPEditorWizardStage?
    @State private var retryingListing = false
    @State private var failedPhotoTitle: String?

    // Step 1: Identity & Media
    @State private var cloudImageURLs: [String] = []
    @State private var localImages: [PPMarketDraftPhoto] = []
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var showListingPhotos = false
    @State private var localCover = false
    @State private var photoReadFailed = false
    @State private var selectedVideoItem: PhotosPickerItem?
    @State private var preparedVideo: PPMarketCatalogVideo?
    @State private var videos: [[String: Any]] = []
    @State private var videoChanged = false
    @State private var videoError: String?
    @State private var videoPreview: VideoPreview?
    @State private var unconfirmedProductID: String?
    @State private var showVideoCheck = false
    @State private var nameAr: String = ""
    @State private var nameEn: String = ""
    @State private var activeNameIsArabic: Bool = true
    @State private var descAr: String = ""
    @State private var descEn: String = ""
    @State private var activeDescIsArabic: Bool = true
    @State private var barcode: String = ""
    @State private var sku: String = ""
    @State private var showBarcodeScanner = false

    @State private var variantsAfterSave = false
    @State private var lotsAfterSave = false
    @State private var initialVariantInputs: [String] = []
    @State private var initialCatalogInputs: [String] = []

    // Step 2: Specifications
    @State private var selectedSpeciesID: Int = 1
    @State private var selectedSpeciesName: String = "الكلاب"
    @State private var selectedSubCategoryID: Int = 0
    @State private var selectedSubCategoryName: String = ""
    @State private var liveSpeciesCatalog: [PPMarketSpeciesItem] = []
    @State private var isLoadingSpeciesCatalog = false
    @State private var selectedCategoryOption: PPAccessoryCategoryOption = PPAccessoryCategoryOption.defaults[0]
    @State private var accessKindType: Int = 1
    @State private var creationCommandID = UUID().uuidString
    @State private var isNewCondition: Bool = true
    @State private var selectedPhysicalSpec: PPPhysicalSpecMode? = nil
    @State private var dimensionWidth: String = ""
    @State private var dimensionHeight: String = ""
    @State private var sizeValue: String = ""
    @State private var weightValue: String = ""
    @State private var weightUnit: String = "g"
    @State private var showSpeciesPicker = false
    @State private var showBreedPicker = false
    @State private var showCategoryPicker = false

    // Step 3: Pricing & Stock
    @State private var priceString: String = ""
    @State private var costPriceString: String = ""
    @State private var fixedDiscount = false
    @State private var inactiveDiscount = ""
    @State private var discountPercentString: String = ""
    @State private var discountAmountString: String = ""
    @State private var wholesaleEnabled: Bool = false
    @State private var wholesalePriceString: String = ""
    @State private var quantity: Int = 0

    // Step 4: Release & Visibility
    @State private var showInAppMarket: Bool = true

    // Wizard State
    @State private var isSaving = false
    @State private var savingStatusMessage = ""
    @State private var errorMessage: String?
    @State private var showStageJumpSheet = false
    @State private var hasLoadedInitialData = false

    private var ar: Bool { Language.isRTL() }
    private func tr(_ arabic: String, _ english: String) -> String { ar ? arabic : english }
    private var isEditing: Bool { itemToEdit != nil && !(itemToEdit?.itemID ?? "").isEmpty }
    private var totalImageCount: Int { cloudImageURLs.count + localImages.count }
    private var mediaScope: PPMarketMediaScope {
        PPMarketMediaScope(uid: inventoryOwner, branch: inventoryBranchID, generation: inventoryGeneration)
    }
    private var mediaLoading: Bool { selectedVideoItem != nil || !selectedPhotoItems.isEmpty }

    private var speciesItems: [PPMarketSpeciesItem] {
        liveSpeciesCatalog.isEmpty ? PPMarketSpeciesCatalog.items : liveSpeciesCatalog
    }

    private var selectedSpeciesDisplay: String {
        if let found = speciesItems.first(where: { $0.id == selectedSpeciesID }) {
            return found.localizedTitle
        }
        return selectedSpeciesName.isEmpty ? tr("اختر الحيوان", "Select Animal") : selectedSpeciesName
    }

    // MARK: Pricing Computations

    private var parsedBasePrice: Double {
        max(0, PPEditorNumericParser.parse(priceString) ?? 0)
    }

    private var parsedDiscountPercent: Double {
        max(0, min(100, PPEditorNumericParser.parse(discountPercentString) ?? 0))
    }

    private var parsedDiscountAmount: Double {
        max(0, PPEditorNumericParser.parse(discountAmountString) ?? 0)
    }

    private var computedFinalPrice: Double {
        let base = parsedBasePrice
        guard base > 0 else { return 0 }
        if parsedDiscountPercent > 0 {
            return max(0, base * (1.0 - parsedDiscountPercent / 100.0))
        }
        if parsedDiscountAmount > 0 {
            return max(0, base - parsedDiscountAmount)
        }
        return base
    }

    // MARK: Stage Completion & Validation

    private func isStageComplete(_ stage: PPEditorWizardStage) -> Bool {
        switch stage {
        case .identity:
            return !nameAr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || !nameEn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .specifications:
            return selectedSpeciesID > 0
        case .pricing:
            return parsedBasePrice > 0
        case .release:
            return true
        }
    }

    private var completedStageCount: Int {
        PPEditorWizardStage.allCases.filter { isStageComplete($0) }.count
    }

    private var activeValidationHint: String? {
        switch activeStage {
        case .identity:
            if !isStageComplete(.identity) {
                return tr("في خطوة الهوية، أدخل اسم الصنف ثم تابع الحفظ.", "In Identity, enter the item name to continue.")
            }
            return nil
        case .specifications:
            if !isStageComplete(.specifications) {
                return tr("اختر الحيوانات المعنية للمتابعة.", "Select target animals to continue.")
            }
            return nil
        case .pricing:
            if let warning = editPriceWarning { return warning }
            if !isStageComplete(.pricing) {
                return tr("أدخل السعر الأساسي للصنف للمتابعة.", "Enter the base price to continue.")
            }
            return nil
        case .release:
            if !isStageComplete(.identity) {
                return tr("أدخل اسم الصنف في خطوة الهوية قبل الحفظ.", "Enter the item name in Identity before saving.")
            }
            if !isStageComplete(.pricing) {
                return tr("أدخل السعر الأساسي في خطوة التسعير قبل الحفظ.", "Enter the base price in Pricing before saving.")
            }
            return nil
        }
    }

    // MARK: Body

    public var body: some View {
        ZStack {
            (listingEditor ? Color(uiColor: .systemBackground) : PPEditorPalette.background)
                .ignoresSafeArea()
                .onTapGesture { dismissKeyboard() }

            Group {
                if showListingPhotos && isEditing && listingEditor {
                    EditorSection { marketMedia }
                } else {
                    wizard
                }
            }
            .disabled(isSaving || unconfirmedProductID != nil)
        }
        .environment(\.layoutDirection, ar ? .rightToLeft : .leftToRight)
        .interactiveDismissDisabled(isSaving || variantModel.blocksIdentityChanges)
        .onReceive(variantModel.identityUpdates, perform: acceptVariantRoot)
        .onReceive(variantModel.inventoryInvalidations) { _ in
            onSaved()
            errorMessage = Language.get("Rx_BalanceChanged", alter: nil)
        }
        .onAppear {
            if !hasLoadedInitialData {
                hasLoadedInitialData = true
                seedFormFromItem()
                if opensAtPricing && isEditing { activeStage = .pricing }
                initialVariantInputs = variantInputs
                loadLiveSpeciesCatalog()
            }
        }
        .task(id: selectedPhotoItems) {
            guard !selectedPhotoItems.isEmpty else { return }
            await loadPickedPhotos(selectedPhotoItems)
        }
        .task(id: selectedVideoItem) {
            guard let selectedVideoItem else { return }
            await prepareVideo(selectedVideoItem)
        }
        .sheet(item: $videoPreview) { preview in
            NavigationStack {
                VideoPlayer(player: preview.player)
                    .background(Color.black)
                    .navigationTitle(Language.get("MarketVideo_Preview", alter: nil))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(Language.get("Done", alter: nil)) { videoPreview = nil }
                        }
                    }
                    .onAppear { preview.player.play() }
                    .onDisappear { preview.player.pause() }
            }
            .environment(\.layoutDirection, ar ? .rightToLeft : .leftToRight)
        }
        .alert(Language.get("MarketVideo_CheckTitle", alter: nil), isPresented: $showVideoCheck) {
            Button(Language.get("MarketVideo_CheckAgain", alter: nil)) {
                guard let id = unconfirmedProductID else { return }
                isSaving = true
                Task { await finishSave(productID: id) }
            }
            Button(Language.get("Done", alter: nil), role: .cancel) {
                onSaved()
                onDismiss()
            }
        } message: {
            Text(Language.get("MarketVideo_CheckMessage", alter: nil))
        }
        .sheet(isPresented: $showBarcodeScanner) {
            PPBarcodeScannerSheet(onScanned: { code in
                barcode = code
                showBarcodeScanner = false
            }, onCancel: {
                showBarcodeScanner = false
            })
        }
        .sheet(isPresented: $showSpeciesPicker) {
            speciesPickerSheet
        }
        .sheet(isPresented: $showBreedPicker) {
            breedPickerSheet
        }
        .sheet(isPresented: $showCategoryPicker) {
            categoryPickerSheet
        }
        .sheet(isPresented: $showStageJumpSheet) {
            ScrollView { stageJumpOverviewSheet }
                .presentationDetents(reviewTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
                .presentationDragIndicator(.visible)
        }

    }

    // MARK: 1. Top Navigation Bar

    private var wizard: some View {
        VStack(spacing: 0) {
            Group {
                if listingEditor { reviewHeader } else { wizardHeaderBar }
            }
            .accessibilityHidden(isSaving)

            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 14) {
                        if !customerReview {
                            if listingEditor {
                                listingSteps.disabled(mediaLoading || variantModel.blocksIdentityChanges)
                            } else {
                                stageCompassCard.disabled(selectedVideoItem != nil)
                            }
                            if let err = errorMessage, !err.isEmpty {
                                errorBanner(err).id("market.editor.saveError")
                            }
                        }
                        EditorSection { stageContent }
                    }
                    .padding(.horizontal, listingEditor ? 20 : 16)
                    .padding(.top, 6).padding(.bottom, 28)
                    .frame(maxWidth: listingEditor ? 700 : .infinity)
                    .frame(maxWidth: .infinity).id("market.editor.top")
                }
                .onChange(of: activeStage) { _, current in
                    if reviewingCorrection != current { reviewingCorrection = nil }
                    if errorMessage == nil { proxy.scrollTo("market.editor.top", anchor: .top) }
                }
                .onChange(of: errorMessage) { _, message in
                    guard let message, !message.isEmpty else {
                        failedPhotoTitle = nil
                        return
                    }
                    proxy.scrollTo("market.editor.saveError", anchor: .top)
                    let announcement = [failedPhotoTitle, message].compactMap { $0 }.joined(separator: ". ")
                    UIAccessibility.post(notification: .announcement, argument: announcement)
                }
            }
            .accessibilityHidden(isSaving)

            if isSaving {
                saveProgress
            } else if customerReview {
                listingAction
            } else {
                stickyBottomActionDock.disabled(variantModel.blocksIdentityChanges)
            }
        }
    }

    private func confirmExit() {
        guard !variantModel.isWriting, !isSaving else { return }
        dismissKeyboard()
        PPAlertHelper.showThreeActionConfirmation(
            in: nil,
            title: tr("حفظ التغييرات؟", "Save Changes?"),
            subtitle: tr("لديك تعديلات غير محفوظة. هل تريد حفظها قبل الخروج؟", "You have unsaved changes. Would you like to save before leaving?"),
            primaryButton: tr("حفظ قبل الخروج", "Save Before Exit"),
            primaryStyle: .default,
            secondaryButton: tr("تجاهل والخروج", "Discard & Leave"),
            secondaryStyle: .destructive,
            tertiaryButton: tr("متابعة التعديل", "Keep Editing"),
            tertiaryStyle: .cancel,
            primaryBlock: { saveMarketProduct() },
            secondaryBlock: { onDismiss() },
            tertiaryBlock: nil
        )
    }

    private var wizardHeaderBar: some View {
        HStack(spacing: 12) {
            Button {
                confirmExit()
            } label: {
                Image(systemName: "chevron.backward")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(PPEditorPalette.primaryText)
                    .frame(width: 44, height: 44)
                    .background(PPEditorPalette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(PPEditorPalette.hairline, lineWidth: 0.75)
                    )
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                Text(isEditing ? tr("تعديل ملحق", "Edit Accessory") : tr("إضافة ملحق", "Add Accessory"))
                    .font(PPFont.bold(19, relativeTo: .title3))
                    .foregroundStyle(PPEditorPalette.primaryText)

                HStack(spacing: 5) {
                    Circle()
                        .fill(showInAppMarket ? PPEditorPalette.success : PPEditorPalette.warning)
                        .frame(width: 6, height: 6)
                    Text(showInAppMarket ? tr("جاهز للتفعيل", "Ready to activate") : tr("مسودة غير ظاهرة", "Hidden draft"))
                        .font(PPFont.regular(12, relativeTo: .caption2))
                        .foregroundStyle(PPEditorPalette.secondaryText)
                }
            }

            Spacer()

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                showStageJumpSheet = true
            } label: {
                Image(systemName: "cube.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(PPEditorPalette.crimson)
                    .frame(width: 44, height: 44)
                    .background(PPEditorPalette.crimsonSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(PPEditorPalette.crimson.opacity(0.24), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    // MARK: 2. Stage Progress Header Card

    private var stageCompassCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(ar ? "الخطوة \(activeStage.rawValue + 1)" : "STEP \(activeStage.rawValue + 1)")
                        .font(PPFont.bold(12, relativeTo: .caption))
                        .foregroundStyle(PPEditorPalette.crimson)
                    Text(activeStage.stageTitle(ar: ar))
                        .font(PPFont.bold(22, relativeTo: .title2))
                        .foregroundStyle(PPEditorPalette.primaryText)
                    Text(activeStage.stageSubtitle(ar: ar))
                        .font(PPFont.regular(13, relativeTo: .footnote))
                        .foregroundStyle(PPEditorPalette.secondaryText)
                }

                Spacer(minLength: 4)

                Text(ar ? "\(completedStageCount) من 4 مكتملة" : "\(completedStageCount) of 4 done")
                    .font(PPFont.bold(11, relativeTo: .caption2))
                    .foregroundStyle(PPEditorPalette.crimson)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(PPEditorPalette.crimsonSoft, in: Capsule())
            }

            // 4 Horizontal Stage Pills
            HStack(spacing: 6) {
                ForEach(PPEditorWizardStage.allCases) { stage in
                    let isActive = activeStage == stage
                    let isDone = isStageComplete(stage)
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.85)) {
                            activeStage = stage
                            errorMessage = nil
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: isDone ? "checkmark.circle.fill" : stage.pillSymbol)
                                .font(.system(size: 12, weight: .semibold))
                            Text(stage.shortPillTitle(ar: ar))
                                .font(PPFont.bold(12, relativeTo: .caption))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .foregroundStyle(
                            isActive
                            ? Color.white
                            : (isDone ? PPEditorPalette.success : PPEditorPalette.secondaryText)
                        )
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .padding(.horizontal, 6)
                        .background(
                            isActive
                            ? PPEditorPalette.crimson
                            : (isDone ? PPEditorPalette.success.opacity(0.12) : PPEditorPalette.control),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .background(
            LinearGradient(
                colors: [PPEditorPalette.surface, PPEditorPalette.blushFill.opacity(0.9)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(PPEditorPalette.crimson.opacity(0.14), lineWidth: 0.9)
        )
    }

    // MARK: 3. Stage Router

    // Defer heavy builders until SwiftUI renders the child. Eagerly constructing
    // the card, photos and video on the same stack can exhaust the main thread.
    private struct EditorSection<Content: View>: View {
        let content: () -> Content
        var body: some View { content() }
    }

    @ViewBuilder
    private var stageContent: some View {
        switch activeStage {
        case .identity:
            step1IdentityCard
        case .specifications:
            step2SpecificationsCard
        case .pricing:
            step3PricingCard
        case .release:
            if customerReview { customerPreview } else { step4ReleaseCard }
        }
    }

    // MARK: - STEP 1: Identity & Media

    private var listingNames: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField(Language.get("Rx_ArabicName", alter: nil), text: $nameAr)
                .environment(\.layoutDirection, .rightToLeft).frame(minHeight: 44)
                .accessibilityLabel(Language.get("Rx_ArabicName", alter: nil))
            Divider()
            TextField(Language.get("Rx_NameEnglish", alter: nil), text: $nameEn)
                .environment(\.layoutDirection, .leftToRight).frame(minHeight: 44)
                .accessibilityLabel(Language.get("Rx_NameEnglish", alter: nil))
            Button {
                dismissKeyboard()
                errorMessage = nil
                activeStage = .pricing
            } label: {
                Text(isStageComplete(.pricing) ? computedFinalPrice.formatted(.currency(code: "QAR").locale(reviewLocale)) :
                        tr("أضف السعر", "Add price"))
                    .font(PPFont.bold(23, relativeTo: .title2)).monospacedDigit()
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .multilineTextAlignment(.leading).contentShape(Rectangle())
            }
            .disabled(mediaLoading).accessibilityHint(tr("تعديل السعر", "Edit price"))
        }
        .buttonStyle(.plain)
        .font(PPFont.medium(18, relativeTo: .headline))
        .autocorrectionDisabled()
        .accessibilityIdentifier(marketMedicine ? "pro.market.medicine.names" : "pro.market.product.names")
    }

    @ViewBuilder private var listingPhoto: some View {
        if !selectedPhotoItems.isEmpty {
            ProgressView().frame(width: 104, height: 104)
                .accessibilityLabel(tr("تحميل الصور", "Loading photos"))
        } else if totalImageCount == 0 {
            let add = Language.get("Rx_AddPhoto", alter: nil)
            PhotosPicker(selection: $selectedPhotoItems, maxSelectionCount: 9, matching: .images) {
                VStack(spacing: 6) {
                    Image(systemName: "photo.badge.plus").font(.title2).accessibilityHidden(true)
                    Text(verbatim: add).font(PPFont.medium(15, relativeTo: .footnote))
                        .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.center)
                }
                .padding(6).frame(width: 104).frame(minHeight: 104)
                .foregroundStyle(PPEditorPalette.crimson)
                .background(PPEditorPalette.control, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            }
            .disabled(mediaLoading)
            .accessibilityHint(tr("حتى ٩ صور. الصورة الأولى هي الرئيسية.", "Choose up to 9 photos. The first is the cover."))
        } else {
            Button {
                dismissKeyboard()
                showListingPhotos.toggle()
            } label: {
                VStack(spacing: 5) {
                    previewPhoto
                    Text(showListingPhotos ? tr("إخفاء الصور", "Hide photos") : tr("تعديل الصور", "Edit photos"))
                        .font(PPFont.medium(15, relativeTo: .footnote))
                }
            }
            .buttonStyle(.plain).disabled(mediaLoading)
            .accessibilityValue("\(totalImageCount)")
        }
    }

    private var mediaLink: some View {
        Button {
            dismissKeyboard()
            showListingPhotos = true
        } label: {
            reviewLayout {
                previewPhoto
                VStack(alignment: .leading, spacing: 5) {
                    Label(marketText("MarketSheet_Media"), systemImage: "photo.on.rectangle")
                        .font(PPFont.bold(18, relativeTo: .headline)).foregroundStyle(PPMarketStyle.accent)
                    Text(verbatim: String(format: marketText("MarketSheet_PhotoCount"), String(totalImageCount)))
                        .font(PPFont.medium(16, relativeTo: .callout)).foregroundStyle(.secondary)
                    if preparedVideo != nil || !videos.isEmpty {
                        Label(marketText("MarketVideo_Attached"), systemImage: "video")
                            .font(PPFont.medium(15, relativeTo: .footnote))
                    }
                }
                if !reviewStacked { Spacer(minLength: 4) }
                Image(systemName: "chevron.forward").font(.footnote).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.leading)
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(PPMarketStyle.inset, in: RoundedRectangle(cornerRadius: 19))
        }
        .buttonStyle(.plain).disabled(mediaLoading)
        .accessibilityIdentifier("pro.market.editor.media")
    }

    private var marketMedia: some View {
        NavigationStack {
            PPMarketPage {
                let preferred = ar ? nameAr : nameEn
                PPMarketFact(label: marketText("MarketSheet_Product"),
                             value: preferred.isEmpty ? (ar ? nameEn : nameAr) : preferred)
                VStack(spacing: 12) {
                    ForEach(Array(cloudImageURLs.enumerated()), id: \.offset) { index, url in
                        mediaPhoto(position: index + 1, cover: !localCover && index == 0) {
                            PPMarketPortrait(url: URL(string: url), size: 86)
                        } select: {
                            guard cloudImageURLs.indices.contains(index), cloudImageURLs[index] == url else { return }
                            cloudImageURLs.move(fromOffsets: IndexSet(integer: index), toOffset: 0)
                            localCover = false
                        } remove: {
                            guard cloudImageURLs.indices.contains(index), cloudImageURLs[index] == url else { return }
                            cloudImageURLs.remove(at: index)
                        }
                    }
                    ForEach(Array(localImages.enumerated()), id: \.element.id) { index, photo in
                        mediaPhoto(position: cloudImageURLs.count + index + 1,
                                   cover: (localCover || cloudImageURLs.isEmpty) && index == 0) {
                            Image(uiImage: photo.image).resizable().scaledToFit().frame(width: 86, height: 86)
                                .clipShape(RoundedRectangle(cornerRadius: 16)).accessibilityHidden(true)
                        } select: {
                            guard localImages.indices.contains(index), localImages[index].id == photo.id else { return }
                            localImages.move(fromOffsets: IndexSet(integer: index), toOffset: 0)
                            localCover = true
                        } remove: {
                            guard localImages.indices.contains(index), localImages[index].id == photo.id else { return }
                            if index == 0 { localCover = false }
                            localImages.remove(at: index)
                        }
                    }
                    if !selectedPhotoItems.isEmpty {
                        ProgressView().accessibilityLabel(marketText("MarketSheet_LoadingPhotos"))
                    } else if totalImageCount < 9 {
                        PhotosPicker(selection: $selectedPhotoItems, maxSelectionCount: max(1, 9 - totalImageCount),
                                     matching: .images) {
                            Label(marketText("MarketSheet_AddPhotos"), systemImage: "plus")
                                .font(PPFont.bold(17, relativeTo: .headline))
                                .padding(8).frame(maxWidth: .infinity, minHeight: 50)
                                .background(PPMarketStyle.inset, in: RoundedRectangle(cornerRadius: 15))
                        }
                    }
                    photoReadNotice
                }
                .disabled(mediaLoading || variantModel.blocksIdentityChanges)
                Divider()
                videoControls.disabled(!selectedPhotoItems.isEmpty || variantModel.blocksIdentityChanges)
            } controls: {
                Button(marketText("Done")) { showListingPhotos = false }
                    .buttonStyle(PPMarketPrimaryButton()).disabled(mediaLoading)
            }
            .navigationTitle(marketText("MarketSheet_Media"))
            .navigationBarTitleDisplayMode(.inline)
        }
        .tint(PPMarketStyle.accent)
    }

    private func mediaPhoto<Photo: View>(position: Int, cover: Bool, @ViewBuilder photo: () -> Photo,
                                         select: @escaping () -> Void, remove: @escaping () -> Void) -> some View {
        let identity = String(format: marketText(cover ? "MarketSheet_CoverPosition" : "MarketSheet_PhotoPosition"),
                              String(position), String(totalImageCount))
        return VStack(spacing: 10) {
            Divider()
            reviewLayout {
                photo()
                VStack(alignment: .leading, spacing: 0) {
                    if cover {
                        Label(marketText("MarketSheet_Cover"), systemImage: "checkmark.circle")
                            .foregroundStyle(PPMarketStyle.available).frame(minHeight: 44)
                            .accessibilityLabel(identity)
                    } else {
                        Button(marketText("MarketSheet_MakeCover"), action: select).frame(minHeight: 44)
                            .accessibilityLabel(marketText("MarketSheet_MakeCover") + ", " + identity)
                    }
                    Button(marketText("Rx_RemovePhoto"), role: .destructive, action: remove)
                        .frame(minHeight: 44)
                        .accessibilityLabel(marketText("Rx_RemovePhoto") + ", " + identity)
                }
                .font(PPFont.bold(16, relativeTo: .callout)).multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var videoControls: some View {
        CatalogVideoSection(selectedVideoItem: $selectedVideoItem, preparedVideo: $preparedVideo,
                            videos: $videos, videoChanged: $videoChanged, videoError: $videoError,
                            videoPreview: $videoPreview, videoDurationText: videoDurationText)
    }


    @ViewBuilder private var listingIdentity: some View {
        if isEditing {
            VStack(alignment: .leading, spacing: 14) {
                mediaLink
                EditorSection { listingNames }
            }
        } else {
            newListingIdentity
        }
        photoReadNotice
    }

    @ViewBuilder private var photoReadNotice: some View {
        if photoReadFailed {
            Label(marketText("MarketSheet_PhotoFailure"), systemImage: "exclamationmark.circle")
                .font(PPFont.medium(16)).foregroundStyle(reviewWarning)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var newListingIdentity: some View {
        VStack(alignment: .leading, spacing: 10) {
            reviewLayout {
                EditorSection { listingPhoto }
                EditorSection { listingNames }
                    .padding(.leading, reviewStacked ? 0 : 14)
                    .overlay(alignment: .leading) {
                        if !reviewStacked {
                            Rectangle().fill(PPEditorPalette.crimson.opacity(0.16))
                                .frame(width: 2).accessibilityHidden(true)
                        }
                    }
            }
            if showListingPhotos && totalImageCount > 0 {
                EditorSection { photoGallery }
            }
        }
    }

    private var photoGallery: some View {
        CatalogPhotos(ar: ar, cloudImageURLs: $cloudImageURLs,
                      localImages: $localImages, selectedPhotoItems: $selectedPhotoItems)
            .disabled(mediaLoading)
    }

    private var itemNameFields: some View {
        // Bilingual Name Field
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 3) {
                    Text(tr("اسم الصنف", "Item Name"))
                        .font(PPFont.bold(14, relativeTo: .subheadline))
                        .foregroundStyle(PPEditorPalette.primaryText)
                    Text("*")
                        .font(PPFont.bold(14, relativeTo: .subheadline))
                        .foregroundStyle(PPEditorPalette.crimson)
                }
                Spacer()
                bilingualSwitcher(
                    isArabic: $activeNameIsArabic,
                    arFilled: !nameAr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    enFilled: !nameEn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                )
            }

            TextField(
                activeNameIsArabic
                    ? tr("مثال: اسم منتج واضح وسهل البحث", "e.g., Clear searchable Arabic name")
                    : tr("e.g., Tabletop Bird Play Stand", "e.g., Tabletop Bird Play Stand"),
                text: activeNameIsArabic ? $nameAr : $nameEn
            )
            .font(PPFont.regular(15, relativeTo: .body))
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .background(PPEditorPalette.control.opacity(0.65), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(PPEditorPalette.hairline, lineWidth: 0.75)
            )

            HStack {
                if !nameAr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && !nameEn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(PPEditorPalette.success)
                        Text(tr("مكتمل باللغتين (العربية والإنجليزية)", "Complete in both Arabic & English"))
                            .font(PPFont.regular(11, relativeTo: .caption2))
                            .foregroundStyle(PPEditorPalette.secondaryText)
                    }
                }
                Spacer()
                let currentLen = activeNameIsArabic ? nameAr.count : nameEn.count
                Text("\(currentLen)/300")
                    .font(PPFont.regular(11, relativeTo: .caption2))
                    .monospacedDigit()
                    .foregroundStyle(PPEditorPalette.tertiaryText)
            }
        }
    }

    private var step1IdentityCard: some View {
        decisionSurfaceCard(
            eyebrow: tr("الهوية المرئية", "Visual Identity"),
            title: tr("عرّف الصنف كما سيظهر للفريق والعملاء", "Define the item as your team and customers see it"),
            subtitle: tr("ابدأ بالصور والاسم والوصف. الاسم مطلوب، ويمكن تحسين بقية المحتوى لاحقاً.", "Start with photos, name, and description. Name is required; the rest can be refined anytime."),
            symbol: "photo.on.rectangle.angled"
        ) {
            VStack(alignment: .leading, spacing: 18) {
                if !listingEditor || !isEditing {
                    VStack(alignment: .leading, spacing: 10) {
                        if !listingEditor {
                            photoGallery
                            photoReadNotice
                        }
                        if accessKindType != 3 { videoControls.disabled(!selectedPhotoItems.isEmpty) }
                    }
                    .disabled(variantModel.blocksIdentityChanges)
                }

                if listingEditor && itemToEdit?.isArchived != true && PPAccessoryVariantService.shared.canManageVariants {
                    EditorSection { identityVariants }
                }

                Divider().background(PPEditorPalette.hairline)

                if !listingEditor { itemNameFields }

                // Bilingual Description Field
                EditorSection { identityDescription }.disabled(variantModel.blocksIdentityChanges)

                // Barcode Field with PP Auto-Gen + Scanner
                EditorSection { identityBarcode }.disabled(variantModel.blocksIdentityChanges)

                // SKU Field
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("رمز المنتج (SKU)", "Product SKU"))
                        .font(PPFont.bold(14, relativeTo: .subheadline))
                        .foregroundStyle(PPEditorPalette.primaryText)

                    TextField(tr("مثال: PP-10023", "e.g., PP-10023"), text: $sku)
                        .font(PPFont.regular(15, relativeTo: .body))
                        .keyboardType(.asciiCapable)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 13)
                        .background(PPEditorPalette.control.opacity(0.65), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(PPEditorPalette.hairline, lineWidth: 0.75)
                        )
                }.disabled(variantModel.blocksIdentityChanges)
            }
        }
    }

    // A studio commit changes the catalog revision. Keep unsaved editor input
    // in the normal validation/save path, then load the confirmed record.
    private var variantInputs: [String] {
        catalogInputs + [priceString, costPriceString, discountPercentString, discountAmountString]
    }

    private var catalogInputs: [String] {
        [nameAr, nameEn, descAr, descEn, sku, barcode, wholesalePriceString, String(wholesaleEnabled),
         String(quantity), String(showInAppMarket), String(isNewCondition), String(accessKindType),
         String(selectedSpeciesID), String(selectedSubCategoryID), selectedPhysicalSpec?.rawValue ?? "",
         dimensionWidth, dimensionHeight, sizeValue, weightValue, weightUnit] + cloudImageURLs
    }

    private var canOpenSavedTools: Bool {
        isEditing && !variantsAfterSave && !lotsAfterSave &&
        variantInputs == initialVariantInputs && !videoChanged && localImages.isEmpty
    }

    private func acceptVariantRoot(_ root: PetAccessory) {
        guard let current = itemToEdit, root.accessoryID == current.itemID,
              root.ownerID == inventoryOwner, root.branchID == inventoryBranchID,
              root.revision >= current.revision, (try? mediaScope.check()) != nil,
              let saved = PPProviderMarketItem.fromAccessory(root) else { return }
        // Family readback has category IDs, but no localized category name.
        if saved.petMainCategoryID == current.petMainCategoryID {
            saved.petMainCategoryName = current.petMainCategoryName
        }
        confirmedItem = saved
        // Only a confirmed catalog readback may replace the editor's revision and media.
        wholesaleEnabled = false
        wholesalePriceString = ""
        discountPercentString = ""
        discountAmountString = ""
        seedFormFromItem()
        initialVariantInputs = variantInputs
        onSaved()
    }

    private var identityVariants: some View {
        let openNow = canOpenSavedTools || variantModel.blocksIdentityChanges
        return VStack(alignment: .leading, spacing: 10) {
            if openNow, let item = itemToEdit {
                if item.ownerID == inventoryOwner, item.inventoryBranchID == inventoryBranchID,
                   [1, 2, 4].contains(Int(item.accessKindType)), (try? mediaScope.check()) != nil {
                    PPIdentityVariantSection(model: variantModel, medicine: marketMedicine,
                                             branchName: inventoryBranchTitle, product: { item.asPetAccessory() },
                                             close: confirmExit)
                } else {
                    Label(Language.get("Options_ReadOnlyBody", alter: nil), systemImage: "lock")
                }
            } else {
                PPInventoryVariantEntry(medicine: marketMedicine, afterSave: $variantsAfterSave)
                    .onChange(of: variantsAfterSave) { _, selected in
                        if selected { lotsAfterSave = false }
                    }
            }
            if itemToEdit?.inventoryTrackingPolicy != "unit" && (openNow || itemToEdit?.usesTrackedStock != true) {
                Divider()
                EditorSection { identityLots(openNow: openNow) }
                    .disabled(variantModel.blocksIdentityChanges)
            }
        }
        .disabled(mediaLoading || isSaving)
    }

    @ViewBuilder
    private func identityLots(openNow: Bool) -> some View {
        if openNow {
            Button { openSavedLots() } label: {
                HStack(spacing: 10) {
                    Text(Language.get("InventoryCell_Lots", alter: nil))
                        .font(PPFont.bold(17, relativeTo: .headline))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.forward").foregroundStyle(.secondary).accessibilityHidden(true)
                }.frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("pro.market.lots")
        } else {
            Toggle(isOn: $lotsAfterSave) {
                Text(Language.get("Rx_LotsAfterSave", alter: nil))
                    .font(PPFont.bold(17, relativeTo: .headline))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .toggleStyle(.switch).tint(PPEditorPalette.crimson).frame(minHeight: 44)
            .onChange(of: lotsAfterSave) { _, selected in
                if selected { variantsAfterSave = false }
            }
            .accessibilityIdentifier("pro.market.lotsAfterSave")
            Text(Language.get("ProInventory_LotsAfterSaveHint", alter: nil))
                .font(PPFont.regular(15, relativeTo: .footnote))
                .foregroundStyle(PPEditorPalette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func openSavedLots() {
        guard canOpenSavedTools, !mediaLoading, !isSaving, !variantModel.blocksIdentityChanges,
              let item = itemToEdit, !item.itemID.isEmpty else { return }
        dismissKeyboard()
        do {
            try mediaScope.check()
            guard item.ownerID == inventoryOwner, item.inventoryBranchID == inventoryBranchID else {
                throw PPMarketVideoError.scopeChanged
            }
            let product = item.asPetAccessory()
            let opened = presentLots(product, false)
            guard opened else { throw PPMarketVideoError.scopeChanged }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private var identityDescription: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(tr("الوصف", "Description"))
                    .font(PPFont.bold(14, relativeTo: .subheadline))
                    .foregroundStyle(PPEditorPalette.primaryText)
                Spacer()
                bilingualSwitcher(
                    isArabic: $activeDescIsArabic,
                    arFilled: !descAr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    enFilled: !descEn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                )
            }

            ZStack(alignment: .topLeading) {
                if (activeDescIsArabic ? descAr : descEn).isEmpty {
                    Text(tr("المزايا، الاستخدام، المقاس أو المعلومات المهمة للعميل...", "Features, usage, dimensions, or helpful customer details..."))
                        .font(PPFont.regular(14, relativeTo: .body))
                        .foregroundStyle(PPEditorPalette.tertiaryText)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 14)
                        .allowsHitTesting(false)
                }
                TextEditor(text: activeDescIsArabic ? $descAr : $descEn)
                    .font(PPFont.regular(14, relativeTo: .body))
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 130)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
            }
            .background(PPEditorPalette.control.opacity(0.65), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(PPEditorPalette.hairline, lineWidth: 0.75)
            )

            if !descAr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !descEn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(PPEditorPalette.success)
                    Text(tr("مكتمل باللغتين (العربية والإنجليزية)", "Complete in both Arabic & English"))
                        .font(PPFont.regular(11, relativeTo: .caption2))
                        .foregroundStyle(PPEditorPalette.secondaryText)
                }
            }
        }
    }

    private var identityBarcode: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(tr("الباركود", "Barcode"))
                .font(PPFont.bold(14, relativeTo: .subheadline))
                .foregroundStyle(PPEditorPalette.primaryText)

            HStack(spacing: 8) {
                TextField(tr("امسح أو اكتب الباركود", "Scan or enter barcode"), text: $barcode)
                    .font(PPFont.regular(15, relativeTo: .body))
                    .keyboardType(.asciiCapable)

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    let randomDigits = String(format: "%08d", Int.random(in: 10_000_000...99_999_999))
                    barcode = "PP\(randomDigits)"
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 10, weight: .bold))
                        Text("PP")
                            .font(PPFont.bold(12, relativeTo: .caption))
                    }
                    .foregroundStyle(PPEditorPalette.crimson)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(PPEditorPalette.crimsonSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    showBarcodeScanner = true
                } label: {
                    Image(systemName: "barcode.viewfinder")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(PPEditorPalette.crimson)
                        .frame(width: 36, height: 34)
                        .background(PPEditorPalette.crimsonSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(PPEditorPalette.control.opacity(0.65), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(PPEditorPalette.hairline, lineWidth: 0.75)
            )
        }
    }

    // MARK: - STEP 2: Specifications & Taxonomy

    private var step2SpecificationsCard: some View {
        decisionSurfaceCard(
            eyebrow: tr("التصنيف والمواصفات", "Category & Specs"),
            title: tr("ثبّت الفئة والحالة والمقاس", "Set category, condition, and sizing"),
            subtitle: tr("تساعد هذه البيانات الفريق والعملاء على العثور على الصنف الصحيح واتخاذ قرار دقيق.", "These details help your team and customers find the right item and decide confidently."),
            symbol: "slider.horizontal.3"
        ) {
            VStack(alignment: .leading, spacing: 16) {
                taxonomySelectorRow(
                    title: tr("الحيوانات المعنية", "Target Animals"),
                    value: selectedSpeciesDisplay,
                    symbol: "cube",
                    required: true
                ) { showSpeciesPicker = true }

                taxonomySelectorRow(
                    title: tr("السلالة (اختياري)", "Breed (Optional)"),
                    value: selectedSubCategoryName.isEmpty ? tr("جميع التصنيفات الفرعية", "All Subcategories") : selectedSubCategoryName,
                    symbol: "tag",
                    required: false
                ) { showBreedPicker = true }

                taxonomySelectorRow(
                    title: tr("تصنيف الإكسسوار", "Accessory Category"),
                    value: selectedCategoryOption.localizedTitle,
                    symbol: "square.grid.2x2",
                    required: true
                ) { showCategoryPicker = true }

                Divider().background(PPEditorPalette.hairline)

                // Product Condition Selector (Matching Screenshots 8 & 9)
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        HStack(spacing: 5) {
                            Image(systemName: "tag.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(PPEditorPalette.crimson)
                            Text(tr("حالة المنتج", "Product Condition"))
                                .font(PPFont.bold(14, relativeTo: .subheadline))
                                .foregroundStyle(PPEditorPalette.primaryText)
                            Text("*")
                                .font(PPFont.bold(14, relativeTo: .subheadline))
                                .foregroundStyle(PPEditorPalette.crimson)
                        }

                        Spacer()

                        HStack(spacing: 5) {
                            Circle()
                                .fill(isNewCondition ? PPEditorPalette.success : PPEditorPalette.warning)
                                .frame(width: 6, height: 6)
                            Text(isNewCondition ? tr("جديد ومغلف", "New & Sealed") : tr("مستعمل ومفحوص", "Used & Inspected"))
                                .font(PPFont.bold(11, relativeTo: .caption2))
                                .foregroundStyle(isNewCondition ? PPEditorPalette.success : PPEditorPalette.warning)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            (isNewCondition ? PPEditorPalette.success : PPEditorPalette.warning).opacity(0.12),
                            in: Capsule()
                        )
                    }

                    HStack(spacing: 10) {
                        conditionCard(
                            selected: isNewCondition,
                            title: tr("جديد", "New"),
                            subtitle: tr("مغلف المصنع • أصلي 100%", "Factory sealed • 100% original"),
                            symbol: "checkmark.seal.fill",
                            accent: PPEditorPalette.success
                        ) {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            isNewCondition = true
                        }

                        conditionCard(
                            selected: !isNewCondition,
                            title: tr("مستعمل", "Used"),
                            subtitle: tr("مفحوص ومعتمد • جاهز للاستخدام", "Inspected • Ready to use"),
                            symbol: "magnifyingglass.circle.fill",
                            accent: PPEditorPalette.warning
                        ) {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            isNewCondition = false
                        }
                    }
                }

                // Physical Specifications (Optional)
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        HStack(spacing: 6) {
                            Button {
                                selectedPhysicalSpec = nil
                            } label: {
                                Image(systemName: "circle.slash")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(selectedPhysicalSpec == nil ? PPEditorPalette.crimson : PPEditorPalette.secondaryText)
                            }
                            .buttonStyle(.plain)

                            Text(tr("المواصفات الفيزيائية للصنف", "Physical Specifications"))
                                .font(PPFont.bold(14, relativeTo: .subheadline))
                                .foregroundStyle(PPEditorPalette.primaryText)
                            Text(tr("(اختياري)", "(Optional)"))
                                .font(PPFont.regular(12, relativeTo: .caption))
                                .foregroundStyle(PPEditorPalette.secondaryText)
                        }
                        Spacer()
                    }

                    // 3-Way Segmented Bar
                    HStack(spacing: 6) {
                        ForEach(PPPhysicalSpecMode.allCases) { mode in
                            let isSelected = selectedPhysicalSpec == mode
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                    selectedPhysicalSpec = isSelected ? nil : mode
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: mode.symbol)
                                        .font(.system(size: 12, weight: .semibold))
                                    Text(mode.title(ar: ar))
                                        .font(PPFont.bold(11, relativeTo: .caption2))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                }
                                .foregroundStyle(isSelected ? .white : PPEditorPalette.secondaryText)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .padding(.horizontal, 6)
                                .background(
                                    isSelected ? PPEditorPalette.crimson : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(4)
                    .background(PPEditorPalette.control, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    // Detail Container
                    VStack(alignment: .leading, spacing: 12) {
                        if let mode = selectedPhysicalSpec {
                            physicalSpecInputs(for: mode)
                        } else {
                            HStack(spacing: 6) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(PPEditorPalette.crimson)
                                Text(tr("اختر نمط قياس واحداً للمنتج أو اتركه بدون تحديد", "Choose one measurement style or leave unspecified"))
                                    .font(PPFont.regular(12, relativeTo: .caption))
                                    .foregroundStyle(PPEditorPalette.secondaryText)
                            }

                            HStack(spacing: 8) {
                                ForEach(PPPhysicalSpecMode.allCases) { mode in
                                    Button {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                            selectedPhysicalSpec = mode
                                        }
                                    } label: {
                                        VStack(spacing: 8) {
                                            Image(systemName: mode.symbol)
                                                .font(.system(size: 18, weight: .semibold))
                                                .foregroundStyle(PPEditorPalette.crimson)
                                            Text(mode.title(ar: ar))
                                                .font(PPFont.bold(11, relativeTo: .caption2))
                                                .foregroundStyle(PPEditorPalette.primaryText)
                                                .multilineTextAlignment(.center)
                                                .lineLimit(2)
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 14)
                                        .padding(.horizontal, 6)
                                        .background(PPEditorPalette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                .strokeBorder(PPEditorPalette.hairline, lineWidth: 0.75)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(14)
                    .background(PPEditorPalette.control.opacity(0.5), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(PPEditorPalette.hairline, lineWidth: 0.75)
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func physicalSpecInputs(for mode: PPPhysicalSpecMode) -> some View {
        switch mode {
        case .dimensions:
            HStack(spacing: 10) {
                labeledNumericField(title: tr("العرض (سم)", "Width (cm)"), placeholder: "20", text: $dimensionWidth)
                labeledNumericField(title: tr("الارتفاع (سم)", "Height (cm)"), placeholder: "30", text: $dimensionHeight)
            }
        case .size:
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(["XS", "S", "M", "L", "XL"], id: \.self) { sz in
                        let selected = sizeValue.uppercased() == sz
                        Button {
                            sizeValue = sz
                        } label: {
                            Text(sz)
                                .font(PPFont.bold(13, relativeTo: .caption))
                                .foregroundStyle(selected ? .white : PPEditorPalette.primaryText)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(
                                    selected ? PPEditorPalette.crimson : PPEditorPalette.surface,
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                TextField(tr("أو اكتب المقاس المخصص (مثال: 26 cm)", "Or enter custom size (e.g., 26 cm)"), text: $sizeValue)
                    .font(PPFont.regular(14, relativeTo: .body))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(PPEditorPalette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        case .weight:
            HStack(spacing: 10) {
                PPMarketNumericField(placeholder: "500", text: $weightValue, accessibilityName: tr("الوزن أو الحجم", "Weight / Volume"), fontSize: 15)
                    .environment(\.layoutDirection, .leftToRight)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(PPEditorPalette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                Picker("", selection: $weightUnit) {
                    Text("g").tag("g")
                    Text("kg").tag("kg")
                    Text("ml").tag("ml")
                    Text("L").tag("L")
                }
                .pickerStyle(.segmented)
                .frame(width: 170)
            }
        }
    }

    // MARK: - STEP 3: Pricing & Stock (Matching Screenshot 10)

    private var itemContext: some View {
        Group {
            if let item = itemToEdit {
                let name = ar ? nameAr : nameEn
                let fallback = ar ? nameEn : nameAr
                let preferred = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? fallback : name
                let option = item.variantOptionLabel
                reviewLayout {
                    if (localCover || cloudImageURLs.isEmpty), let image = localImages.first?.image {
                        Image(uiImage: image).resizable().scaledToFit().frame(width: 54, height: 54)
                            .clipShape(RoundedRectangle(cornerRadius: 12)).accessibilityHidden(true)
                    } else {
                        PPMarketPortrait(url: cloudImageURLs.first.flatMap { URL(string: $0) }, size: 54)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: preferred.isEmpty ? PPInventoryItemModel.from(item).displayName(isRTL: ar) : preferred)
                            .font(PPFont.bold(18, relativeTo: .headline))
                        if !option.isEmpty { Text(verbatim: option).font(PPFont.medium(16)) }
                        if !inventoryBranchTitle.isEmpty {
                            Label(inventoryBranchTitle, systemImage: "building.2")
                                .font(PPFont.medium(15, relativeTo: .subheadline)).foregroundStyle(.secondary)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// Use the existing price strings and final price calculation all the way through review and save.
    private var editPricing: some View {
        VStack(alignment: .leading, spacing: 16) {
            itemContext
            priceField("MarketSheet_BasePrice", text: $priceString, required: true)
            Divider()
            reviewLayout {
                Text(marketText("MarketSheet_Discount"))
                    .font(PPFont.bold(18, relativeTo: .headline)).accessibilityAddTraits(.isHeader)
                if !reviewStacked { Spacer(minLength: 0) }
                if !discountPercentString.isEmpty || !discountAmountString.isEmpty || !inactiveDiscount.isEmpty {
                    Button(marketText("MarketSheet_RemoveDiscount")) {
                        dismissKeyboard()
                        discountPercentString = ""
                        discountAmountString = ""
                        inactiveDiscount = ""
                    }
                    .font(PPFont.bold(16, relativeTo: .callout)).foregroundStyle(PPMarketStyle.accent)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("pro.market.offer.remove")
                }
            }
            let mode = Binding<Bool>(get: { fixedDiscount }, set: { useFixed in
                guard useFixed != fixedDiscount else { return }
                dismissKeyboard()
                let outgoing = fixedDiscount ? discountAmountString : discountPercentString
                discountPercentString = useFixed ? "" : inactiveDiscount
                discountAmountString = useFixed ? inactiveDiscount : ""
                inactiveDiscount = outgoing
                fixedDiscount = useFixed
            })
            if reviewStacked {
                Picker(marketText("MarketSheet_DiscountType"), selection: mode) { discountChoices }
                    .pickerStyle(.menu).frame(minHeight: 44)
            } else {
                Picker(marketText("MarketSheet_DiscountType"), selection: mode) { discountChoices }
                    .pickerStyle(.segmented).frame(minHeight: 44)
            }
            if fixedDiscount {
                priceField("MarketSheet_AmountOff", text: $discountAmountString)
            } else {
                priceField("MarketSheet_PercentOff", text: $discountPercentString)
            }
            if let warning = editPriceWarning {
                Label(warning, systemImage: "exclamationmark.circle")
                    .font(PPFont.medium(16, relativeTo: .callout)).foregroundStyle(PPMarketStyle.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
            PPMarketFact(label: marketText("MarketSheet_AfterDiscount"),
                         value: computedFinalPrice.formatted(.currency(code: "QAR").locale(reviewLocale)))
                .padding(.horizontal, 14).padding(.vertical, 3)
                .background((computedFinalPrice > 0 ? PPMarketStyle.available : PPMarketStyle.accent).opacity(0.10),
                            in: RoundedRectangle(cornerRadius: 14))
                .accessibilityIdentifier("pro.market.offer.finalPrice")
            Divider()
            priceField("MarketSheet_Cost", text: $costPriceString)
            stockSummary.accessibilityElement(children: .combine)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tint(PPMarketStyle.accent)
    }

    private var editPriceWarning: String? {
        guard isEditing && listingEditor else { return nil }
        let raw = PPEditorNumericParser.normalize(fixedDiscount ? discountAmountString : discountPercentString)
        if raw.isEmpty {
            return inactiveDiscount.isEmpty ? nil : marketText("MarketSheet_OfferModeHint")
        }
        guard let discount = Double(raw), discount.isFinite, discount >= 0,
              discount <= (fixedDiscount ? parsedBasePrice : 100) else {
            return marketText(fixedDiscount ? "MarketSheet_CheckAmount" : "MarketSheet_CheckPercent")
        }
        return nil
    }

    @ViewBuilder private var discountChoices: some View {
        Text(marketText("MarketSheet_Percent")).tag(false)
        Text(marketText("MarketSheet_FixedAmount")).tag(true)
    }

    private func priceField(_ key: String, text: Binding<String>, required: Bool = false) -> some View {
        let title = marketText(key)
        return labeledNumericContainer(title: title, required: required) {
            PPMarketNumericField(placeholder: "0.00", text: text, accessibilityName: title)
        }
    }

    @ViewBuilder private var step3PricingCard: some View {
        if isEditing && listingEditor {
            editPricing
        } else {
            standardPricing
        }
    }

    private var standardPricing: some View {
        decisionSurfaceCard(
            eyebrow: tr("السعر والمخزون", "Pricing & Stock"),
            title: tr("حدّد سعر البيع والعرض والكمية", "Set selling price, offer, and quantity"),
            subtitle: tr("السعر الأساسي مطلوب. الخصم اختياري، والكمية صفر تعني أن الصنف غير متوفر حالياً.", "Base price is required. Discount is optional, and zero quantity marks the item out of stock."),
            symbol: "tag.fill"
        ) {
            VStack(alignment: .leading, spacing: 16) {
                labeledNumericContainer(title: tr("السعر الأساسي (ر.ق)", "Base Price (QAR)"), required: true) {
                    PPMarketNumericField(placeholder: "0.00", text: $priceString, accessibilityName: tr("السعر الأساسي (ر.ق)", "Base Price (QAR)"))
                }

                labeledNumericContainer(title: tr("سعر التكلفة (ر.ق)", "Cost Price (QAR)"), required: false) {
                    PPMarketNumericField(placeholder: "0.00", text: $costPriceString, accessibilityName: tr("سعر التكلفة (ر.ق)", "Cost Price (QAR)"))
                }

                HStack(spacing: 12) {
                    labeledNumericContainer(title: tr("نسبة الخصم (%)", "Discount (%)")) {
                        PPMarketNumericField(placeholder: "0.00", text: $discountPercentString, accessibilityName: tr("نسبة الخصم (%)", "Discount (%)")) { val in
                            if !val.trimmingCharacters(in: .whitespaces).isEmpty {
                                discountAmountString = ""
                            }
                        }
                    }

                    labeledNumericContainer(title: tr("خصم ثابت (ر.ق)", "Fixed Discount (QAR)")) {
                        PPMarketNumericField(placeholder: "0.00", text: $discountAmountString, accessibilityName: tr("خصم ثابت (ر.ق)", "Fixed Discount (QAR)")) { val in
                            if !val.trimmingCharacters(in: .whitespaces).isEmpty {
                                discountPercentString = ""
                            }
                        }
                    }
                }

                // Final Price Summary Card
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr("السعر النهائي", "Final Price"))
                            .font(PPFont.regular(12, relativeTo: .caption))
                            .foregroundStyle(PPEditorPalette.secondaryText)
                        Text(verbatim: ar ? String(format: "%.2f ر.ق", computedFinalPrice) : String(format: "QAR %.2f", computedFinalPrice))
                            .font(PPFont.bold(22, relativeTo: .title2))
                            .monospacedDigit()
                            .foregroundStyle(PPEditorPalette.crimson)
                    }
                    Spacer()
                    Image(systemName: computedFinalPrice > 0 ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(computedFinalPrice > 0 ? PPEditorPalette.success : PPEditorPalette.warning)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(PPEditorPalette.blushFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(PPEditorPalette.crimson.opacity(0.14), lineWidth: 0.75)
                )

                if isEditing {
                    Text(tr("لتغيير رصيد هذا الفرع، استخدم تعديل الكمية من المخزون.", "Use Adjust Stock in inventory to change this branch’s balance."))
                        .font(PPFont.regular(15, relativeTo: .callout))
                        .foregroundStyle(PPEditorPalette.secondaryText)
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(tr("الكمية المتاحة في المخزون", "Available Stock Quantity"))
                                .font(PPFont.bold(14, relativeTo: .subheadline))
                                .foregroundStyle(PPEditorPalette.primaryText)
                            Spacer()
                            Text(quantity == 0 ? tr("غير متوفر", "Out of stock") : tr("متوفر", "In stock"))
                                .font(PPFont.bold(11, relativeTo: .caption2))
                                .foregroundStyle(quantity == 0 ? PPEditorPalette.error : PPEditorPalette.success)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background((quantity == 0 ? PPEditorPalette.error : PPEditorPalette.success).opacity(0.12), in: Capsule())
                        }

                        HStack(spacing: 12) {
                            Button {
                                guard quantity > 0 else { return }
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                quantity -= 1
                            } label: {
                                Image(systemName: "minus")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(quantity > 0 ? PPEditorPalette.primaryText : PPEditorPalette.tertiaryText)
                                    .frame(width: 48, height: 48)
                                    .background(PPEditorPalette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(PPEditorPalette.hairline, lineWidth: 0.75))
                            }
                            .buttonStyle(.plain)

                            Text("\(quantity)")
                                .font(PPFont.bold(24, relativeTo: .title2))
                                .monospacedDigit()
                                .foregroundStyle(PPEditorPalette.primaryText)
                                .frame(maxWidth: .infinity)

                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                quantity += 1
                            } label: {
                                Image(systemName: "plus")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(PPEditorPalette.primaryText)
                                    .frame(width: 48, height: 48)
                                    .background(PPEditorPalette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(PPEditorPalette.hairline, lineWidth: 0.75))
                            }
                            .buttonStyle(.plain)
                        }
                        .environment(\.layoutDirection, .leftToRight)

                        HStack(spacing: 8) {
                            ForEach([0, 5, 10, 25], id: \.self) { preset in
                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    quantity = preset
                                } label: {
                                    Text("\(preset)")
                                        .font(PPFont.bold(12, relativeTo: .caption))
                                        .foregroundStyle(quantity == preset ? .white : PPEditorPalette.primaryText)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 7)
                                        .background(
                                            quantity == preset ? PPEditorPalette.crimson : PPEditorPalette.surface,
                                            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(14)
                    .background(PPEditorPalette.control.opacity(0.55), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(PPEditorPalette.hairline, lineWidth: 0.75)
                    )
                }
            }
        }
    }

    // Use the same draft and visibility control from entry through review for catalog listings.

    private var customerCatalog: Bool { accessKindType == 1 || accessKindType == 2 }
    // A provider with both permissions can also enter a medicine from the combined catalog.
    private var marketMedicine: Bool { accessKindType == 4 }
    private var listingEditor: Bool { customerCatalog || marketMedicine }
    private var customerReview: Bool { activeStage == .release && listingEditor }

    private var reviewStacked: Bool { reviewTypeSize >= .xxLarge }
    private var reviewLocale: Locale { Locale(identifier: ar ? "ar_QA" : "en_QA") }
    private var reviewLayout: AnyLayout {
        reviewStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) :
            AnyLayout(HStackLayout(alignment: .center, spacing: 14))
    }

    private func editFromReview(_ stage: PPEditorWizardStage) {
        guard !mediaLoading && !isSaving && unconfirmedProductID == nil else { return }
        dismissKeyboard()
        reviewingCorrection = stage
        failedPhotoTitle = nil
        errorMessage = nil
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { activeStage = stage }
    }

    private var reviewTitle: String {
        if isEditing && opensAtPricing && activeStage == .pricing { return marketText("MarketSheet_Offer") }
        if isEditing && !marketMedicine { return marketText("MarketSheet_Edit") }
        if marketMedicine {
            return Language.get(isEditing ? "Pharmacy_Edit_Title" : "Pharmacy_Add_Title", alter: nil)
        }
        if accessKindType == 2 || itemToEdit?.accessKindType == 0 {
            return isEditing ? tr("تعديل طعام", "Edit food") : tr("إضافة طعام", "Add food")
        }
        return isEditing ? tr("تعديل منتج", "Edit product") : tr("إضافة منتج", "Add product")
    }

    private var listingSteps: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6),
                            count: reviewTypeSize.isAccessibilitySize ? 1 : (reviewStacked ? 2 : 4))
        return LazyVGrid(columns: columns, spacing: 0) {
            ForEach(PPEditorWizardStage.allCases) { step in
                let selected = step == activeStage
                Button {
                    guard !selected else { return }
                    dismissKeyboard()
                    errorMessage = nil
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) {
                        activeStage = step
                    }
                } label: {
                    let caption = step == .release ? tr("مراجعة", "Review") : step.shortPillTitle(ar: ar)
                    if isEditing {
                        VStack(spacing: 5) {
                            Text(verbatim: String(step.rawValue + 1))
                                .font(PPFont.bold(14, relativeTo: .caption)).monospacedDigit()
                                .padding(4).frame(minWidth: 24, minHeight: 24)
                                .foregroundStyle(selected ? Color.white : Color.secondary)
                                .background(selected ? PPMarketStyle.action : PPMarketStyle.inset, in: Circle())
                                .accessibilityHidden(true)
                            Text(verbatim: caption).font(PPFont.bold(15, relativeTo: .callout))
                                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                                .foregroundStyle(selected ? PPMarketStyle.accent : Color.secondary)
                            Rectangle().fill(selected ? PPMarketStyle.accent : Color(uiColor: .separator).opacity(0.55))
                                .frame(height: 2)
                        }
                        .frame(maxWidth: .infinity, minHeight: 50).contentShape(Rectangle())
                    } else {
                        Text(verbatim: caption)
                            .font(selected ? PPFont.bold(16, relativeTo: .callout) : PPFont.medium(16, relativeTo: .callout))
                            .foregroundStyle(selected ? PPEditorPalette.primaryText : PPEditorPalette.secondaryText)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                    }
                }
                .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityLabel(step.stageTitle(ar: ar))
            }
        }.accessibilityIdentifier("pro.market.editor.steps")
    }

    private var listingVisibility: some View {
        Toggle(isOn: $showInAppMarket) {
            Label(tr("الظهور في جميع الفروع", "Show in all branches"), systemImage: "eye")
                .font(PPFont.bold(18, relativeTo: .headline))
        }
        .accessibilityHint(customerOutcome).accessibilityIdentifier(customerReview ? "pro.market.review.visibility" : "pro.market.identity.visibility")
        .tint(PPEditorPalette.crimson).frame(minHeight: 62)
    }

    private var reviewHeader: some View {
        let step = activeStage == .release ? Language.get("Rx_ReviewTab", alter: nil) : activeStage.shortPillTitle(ar: ar)
        let stepNumber = String(format: Language.get("Rx_StepCount", alter: nil),
                                (activeStage.rawValue + 1).formatted(.number.locale(reviewLocale)))
        return PPCustomerFirstHeader(
            title: reviewTitle, step: step, position: activeStage.rawValue, count: PPEditorWizardStage.allCases.count,
            backLabel: customerReview ? tr("العودة إلى التسعير", "Back to pricing") : tr("رجوع", "Back"),
            stepsLabel: tr("خطوات الصنف", "Item steps") + ", " + stepNumber,
            back: {
                if customerReview { editFromReview(.pricing) } else { confirmExit() }
            },
            showSteps: {
                guard !variantModel.blocksIdentityChanges else { return }
                dismissKeyboard()
                showStageJumpSheet = true
            }
        )
        .disabled(mediaLoading || isSaving)
    }

    private var customerOutcome: String {
        if !showInAppMarket {
            return tr("سيبقى الصنف في المخزون دون عرضه للعملاء.", "This item will stay in inventory, hidden from customers.")
        }
        if !isStageComplete(.pricing) {
            return Language.get("PPFirst_NeedsPrice", alter: nil)
        }
        if quantity == 0 {
            return tr("العرض مفعّل، لكن الصنف غير متوفر في هذا الفرع.", "Storefront visibility is on. This branch is out of stock.")
        }
        return tr("سيُعرض الصنف بهذا السعر في الفروع التي يتوفر بها.", "Customers will see this price at branches where the item is available.")
    }

    private var reviewWarning: Color {
        reviewScheme == .dark ? Color(red: 1, green: 0.70, blue: 0.58) : Color(red: 0.68, green: 0.15, blue: 0.11)
    }

    private var customerPreview: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let message = errorMessage, !message.isEmpty {
                reviewFailure(message).id("market.editor.saveError").padding(.bottom, 16)
            }
            PPCustomerFirstOutcome(description: customerOutcome)
                .padding(.bottom, 15)
            Divider()
            previewProduct.padding(.vertical, 22)
            listingVisibility
            Divider()
            reviewStock.padding(.vertical, 14)
            if variantsAfterSave || lotsAfterSave {
                Label(Language.get(variantsAfterSave ? "Rx_OptionsNext" : "Rx_LotsAfterSave", alter: nil),
                      systemImage: "arrow.forward")
                    .font(PPFont.medium(15, relativeTo: .footnote)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 12)
            }
            DisclosureGroup(tr("تفاصيل الصنف", "Item details")) {
                VStack(spacing: 12) {
                    LabeledContent(tr("التصنيف", "Category"), value: selectedCategoryOption.localizedTitle)
                    LabeledContent(tr("الحالة", "Condition"), value: isNewCondition ? tr("جديد", "New") : tr("مستعمل", "Used"))
                    if preparedVideo != nil || !videos.isEmpty {
                        LabeledContent(Language.get("MarketVideo_Label", alter: nil),
                                       value: videoDurationText ?? Language.get("MarketVideo_Attached", alter: nil))
                    }
                    if !barcode.isEmpty { LabeledContent(tr("الباركود", "Barcode"), value: barcode) }
                    if !sku.isEmpty { LabeledContent("SKU", value: sku) }
                }.padding(.vertical, 10)
            }
            .font(PPFont.medium(16)).tint(.secondary).frame(minHeight: 44)
        }
        .padding(.top, 14).frame(maxWidth: .infinity, alignment: .leading)
    }

    private var previewProduct: some View {
        let layout = reviewStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) :
            AnyLayout(HStackLayout(alignment: .center, spacing: 14))
        let arabic = nameAr.trimmingCharacters(in: .whitespacesAndNewlines)
        let english = nameEn.trimmingCharacters(in: .whitespacesAndNewlines)
        let first = ar ? arabic : english
        let second = ar ? english : arabic
        let displayName = first.isEmpty ? second : first
        return layout {
            Button {
                showListingPhotos = true
                editFromReview(.identity)
            } label: { previewPhoto }
                .accessibilityLabel(tr("تعديل صور الصنف", "Edit item photos"))
            VStack(alignment: .leading, spacing: 0) {
                Button { editFromReview(.identity) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(displayName.isEmpty ? tr("أدخل اسم الصنف", "Enter item name") : displayName)
                            .font(PPFont.bold(24, relativeTo: .title2))
                        if !second.isEmpty && second != displayName {
                            Text(second).font(PPFont.medium(17)).foregroundStyle(.secondary)
                                .environment(\.layoutDirection, ar ? .leftToRight : .rightToLeft)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }.accessibilityHint(tr("تعديل الاسم", "Edit name"))
                Button { editFromReview(.specifications) } label: {
                    Text(previewSpecs).font(PPFont.regular(16)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }.accessibilityHint(tr("تعديل المواصفات", "Edit specifications"))
                Button { editFromReview(.pricing) } label: {
                    Text(isStageComplete(.pricing) ? computedFinalPrice.formatted(.currency(code: "QAR").locale(reviewLocale)) : tr("أضف السعر", "Add price"))
                        .font(PPFont.bold(30, relativeTo: .title)).monospacedDigit().minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }.accessibilityHint(tr("تعديل السعر", "Edit price"))
            }
            .padding(.leading, reviewStacked ? 0 : 16)
            .overlay(alignment: .leading) {
                if !reviewStacked { Rectangle().fill(PPEditorPalette.crimson.opacity(0.15)).frame(width: 2) }
            }
        }
        .buttonStyle(.plain).multilineTextAlignment(.leading).disabled(mediaLoading)
    }

    private var previewSpecs: String {
        var values = [selectedSpeciesDisplay]
        switch selectedPhysicalSpec {
        case .weight:
            if !weightValue.isEmpty { values.append(weightValue + " " + weightUnit) }
        case .size:
            if !sizeValue.isEmpty { values.append(sizeValue) }
        case .dimensions:
            if !dimensionWidth.isEmpty && !dimensionHeight.isEmpty {
                values.append(dimensionWidth + " × " + dimensionHeight + " cm")
            }
        case nil: break
        }
        return values.joined(separator: " · ")
    }

    private var previewPhoto: some View {
        ZStack {
            PPEditorPalette.background
            if localCover, let image = localImages.first?.image {
                Image(uiImage: image).resizable().scaledToFit()
            } else if let raw = cloudImageURLs.first, let url = URL(string: raw) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image): image.resizable().scaledToFill()
                    case .failure: Image(systemName: "exclamationmark.triangle").foregroundStyle(reviewWarning)
                    default: ProgressView()
                    }
                }
            } else if let image = localImages.first?.image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "photo.badge.plus").font(.title2).foregroundStyle(.secondary)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .containerRelativeFrame(.horizontal) { width, _ in min(118, max(88, (width - 40) * 0.34)) }
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
    }

    private var reviewStock: some View {
        Group {
            if isEditing {
                stockSummary.accessibilityElement(children: .combine)
            } else {
                Button { editFromReview(.pricing) } label: { stockSummary }
                    .buttonStyle(.plain).disabled(mediaLoading)
                    .accessibilityHint(tr("تعديل الكمية الافتتاحية", "Edit opening stock"))
            }
        }
    }

    private var stockSummary: some View {
        let stackCount = reviewStacked || quantity > 9999
        let row = stackCount ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : reviewLayout
        let units = tr((3...10).contains(quantity % 100) ? "وحدات" : "وحدة", quantity == 1 ? "unit" : "units")
        return row {
            VStack(alignment: .leading, spacing: 3) {
                Text(inventoryBranchTitle.isEmpty ? tr("الفرع المحدد", "Selected branch") : inventoryBranchTitle)
                    .font(PPFont.bold(18, relativeTo: .headline))
                Text(isEditing ? tr("لتغيير رصيد الفرع، استخدم تعديل الكمية من المخزون.", "Use Adjust Stock in inventory to change this branch’s balance.") :
                        tr("الكمية تخص هذا الفرع فقط", "Opening stock for this branch only"))
                    .font(PPFont.regular(15, relativeTo: .footnote)).foregroundStyle(.secondary)
            }
            if !stackCount { Spacer(minLength: 0) }
            HStack(spacing: 6) {
                Text(quantity.formatted(.number.locale(reviewLocale)) + " " + units)
                    .font(PPFont.bold(18, relativeTo: .headline)).monospacedDigit()
                if !isEditing { Image(systemName: "chevron.forward").font(.footnote).accessibilityHidden(true) }
            }.layoutPriority(1)
        }
        .multilineTextAlignment(.leading).frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func reviewFailure(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(failedPhotoTitle ?? marketText("MarketPhoto_SaveUnconfirmed"),
                  systemImage: failedPhotoTitle == nil ? "exclamationmark.circle" : "exclamationmark.icloud")
                .foregroundStyle(reviewWarning).font(PPFont.bold(18, relativeTo: .headline))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: message)
                .font(PPFont.regular(16)).fixedSize(horizontal: false, vertical: true)
            if failedPhotoTitle != nil {
                Button {
                    showListingPhotos = true
                    editFromReview(.identity)
                } label: {
                    Label(marketText("MarketPhoto_Change"), systemImage: "photo.on.rectangle")
                        .font(PPFont.bold(16)).frame(minHeight: 44)
                }
                .buttonStyle(.plain).foregroundStyle(reviewScheme == .dark ? Color.primary : PPEditorPalette.crimson)
                .disabled(mediaLoading)
                .accessibilityIdentifier("pro.market.review.changePhotos")
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(reviewWarning.opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityIdentifier("pro.market.review.saveError")
    }

    private var listingActionTitle: String {
        if retryingListing {
            return showInAppMarket ? tr("إعادة الحفظ والإظهار", "Retry save and show") : tr("إعادة الحفظ والإخفاء", "Retry save as hidden")
        }
        return showInAppMarket ? tr("الحفظ والإظهار", "Save and show") : tr("الحفظ دون عرض", "Save as hidden")
    }

    private var listingAction: some View {
        Button(action: handlePrimaryDockAction) {
            HStack(spacing: 8) {
                if retryingListing { Image(systemName: "arrow.clockwise").accessibilityHidden(true) }
                Text(listingActionTitle).font(PPFont.bold(19, relativeTo: .headline)).multilineTextAlignment(.center)
            }
            .foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(PPEditorPalette.crimson, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain).disabled(isSaving || mediaLoading).opacity(mediaLoading ? 0.55 : 1)
        .accessibilityIdentifier("pro.market.review.save")
        .padding(.horizontal, 22).padding(.vertical, 10).frame(maxWidth: 700)
        .frame(maxWidth: .infinity).background(Color(uiColor: .systemBackground))
    }

    // MARK: - STEP 4: Release & Review

    private var step4ReleaseCard: some View {
        decisionSurfaceCard(
            eyebrow: tr("المراجعة والإتاحة", "Review & Release"),
            title: tr("راجع الصنف ثم احفظه في الكتالوج", "Review and save item to catalog"),
            subtitle: tr("اختر حالة الظهور في متجر التطبيق ثم اعتمد الحفظ بأمان.", "Confirm storefront visibility and save safely."),
            symbol: "checkmark.shield.fill"
        ) {
            VStack(alignment: .leading, spacing: 16) {
                Toggle(isOn: $showInAppMarket) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr("العرض في متجر التطبيق", "Show in App Storefront"))
                            .font(PPFont.bold(15, relativeTo: .subheadline))
                            .foregroundStyle(PPEditorPalette.primaryText)
                        Text(
                            showInAppMarket
                                ? tr("سيظهر الصنف للعملاء في تطبيق Pure Pets فور الحفظ.", "Visible to customers in Pure Pets immediately after saving.")
                                : tr("الصنف مخفي عن متجر التطبيق حالياً.", "Hidden from the customer storefront for now.")
                        )
                        .font(PPFont.regular(12, relativeTo: .caption))
                        .foregroundStyle(PPEditorPalette.secondaryText)
                    }
                }
                .tint(PPEditorPalette.crimson)
                .padding(14)
                .background(PPEditorPalette.control.opacity(0.55), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                VStack(alignment: .leading, spacing: 12) {
                    Text(tr("ملخص قبل الحفظ", "Pre-Save Summary"))
                        .font(PPFont.bold(16, relativeTo: .headline))
                        .foregroundStyle(PPEditorPalette.primaryText)

                    reviewRow(symbol: "cube.fill", title: tr("الصنف", "Item"), value: nameAr.isEmpty ? (nameEn.isEmpty ? tr("غير محدد", "Not set") : nameEn) : nameAr)
                    reviewRow(symbol: "pawprint.fill", title: tr("الحيوانات المعنية", "Target Animals"), value: selectedSpeciesDisplay)
                    reviewRow(symbol: "square.grid.2x2", title: tr("التصنيف", "Category"), value: selectedCategoryOption.localizedTitle)
                    reviewRow(symbol: "checkmark.seal.fill", title: tr("الحالة", "Condition"), value: isNewCondition ? tr("جديد", "New") : tr("مستعمل", "Used"))
                    reviewRow(symbol: "tag.fill", title: tr("السعر النهائي", "Final Price"), value: ar ? String(format: "%.2f ر.ق", computedFinalPrice) : String(format: "QAR %.2f", computedFinalPrice))
                    reviewRow(symbol: "shippingbox.fill", title: tr("الكمية", "Stock"), value: "\(quantity)")
                    if preparedVideo != nil || !videos.isEmpty {
                        reviewRow(symbol: "video.fill", title: Language.get("MarketVideo_Label", alter: nil),
                                  value: videoDurationText ?? Language.get("MarketVideo_Attached", alter: nil))
                    }
                    if !barcode.isEmpty {
                        reviewRow(symbol: "barcode.viewfinder", title: tr("الباركود", "Barcode"), value: barcode)
                    }
                    if !sku.isEmpty {
                        reviewRow(symbol: "number", title: "SKU", value: sku)
                    }
                }
                .padding(14)
                .background(PPEditorPalette.control.opacity(0.45), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    // MARK: - Sticky Bottom Action Dock

    private var stickyBottomActionDock: some View {
        VStack(spacing: 8) {
            if let hint = activeValidationHint {
                HStack(spacing: 6) {
                    Image(systemName: "circle.dotted")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(PPEditorPalette.warning)
                    Text(hint)
                        .font(PPFont.bold(12, relativeTo: .caption))
                        .foregroundStyle(PPEditorPalette.warning)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            HStack(spacing: 10) {
                if activeStage.rawValue > 0 {
                    Button {
                        guard let prev = PPEditorWizardStage(rawValue: activeStage.rawValue - 1) else { return }
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.85)) {
                            activeStage = prev
                            errorMessage = nil
                        }
                    } label: {
                        Image(systemName: "arrow.backward")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(PPEditorPalette.primaryText)
                            .frame(width: 52, height: 52)
                            .background(PPEditorPalette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(PPEditorPalette.hairline, lineWidth: 0.85)
                            )
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    handlePrimaryDockAction()
                } label: {
                    HStack(spacing: 8) {
                        if activeStage == .release {
                            Image(systemName: "checkmark.shield.fill")
                                .font(.system(size: 16, weight: .bold))
                        }

                        Text(primaryButtonTitle)
                            .font(PPFont.bold(17, relativeTo: .headline))

                        if activeStage != .release {
                            Image(systemName: "arrow.forward")
                                .font(.system(size: 16, weight: .bold))
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 52)
                    .background {
                        if listingEditor {
                            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(PPEditorPalette.crimson)
                        } else {
                            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(LinearGradient(
                                colors: [PPEditorPalette.crimson, PPEditorPalette.crimsonPressed],
                                startPoint: .topLeading, endPoint: .bottomTrailing))
                                .shadow(color: PPEditorPalette.crimson.opacity(0.26), radius: 8, x: 0, y: 3)
                        }
                    }
                }
                .buttonStyle(.plain)
                .disabled(isSaving || mediaLoading)
                .opacity(mediaLoading ? 0.55 : 1)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) {
            Divider().background(PPEditorPalette.hairline)
        }
    }

    private var primaryButtonTitle: String {
        if reviewingCorrection == activeStage { return tr("العودة إلى المراجعة", "Back to review") }
        if activeStage != .release {
            return tr("متابعة", "Continue")
        }
        return isEditing ? tr("حفظ التغييرات", "Save Changes") : tr("حفظ واعتماد الصنف", "Save & Publish")
    }

    private func handlePrimaryDockAction() {
        dismissKeyboard()
        if activeStage != .release {
            if let hint = activeValidationHint {
                errorMessage = hint
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                return
            }
            if let next = PPEditorWizardStage(rawValue: activeStage.rawValue + 1) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.85)) {
                    activeStage = reviewingCorrection == activeStage ? .release : next
                    errorMessage = nil
                }
            }
            return
        }
        saveMarketProduct()
    }

    // MARK: - Reusable UI Components

    @ViewBuilder
    private func decisionSurfaceCard<Content: View>(
        eyebrow: String,
        title: String,
        subtitle: String,
        symbol: String,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        if listingEditor {
            VStack(alignment: .leading, spacing: 14) {
                if activeStage == .identity {
                    PPCustomerFirstOutcome(description: customerOutcome)
                    Divider()
                    EditorSection { listingIdentity }.disabled(variantModel.blocksIdentityChanges)
                    listingVisibility.disabled(variantModel.blocksIdentityChanges)
                    Divider()
                    if isEditing {
                        stockSummary.accessibilityElement(children: .combine)
                    } else {
                        Button { dismissKeyboard(); activeStage = .pricing } label: { stockSummary }
                            .buttonStyle(.plain).disabled(mediaLoading)
                            .accessibilityHint(tr("تعديل الكمية الافتتاحية", "Edit opening stock"))
                    }
                } else {
                    if isEditing && activeStage == .specifications { itemContext }
                    Text(activeStage.stageTitle(ar: ar))
                        .font(PPFont.bold(25, relativeTo: .title2)).accessibilityAddTraits(.isHeader)
                    Text(subtitle).font(PPFont.regular(16)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Divider()
                EditorSection(content: content)
            }.frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(PPEditorPalette.crimsonSoft)
                            .frame(width: 46, height: 46)
                        Image(systemName: symbol)
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(PPEditorPalette.crimson)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(eyebrow)
                            .font(PPFont.bold(12, relativeTo: .caption))
                            .foregroundStyle(PPEditorPalette.crimson)
                        Text(title)
                            .font(PPFont.bold(20, relativeTo: .title3))
                            .foregroundStyle(PPEditorPalette.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(subtitle)
                            .font(PPFont.regular(13, relativeTo: .footnote))
                            .foregroundStyle(PPEditorPalette.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                EditorSection(content: content)
            }
            .padding(18)
            .background(PPEditorPalette.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(PPEditorPalette.hairline, lineWidth: 0.75)
            )
            .shadow(color: .black.opacity(0.03), radius: 10, x: 0, y: 4)
        }
    }

    private struct VideoPreview: Identifiable {
        let id = UUID()
        let player: AVPlayer
    }

    private var videoDurationText: String? {
        guard let duration = preparedVideo?.duration ?? (videos.first?["duration"] as? NSNumber)?.doubleValue,
              duration.isFinite, duration > 0, duration <= 3600 else { return nil }
        let seconds = Int(duration.rounded(.up))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private struct CatalogPhotos: View {
        let ar: Bool
        @Binding var cloudImageURLs: [String]
        @Binding var localImages: [PPMarketDraftPhoto]
        @Binding var selectedPhotoItems: [PhotosPickerItem]

        private var totalImageCount: Int { cloudImageURLs.count + localImages.count }
        private func tr(_ arabic: String, _ english: String) -> String { ar ? arabic : english }

        var body: some View {
            // Resolve copy on the main actor before PhotosPicker runs its label closure.
            let addPhotos = tr("إضافة صور", "Add Photos")
            let firstPhoto = tr("ابدأ بصورة واضحة للصنف", "Start with a clear product photo")
            let photoLimit = tr("يمكنك اختيار حتى 9 صور، وستصبح الصورة الأولى هي الرئيسية.", "You can pick up to 9 photos; the first becomes the primary image.")
            return VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("صور الكتالوج", "Catalog Photos"))
                            .font(PPFont.bold(16, relativeTo: .headline))
                            .foregroundStyle(PPEditorPalette.primaryText)
                        Text(ar ? "\(totalImageCount) من 9 صور" : "\(totalImageCount) of 9 photos")
                            .font(PPFont.regular(12, relativeTo: .caption))
                            .foregroundStyle(PPEditorPalette.secondaryText)
                    }

                    Spacer()

                    if totalImageCount < 9 {
                        PhotosPicker(
                            selection: $selectedPhotoItems,
                            maxSelectionCount: max(1, 9 - totalImageCount),
                            matching: .images
                        ) {
                            HStack(spacing: 6) {
                                Image(systemName: "photo.badge.plus")
                                    .font(.system(size: 13, weight: .semibold))
                                Text(addPhotos)
                                    .font(PPFont.bold(13, relativeTo: .caption))
                            }
                            .foregroundStyle(PPEditorPalette.crimson)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(PPEditorPalette.crimsonSoft, in: Capsule())
                        }
                    }
                }

                if totalImageCount == 0 {
                    PhotosPicker(
                        selection: $selectedPhotoItems,
                        maxSelectionCount: 9,
                        matching: .images
                    ) {
                        VStack(spacing: 8) {
                            ZStack {
                                Circle()
                                    .strokeBorder(PPEditorPalette.crimson, lineWidth: 1.8)
                                    .frame(width: 44, height: 44)
                                Image(systemName: "cube.fill")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(PPEditorPalette.crimson)
                            }
                            Text(firstPhoto)
                                .font(PPFont.bold(15, relativeTo: .subheadline))
                                .foregroundStyle(PPEditorPalette.crimson)
                            Text(photoLimit)
                                .font(PPFont.regular(12, relativeTo: .caption))
                                .foregroundStyle(PPEditorPalette.crimson.opacity(0.8))
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 26)
                        .padding(.horizontal, 14)
                        .background(PPEditorPalette.blushFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [6, 5]))
                                .foregroundStyle(PPEditorPalette.crimson.opacity(0.35))
                        )
                    }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(Array(cloudImageURLs.enumerated()), id: \.offset) { idx, urlStr in
                                photoThumbnailTile(isPrimary: idx == 0) {
                                    AsyncImage(url: URL(string: urlStr)) { phase in
                                        if case .success(let img) = phase {
                                            img.resizable().scaledToFill()
                                        } else {
                                            ProgressView().tint(PPEditorPalette.crimson)
                                        }
                                    }
                                } onRemove: {
                                    guard cloudImageURLs.indices.contains(idx), cloudImageURLs[idx] == urlStr else { return }
                                    cloudImageURLs.remove(at: idx)
                                }
                            }

                            ForEach(Array(localImages.enumerated()), id: \.element.id) { idx, photo in
                                let absoluteIdx = cloudImageURLs.count + idx
                                photoThumbnailTile(isPrimary: absoluteIdx == 0) {
                                    Image(uiImage: photo.image)
                                        .resizable()
                                        .scaledToFill()
                                } onRemove: {
                                    guard localImages.indices.contains(idx), localImages[idx].id == photo.id else { return }
                                    localImages.remove(at: idx)
                                }
                            }

                            if totalImageCount < 9 {
                                PhotosPicker(
                                    selection: $selectedPhotoItems,
                                    maxSelectionCount: max(1, 9 - totalImageCount),
                                    matching: .images
                                ) {
                                    VStack(spacing: 6) {
                                        Image(systemName: "plus")
                                            .font(.system(size: 22, weight: .semibold))
                                            .foregroundStyle(PPEditorPalette.crimson)
                                        Text(addPhotos)
                                            .font(PPFont.bold(12, relativeTo: .caption))
                                            .foregroundStyle(PPEditorPalette.crimson)
                                    }
                                    .frame(width: 132, height: 132)
                                    .background(PPEditorPalette.blushFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [6, 5]))
                                            .foregroundStyle(PPEditorPalette.crimson.opacity(0.35))
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }

        private func photoThumbnailTile<Img: View>(
            isPrimary: Bool,
            @ViewBuilder image: () -> Img,
            onRemove: @escaping () -> Void
        ) -> some View {
            ZStack(alignment: .topTrailing) {
                image()
                    .frame(width: 132, height: 132)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(isPrimary ? PPEditorPalette.crimson : PPEditorPalette.hairline, lineWidth: isPrimary ? 2 : 0.75)
                    )
                    .overlay(alignment: .bottomLeading) {
                        if isPrimary {
                            Text(tr("الصورة الرئيسية", "Primary Photo"))
                                .font(PPFont.bold(10, relativeTo: .caption2))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(PPEditorPalette.crimson, in: Capsule())
                                .padding(6)
                        }
                    }

                Button(action: onRemove) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(Color.black.opacity(0.68), in: Circle())
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("إزالة الصورة", "Remove photo"))
            }
        }
    }

    private struct CatalogVideoPicker: View {
        @Binding var selectedVideoItem: PhotosPickerItem?

        var body: some View {
            let addVideo = Language.get("MarketVideo_Add", alter: nil)
            let limit = Language.get("MarketVideo_Limit", alter: nil)
            PhotosPicker(selection: $selectedVideoItem, matching: .videos, preferredItemEncoding: .current) {
                VStack(spacing: 6) {
                    Image(systemName: "video.badge.plus")
                        .font(.system(size: 22, weight: .semibold))
                    Text(addVideo)
                        .font(PPFont.bold(13, relativeTo: .caption))
                    Text(limit)
                        .font(PPFont.regular(11, relativeTo: .caption2))
                        .foregroundStyle(PPEditorPalette.secondaryText)
                }
                .multilineTextAlignment(.center)
                .foregroundStyle(PPEditorPalette.crimson)
                .padding(10)
                .frame(minWidth: 132, minHeight: 120)
                .background(PPEditorPalette.blushFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(PPEditorPalette.crimson.opacity(0.35), style: StrokeStyle(lineWidth: 1.2, dash: [6, 5]))
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("market.editor.addVideo")
        }
    }

    private struct CatalogVideoSection: View {
        @Binding var selectedVideoItem: PhotosPickerItem?
        @Binding var preparedVideo: PPMarketCatalogVideo?
        @Binding var videos: [[String: Any]]
        @Binding var videoChanged: Bool
        @Binding var videoError: String?
        @Binding var videoPreview: VideoPreview?
        let videoDurationText: String?

        var body: some View {
            VStack(alignment: .leading, spacing: 8) {
                if selectedVideoItem != nil {
                    ProgressView(Language.get("MarketVideo_Preparing", alter: nil))
                        .font(PPFont.bold(13, relativeTo: .caption))
                        .tint(PPEditorPalette.crimson)
                        .frame(minWidth: 132, minHeight: 120)
                        .background(PPEditorPalette.control, in: RoundedRectangle(cornerRadius: 16))
                } else if preparedVideo != nil || !videos.isEmpty {
                    videoTile
                } else {
                    CatalogVideoPicker(selectedVideoItem: $selectedVideoItem)
                }
                if let videoError {
                    Label(videoError, systemImage: "exclamationmark.circle")
                        .font(PPFont.bold(13, relativeTo: .footnote))
                        .foregroundStyle(PPEditorPalette.error)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }

        private var videoTile: some View {
            ZStack(alignment: .topTrailing) {
                Button {
                    let remote = (videos.first?["url"] as? String).flatMap { URL(string: $0) }
                    guard let url = preparedVideo?.file.url ?? remote else {
                        videoError = PPMarketVideoError.preparation.message
                        return
                    }
                    videoPreview = VideoPreview(player: AVPlayer(url: url))
                } label: {
                    ZStack {
                        PPEditorPalette.control
                        if let preparedVideo, let image = UIImage(data: preparedVideo.poster) {
                            Image(uiImage: image).resizable().scaledToFill()
                        } else if let poster = videos.first?["thumbnail_url"] as? String,
                                  poster != (videos.first?["url"] as? String),
                                  let url = URL(string: poster), url.scheme == "https" {
                            AsyncImage(url: url) { image in
                                image.resizable().scaledToFill()
                            } placeholder: {
                                PPEditorPalette.control
                            }
                        }
                    }
                    .frame(width: 132, height: 120)
                    .clipped()
                    .overlay {
                        Image(systemName: "play.fill")
                            .font(.system(size: 15, weight: .bold))
                            .frame(width: 38, height: 38)
                            .background(Color.black.opacity(0.65), in: Circle())
                    }
                    .overlay(alignment: .bottomLeading) {
                        Text(videoDurationText ?? Language.get("MarketVideo_Label", alter: nil))
                            .font(PPFont.bold(12, relativeTo: .caption))
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Color.black.opacity(0.72), in: Capsule())
                            .padding(6)
                    }
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .accessibilityLabel(Language.get("MarketVideo_Preview", alter: nil))
                .accessibilityValue(videoDurationText ?? "")
                Button(role: .destructive) {
                    preparedVideo = nil
                    if !videos.isEmpty { videos.removeFirst() }
                    videoChanged = true
                    videoError = nil
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white, Color.black.opacity(0.75))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(Language.get("MarketVideo_Remove", alter: nil))
            }
            .buttonStyle(.plain)
        }
    }

    private func prepareVideo(_ selection: PhotosPickerItem) async {
        videoError = nil
        defer { if selectedVideoItem == selection { selectedVideoItem = nil } }
        do {
            guard let source = try await selection.loadTransferable(type: PPMarketVideoFile.self) else {
                throw PPMarketVideoError.preparation
            }
            try Task.checkCancellation()
            let clip = try await PPMarketCatalogVideo.prepare(source)
            try Task.checkCancellation()
            guard selectedVideoItem == selection, videos.isEmpty, !isSaving else { return }
            preparedVideo = clip
            videoChanged = true
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        } catch {
            guard !Task.isCancelled, selectedVideoItem == selection else { return }
            let message = ((error as? PPMarketVideoError) ?? .preparation).message
            videoError = message
            UIAccessibility.post(notification: .announcement, argument: message)
        }
    }

    private func bilingualSwitcher(isArabic: Binding<Bool>, arFilled: Bool, enFilled: Bool) -> some View {
        HStack(spacing: 4) {
            Button {
                isArabic.wrappedValue = true
            } label: {
                HStack(spacing: 4) {
                    Circle()
                        .fill(arFilled ? PPEditorPalette.success : PPEditorPalette.warning)
                        .frame(width: 6, height: 6)
                    Text("عربي")
                        .font(PPFont.bold(12, relativeTo: .caption))
                }
                .foregroundStyle(isArabic.wrappedValue ? PPEditorPalette.primaryText : PPEditorPalette.secondaryText)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .frame(minWidth: listingEditor ? 44 : nil, minHeight: listingEditor ? 44 : nil)
                .contentShape(Rectangle())
                .background(isArabic.wrappedValue ? PPEditorPalette.surface : Color.clear, in: Capsule())
            }
            .buttonStyle(.plain)

            Button {
                isArabic.wrappedValue = false
            } label: {
                HStack(spacing: 4) {
                    Circle()
                        .fill(enFilled ? PPEditorPalette.success : PPEditorPalette.warning)
                        .frame(width: 6, height: 6)
                    Text("EN")
                        .font(PPFont.bold(12, relativeTo: .caption))
                }
                .foregroundStyle(!isArabic.wrappedValue ? PPEditorPalette.primaryText : PPEditorPalette.secondaryText)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .frame(minWidth: listingEditor ? 44 : nil, minHeight: listingEditor ? 44 : nil)
                .contentShape(Rectangle())
                .background(!isArabic.wrappedValue ? PPEditorPalette.surface : Color.clear, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(3)
        .background(PPEditorPalette.control, in: Capsule())
    }

    private func taxonomySelectorRow(
        title: String,
        value: String,
        symbol: String,
        required: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(PPEditorPalette.crimsonSoft)
                        .frame(width: 44, height: 44)
                    Image(systemName: symbol)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(PPEditorPalette.crimson)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 3) {
                        Text(title)
                            .font(PPFont.regular(12, relativeTo: .caption))
                            .foregroundStyle(PPEditorPalette.secondaryText)
                        if required {
                            Text("*")
                                .font(PPFont.bold(12, relativeTo: .caption))
                                .foregroundStyle(PPEditorPalette.crimson)
                        }
                    }
                    Text(value)
                        .font(PPFont.bold(15, relativeTo: .subheadline))
                        .foregroundStyle(PPEditorPalette.primaryText)
                }

                Spacer()

                Image(systemName: "chevron.forward")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PPEditorPalette.secondaryText)
            }
            .padding(12)
            .background(PPEditorPalette.control.opacity(0.45), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(PPEditorPalette.hairline, lineWidth: 0.75)
            )
        }
        .buttonStyle(.plain)
    }

    private func conditionCard(
        selected: Bool,
        title: String,
        subtitle: String,
        symbol: String,
        accent: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(selected ? accent.opacity(0.18) : PPEditorPalette.control)
                        .frame(width: 40, height: 40)
                    Image(systemName: symbol)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(selected ? accent : PPEditorPalette.secondaryText)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(title)
                            .font(PPFont.bold(15, relativeTo: .subheadline))
                            .foregroundStyle(PPEditorPalette.primaryText)
                        if selected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(accent)
                        }
                    }
                    Text(subtitle)
                        .font(PPFont.regular(11, relativeTo: .caption2))
                        .foregroundStyle(PPEditorPalette.secondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(
                selected ? accent.opacity(0.08) : PPEditorPalette.surface,
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(selected ? accent.opacity(0.55) : PPEditorPalette.hairline, lineWidth: selected ? 1.4 : 0.75)
            )
        }
        .buttonStyle(.plain)
    }

    private func labeledNumericContainer<Field: View>(
        title: String,
        required: Bool = false,
        @ViewBuilder field: () -> Field
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 3) {
                Text(title)
                    .font(PPFont.bold(13, relativeTo: .caption))
                    .foregroundStyle(PPEditorPalette.primaryText)
                if required {
                    Text("*")
                        .font(PPFont.bold(13, relativeTo: .caption))
                        .foregroundStyle(PPEditorPalette.crimson)
                }
            }
            field()
                .environment(\.layoutDirection, .leftToRight)
                .padding(.horizontal, 14)
                .padding(.vertical, 13)
                .background(PPEditorPalette.control.opacity(0.65), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(PPEditorPalette.hairline, lineWidth: 0.75)
                )
        }
    }

    private func labeledNumericField(
        title: String,
        placeholder: String,
        text: Binding<String>,
        required: Bool = false
    ) -> some View {
        labeledNumericContainer(title: title, required: required) {
            PPMarketNumericField(placeholder: placeholder, text: text, accessibilityName: title)
        }
    }

    private func reviewRow(symbol: String, title: String, value: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(PPEditorPalette.crimson)
                .frame(width: 22)
            Text(title)
                .font(PPFont.regular(13, relativeTo: .caption))
                .foregroundStyle(PPEditorPalette.secondaryText)
            Spacer()
            Text(value)
                .font(PPFont.bold(13, relativeTo: .caption))
                .foregroundStyle(PPEditorPalette.primaryText)
                .lineLimit(1)
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(PPEditorPalette.error)
            Text(message)
                .font(PPFont.bold(13, relativeTo: .footnote))
                .foregroundStyle(PPEditorPalette.primaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button { errorMessage = nil } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(PPEditorPalette.secondaryText)
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(PPEditorPalette.error.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(PPEditorPalette.error.opacity(0.25), lineWidth: 0.75))
    }

    private var saveProgress: some View {
        let status = savingStatusMessage.isEmpty ? marketText("MarketPhoto_Saving") : savingStatusMessage
        return reviewLayout {
            ProgressView().tint(PPMarketStyle.accent).accessibilityHidden(true)
            Text(verbatim: status)
                .font(PPFont.bold(18, relativeTo: .headline))
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 56)
        .background(PPMarketStyle.inset, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 22).padding(.vertical, 10).frame(maxWidth: 700)
        .frame(maxWidth: .infinity).background(PPMarketStyle.paper)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("pro.market.review.saving")
        .onChange(of: status, initial: true) { _, value in
            UIAccessibility.post(notification: .announcement, argument: value)
        }
    }

    // MARK: - Picker Sheets

    private var speciesPickerSheet: some View {
        NavigationView {
            List(speciesItems) { item in
                Button {
                    selectedSpeciesID = item.id
                    selectedSpeciesName = item.titleAr
                    selectedSubCategoryID = 0
                    selectedSubCategoryName = ""
                    showSpeciesPicker = false
                } label: {
                    HStack {
                        Text(item.localizedTitle)
                            .font(PPFont.bold(16, relativeTo: .body))
                            .foregroundStyle(PPEditorPalette.primaryText)
                        Spacer()
                        if selectedSpeciesID == item.id {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(PPEditorPalette.crimson)
                        }
                    }
                }
            }
            .navigationTitle(tr("الحيوانات المعنية", "Target Animals"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("إغلاق", "Close")) { showSpeciesPicker = false }
                }
            }
        }
    }

    private var breedPickerSheet: some View {
        NavigationView {
            List {
                Button {
                    selectedSubCategoryID = 0
                    selectedSubCategoryName = ""
                    showBreedPicker = false
                } label: {
                    HStack {
                        Text(tr("جميع التصنيفات الفرعية", "All Subcategories"))
                            .font(PPFont.bold(15, relativeTo: .body))
                            .foregroundStyle(PPEditorPalette.primaryText)
                        Spacer()
                        if selectedSubCategoryID == 0 {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(PPEditorPalette.crimson)
                        }
                    }
                }
            }
            .navigationTitle(tr("السلالة (اختياري)", "Breed (Optional)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("إغلاق", "Close")) { showBreedPicker = false }
                }
            }
        }
    }

    private var categoryPickerSheet: some View {
        NavigationView {
            List(PPAccessoryCategoryOption.defaults) { option in
                Button {
                    selectedCategoryOption = option
                    accessKindType = option.kindType
                    showCategoryPicker = false
                } label: {
                    HStack {
                        Text(option.localizedTitle)
                            .font(PPFont.bold(16, relativeTo: .body))
                            .foregroundStyle(PPEditorPalette.primaryText)
                        Spacer()
                        if selectedCategoryOption.id == option.id {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(PPEditorPalette.crimson)
                        }
                    }
                }
            }
            .navigationTitle(tr("تصنيف الإكسسوار", "Accessory Category"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("إغلاق", "Close")) { showCategoryPicker = false }
                }
            }
        }
    }

    private var stageJumpOverviewSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("مراحل إضافة الصنف", "Product Wizard Steps"))
                .font(PPFont.bold(18, relativeTo: .headline))
                .foregroundStyle(PPEditorPalette.primaryText)

            ForEach(PPEditorWizardStage.allCases) { stage in
                let isCurrent = activeStage == stage
                let isDone = isStageComplete(stage)
                Button {
                    if stage != activeStage { errorMessage = nil }
                    activeStage = stage
                    showStageJumpSheet = false
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: isDone ? "checkmark.circle.fill" : stage.pillSymbol)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(isCurrent ? PPEditorPalette.crimson : (isDone ? PPEditorPalette.success : PPEditorPalette.secondaryText))
                            .frame(width: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(stage.stageTitle(ar: ar))
                                .font(PPFont.bold(15, relativeTo: .subheadline))
                                .foregroundStyle(PPEditorPalette.primaryText)
                            Text(stage.stageSubtitle(ar: ar))
                                .font(PPFont.regular(12, relativeTo: .caption))
                                .foregroundStyle(PPEditorPalette.secondaryText)
                        }
                        Spacer()
                        if isCurrent {
                            Text(tr("الحالية", "Current"))
                                .font(PPFont.bold(11, relativeTo: .caption2))
                                .foregroundStyle(PPEditorPalette.crimson)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(PPEditorPalette.crimsonSoft, in: Capsule())
                        }
                    }
                    .padding(12)
                    .background(PPEditorPalette.control, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
    }

    // MARK: - Helpers, Seed Data, Variant Studio & Save Pipeline

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func loadPickedPhotos(_ items: [PhotosPickerItem]) async {
        var added: [PPMarketDraftPhoto] = []
        for item in items.prefix(max(0, 9 - totalImageCount)) {
            guard !Task.isCancelled else { return }
            if let data = try? await item.loadTransferable(type: Data.self),
               let jpeg = await PPMarketDraftPhoto.prepare(data), let image = UIImage(data: jpeg) {
                added.append(PPMarketDraftPhoto(image: image, jpeg: jpeg))
            }
        }
        guard !Task.isCancelled, selectedPhotoItems == items else { return }
        selectedPhotoItems = []
        guard (try? mediaScope.check()) != nil else {
            errorMessage = PPMarketVideoError.scopeChanged.message
            return
        }
        photoReadFailed = added.count < items.count
        localImages.append(contentsOf: added)
    }

    private func loadLiveSpeciesCatalog() {
        guard !isLoadingSpeciesCatalog else { return }
        isLoadingSpeciesCatalog = true
        Firestore.firestore()
            .collection("MainKindsCollection")
            .order(by: "sortingKey", descending: false)
            .getDocuments(source: .server) { snapshot, _ in
                DispatchQueue.main.async {
                    self.isLoadingSpeciesCatalog = false
                    let parsed: [PPMarketSpeciesItem] = (snapshot?.documents ?? []).compactMap { doc in
                        let data = doc.data()
                        let rawID = (data["ID"] as? NSNumber) ?? (data["id"] as? NSNumber)
                        let id = rawID?.intValue ?? Int(data["ID"] as? String ?? "") ?? Int(doc.documentID) ?? 0
                        guard id > 0 else { return nil }
                        let titleAr = (data["KindNameAr"] as? String ?? data["nameAr"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        let titleEn = (data["KindNameEn"] as? String ?? data["nameEn"] as? String ?? titleAr).trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !titleAr.isEmpty || !titleEn.isEmpty else { return nil }
                        let icon = (data["emoji"] as? String) ?? "🐾"
                        return PPMarketSpeciesItem(id: id, emoji: icon, titleAr: titleAr.isEmpty ? titleEn : titleAr, titleEn: titleEn.isEmpty ? titleAr : titleEn)
                    }
                    if !parsed.isEmpty {
                        self.liveSpeciesCatalog = parsed
                        // A taxonomy refresh must not turn a saved identity into an
                        // unsaved draft or replace a previously selected species.
                        if !(self.isEditing && self.listingEditor),
                           !parsed.contains(where: { $0.id == self.selectedSpeciesID }), let first = parsed.first {
                            self.selectedSpeciesID = first.id
                            self.selectedSpeciesName = first.titleAr
                        }
                    }
                }
            }
    }

    private func seedFormFromItem() {
        accessKindType = initialAccessKindType > 0 ? initialAccessKindType : 1
        if let match = PPAccessoryCategoryOption.defaults.first(where: { $0.kindType == accessKindType }) {
            selectedCategoryOption = match
        }

        guard let item = itemToEdit else { return }
        nameAr = item.name
        nameEn = item.nameEn ?? ""
        descAr = item.desc
        descEn = item.descEn ?? ""
        barcode = item.barcode ?? ""
        sku = item.sku ?? ""
        cloudImageURLs = item.imageURLsArray.filter { !$0.isEmpty }
        videos = item.imageMeta.filter { $0["media_type"] as? String == "video" }
        isNewCondition = item.hasCondition ? item.isNew : true
        selectedSpeciesID = item.petMainCategoryID > 0 ? Int(item.petMainCategoryID) : 1
        selectedSpeciesName = item.petMainCategoryName ?? "الكلاب"
        selectedSubCategoryID = Int(item.petSubCategoryID)
        accessKindType = item.accessKindType > 0 ? Int(item.accessKindType) : 1
        if let match = PPAccessoryCategoryOption.defaults.first(where: { $0.kindType == accessKindType }) {
            selectedCategoryOption = match
        }
        priceString = item.price > 0 ? String(format: "%.2f", item.price) : ""
        let costVal = item.costPrice?.doubleValue ?? 0
        costPriceString = costVal > 0 ? String(format: "%.2f", costVal) : ""
        let dpVal = item.discountPercent?.doubleValue ?? 0
        let daVal = item.discountAmount?.doubleValue ?? 0
        fixedDiscount = dpVal <= 0 && daVal > 0
        inactiveDiscount = ""
        if dpVal > 0 {
            discountPercentString = String(format: "%.2f", dpVal)
        } else if daVal > 0 {
            discountAmountString = String(format: "%.2f", daVal)
        }
        wholesaleEnabled = false
        wholesalePriceString = ""
        quantity = max(0, Int(item.quantity))
        showInAppMarket = item.showInAppMarket
        initialCatalogInputs = catalogInputs
    }

    private func catalogMetadata(for photos: [String]) -> [[String: Any]] {
        let originals = itemToEdit?.imageMeta ?? []
        let images = photos.map { url -> [String: Any] in
            var record = originals.first { $0["url"] as? String == url && $0["media_type"] as? String != "video" } ?? [:]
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

    private func saveMarketProduct() {
        guard !isSaving, !mediaLoading, !variantModel.blocksIdentityChanges, unconfirmedProductID == nil else { return }
        dismissKeyboard()

        let trimmedAr = nameAr.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedEn = nameEn.trimmingCharacters(in: .whitespacesAndNewlines)
        let primaryName = !trimmedAr.isEmpty ? trimmedAr : trimmedEn
        guard !primaryName.isEmpty else {
            errorMessage = tr("يرجى إدخال اسم الصنف قبل الحفظ.", "Please enter the item name before saving.")
            activeStage = .identity
            return
        }

        let basePrice = parsedBasePrice
        guard basePrice.isFinite, basePrice > 0 else {
            errorMessage = tr("يرجى إدخال السعر الأساسي للصنف.", "Please enter a valid base price.")
            activeStage = .pricing
            return
        }

        if let warning = editPriceWarning {
            errorMessage = warning
            activeStage = .pricing
            return
        }
        // A price-only change must not re-publish an item or replace unrelated listing metadata.
        let pricingOnly = opensAtPricing && isEditing && initialCatalogInputs == catalogInputs
            && localImages.isEmpty && !videoChanged
        isSaving = true
        errorMessage = nil
        failedPhotoTitle = nil
        savingStatusMessage = marketText("MarketPhoto_Preparing")

        Task {
            do {
                try mediaScope.check()
                let videoCount = preparedVideo != nil ? 1 : videos.count
                guard totalImageCount + videoCount <= 12 else { throw PPMarketVideoError.mediaLimit }
                var finalURLs = cloudImageURLs
                if !localImages.isEmpty {
                    let uploaded = try await uploadDraftPhotos()
                    try mediaScope.check()
                    // Compose only the outgoing payload. Keep the selected cover and preview
                    // in the draft if video upload or the catalog command fails later.
                    if localCover, let cover = uploaded.first {
                        finalURLs.insert(cover, at: 0)
                        finalURLs.append(contentsOf: uploaded.dropFirst())
                    } else {
                        finalURLs.append(contentsOf: uploaded)
                    }
                }
                if let preparedVideo, videos.isEmpty {
                    savingStatusMessage = Language.get("MarketVideo_Uploading", alter: nil)
                    let uploadedVideo = try await mediaScope.upload(preparedVideo)
                    videos = [uploadedVideo]
                }

                let dp = parsedDiscountPercent
                let da = dp > 0 ? 0 : parsedDiscountAmount
                let hasOffer = dp > 0 || da > 0
                let cp = PPEditorNumericParser.parse(costPriceString) ?? 0

                var fields: [String: Any] = [
                    "condition": isNewCondition ? 1 : 2,
                    "isNew": isNewCondition,
                    "name": primaryName,
                    "nameEn": trimmedEn,
                    "desc": descAr,
                    "descEn": descEn,
                    "price": basePrice,
                    "finalPrice": computedFinalPrice,
                    "quantity": max(0, quantity),
                    "petMainCategoryID": selectedSpeciesID,
                    "petMainCategoryName": selectedSpeciesDisplay,
                    "petSubCategoryID": selectedSubCategoryID,
                    "accessKindType": accessKindType,
                    "hasOffer": hasOffer,
                    "imageURLsArray": finalURLs,
                    "discountPercent": dp,
                    "discountAmount": da,
                    "showInAppMarket": showInAppMarket
                ]
                // Both callables accept mixed media in imageMeta. The older
                // imageURLsArray projection must never contain the MP4 or poster.
                if videoChanged || !videos.isEmpty || finalURLs != (itemToEdit?.imageURLsArray ?? []) {
                    fields["imageMeta"] = catalogMetadata(for: finalURLs)
                }

                if !sku.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    fields["sku"] = sku.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                if !barcode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    fields["barcode"] = barcode.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                if cp > 0 {
                    fields["costPrice"] = cp
                }

                // Physical specs mapping
                if let specMode = selectedPhysicalSpec {
                    switch specMode {
                    case .dimensions:
                        let w = PPEditorNumericParser.normalize(dimensionWidth)
                        let h = PPEditorNumericParser.normalize(dimensionHeight)
                        if !w.isEmpty || !h.isEmpty {
                            fields["size"] = "\(w)×\(h) cm"
                        }
                    case .size:
                        let sz = sizeValue.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !sz.isEmpty { fields["size"] = sz }
                    case .weight:
                        if let wt = PPEditorNumericParser.parse(weightValue), wt > 0 {
                            fields["weight"] = wt
                            fields["weightUnit"] = weightUnit
                        }
                    }
                }

                savingStatusMessage = marketText("MarketPhoto_Saving")

                try mediaScope.check()
                let savedID: String
                if let existing = itemToEdit, !existing.itemID.isEmpty {
                    let existingID = existing.itemID
                    savedID = existingID
                    fields.removeValue(forKey: "quantity")
                    if pricingOnly {
                        let pricingKeys: Set<String> = ["price", "finalPrice", "hasOffer", "discountPercent",
                                                        "discountAmount", "costPrice"]
                        fields = fields.filter { pricingKeys.contains($0.key) }
                    }
                    fields["expectedRevision"] = existing.revision
                    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                        PPProviderMarketplaceManager.shared().updateMarketItem(existingID, fields: fields) { success, msg, err in
                            if success {
                                continuation.resume()
                            } else {
                                continuation.resume(throwing: err ?? NSError(domain: "PPMarket", code: 500, userInfo: [NSLocalizedDescriptionKey: msg ?? Language.get("Market_ItemSaveFailed", alter: nil)]))
                            }
                        }
                    }
                } else {
                    fields["branchId"] = inventoryBranchID
                    fields["commandId"] = creationCommandID
                    savedID = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
                        PPProviderMarketplaceManager.shared().createMarketItem(fields) { success, itemID, msg, err in
                            if success, let itemID, !itemID.isEmpty {
                                continuation.resume(returning: itemID)
                            } else {
                                continuation.resume(throwing: err ?? NSError(domain: "PPMarket", code: 500, userInfo: [NSLocalizedDescriptionKey: msg ?? Language.get("Market_ItemSaveFailed", alter: nil)]))
                            }
                        }
                    }
                }

                await finishSave(productID: savedID)
            } catch {
                await MainActor.run {
                    self.isSaving = false
                    self.retryingListing = true
                    self.errorMessage = (error as? PPMarketPhotoFailure)?.message
                        ?? (error as? PPMarketVideoError)?.message ?? error.localizedDescription
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                }
            }
        }
    }

    private func finishSave(productID: String) async {
        if videoChanged {
            savingStatusMessage = Language.get("MarketVideo_Checking", alter: nil)
            guard await mediaScope.confirms(productID: productID, videos: videos) else {
                // The command succeeded. Retry only its readback, never the write.
                unconfirmedProductID = productID
                isSaving = false
                showVideoCheck = true
                return
            }
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        PPToast.toast(tr("تم حفظ الصنف بنجاح", "Item saved successfully"), style: .success, haptic: true, duration: 2.0)
        onSaved()
        if (variantsAfterSave || lotsAfterSave) && listingEditor {
            do {
                try mediaScope.check()
                let saved = try await PPAccessoryVariantService.shared.loadProduct(productId: productID)
                try mediaScope.check()
                guard saved.accessoryID == productID, saved.ownerID == inventoryOwner,
                      saved.branchID == inventoryBranchID else { throw PPMarketVideoError.scopeChanged }
                let opened = variantsAfterSave ? presentVariants(saved, true) : presentLots(saved, true)
                guard opened else { throw PPMarketVideoError.scopeChanged }
                return
            } catch {
                // The write already succeeded. Never send it again to recover a read.
                let message = variantsAfterSave
                    ? tr("تم الحفظ. افتح خيارات الصنف من المخزون.", "Saved. Open Manage variants from inventory.")
                    : Language.get("ProInventory_LotsSavedFallback", alter: nil)
                PPToast.toast(message, style: .warning, haptic: false, duration: 4)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { onDismiss() }
    }

    /// Keep the draft intact until every selected image has a confirmed HTTPS URL.
    /// Only the pending operation is retried. Catalog writes are outside this loop.
    private func uploadDraftPhotos() async throws -> [String] {
        var refreshedSession = false
        var urls: [String] = []
        for index in localImages.indices {
            let photo = localImages[index]
            // Use the same position as the gallery, including any existing photos.
            let position = String(cloudImageURLs.count + index + 1)
            let total = String(totalImageCount)
            while true {
                try mediaScope.check()
                if case let .ready(url) = localImages[index].transfer {
                    urls.append(url)
                    break
                }
                guard let storage = PPProSessionCoordinator.shared().activeStorage() else {
                    throw PPMarketVideoError.scopeChanged
                }
                let object = storage.reference().child("marketplace_items/\(inventoryOwner)/images/\(photo.id.uuidString).jpg")
                var retrievingLink = false
                do {
                    if case .pending = localImages[index].transfer {
                        savingStatusMessage = String(format: marketText("MarketPhoto_Uploading"), position, total)
                        let metadata = StorageMetadata()
                        metadata.contentType = "image/jpeg"
                        metadata.customMetadata = ["uploaded_by": inventoryOwner, "media_type": "marketplace_product"]
                        _ = try await object.putDataAsync(photo.jpeg, metadata: metadata)
                        try mediaScope.check()
                        localImages[index].transfer = .stored
                    }
                    retrievingLink = true
                    savingStatusMessage = String(format: marketText("MarketPhoto_Confirming"), position, total)
                    let url = try await object.downloadURL()
                    try mediaScope.check()
                    guard url.scheme == "https", url.host?.isEmpty == false else { throw PPMarketPhotoFailure.link }
                    localImages[index].transfer = .ready(url.absoluteString)
                    urls.append(url.absoluteString)
                    break
                } catch {
                    try mediaScope.check()
                    let failure = PPMarketPhotoFailure.classify(error, retrievingLink: retrievingLink)
                    #if DEBUG
                    let stage = retrievingLink ? "link" : "upload"
                    let code = (error as NSError).code
                    print("[PPItemEditor] photo stage=\(stage) code=\(code) reason=\(failure) refreshed=\(refreshedSession)")
                    #endif
                    // Refresh Auth and App Check together on the active account only.
                    // A second rejection ends the attempt without switching paths or users.
                    if !refreshedSession && (failure == .authentication || failure == .denied) {
                        refreshedSession = true
                        savingStatusMessage = marketText("MarketPhoto_CheckingSession")
                        let refreshed: Bool = await withCheckedContinuation { continuation in
                            PPProviderApplicationManager.shared().refreshActiveAuthSession { success in
                                continuation.resume(returning: success)
                            }
                        }
                        try mediaScope.check()
                        if refreshed { continue }
                    }
                    if failure == .missing { localImages[index].transfer = .pending }
                    failedPhotoTitle = String(format: marketText("MarketPhoto_NotSaved"), position, total)
                    throw failure
                }
            }
        }
        return urls
    }
}

// MARK: - Objective-C Hosting Bridge (100% Backward Compatible)

@objc(PPProviderMarketItemStudioHostingController)
public final class PPProviderMarketItemStudioHostingController: UIViewController {
    private let itemToEdit: PPProviderMarketItem?
    private let initialAccessKindType: NSInteger
    private let onDismissHandler: (() -> Void)?
    private let onSavedHandler: (() -> Void)?
    private var hostingController: UIHostingController<PPProviderMarketItemStudioScreen>?
    @objc public var inventoryBranch: PPMarketplaceBranch?
    @objc public var opensAtPricing = false

    @objc public init(
        marketItem: PPProviderMarketItem? = nil,
        initialAccessKindType: NSInteger = 1,
        onDismiss: (() -> Void)? = nil,
        onSaved: (() -> Void)? = nil
    ) {
        self.itemToEdit = marketItem
        self.initialAccessKindType = initialAccessKindType
        self.onDismissHandler = onDismiss
        self.onSavedHandler = onSaved
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // A stock or variant command changes the item's revision. Never resume a stale editor.
    private func closeAfterTool(afterSave: Bool, committed: Bool) {
        guard afterSave || committed else { return }
        if let nav = navigationController, nav.topViewController !== parent && nav.topViewController !== self { return }
        if committed { onSavedHandler?() }
        if let dismiss = onDismissHandler { dismiss() }
        else if let nav = navigationController { nav.popViewController(animated: true) }
        else { dismiss(animated: true) }
    }

    private func presentLots(for product: PetAccessory, branchTitle: String, afterSave: Bool) -> Bool {
        guard viewIfLoaded?.window != nil, presentedViewController == nil,
              parent?.presentedViewController == nil, !product.accessoryID.isEmpty,
              let branchID = product.branchID, !branchID.isEmpty,
              branchID == PPProviderMarketplaceManager.shared().activeInventoryBranchID,
              product.ownerID == PPProSessionCoordinator.shared().activeUID,
              !product.isArchived, [1, 2, 4].contains(product.accessKindType.rawValue),
              product.inventoryTrackingPolicy?.lowercased() != "unit",
              PPAccessoryVariantService.shared.canManageVariants else { return false }
        let english = product.nameEn ?? ""
        let names = Language.isRTL() ? [product.name, english] : [english, product.name]
        var title = names.first(where: { !$0.isEmpty }) ?? product.accessoryID
        if let item = itemToEdit, item.itemID == product.accessoryID, !item.variantOptionLabel.isEmpty {
            title += " · " + item.variantOptionLabel
        }
        var committed = false
        let controller = PPInventoryLotsController(
            productID: product.accessoryID, branchID: branchID, title: title,
            branchName: branchTitle.isEmpty ? branchID : branchTitle,
            onChange: { committed = true }
        )
        controller.marketPresentation = itemToEdit != nil
        controller.marketPhotoURL = PetAccessory.firstImageURL(for: product)
        controller.onClose = { [weak self] in
            self?.closeAfterTool(afterSave: afterSave, committed: committed)
        }
        controller.modalPresentationStyle = .pageSheet
        controller.sheetPresentationController?.detents = [.large()]
        controller.sheetPresentationController?.prefersGrabberVisible = true
        present(controller, animated: true)
        return true
    }

    private func presentVariants(for product: PetAccessory, afterSave: Bool) -> Bool {
        guard viewIfLoaded?.window != nil, presentedViewController == nil,
              parent?.presentedViewController == nil, !product.accessoryID.isEmpty,
              !product.isArchived, product.accessKindType.rawValue != 3,
              PPAccessoryVariantService.shared.canManageVariants else { return false }
        let studio = PPAccessoryVariantStudioHostController(accessory: product)
        studio.pharmacyPresentation = product.accessKindType.rawValue == 4
        studio.marketPresentation = itemToEdit != nil && !studio.pharmacyPresentation
        studio.pharmacyBranchDisplayName = inventoryBranch?.displayName()
        var committed = false
        studio.onInventoryReloadRequired = { committed = true }
        studio.onSaved = { updated in
            guard updated.accessoryID == product.accessoryID, updated.ownerID == product.ownerID,
                  updated.branchID == product.branchID else { return }
            committed = true
        }
        studio.onStudioClosed = { [weak self] in
            self?.closeAfterTool(afterSave: afterSave, committed: committed)
        }
        let nav = UINavigationController(rootViewController: studio)
        nav.modalPresentationStyle = .pageSheet
        nav.sheetPresentationController?.detents = [.large()]
        nav.sheetPresentationController?.prefersGrabberVisible = true
        present(nav, animated: true)
        return true
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = UIColor.systemGroupedBackground

        let branchID = self.itemToEdit?.inventoryBranchID ?? PPProviderMarketplaceManager.shared().activeInventoryBranchID ?? ""
        let matchingBranch = inventoryBranch?.branchID == branchID && !branchID.isEmpty ? inventoryBranch : nil
        let branchTitle = [matchingBranch?.nameAr, matchingBranch?.nameEn].contains { !($0 ?? "").isEmpty }
            ? matchingBranch?.displayName() : nil
        let studioView = PPProviderMarketItemStudioScreen(
            initialItem: self.itemToEdit,
            opensAtPricing: opensAtPricing,
            initialAccessKindType: Int(self.initialAccessKindType),
            inventoryBranchID: branchID,
            inventoryBranchTitle: branchTitle ?? "",
            inventoryOwner: PPProSessionCoordinator.shared().activeUID ?? "",
            inventoryGeneration: PPProSessionCoordinator.shared().sessionGeneration,
            onDismiss: { [weak self] in
                if let handler = self?.onDismissHandler {
                    handler()
                } else if let nav = self?.navigationController {
                    nav.popViewController(animated: true)
                } else {
                    self?.dismiss(animated: true, completion: nil)
                }
            },
            onSaved: { [weak self] in
                self?.onSavedHandler?()
            },
            presentVariants: { [weak self] product, afterSave in
                self?.presentVariants(for: product, afterSave: afterSave) ?? false
            },
            presentLots: { [weak self] product, afterSave in
                self?.presentLots(for: product, branchTitle: branchTitle ?? "", afterSave: afterSave) ?? false
            }
        )

        let host = UIHostingController(rootView: studioView)
        self.hostingController = host

        self.addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        self.view.addSubview(host.view)

        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: self.view.topAnchor),
            host.view.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
            host.view.bottomAnchor.constraint(equalTo: self.view.bottomAnchor)
        ])

        host.didMove(toParent: self)
    }
}

// MARK: - Legacy Compatibility Stubs

@objc(PPItemEditorHeroSnapshot)
public final class PPItemEditorHeroSnapshot: NSObject {
    @objc public let isCreate: Bool
    @objc public let title: String
    @objc public let subtitle: String
    @objc public let itemName: String
    @objc public let categoryName: String
    @objc public let primaryImageURL: String?
    @objc public let primaryImage: UIImage?
    @objc public let imageCount: Int
    @objc public let allImageURLs: [String]
    @objc public let allSelectedImages: [UIImage]
    @objc public let isPublished: Bool
    @objc public let isAvailable: Bool
    @objc public let completionProgress: Double
    @objc public let stateIndex: Int
    @objc public let errorMessage: String?

    @objc public init(
        isCreate: Bool,
        title: String,
        subtitle: String,
        itemName: String,
        categoryName: String,
        primaryImageURL: String?,
        primaryImage: UIImage?,
        imageCount: Int,
        allImageURLs: [String],
        allSelectedImages: [UIImage],
        isPublished: Bool,
        isAvailable: Bool,
        completionProgress: Double,
        stateIndex: Int,
        errorMessage: String?
    ) {
        self.isCreate = isCreate
        self.title = title
        self.subtitle = subtitle
        self.itemName = itemName
        self.categoryName = categoryName
        self.primaryImageURL = primaryImageURL
        self.primaryImage = primaryImage
        self.imageCount = imageCount
        self.allImageURLs = allImageURLs
        self.allSelectedImages = allSelectedImages
        self.isPublished = isPublished
        self.isAvailable = isAvailable
        self.completionProgress = completionProgress
        self.stateIndex = stateIndex
        self.errorMessage = errorMessage
        super.init()
    }
}

@objc(PPItemEditorHeroHostView)
public final class PPItemEditorHeroHostView: UIView {
    @objc public var onPickImage: (() -> Void)?
    @objc public var onRemoveImageAtIndex: ((NSInteger) -> Void)?
    @objc public var onRetry: (() -> Void)?

    @objc public init(snapshot: PPItemEditorHeroSnapshot) {
        super.init(frame: .zero)
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc public func updateSnapshot(_ snapshot: PPItemEditorHeroSnapshot) {}
}
