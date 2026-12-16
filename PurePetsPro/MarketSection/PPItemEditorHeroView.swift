//
//  PPItemEditorHeroView.swift
//  PurePetsPro
//
//  First-Principles Invention: Category-Defining Marketplace Product Studio (SwiftyMax NextGen V9).
//  Reinvented from absolute first principles in SwiftUI separately for iPhone & iPad:
//  - Live 1:1 Holographic Customer Storefront Simulator (mirrors Qatar consumer app)
//  - Multi-Angle Visual Media Studio (5-slot filmstrip with primary cover halo & completion ring)
//  - High-Contrast Bilingual Identity Deck (Arabic Primary 🇶🇦 / English Secondary 🇬🇧)
//  - Intelligent Description Workshop with smart creative snippet injection
//  - Real-time Pricing & Promotional Economics Engine (QAR calculations & discount preview)
//  - Tactile Inventory Stock Stepper with rapid multiplier chips
//  - Animal Species & Category Horizon (Dogs, Cats, Birds, Small Pets, Aquatic, Horses)
//  - Variant Matrix Studio Doorway (Multi-axis combinations & PPAccessoryVariantStudioHostController)
//  - Storefront Catalog Visibility & Delivery Radar
//  - Full RTL/LTR localization, Dynamic Type, accessibility traits, and reduce-motion resilience.
//

import SwiftUI
import UIKit
import PhotosUI
import FirebaseStorage
import FirebaseAuth
import FirebaseFirestore

// MARK: - Species Catalog Item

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

// MARK: - Enums for Form Options

public enum PPProductAccessKind: Int, CaseIterable, Identifiable {
    case accessory = 1
    case food = 2

    public var id: Int { rawValue }

    public var titleAr: String {
        switch self {
        case .accessory: return "مستلزمات وإكسسوارات"
        case .food: return "أطعمة وتغذية علاجية"
        }
    }

    public var titleEn: String {
        switch self {
        case .accessory: return "Accessories & Gear"
        case .food: return "Food & Nutrition"
        }
    }

    public var localizedTitle: String {
        Language.isRTL() ? titleAr : titleEn
    }

    public var symbol: String {
        switch self {
        case .accessory: return "bag.fill"
        case .food: return "fork.knife"
        }
    }
}

public enum PPDiscountType: String, CaseIterable, Identifiable {
    case percent = "percent"
    case fixed = "fixed"

    public var id: String { rawValue }

    public var titleAr: String {
        switch self {
        case .percent: return "نسبة مئوية (%)"
        case .fixed: return "خصم نقدي (ر.ق)"
        }
    }

    public var titleEn: String {
        switch self {
        case .percent: return "Percentage (%)"
        case .fixed: return "Fixed (QAR)"
        }
    }

    public var localizedTitle: String {
        Language.isRTL() ? titleAr : titleEn
    }
}

// MARK: - Live native numeric entry
// Numeric strings remain raw while editing. Parsing is separate from the text
// renderer, so a partial decimal, selection, or Arabic digit never resets focus.
private enum PPMarketNumericInput {
    static func parse(_ input: String) -> Double? {
        let arabic = Array("٠١٢٣٤٥٦٧٨٩")
        let persian = Array("۰۱۲۳۴۵۶۷۸۹")
        let value = String(input.trimmingCharacters(in: .whitespacesAndNewlines).map { character -> Character in
            if let index = arabic.firstIndex(of: character) { return Character(String(index)) }
            if let index = persian.firstIndex(of: character) { return Character(String(index)) }
            if character == "٫" || character == "," { return "." }
            return character
        })
        guard !value.isEmpty,
              value.allSatisfy({ "0123456789.".contains($0) }),
              let number = Double(value), number.isFinite else { return nil }
        return number
    }
}

private struct PPMarketNumericField: UIViewRepresentable {
    let placeholder: String
    @Binding var text: String
    let accessibilityName: String
    var fontSize: CGFloat = 17
    var bold: Bool = true
    @Environment(\.isEnabled) private var isEnabled

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeUIView(context: Context) -> UITextField {
        PPBrandFont.registerIfNeeded()
        let field = UITextField(frame: .zero)
        field.keyboardType = .decimalPad
        field.semanticContentAttribute = .forceLeftToRight
        field.textAlignment = .left
        field.borderStyle = .none
        field.backgroundColor = .clear
        field.textColor = UIColor.ppTextPrimary
        field.tintColor = UIColor.ppPrimary
        let baseFont = UIFont(name: bold ? "Beiruti-Bold" : "Beiruti-Medium", size: fontSize)
            ?? .systemFont(ofSize: fontSize, weight: bold ? .bold : .medium)
        let scaledFont = UIFontMetrics(forTextStyle: .body).scaledFont(for: baseFont)
        field.font = scaledFont
        field.defaultTextAttributes = [.font: scaledFont, .foregroundColor: UIColor.ppTextPrimary]
        field.adjustsFontForContentSizeCategory = true
        field.attributedPlaceholder = NSAttributedString(string: placeholder, attributes: [.foregroundColor: UIColor.ppTextSecondary, .font: scaledFont])
        field.accessibilityLabel = accessibilityName
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.addTarget(context.coordinator, action: #selector(Coordinator.textDidChange(_:)), for: .editingChanged)
        field.text = text
        return field
    }

    func updateUIView(_ uiView: UITextField, context: Context) {
        context.coordinator.text = $text
        uiView.isEnabled = isEnabled
        uiView.accessibilityLabel = accessibilityName
        // Do not reassign text, attributes, or font for each keystroke.
        // UIKit owns the focused editor and caret; external quick-add actions
        // still update the control through the same binding.
        if uiView.text != text, uiView.markedTextRange == nil { uiView.text = text }
    }

    @MainActor
    final class Coordinator: NSObject {
        var text: Binding<String>
        init(text: Binding<String>) { self.text = text }

        @objc func textDidChange(_ sender: UITextField) {
            let value = sender.text ?? ""
            if text.wrappedValue != value { text.wrappedValue = value }
        }
    }
}

// MARK: - Main Sovereign Marketplace Product Studio Screen

public struct PPProviderMarketItemStudioScreen: View {
    public let itemToEdit: PPProviderMarketItem?
    public let initialAccessKindType: Int
    public let onDismiss: () -> Void
    public let onSaved: () -> Void

    // Product Core Attributes
    @State private var nameAr: String = ""
    @State private var isNewCondition: Bool? = true
    @State private var nameEn: String = ""
    @State private var descAr: String = ""
    @State private var descEn: String = ""
    @State private var activeDescLangIsArabic: Bool = true

    // Commercial & Financials
    @State private var priceString: String = ""
    @State private var wholesalePriceString: String = ""
    @State private var quantity: Int = 10
    @State private var sku: String = ""
    @State private var barcode: String = ""

    // Promotion & Offers
    @State private var hasOffer: Bool = false
    @State private var discountType: PPDiscountType = .percent
    @State private var discountPercentString: String = ""
    @State private var discountAmountString: String = ""

    // Classification & Pet Matrix
    @State private var accessKindType: PPProductAccessKind = .accessory
    @State private var selectedSpeciesID: Int = 1
    @State private var selectedSpeciesName: String = "الكلاب"
    @State private var selectedSubCategoryID: Int = 0
    // The Admin inventory editor is the authority for this taxonomy. The Pro editor
    // hydrates the same MainKindsCollection at runtime instead of maintaining a
    // second hard-coded species list.
    @State private var liveSpeciesCatalog: [PPMarketSpeciesItem] = []
    @State private var isLoadingSpeciesCatalog = false
    @State private var speciesCatalogError: String?

    // Marketplace Catalog Visibility
    @State private var showInAppMarket: Bool = true

    // Visual Media Gallery (Up to 5 images)
    @State private var cloudImageURLs: [String] = []
    @State private var localImages: [UIImage] = []
    @State private var photoPickerItems: [PhotosPickerItem] = []
    @State private var showPhotoPicker: Bool = false
    @State private var showCameraPicker: Bool = false

    // Variant Family Integration
    @State private var belongsToVariantFamily: Bool = false
    @State private var variantFamilyID: String = ""
    @State private var variantCombinationLabel: String = ""

    // Persistence & Feedback
    @State private var isSaving: Bool = false
    @State private var savingStatusMessage: String = ""
    @State private var errorMessage: String? = nil
    @State private var pulseBeacon: Bool = false
    @State private var showDiscardAlert: Bool = false
    @State private var initialDraft: [String]?
    @State private var previewExpanded = false
    @State private var selectedWorkbenchSection: WorkbenchSection = .listing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isEditing: Bool { itemToEdit != nil }

    // Design Tokens
    private var primaryBrandPink: Color {
        Color(uiColor: .ppPrimary)
    }

    private var primaryAccent: Color {
        Color(uiColor: .ppAccentText)
    }

    private var cardBackground: Color {
        Color(uiColor: .ppCard)
    }

    private var canvasBackground: Color {
        Color(uiColor: .ppBackground)
    }

    private var surfaceBackground: Color {
        Color(uiColor: .ppSecondarySurface)
    }

    private var hairlineColor: Color {
        Color(uiColor: .ppBorder)
    }

    // MARK: - Initializer & Seed

    public init(
        itemToEdit: PPProviderMarketItem?,
        initialAccessKindType: Int = 1,
        onDismiss: @escaping () -> Void,
        onSaved: @escaping () -> Void
    ) {
        self.itemToEdit = itemToEdit
        self.initialAccessKindType = initialAccessKindType
        self.onDismiss = onDismiss
        self.onSaved = onSaved
    }

    // MARK: - Body Root

    public var body: some View {
        ZStack {
            canvasBackground.ignoresSafeArea()

            VStack(spacing: 0) {
                navigationHeaderBar

                if horizontalSizeClass == .regular && !dynamicTypeSize.isAccessibilitySize {
                    padPanoramicCockpit
                } else {
                    phoneErgonomicFlow
                }

                catalystActionDock
            }

            if isSaving {
                savingHUDOverlay
            }
        }
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
        .photosPicker(
            isPresented: $showPhotoPicker,
            selection: $photoPickerItems,
            maxSelectionCount: max(1, 5 - (cloudImageURLs.count + localImages.count)),
            matching: .images
        )
        .onChange(of: photoPickerItems) { newItems in
            handlePhotoPickerSelection(newItems)
        }
        .alert(isPresented: $showDiscardAlert) {
            Alert(
                title: Text(Language.isRTL() ? "تجاهل التغييرات؟" : "Discard Changes?"),
                message: Text(Language.isRTL() ? "لديك تعديلات غير محفوظة، هل أنت متأكد من الخروج؟" : "You have unsaved changes. Are you sure you want to discard them?"),
                primaryButton: .destructive(Text(Language.isRTL() ? "تجاهل وخروج" : "Discard"), action: onDismiss),
                secondaryButton: .cancel(Text(Language.isRTL() ? "متابعة التعديل" : "Keep Editing"))
            )
        }
        .onAppear {
            PPBrandFont.registerIfNeeded()
            if initialDraft == nil {
                seedFormFromItem()
                initialDraft = draftFingerprint
                loadLiveSpeciesCatalog()
            }
        }
    }

    // MARK: - Live taxonomy contract

    private var speciesItems: [PPMarketSpeciesItem] {
        liveSpeciesCatalog.isEmpty ? PPMarketSpeciesCatalog.items : liveSpeciesCatalog
    }

    /// Mirrors Admin's MainKindsArrayManager contract:
    /// MainKindsCollection ordered by sortingKey, using the document's ID/name
    /// fields as the single source for the Pro marketplace target selector.
    private func loadLiveSpeciesCatalog() {
        guard !isLoadingSpeciesCatalog else { return }
        isLoadingSpeciesCatalog = true
        speciesCatalogError = nil
        let query = Firestore.firestore()
            .collection("MainKindsCollection")
            .order(by: "sortingKey", descending: false)

        query.getDocuments(source: .server) { snapshot, error in
            DispatchQueue.main.async {
                self.isLoadingSpeciesCatalog = false
                if let error {
                    self.speciesCatalogError = error.localizedDescription
                    return
                }
                let parsed: [PPMarketSpeciesItem] = (snapshot?.documents ?? []).compactMap { document in
                    let data = document.data()
                    let rawID = data["ID"] as? NSNumber
                        ?? (data["id"] as? NSNumber)
                    let id = rawID?.intValue
                        ?? Int(data["ID"] as? String ?? "")
                        ?? Int(data["id"] as? String ?? "")
                        ?? Int(document.documentID)
                        ?? 0
                    guard id > 0 else { return nil }
                    let titleAr = (data["KindNameAr"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                        ?? (data["nameAr"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                        ?? ""
                    let titleEn = (data["KindNameEn"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                        ?? (data["nameEn"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                        ?? titleAr
                    guard !titleAr.isEmpty || !titleEn.isEmpty else { return nil }
                    let icon = (data["emoji"] as? String)
                        ?? (data["KindIconName"] as? String)
                        ?? "🐾"
                    return PPMarketSpeciesItem(id: id, emoji: icon, titleAr: titleAr.isEmpty ? titleEn : titleAr, titleEn: titleEn.isEmpty ? titleAr : titleEn)
                }
                if !parsed.isEmpty {
                    self.liveSpeciesCatalog = parsed
                    if !parsed.contains(where: { $0.id == self.selectedSpeciesID }), let first = parsed.first {
                        self.selectedSpeciesID = first.id
                        self.selectedSpeciesName = first.titleAr
                    }
                }
            }
        }
    }

    // MARK: - Seed Data

    private func seedFormFromItem() {
        if let item = itemToEdit {
            nameAr = item.name
            isNewCondition = item.hasCondition ? item.isNew : nil
            nameEn = item.nameEn ?? ""
            descAr = item.desc
            descEn = item.descEn ?? ""
            priceString = item.price > 0 ? String(format: "%.2f", item.price) : ""
            quantity = item.quantity >= 0 ? item.quantity : 10
            sku = item.sku ?? ""
            barcode = item.barcode ?? ""

            let wpVal = item.wholesalePrice?.doubleValue ?? 0
            if wpVal > 0 {
                wholesalePriceString = String(format: "%.2f", wpVal)
            }

            let dpVal = item.discountPercent?.doubleValue ?? 0
            let daVal = item.discountAmount?.doubleValue ?? 0
            if dpVal > 0 {
                hasOffer = true
                discountType = .percent
                discountPercentString = String(format: "%.2f", dpVal)
            } else if daVal > 0 {
                hasOffer = true
                discountType = .fixed
                discountAmountString = String(format: "%.2f", daVal)
            } else {
                hasOffer = item.hasOffer
            }

            accessKindType = PPProductAccessKind(rawValue: item.accessKindType) ?? .accessory
            selectedSpeciesID = item.petMainCategoryID > 0 ? item.petMainCategoryID : 1
            selectedSpeciesName = item.petMainCategoryName ?? "الكلاب"
            selectedSubCategoryID = item.petSubCategoryID

            showInAppMarket = item.showInAppMarket

            cloudImageURLs = item.imageURLsArray
            belongsToVariantFamily = item.belongsToVariantFamily
            variantFamilyID = item.productFamilyId ?? ""
            variantCombinationLabel = item.variantOptionLabel
        } else {
            accessKindType = PPProductAccessKind(rawValue: initialAccessKindType) ?? .accessory
            isNewCondition = true
            showInAppMarket = true
            quantity = 15
        }
    }

    // MARK: - Navigation Header Bar

    private var navigationHeaderBar: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 12) {
                Button {
                    if hasUnsavedEdits { showDiscardAlert = true } else { onDismiss() }
                } label: {
                    Image(systemName: Language.isRTL() ? "arrow.right" : "arrow.left")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color(uiColor: .ppTextPrimary))
                        .frame(width: 44, height: 44)
                        .background(surfaceBackground, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(Language.isRTL() ? "رجوع" : "Back"))
                VStack(alignment: .leading, spacing: 2) {
                    Text(Language.isRTL() ? "استوديو السوق" : "Marketplace studio")
                        .font(PPFont.medium(12, relativeTo: .caption))
                        .foregroundStyle(Color(uiColor: .ppTextSecondary))
                    Text(isEditing ? (Language.isRTL() ? "تعديل المنتج" : "Edit product") : (Language.isRTL() ? "إضافة منتج" : "Add product"))
                        .font(PPFont.bold(23, relativeTo: .title2))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                Spacer(minLength: 4)
                Text("\(Int(completionProgress * 100))%")
                    .font(PPFont.bold(20, relativeTo: .headline))
                    .monospacedDigit()
                    .foregroundStyle(primaryAccent)
                    .accessibilityLabel(Text(Language.isRTL() ? "الاكتمال" : "Completeness"))
                    .accessibilityValue(Text("\(Int(completionProgress * 100))%"))
            }
            ProgressView(value: completionProgress)
                .tint(primaryAccent)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(cardBackground)
    }

    // MARK: - Phone Ergonomic Flow

    private enum WorkbenchSection: String, CaseIterable {
        case listing, commerce, category, publish
        var title: String {
            switch self {
            case .listing: return Language.isRTL() ? "المنتج" : "Listing"
            case .commerce: return Language.isRTL() ? "البيع" : "Commerce"
            case .category: return Language.isRTL() ? "التصنيف" : "Category"
            case .publish: return Language.isRTL() ? "النشر" : "Publish"
            }
        }
        var symbol: String {
            switch self {
            case .listing: return "tag"
            case .commerce: return "wallet.pass"
            case .category: return "pawprint"
            case .publish: return "globe"
            }
        }
    }

    private var phoneErgonomicFlow: AnyView {
        AnyView(
            VStack(spacing: 0) {
                workbenchTabRail

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        if let err = errorMessage {
                            errorBanner(err)
                        }

                        selectedWorkbenchContent
                            .id(selectedWorkbenchSection.rawValue)
                            .transition(
                                reduceMotion
                                    ? .opacity
                                    : .asymmetric(
                                        insertion: .opacity.combined(with: .move(edge: .trailing)),
                                        removal: .opacity
                                    )
                            )
                    }
                    .frame(maxWidth: 700)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                .accessibilityIdentifier("marketProductStudio.sectionContent")
            }
            .animation(
                reduceMotion ? nil : .easeInOut(duration: 0.18),
                value: selectedWorkbenchSection
            )
        )
    }

    /// A real section switcher, not scroll-to-anchor decoration. The selected
    /// section owns the visible form, so the highlight and content can never
    /// drift apart after manual scrolling or keyboard dismissal.
    private var workbenchTabRail: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(WorkbenchSection.allCases, id: \.self) { section in
                    let isSelected = selectedWorkbenchSection == section
                    Button {
                        guard !isSelected else { return }
                        UIApplication.shared.sendAction(
                            #selector(UIResponder.resignFirstResponder),
                            to: nil,
                            from: nil,
                            for: nil
                        )
                        UISelectionFeedbackGenerator().selectionChanged()
                        selectedWorkbenchSection = section
                    } label: {
                        Label {
                            Text(section.title)
                                .font(PPFont.bold(13, relativeTo: .subheadline))
                                .lineLimit(1)
                        } icon: {
                            Image(systemName: section.symbol)
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundStyle(
                            isSelected
                                ? primaryAccent
                                : Color(uiColor: .ppTextSecondary)
                        )
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(primaryAccent.opacity(colorScheme == .dark ? 0.18 : 0.09))
                            }
                        }
                        .overlay {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(primaryAccent.opacity(0.24), lineWidth: 0.8)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("marketProductStudio.tab.\(section.rawValue)")
                    .accessibilityLabel(Text(section.title))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityHint(
                        Text(Language.isRTL() ? "يعرض هذا القسم من بيانات المنتج" : "Shows this product section")
                    )
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .background(cardBackground)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(hairlineColor.opacity(0.55))
                .frame(height: 0.5)
        }
    }

    // Keep the active workbench's view graph shallow. The previous generic
    // ViewBuilder + generic workbenchGroup composed every large editor deck into
    // one deeply nested concrete type. On device, Swift's runtime recursively
    // demangled that type during first presentation and overflowed the main
    // thread stack. AnyView boundaries isolate each deck without changing its UI.
    private var selectedWorkbenchContent: AnyView {
        switch selectedWorkbenchSection {
        case .listing:
            return AnyView(
                VStack(alignment: .leading, spacing: 16) {
                    AnyView(compactPreview)
                    if previewExpanded {
                        AnyView(holographicCustomerPreviewCard)
                    }
                    workbenchGroup(.listing, content: [
                        AnyView(visualMediaStudioDeck),
                        AnyView(bilingualIdentityDeck),
                        AnyView(descriptionWorkshopDeck)
                    ])
                }
            )
        case .commerce:
            return workbenchGroup(.commerce, content: [
                AnyView(financialsEconomicsDeck),
                AnyView(inventoryWarehouseDeck)
            ])
        case .category:
            return workbenchGroup(.category, content: [
                AnyView(speciesTargetDeck),
                AnyView(variantMatrixGatewayCard)
            ])
        case .publish:
            return workbenchGroup(.publish, content: [
                AnyView(marketplaceVisibilityDeck)
            ])
        }
    }

    private func workbenchGroup(_ section: WorkbenchSection, content: [AnyView]) -> AnyView {
        AnyView(
            VStack(alignment: .leading, spacing: 12) {
                Label {
                    Text(section.title).font(PPFont.bold(19, relativeTo: .title3))
                } icon: {
                    Image(systemName: section.symbol).font(.system(size: 16, weight: .semibold))
                }
                .foregroundStyle(Color(uiColor: .ppTextPrimary))
                .accessibilityAddTraits(.isHeader)
                ForEach(Array(content.enumerated()), id: \.offset) { entry in
                    entry.element
                }
            }
        )
    }

    private var compactPreview: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Group {
                    if let first = cloudImageURLs.first, let url = URL(string: first) {
                        AsyncImage(url: url) { image in image.resizable().scaledToFill() }
                            placeholder: { Image(systemName: accessKindType.symbol).foregroundStyle(primaryAccent) }
                    } else if let photo = localImages.first {
                        Image(uiImage: photo).resizable().scaledToFill()
                    } else {
                        Image(systemName: accessKindType.symbol).font(.system(size: 27)).foregroundStyle(primaryAccent)
                    }
                }
                .frame(width: 76, height: 76)
                .background(primaryAccent.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 15))
                VStack(alignment: .leading, spacing: 4) {
                    Text(accessKindType.localizedTitle)
                        .font(PPFont.medium(12, relativeTo: .caption))
                        .foregroundStyle(Color(uiColor: .ppTextSecondary))
                    Text(nameAr.isEmpty ? (Language.isRTL() ? "اسم المنتج" : "Product name") : nameAr)
                        .font(PPFont.bold(20, relativeTo: .title3))
                        .foregroundStyle(Color(uiColor: .ppTextPrimary))
                    Text(priceString.isEmpty ? "—" : "\(String(format: "%.2f", computedFinalPrice)) QAR")
                        .font(PPFont.bold(18, relativeTo: .headline))
                        .foregroundStyle(Color(uiColor: .ppTextPrimary))
                    Text("\(Language.get("Condition", alter: "الحالة")) · \(conditionDisplayTitle)")
                        .font(PPFont.medium(12, relativeTo: .caption))
                        .foregroundStyle(primaryAccent)
                    Text(quantity > 0 ? (Language.isRTL() ? "متوفر بالمخزون" : "In stock") : (Language.isRTL() ? "نفد المخزون" : "Out of stock"))
                        .font(PPFont.medium(13, relativeTo: .caption))
                        .foregroundStyle(Color(uiColor: quantity > 0 ? .ppSuccess : .ppError))
                }
                Spacer(minLength: 0)
            }
            Divider()
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { previewExpanded.toggle() }
            } label: {
                HStack {
                    Label(Language.isRTL() ? "معاينة العميل" : "Customer preview", systemImage: "eye")
                        .font(PPFont.bold(15, relativeTo: .subheadline))
                    Spacer()
                    Image(systemName: previewExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(primaryAccent)
                .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityValue(Text(previewExpanded ? (Language.isRTL() ? "موسعة" : "Expanded") : (Language.isRTL() ? "مطوية" : "Collapsed")))
            Text(showInAppMarket ? (Language.isRTL() ? "مسودة: الظهور مفعّل" : "Draft: visibility enabled") : (Language.isRTL() ? "مسودة: مخفي" : "Draft: hidden"))
                .font(PPFont.medium(12, relativeTo: .caption))
                .foregroundStyle(Color(uiColor: .ppTextSecondary))
        }
        .padding(16)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(hairlineColor.opacity(0.45), lineWidth: 0.5))
    }

    // MARK: - iPad Panoramic Cockpit

    private var padPanoramicCockpit: some View {
        HStack(alignment: .top, spacing: 20) {
            // Left Column: Holographic Preview, Photos, Readiness
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 16) {
                    holographicCustomerPreviewCard
                    visualMediaStudioDeck
                    marketplaceVisibilityDeck
                    variantMatrixGatewayCard
                }
                .padding(.top, 16)
                .padding(.bottom, 24)
            }
            .frame(width: 380)

            // Right Column: Form Configuration Decks
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 16) {
                    if let err = errorMessage {
                        errorBanner(err)
                    }

                    bilingualIdentityDeck
                    descriptionWorkshopDeck
                    financialsEconomicsDeck
                    inventoryWarehouseDeck
                    speciesTargetDeck

                    Spacer(minLength: 40)
                }
                .padding(.top, 16)
                .padding(.bottom, 24)
            }
        }
        .padding(.horizontal, 24)
    }

    // MARK: - 1. Live Holographic Customer Storefront Simulator

    private var holographicCustomerPreviewCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header Tag
            HStack {
                HStack(spacing: 5) {
                    Image(systemName: "eye.fill")
                        .font(.system(size: 11, weight: .bold))
                    Text(Language.isRTL() ? "محاكاة العرض المباشر للعميل في قطر" : "Live Qatar Consumer Preview")
                        .font(PPFont.bold(11, relativeTo: .caption2))
                }
                .foregroundStyle(primaryAccent)

                Spacer()

                HStack(spacing: 4) {
                    Circle()
                        .fill(quantity > 0 ? Color.green : Color.red)
                        .frame(width: 6, height: 6)
                    Text(quantity > 0
                         ? (Language.isRTL() ? "متوفر بالمخزون" : "In Stock")
                         : (Language.isRTL() ? "نفذ من المخزون" : "Out of Stock")
                    )
                    .font(PPFont.bold(10.5, relativeTo: .caption2))
                    .foregroundStyle(quantity > 0 ? Color.green : Color.red)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background((quantity > 0 ? Color.green : Color.red).opacity(0.12), in: Capsule())
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 8)

            // Media Hero Showcase
            ZStack(alignment: .topTrailing) {
                if let primaryUrlStr = cloudImageURLs.first, let url = URL(string: primaryUrlStr) {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFill()
                        default:
                            placeholderHeroCover
                        }
                    }
                    .frame(height: 168)
                    .clipped()
                } else if let primaryLocal = localImages.first {
                    Image(uiImage: primaryLocal).resizable().scaledToFill().frame(height: 168).clipped()
                } else {
                    placeholderHeroCover
                }

                // Discount Ribbon
                if hasOffer && calculatedDiscountPercentage.isFinite && calculatedDiscountPercentage > 0 && calculatedDiscountPercentage <= 100 {
                    HStack(spacing: 3) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 10, weight: .black))
                        Text("-\(Int(calculatedDiscountPercentage))%")
                            .font(PPFont.bold(11, relativeTo: .caption2))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(primaryBrandPink, in: Capsule())
                    .shadow(color: primaryBrandPink.opacity(0.4), radius: 4, y: 2)
                    .padding(10)
                }

                // Total Images Pill
                let totalPhotos = cloudImageURLs.count + localImages.count
                if totalPhotos > 0 {
                    HStack(spacing: 4) {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 9))
                        Text("\(totalPhotos)")
                            .font(PPFont.bold(10, relativeTo: .caption2))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.black.opacity(0.65), in: Capsule())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(10)
                }
            }
            .frame(height: 168)

            // Details Deck
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        // Category & Species Pill
                        HStack(spacing: 5) {
                            Text(accessKindType.localizedTitle)
                                .font(PPFont.bold(10.5, relativeTo: .caption2))
                                .foregroundStyle(primaryAccent)

                            Text("•")
                                .font(.system(size: 10))
                                .foregroundStyle(Color(UIColor.tertiaryLabel))

                            Text("\(selectedSpeciesEmoji) \(selectedSpeciesLocalizedName)")
                                .font(PPFont.medium(10.5, relativeTo: .caption2))
                                .foregroundStyle(Color(UIColor.secondaryLabel))
                        }

                        // Product Title
                        Text(nameAr.isEmpty ? (Language.isRTL() ? "اسم المنتج التجاري..." : "Product Commercial Title...") : nameAr)
                            .font(PPFont.bold(15, relativeTo: .headline))
                            .foregroundStyle(Color(UIColor.label))
                            .lineLimit(2)

                        if !nameEn.isEmpty {
                            Text(nameEn)
                                .font(PPFont.regular(12, relativeTo: .caption))
                                .foregroundStyle(Color(UIColor.secondaryLabel))
                                .lineLimit(1)
                        }
                    }

                    Spacer()

                    // Pricing Column
                    VStack(alignment: .trailing, spacing: 1) {
                        if hasOffer && computedFinalPrice < (PPMarketNumericInput.parse(priceString) ?? 0) {
                            Text("\(priceString) QAR")
                                .font(PPFont.regular(11, relativeTo: .caption2))
                                .foregroundStyle(Color(UIColor.tertiaryLabel))
                                .strikethrough()

                            Text(String(format: "%.2f", computedFinalPrice))
                                .font(PPFont.bold(18, relativeTo: .title3))
                                .foregroundStyle(primaryBrandPink)

                            Text(Language.get("QAR", alter: "ر.ق QAR"))
                                .font(PPFont.bold(10, relativeTo: .caption2))
                                .foregroundStyle(primaryBrandPink)
                        } else {
                            Text(priceString.isEmpty ? "0" : priceString)
                                .font(PPFont.bold(18, relativeTo: .title3))
                                .foregroundStyle(Color(UIColor.label))

                            Text(Language.get("QAR", alter: "ر.ق QAR"))
                                .font(PPFont.bold(10, relativeTo: .caption2))
                                .foregroundStyle(primaryAccent)
                        }
                    }
                }
            }
            .padding(14)
            .background(surfaceBackground)
        }
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [primaryAccent.opacity(0.35), hairlineColor],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.0
                )
        )
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.35 : 0.06), radius: 14, y: 4)
    }

    private var placeholderHeroCover: some View {
        ZStack {
            LinearGradient(
                colors: [
                    primaryAccent.opacity(0.12),
                    primaryBrandPink.opacity(0.08)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            VStack(spacing: 8) {
                Image(systemName: accessKindType.symbol)
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(primaryAccent.opacity(0.7))
                Text(Language.isRTL() ? "انقر أدناه لإضافة صور للمنتج" : "Tap below to add product imagery")
                    .font(PPFont.medium(11, relativeTo: .caption2))
                    .foregroundStyle(Color(UIColor.secondaryLabel))
            }
        }
        .frame(height: 168)
    }

    // MARK: - 2. Multi-Angle Visual Media Studio (5 photos)

    private var visualMediaStudioDeck: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                sectionHeader(
                    title: Language.isRTL() ? "معرض صور المنتج (٥ صور كحد أقصى)" : "Product Visual Media Studio",
                    subtitle: Language.isRTL() ? "الصورة الأولى هي الغلاف الرئيسي في بطاقة العرض" : "First image acts as primary storefront cover",
                    symbol: "photo.stack.fill"
                )

                Spacer()

                // Progress Badge
                let total = cloudImageURLs.count + localImages.count
                HStack(spacing: 4) {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 11))
                    Text("\(total)/5")
                        .font(PPFont.bold(11, relativeTo: .caption2))
                }
                .foregroundStyle(primaryBrandPink)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(primaryBrandPink.opacity(0.10), in: Capsule())
            }

            if cloudImageURLs.isEmpty && localImages.isEmpty {
                Button {
                    showPhotoPicker = true
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 25, weight: .medium))
                            .foregroundStyle(primaryAccent)
                            .frame(width: 58, height: 58)
                            .background(primaryAccent.opacity(0.10), in: RoundedRectangle(cornerRadius: 16))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(Language.isRTL() ? "أضف غلاف المنتج" : "Add a product cover")
                                .font(PPFont.bold(17, relativeTo: .headline))
                                .foregroundStyle(Color(uiColor: .ppTextPrimary))
                            Text(Language.isRTL() ? "اختر حتى ٥ صور" : "Choose up to five photos")
                                .font(PPFont.regular(13, relativeTo: .footnote))
                                .foregroundStyle(Color(uiColor: .ppTextSecondary))
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.forward").font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(primaryAccent)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(surfaceBackground, in: RoundedRectangle(cornerRadius: 17))
                }
                .buttonStyle(.plain)
            } else {
            // Photos Filmstrip
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    // 1. Add Image Slot Button
                    if (cloudImageURLs.count + localImages.count) < 5 {
                        Button(action: {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            showPhotoPicker = true
                        }) {
                            VStack(spacing: 6) {
                                ZStack {
                                    Circle()
                                        .fill(primaryBrandPink.opacity(0.12))
                                        .frame(width: 38, height: 38)
                                    Image(systemName: "camera.badge.ellipsis")
                                        .font(.system(size: 17, weight: .bold))
                                        .foregroundStyle(primaryBrandPink)
                                }

                                Text(Language.isRTL() ? "إضافة صورة" : "Add Image")
                                    .font(PPFont.bold(11, relativeTo: .caption2))
                                    .foregroundStyle(primaryBrandPink)
                            }
                            .frame(width: 112, height: 100)
                            .background(Color(UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(primaryBrandPink.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                            )
                        }
                        .buttonStyle(PlainButtonStyle())
                    }

                    // 2. Local Images
                    ForEach(Array(localImages.enumerated()), id: \.offset) { index, image in
                        photoThumbnailCard(
                            image: image,
                            isPrimary: (index == 0 && cloudImageURLs.isEmpty),
                            onDelete: {
                                withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.75)) {
                                    if localImages.indices.contains(index) { localImages.remove(at: index) }
                                }
                            }
                        )
                    }

                    // 3. Existing Cloud URLs
                    ForEach(Array(cloudImageURLs.enumerated()), id: \.offset) { index, urlString in
                        cloudPhotoThumbnailCard(
                            urlString: urlString,
                            isPrimary: (index == 0),
                            onDelete: {
                                withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.75)) {
                                    if cloudImageURLs.indices.contains(index) { cloudImageURLs.remove(at: index) }
                                }
                            }
                        )
                    }
                }
                .padding(.vertical, 2)
            }
            }
        }
        .padding(16)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(hairlineColor.opacity(0.40), lineWidth: 0.5))
    }

    private func photoThumbnailCard(image: UIImage, isPrimary: Bool, onDelete: @escaping () -> Void) -> some View {
        ZStack(alignment: .topTrailing) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 96, height: 104)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            if isPrimary {
                Text(Language.isRTL() ? "غلاف" : "Cover")
                    .font(PPFont.bold(9, relativeTo: .caption2))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(primaryBrandPink, in: Capsule())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(6)
            }

            Button(action: {
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                onDelete()
            }) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.white, Color.black.opacity(0.65))
            }
            .padding(4)
        }
        .frame(width: 96, height: 104)
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(isPrimary ? primaryBrandPink : hairlineColor, lineWidth: isPrimary ? 2 : 0.75)
        )
    }

    private func cloudPhotoThumbnailCard(urlString: String, isPrimary: Bool, onDelete: @escaping () -> Void) -> some View {
        ZStack(alignment: .topTrailing) {
            if let url = URL(string: urlString) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().scaledToFill()
                    default:
                        Color.gray.opacity(0.2)
                    }
                }
                .frame(width: 96, height: 104)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

            if isPrimary {
                Text(Language.isRTL() ? "غلاف" : "Cover")
                    .font(PPFont.bold(9, relativeTo: .caption2))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(primaryBrandPink, in: Capsule())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(6)
            }

            Button(action: {
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                onDelete()
            }) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.white, Color.black.opacity(0.65))
            }
            .padding(4)
        }
        .frame(width: 96, height: 104)
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(isPrimary ? primaryBrandPink : hairlineColor, lineWidth: isPrimary ? 2 : 0.75)
        )
    }

    // MARK: - 3. Bilingual Brand Identity Deck

    private var bilingualIdentityDeck: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader(
                title: Language.isRTL() ? "الأسماء والهوية التجارية للمنتج" : "Bilingual Product Identity",
                subtitle: Language.isRTL() ? "الاسم التجاري المعتمد لبطاقة العرض بالسوق" : "Official bilingual names for the marketplace catalog",
                symbol: "tag.fill"
            )

            // Arabic Name (Required)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Text(Language.isRTL() ? "الاسم باللغة العربية" : "Arabic Product Name")
                        .font(PPFont.bold(12.5, relativeTo: .caption))
                        .foregroundStyle(Color(UIColor.label))
                    Text("*")
                        .font(PPFont.bold(13))
                        .foregroundStyle(primaryBrandPink)
                    Spacer()
                    Text("🇶🇦")
                        .font(.system(size: 14))
                }

                HStack(spacing: 10) {
                    Image(systemName: "pencil.line")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(primaryAccent)
                        .frame(width: 24)

                    TextField(
                        Language.isRTL() ? "مثال: طوق جلدي فاخر للكلاب مع مقود" : "e.g. Luxury Leather Dog Collar",
                        text: $nameAr
                    )
                    .font(PPFont.medium(14, relativeTo: .body))
                    .foregroundStyle(Color(UIColor.label))

                    if !nameAr.isEmpty {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.green)
                    }
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 52)
                .background(Color(UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(nameAr.isEmpty ? hairlineColor : primaryAccent.opacity(0.4), lineWidth: 0.75))
            }

            conditionSelectionDeck

            // English Name (Optional)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Text(Language.isRTL() ? "الاسم باللغة الإنجليزية (اختياري)" : "English Product Name (Optional)")
                        .font(PPFont.bold(12.5, relativeTo: .caption))
                        .foregroundStyle(Color(UIColor.label))
                    Spacer()
                    Text("🇬🇧")
                        .font(.system(size: 14))
                }

                HStack(spacing: 10) {
                    Image(systemName: "character.cursor.ibeam")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(primaryAccent)
                        .frame(width: 24)

                    TextField(
                        "e.g. Premium Leather Dog Collar & Leash",
                        text: $nameEn
                    )
                    .font(PPFont.medium(14, relativeTo: .body))
                    .foregroundStyle(Color(UIColor.label))
                    .environment(\.layoutDirection, .leftToRight)
                }
                .padding(.horizontal, 14)
                .frame(height: 52)
                .background(Color(UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(hairlineColor, lineWidth: 0.75))
            }
        }
        .padding(16)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(hairlineColor.opacity(0.40), lineWidth: 0.5))
    }

    private var conditionSelectionDeck: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(Language.get("Condition", alter: "الحالة"))
                .font(PPFont.bold(12.5, relativeTo: .caption))
                .foregroundStyle(Color(UIColor.label))

            HStack(spacing: 9) {
                conditionChoice(isNew: true)
                conditionChoice(isNew: false)
            }

            Text(Language.get("MarketItemConditionHint", alter: "اختر جديد أو مستعمل؛ حالة المنتج مستقلة عن كمية المخزون."))
                .font(PPFont.medium(11, relativeTo: .caption))
                .foregroundStyle(Color(uiColor: .ppTextSecondary))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func conditionChoice(isNew: Bool) -> some View {
        let isSelected = isNewCondition == isNew
        let title = Language.get(isNew ? "New" : "Used", alter: isNew ? "جديد" : "مستعمل")

        return Button {
            guard isNewCondition != isNew else { return }
            UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) {
                isNewCondition = isNew
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16, weight: .semibold))
                Text(title)
                    .font(PPFont.bold(13, relativeTo: .subheadline))
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? primaryAccent : Color(uiColor: .ppTextPrimary))
            .frame(maxWidth: .infinity)
            .frame(minHeight: 48)
            .background(
                isSelected ? primaryAccent.opacity(colorScheme == .dark ? 0.20 : 0.10) : Color(UIColor.secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(isSelected ? primaryAccent : hairlineColor, lineWidth: isSelected ? 1.2 : 0.75)
            }
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("marketProductStudio.condition.\(isNew ? "new" : "used")")
        .accessibilityLabel(Text(title))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - 4. Description Workshop Deck

    private var descriptionWorkshopDeck: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader(
                title: Language.isRTL() ? "الوصف ومواصفات المنتج" : "Product Narrative & Specifications",
                subtitle: Language.isRTL() ? "اشرح المنتج، الاستخدام، المقاسات، وأي تفاصيل مهمة للعميل" : "Detail dimensions, usage directions, materials, and highlights",
                symbol: "doc.text.fill"
            )

            // Language Selector Pill
            HStack(spacing: 8) {
                Button(action: {
                    UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                    activeDescLangIsArabic = true
                }) {
                    HStack(spacing: 4) {
                        Text("🇶🇦")
                        Text(Language.isRTL() ? "العربية" : "Arabic")
                            .font(PPFont.bold(12, relativeTo: .caption))
                    }
                    .foregroundStyle(activeDescLangIsArabic ? primaryBrandPink : Color(UIColor.secondaryLabel))
                    .frame(maxWidth: .infinity)
                    .frame(height: 34)
                    .background(
                        activeDescLangIsArabic ? primaryBrandPink.opacity(0.12) : Color(UIColor.secondarySystemGroupedBackground),
                        in: Capsule()
                    )
                    .overlay(Capsule().strokeBorder(activeDescLangIsArabic ? primaryBrandPink : hairlineColor, lineWidth: 0.75))
                }

                Button(action: {
                    UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                    activeDescLangIsArabic = false
                }) {
                    HStack(spacing: 4) {
                        Text("🇬🇧")
                        Text(Language.isRTL() ? "الإنجليزية" : "English")
                            .font(PPFont.bold(12, relativeTo: .caption))
                    }
                    .foregroundStyle(!activeDescLangIsArabic ? primaryBrandPink : Color(UIColor.secondaryLabel))
                    .frame(maxWidth: .infinity)
                    .frame(height: 34)
                    .background(
                        !activeDescLangIsArabic ? primaryBrandPink.opacity(0.12) : Color(UIColor.secondarySystemGroupedBackground),
                        in: Capsule()
                    )
                    .overlay(Capsule().strokeBorder(!activeDescLangIsArabic ? primaryBrandPink : hairlineColor, lineWidth: 0.75))
                }
            }

            // Quick Insertion Snippet Chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    quickPromptChip(
                        title: Language.isRTL() ? "+ طريقة الاستخدام 📋" : "+ Usage Instructions 📋",
                        snippet: activeDescLangIsArabic ? "\n• طريقة الاستخدام: " : "\n• How to use: "
                    )
                    quickPromptChip(
                        title: Language.isRTL() ? "+ المميزات الرئيسية ✨" : "+ Key Highlights ✨",
                        snippet: activeDescLangIsArabic ? "\n• المميزات الرئيسية: " : "\n• Key Highlights: "
                    )
                    quickPromptChip(
                        title: Language.isRTL() ? "+ المكونات والمواد 🔬" : "+ Materials & Ingredients 🔬",
                        snippet: activeDescLangIsArabic ? "\n• المكونات والمواد: " : "\n• Materials & Ingredients: "
                    )
                    quickPromptChip(
                        title: Language.isRTL() ? "+ المقاسات والأبعاد 📏" : "+ Dimensions & Sizes 📏",
                        snippet: activeDescLangIsArabic ? "\n• المقاسات والأبعاد: " : "\n• Dimensions & Sizes: "
                    )
                    quickPromptChip(
                        title: Language.isRTL() ? "+ التخزين والصلاحية ❄️" : "+ Storage & Care ❄️",
                        snippet: activeDescLangIsArabic ? "\n• إرشادات الحفظ والتخزين: " : "\n• Storage instructions: "
                    )
                }
            }

            // Text Editor
            ZStack(alignment: .topLeading) {
                let currentText = activeDescLangIsArabic ? descAr : descEn
                if currentText.isEmpty {
                    Text(activeDescLangIsArabic
                         ? "اكتب تفاصيل المنتج، مميزاته، الفئات المناسبة له، وكيفية الاستخدام..."
                         : "Enter product specifications, suitability, and benefits..."
                    )
                    .font(PPFont.regular(13.5, relativeTo: .body))
                    .foregroundStyle(Color(UIColor.tertiaryLabel))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                }

                if activeDescLangIsArabic {
                    TextEditor(text: $descAr)
                        .font(PPFont.medium(14, relativeTo: .body))
                        .foregroundStyle(Color(UIColor.label))
                        .frame(minHeight: 110)
                        .padding(8)
                        .scrollContentBackground(.hidden)
                } else {
                    TextEditor(text: $descEn)
                        .font(PPFont.medium(14, relativeTo: .body))
                        .foregroundStyle(Color(UIColor.label))
                        .frame(minHeight: 110)
                        .padding(8)
                        .scrollContentBackground(.hidden)
                        .environment(\.layoutDirection, .leftToRight)
                }
            }
            .background(Color(UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(hairlineColor, lineWidth: 0.75))

            // Character Counter
            HStack {
                Spacer()
                let count = (activeDescLangIsArabic ? descAr : descEn).count
                Text("\(count) / 1000")
                    .font(PPFont.medium(11, relativeTo: .caption2))
                    .foregroundStyle(count > 1000 ? Color.red : Color(UIColor.secondaryLabel))
            }
        }
        .padding(16)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(hairlineColor.opacity(0.40), lineWidth: 0.5))
    }

    private func quickPromptChip(title: String, snippet: String) -> some View {
        Button(action: {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            if activeDescLangIsArabic {
                descAr = descAr.trimmingCharacters(in: .whitespaces) + snippet
            } else {
                descEn = descEn.trimmingCharacters(in: .whitespaces) + snippet
            }
        }) {
            Text(title)
                .font(PPFont.bold(11, relativeTo: .caption2))
                .foregroundStyle(primaryAccent)
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .background(surfaceBackground, in: RoundedRectangle(cornerRadius: 11))
        }
    }

    // MARK: - 5. Commercial Pricing & Economics Studio

    private var financialsEconomicsDeck: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader(
                title: Language.isRTL() ? "التسعير والعروض الترويجية" : "Pricing & Promotional Economics",
                subtitle: Language.isRTL() ? "تحديد سعر البيع بالريال القطري والخصومات المتاحة" : "Set QAR consumer pricing and active promotional discounts",
                symbol: "dollarsign.circle.fill"
            )

            // Direct Selling Price
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Text(Language.isRTL() ? "سعر البيع النهائي للعميل" : "Consumer Selling Price")
                        .font(PPFont.bold(12.5, relativeTo: .caption))
                        .foregroundStyle(Color(UIColor.label))
                    Text("*")
                        .font(PPFont.bold(13))
                        .foregroundStyle(primaryBrandPink)
                }

                HStack(spacing: 10) {
                    Image(systemName: "banknote.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(primaryAccent)
                        .frame(width: 24)

                    PPMarketNumericField(placeholder: "150", text: $priceString, accessibilityName: Language.isRTL() ? "سعر البيع" : "Selling price")

                    Text(Language.get("QAR", alter: "ر.ق QAR"))
                        .font(PPFont.bold(12, relativeTo: .caption))
                        .foregroundStyle(primaryAccent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(primaryAccent.opacity(0.12), in: Capsule())
                }
                .padding(.horizontal, 14)
                .frame(height: 52)
                .background(Color(UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(priceString.isEmpty ? hairlineColor : primaryAccent.opacity(0.4), lineWidth: 0.75))
            }

            // Quick Pricing Stepper Chips
            HStack(spacing: 8) {
                pricingAddChip(label: "+10", delta: 10)
                pricingAddChip(label: "+25", delta: 25)
                pricingAddChip(label: "+50", delta: 50)
                pricingAddChip(label: "+100", delta: 100)
            }

            // Wholesale Price (Optional)
            VStack(alignment: .leading, spacing: 6) {
                Text(Language.isRTL() ? "سعر الجملة / التكلفة الداخلية (اختياري)" : "Wholesale / Cost Price (Optional)")
                    .font(PPFont.bold(12.5, relativeTo: .caption))
                    .foregroundStyle(Color(UIColor.label))

                HStack(spacing: 10) {
                    Image(systemName: "tag.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color(UIColor.secondaryLabel))
                        .frame(width: 24)

                    PPMarketNumericField(placeholder: "95", text: $wholesalePriceString, accessibilityName: Language.isRTL() ? "سعر الجملة" : "Wholesale price", fontSize: 15, bold: false)

                    Text("QAR")
                        .font(PPFont.medium(11, relativeTo: .caption2))
                        .foregroundStyle(Color(UIColor.secondaryLabel))
                }
                .padding(.horizontal, 14)
                .frame(height: 50)
                .background(Color(UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(hairlineColor, lineWidth: 0.75))
            }

            // Promotional Offer Toggle
            Toggle(isOn: $hasOffer) {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(primaryBrandPink)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Language.isRTL() ? "تفعيل عرض خاص وتخفيض فوري" : "Activate Special Promotional Discount")
                            .font(PPFont.bold(13, relativeTo: .subheadline))
                            .foregroundStyle(Color(UIColor.label))
                        Text(Language.isRTL() ? "يظهر شريط الخصم المباشر للعملاء في التطبيق" : "Displays an active promotional ribbon to shoppers")
                            .font(PPFont.regular(11, relativeTo: .caption2))
                            .foregroundStyle(Color(UIColor.secondaryLabel))
                    }
                }
            }
            .toggleStyle(SwitchToggleStyle(tint: primaryBrandPink))
            .padding(.top, 4)

            // Discount Settings (When Active)
            if hasOffer {
                VStack(spacing: 10) {
                    Picker("", selection: $discountType) {
                        ForEach(PPDiscountType.allCases) { type in
                            Text(type.localizedTitle).tag(type)
                        }
                    }
                    .pickerStyle(SegmentedPickerStyle())

                    if discountType == .percent {
                        HStack(spacing: 10) {
                            Text(Language.isRTL() ? "نسبة الخصم:" : "Discount %:")
                                .font(PPFont.bold(12.5, relativeTo: .caption))
                            PPMarketNumericField(placeholder: "20", text: $discountPercentString, accessibilityName: Language.isRTL() ? "نسبة الخصم" : "Discount percentage", fontSize: 16)
                            Text("%")
                                .font(PPFont.bold(14))
                                .foregroundStyle(primaryBrandPink)
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 48)
                        .background(Color(UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    } else {
                        HStack(spacing: 10) {
                            Text(Language.isRTL() ? "قيمة الخصم:" : "Discount Amount:")
                                .font(PPFont.bold(12.5, relativeTo: .caption))
                            PPMarketNumericField(placeholder: "30", text: $discountAmountString, accessibilityName: Language.isRTL() ? "قيمة الخصم" : "Discount amount", fontSize: 16)
                            Text("QAR")
                                .font(PPFont.bold(12))
                                .foregroundStyle(primaryBrandPink)
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 48)
                        .background(Color(UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    // Calculated Final Price Info Box
                    HStack {
                        Text(Language.isRTL() ? "السعر بعد الخصم:" : "Final Discounted Price:")
                            .font(PPFont.medium(12, relativeTo: .caption))
                            .foregroundStyle(Color(UIColor.secondaryLabel))
                        Spacer()
                        Text("\(String(format: "%.2f", computedFinalPrice)) QAR")
                            .font(PPFont.bold(15, relativeTo: .subheadline))
                            .foregroundStyle(primaryBrandPink)
                    }
                    .padding(.horizontal, 8)
                }
                .padding(12)
                .background(primaryBrandPink.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(primaryBrandPink.opacity(0.2), lineWidth: 0.75))
            }
        }
        .padding(16)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(hairlineColor.opacity(0.40), lineWidth: 0.5))
    }

    private func pricingAddChip(label: String, delta: Double) -> some View {
        Button(action: {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            let current = PPMarketNumericInput.parse(priceString) ?? 0
            priceString = String(format: "%.2f", current + delta)
        }) {
            Text(label)
                .font(PPFont.bold(12, relativeTo: .caption))
                .foregroundStyle(primaryAccent)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 44)
                .background(surfaceBackground, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
    }

    // MARK: - 6. Inventory & Warehouse Tracking

    private var inventoryWarehouseDeck: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader(
                title: Language.isRTL() ? "المخزون والرموز اللوجستية" : "Inventory & Warehouse Tracking",
                subtitle: Language.isRTL() ? "تحديد كمية المخزون المتاحة والباركود لسهولة الجرد" : "Manage stock levels, warehouse SKU, and scanner barcodes",
                symbol: "shippingbox.fill"
            )

            // Stock Stepper Row
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Text(Language.isRTL() ? "الكمية المتاحة في المخزن" : "Available Stock Quantity")
                        .font(PPFont.bold(12.5, relativeTo: .caption))
                        .foregroundStyle(Color(UIColor.label))
                    Text("*")
                        .font(PPFont.bold(13))
                        .foregroundStyle(primaryBrandPink)
                }

                HStack(spacing: 12) {
                    Button(action: {
                        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                        if quantity > 0 { quantity -= 1 }
                    }) {
                        Image(systemName: "minus")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Color(UIColor.label))
                            .frame(width: 44, height: 44)
                            .background(surfaceBackground, in: Circle())
                            .overlay(Circle().strokeBorder(hairlineColor, lineWidth: 0.75))
                    }

                    Text("\(quantity)")
                        .font(PPFont.bold(20, relativeTo: .title3))
                        .foregroundStyle(quantity == 0 ? Color.red : Color(UIColor.label))
                        .frame(maxWidth: .infinity)

                    Button(action: {
                        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                        quantity += 1
                    }) {
                        Image(systemName: "plus")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Color(UIColor.label))
                            .frame(width: 44, height: 44)
                            .background(surfaceBackground, in: Circle())
                            .overlay(Circle().strokeBorder(hairlineColor, lineWidth: 0.75))
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 54)
                .background(Color(UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(hairlineColor, lineWidth: 0.75))
            }

            // Quick Stock Chips
            HStack(spacing: 8) {
                stockChip(label: "+5", delta: 5)
                stockChip(label: "+10", delta: 10)
                stockChip(label: "+25", delta: 25)
                stockChip(label: "+50", delta: 50)
                stockChip(label: "+100", delta: 100)
            }

            // SKU & Barcode Inputs
            HStack(spacing: 10) {
                // SKU
                VStack(alignment: .leading, spacing: 4) {
                    Text(Language.isRTL() ? "رمز التخزين SKU" : "Warehouse SKU")
                        .font(PPFont.bold(11, relativeTo: .caption2))
                        .foregroundStyle(Color(UIColor.secondaryLabel))

                    HStack(spacing: 6) {
                        Image(systemName: "barcode")
                            .font(.system(size: 13))
                            .foregroundStyle(Color(UIColor.secondaryLabel))
                        TextField("SKU-1024", text: $sku)
                            .font(PPFont.medium(13, relativeTo: .body))
                            .foregroundStyle(Color(UIColor.label))
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 44)
                    .background(Color(UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(hairlineColor, lineWidth: 0.75))
                }

                // Barcode
                VStack(alignment: .leading, spacing: 4) {
                    Text(Language.isRTL() ? "الباركود الدولي" : "Barcode")
                        .font(PPFont.bold(11, relativeTo: .caption2))
                        .foregroundStyle(Color(UIColor.secondaryLabel))

                    HStack(spacing: 6) {
                        Image(systemName: "barcode.viewfinder")
                            .font(.system(size: 13))
                            .foregroundStyle(Color(UIColor.secondaryLabel))
                        TextField("62910...", text: $barcode)
                            .font(PPFont.medium(13, relativeTo: .body))
                            .foregroundStyle(Color(UIColor.label))
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 44)
                    .background(Color(UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(hairlineColor, lineWidth: 0.75))
                }
            }
        }
        .padding(16)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(hairlineColor.opacity(0.40), lineWidth: 0.5))
    }

    private func stockChip(label: String, delta: Int) -> some View {
        Button(action: {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            quantity += delta
        }) {
            Text(label)
                .font(PPFont.bold(11.5, relativeTo: .caption2))
                .foregroundStyle(primaryAccent)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 44)
                .background(surfaceBackground, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
    }

    // Firestore's KindIconName values are sometimes semantic asset keys
    // (for example "cat_icon"), not SF Symbols or literal emoji. Resolve them
    // into native symbols so raw database keys never leak into the interface.
    @ViewBuilder
    private func speciesArtwork(for rawValue: String) -> some View {
        let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty && value.rangeOfCharacter(from: .letters) == nil {
            // The fallback catalog can provide literal emoji artwork.
            Text(value)
                .font(.system(size: 22))
        } else {
            Image(systemName: speciesSymbol(for: value))
                .font(.system(size: 19, weight: .semibold))
        }
    }

    private func speciesSymbol(for rawValue: String) -> String {
        let key = rawValue.lowercased()
        if key.contains("cat") { return "cat.fill" }
        if key.contains("dog") || key.contains("puppy") { return "dog.fill" }
        if key.contains("falcon") || key.contains("bird") || key.contains("parrot") { return "bird.fill" }
        if key.contains("fish") || key.contains("aquatic") { return "fish.fill" }
        if key.contains("horse") || key.contains("equine") { return "figure.equestrian.sports" }
        if key.contains("rabbit") || key.contains("hare") { return "hare.fill" }
        if key.contains("turtle") || key.contains("reptile") { return "tortoise.fill" }
        return "pawprint.fill"
    }

    // MARK: - 7. Animal Species & Category Horizon

    private var speciesTargetDeck: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader(
                title: Language.isRTL() ? "تصنيف المنتج ونوع الحيوان" : "Species Targeting & Product Category",
                subtitle: Language.isRTL() ? "حدد نوع المنتج وفصيلة الحيوان المستهدفة" : "Target pet species and product classification",
                symbol: "pawprint.fill"
            )

            // Product Access Kind Picker (Accessories vs Food)
            Picker("", selection: $accessKindType) {
                ForEach(PPProductAccessKind.allCases) { kind in
                    Text(kind.localizedTitle).tag(kind)
                }
            }
            .pickerStyle(SegmentedPickerStyle())

            // Target Animal Species Grid
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(Language.isRTL() ? "فصيلة الحيوان المستهدفة" : "Target Pet Species")
                    if isLoadingSpeciesCatalog {
                        ProgressView().controlSize(.small)
                    }
                    Spacer()
                    Text(Language.isRTL() ? "من الكتالوج الرئيسي" : "Live catalog")
                        .font(PPFont.medium(10, relativeTo: .caption2))
                        .foregroundStyle(primaryAccent)
                }
                    .font(PPFont.bold(12, relativeTo: .caption))
                    .foregroundStyle(Color(UIColor.secondaryLabel))

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 95), spacing: 8)], spacing: 8) {
                    ForEach(speciesItems) { item in
                        let isSelected = (selectedSpeciesID == item.id)
                        Button(action: {
                            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                            withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.75)) {
                                selectedSpeciesID = item.id
                                selectedSpeciesName = item.titleAr
                                selectedSubCategoryID = 0
                            }
                        }) {
                            VStack(spacing: 8) {
                                speciesArtwork(for: item.emoji)
                                    .foregroundStyle(isSelected ? primaryAccent : Color(uiColor: .ppTextSecondary))
                                    .frame(width: 38, height: 38)
                                    .background(
                                        isSelected
                                            ? primaryAccent.opacity(0.12)
                                            : surfaceBackground,
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    )
                                    .accessibilityHidden(true)

                                Text(item.localizedTitle)
                                    .font(PPFont.bold(12.5, relativeTo: .caption))
                                    .multilineTextAlignment(.center)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .foregroundStyle(isSelected ? primaryAccent : Color(UIColor.label))
                            }
                            .frame(maxWidth: .infinity, minHeight: 86)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 17, style: .continuous)
                                    .fill(isSelected ? primaryAccent.opacity(0.075) : cardBackground)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 17, style: .continuous)
                                    .strokeBorder(
                                        isSelected ? primaryAccent.opacity(0.72) : hairlineColor.opacity(0.48),
                                        lineWidth: isSelected ? 1.2 : 0.65
                                    )
                            )
                        }
                        .buttonStyle(PlainButtonStyle())
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
            }
            if let speciesCatalogError {
                Text(Language.isRTL() ? "تعذر تحميل فئات الحيوانات من الكتالوج. يتم عرض آخر خيارات متاحة." : "The live species catalog could not be loaded. Showing the last available options.")
                    .font(PPFont.regular(11, relativeTo: .caption2))
                    .foregroundStyle(Color(uiColor: .ppTextSecondary))
                    .accessibilityHint(Text(speciesCatalogError))
            }
        }
        .padding(16)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(hairlineColor.opacity(0.40), lineWidth: 0.5))
    }

    // MARK: - 8. Variant Matrix Studio Gateway

    private var variantMatrixGatewayCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(primaryAccent.opacity(0.12))
                    Image(systemName: "slider.horizontal.2.square.on.square")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(primaryAccent)
                }
                .frame(width: 32, height: 32)

                VStack(alignment: .leading, spacing: 1) {
                    Text(Language.isRTL() ? "خيارات الصنف والمصفوفة" : "Product Options & Matrix Studio")
                        .font(PPFont.bold(14, relativeTo: .headline))
                        .foregroundStyle(Color(UIColor.label))
                    Text(Language.isRTL() ? "ألوان ومقاسات وأوزان الصنف مع باركود مستقل" : "Manage multi-axis colors, sizes, and variant pricing")
                        .font(PPFont.regular(11, relativeTo: .caption2))
                        .foregroundStyle(Color(UIColor.secondaryLabel))
                }
                Spacer()
            }

            if belongsToVariantFamily {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(Color.green)
                    Text(Language.isRTL() ? "ينتمي هذا المنتج إلى مصفوفة خيارات معتمدة" : "This product belongs to an active option matrix")
                        .font(PPFont.medium(12, relativeTo: .caption))
                        .foregroundStyle(Color.green)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.green.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                Text(Language.isRTL()
                     ? "يمكنك توليد مقاسات وألوان وأوزان متعددة لهذا المنتج وتحديد سعر ومخزون خاص لكل تركيبة."
                     : "You can generate multiple sizes, colors, and weights with custom price and stock per combination.")
                    .font(PPFont.regular(12, relativeTo: .caption))
                    .foregroundStyle(Color(UIColor.secondaryLabel))
            }

            Button(action: openVariantStudio) {
                HStack(spacing: 6) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 13, weight: .bold))
                    Text(belongsToVariantFamily
                         ? (Language.isRTL() ? "فتح استوديو الخيارات والمصفوفة" : "Open Options & Matrix Studio")
                         : (Language.isRTL() ? "تفعيل الخيارات وتجهيز الاستوديو" : "Enable Options & Open Studio")
                    )
                    .font(PPFont.bold(13, relativeTo: .subheadline))
                    Spacer()
                    Image(systemName: Language.isRTL() ? "chevron.left" : "chevron.right")
                        .font(.system(size: 11, weight: .bold))
                }
                .foregroundStyle(primaryAccent)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(minHeight: 48)
                .background(surfaceBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .padding(16)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(hairlineColor.opacity(0.40), lineWidth: 0.5))
    }

    // MARK: - 9. Marketplace Catalog Visibility & Status

    private var marketplaceVisibilityDeck: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader(
                title: Language.isRTL() ? "حالة النشر والظهور في متجر بيور بيتس" : "Catalog Visibility & Storefront Radar",
                subtitle: Language.isRTL() ? "التحكم في ظهور المنتج وتوفر الطلب الفوري" : "Control live consumer visibility and instant ordering",
                symbol: "antenna.radiowaves.left.and.right"
            )

            // Market Publication Toggle
            Toggle(isOn: $showInAppMarket) {
                HStack(spacing: 10) {
                    Image(systemName: "globe.badge.chevron.backward")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(primaryAccent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Language.isRTL() ? "معروض في متجر بيور بيتس" : "Live in Pure Pets Consumer App")
                            .font(PPFont.bold(13, relativeTo: .subheadline))
                            .foregroundStyle(Color(UIColor.label))
                        Text(Language.isRTL() ? "يظهر لجميع العملاء في السوق الرقمي" : "Visible across consumer discovery feeds")
                            .font(PPFont.regular(11, relativeTo: .caption2))
                            .foregroundStyle(Color(UIColor.secondaryLabel))
                    }
                }
            }
            .toggleStyle(SwitchToggleStyle(tint: primaryAccent))
            .disabled(isEditing)
            if isEditing {
                Text(Language.isRTL() ? "لتغيير حالة النشر، استخدم إجراءات النشر والأرشفة في قائمة المنتجات." : "To change publication status, use the publish and archive actions in your product list.")
                    .font(PPFont.regular(13, relativeTo: .footnote))
                    .foregroundStyle(Color(uiColor: .ppTextSecondary))
            }

            // Stock availability is derived by the server from quantity.
            Toggle(isOn: .constant(quantity > 0)) {
                HStack(spacing: 10) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Language.isRTL() ? "متوفر بالمخزون" : "Stock availability")
                            .font(PPFont.bold(13, relativeTo: .subheadline))
                            .foregroundStyle(Color(UIColor.label))
                        Text(Language.isRTL() ? "يتم احتساب التوفر من الكمية" : "Derived from recorded quantity")
                            .font(PPFont.regular(11, relativeTo: .caption2))
                            .foregroundStyle(Color(UIColor.secondaryLabel))
                    }
                }
            }
            .toggleStyle(SwitchToggleStyle(tint: Color.green))
            .disabled(true)
            Text(Language.isRTL() ? "يتحدد توفر المخزون حسب الكمية المسجلة." : "Stock availability is determined by the recorded quantity.")
                .font(PPFont.regular(13, relativeTo: .footnote))
                .foregroundStyle(Color(uiColor: .ppTextSecondary))
        }
        .padding(16)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(hairlineColor.opacity(0.40), lineWidth: 0.5))
    }

    // MARK: - Catalyst Action Dock

    private var catalystActionDock: some View {
        VStack(spacing: 0) {
            Divider().overlay(hairlineColor)
            if let err = errorMessage {
                errorBanner(err)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }
            Button(action: saveMarketProduct) {
                HStack(spacing: 8) {
                    if isSaving {
                        ProgressView().tint(.white)
                        Text(savingStatusMessage)
                            .font(PPFont.bold(15, relativeTo: .headline))
                    } else {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 16, weight: .bold))
                        Text(isEditing
                             ? (Language.isRTL() ? "حفظ وتحديث بيانات المنتج" : "Save Product Updates")
                             : (Language.isRTL() ? "نشر وتثبيت المنتج في السوق" : "Publish Product to Market")
                        )
                        .font(PPFont.bold(16, relativeTo: .headline))
                        Image(systemName: Language.isRTL() ? "chevron.left" : "chevron.right")
                            .font(.system(size: 12, weight: .black))
                    }
                }
                .foregroundStyle(isFormValid ? Color.white : Color(uiColor: .ppTextSecondary))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .frame(minHeight: 52)
                .background(isFormValid ? primaryBrandPink : surfaceBackground, in: RoundedRectangle(cornerRadius: 15))
            }
            .disabled(!isFormValid || isSaving)
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 12)
        }
        .background(cardBackground)
    }

    // MARK: - Saving HUD Overlay

    private var savingHUDOverlay: some View {
        ZStack {
            Color.black.opacity(0.32).ignoresSafeArea()
            HStack(spacing: 14) {
                ProgressView()
                    .tint(primaryAccent)
                    .frame(width: 46, height: 46)
                    .background(surfaceBackground, in: RoundedRectangle(cornerRadius: 15))
                    .accessibilityHidden(true)
                Text(savingStatusMessage.isEmpty
                     ? (Language.isRTL() ? "جارٍ نشر المنتج في السوق..." : "Publishing to catalog...")
                     : savingStatusMessage)
                    .font(PPFont.bold(17, relativeTo: .headline))
                    .foregroundStyle(Color(uiColor: .ppTextPrimary))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(18)
            .frame(maxWidth: 360)
            .background(cardBackground, in: RoundedRectangle(cornerRadius: 22))
            .padding(24)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.updatesFrequently)
        }
        .transition(.opacity)
    }

    // MARK: - Error Banner

    private func errorBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Color.red)
            Text(text)
                .font(PPFont.medium(12.5, relativeTo: .caption))
                .foregroundStyle(Color.red)
            Spacer()
            Button(action: { errorMessage = nil }) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color.red)
            }
        }
        .padding(12)
        .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.red.opacity(0.25), lineWidth: 0.75))
    }

    // MARK: - Section Header Reusable Primitive

    private func sectionHeader(title: String, subtitle: String, symbol: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(primaryAccent)
                .frame(width: 36, height: 36)
                .background(surfaceBackground, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(PPFont.bold(17, relativeTo: .headline))
                    .foregroundStyle(Color(uiColor: .ppTextPrimary))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle)
                    .font(PPFont.regular(13, relativeTo: .footnote))
                    .foregroundStyle(Color(uiColor: .ppTextSecondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: - Computed State Helpers

    private var conditionDisplayTitle: String {
        guard let isNewCondition else {
            return Language.get("MarketItemConditionChoose", alter: "اختر الحالة")
        }
        return Language.get(isNewCondition ? "New" : "Used", alter: isNewCondition ? "جديد" : "مستعمل")
    }

    private var isFormValid: Bool {
        let trimmedName = nameAr.trimmingCharacters(in: .whitespacesAndNewlines)
        let price = PPMarketNumericInput.parse(priceString) ?? 0
        return !trimmedName.isEmpty && price.isFinite && price > 0 && isNewCondition != nil
    }

    private var draftFingerprint: [String] {
        [nameAr, nameEn, descAr, descEn, priceString, wholesalePriceString,
         String(quantity), sku, barcode, isNewCondition.map { $0 ? "new" : "used" } ?? "unset", String(hasOffer), discountType.rawValue,
         discountPercentString, discountAmountString, String(accessKindType.rawValue),
         String(selectedSpeciesID), selectedSpeciesName, String(selectedSubCategoryID),
         String(showInAppMarket), String(belongsToVariantFamily),
         variantFamilyID, variantCombinationLabel] + cloudImageURLs
    }

    private var hasUnsavedEdits: Bool {
        guard let initialDraft else { return false }
        return draftFingerprint != initialDraft || !localImages.isEmpty
    }

    private var completionProgress: Double {
        var score: Double = 0.1
        if !nameAr.trimmingCharacters(in: .whitespaces).isEmpty { score += 0.25 }
        if (PPMarketNumericInput.parse(priceString) ?? 0) > 0 { score += 0.25 }
        if !descAr.trimmingCharacters(in: .whitespaces).isEmpty { score += 0.15 }
        if (cloudImageURLs.count + localImages.count) > 0 { score += 0.25 }
        return min(score, 1.0)
    }

    private var computedFinalPrice: Double {
        let base = PPMarketNumericInput.parse(priceString) ?? 0
        guard hasOffer && base > 0 else { return base }

        if discountType == .percent {
            let pct = PPMarketNumericInput.parse(discountPercentString) ?? 0
            if pct > 0 {
                return max(0, base - (base * (pct / 100.0)))
            }
        } else {
            let amt = PPMarketNumericInput.parse(discountAmountString) ?? 0
            if amt > 0 {
                return max(0, base - amt)
            }
        }
        return base
    }

    private var calculatedDiscountPercentage: Double {
        let base = PPMarketNumericInput.parse(priceString) ?? 0
        guard hasOffer && base > 0 else { return 0 }

        if discountType == .percent {
            return PPMarketNumericInput.parse(discountPercentString) ?? 0
        } else {
            let amt = PPMarketNumericInput.parse(discountAmountString) ?? 0
            return (amt / base) * 100.0
        }
    }

    private var selectedSpeciesEmoji: String {
        speciesItems.first(where: { $0.id == selectedSpeciesID })?.emoji ?? "🐾"
    }

    private var selectedSpeciesLocalizedName: String {
        speciesItems.first(where: { $0.id == selectedSpeciesID })?.localizedTitle ?? selectedSpeciesName
    }

    // MARK: - Photo Picker Processing

    private func handlePhotoPickerSelection(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        
        Task {
            for item in items {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    await MainActor.run {
                        if (cloudImageURLs.count + localImages.count) < 5 {
                            localImages.append(image)
                        }
                    }
                }
            }
            
            await MainActor.run {
                photoPickerItems = []
            }
        }
    }

    // MARK: - Variant Studio Presentation

    private func openVariantStudio() {
        
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let rootVC = windowScene.windows.first?.rootViewController else { return }

        var targetItem = itemToEdit
        if targetItem == nil {
            // Synthesize transient item
            targetItem = PPProviderMarketItem()
            targetItem?.name = nameAr
            targetItem?.nameEn = nameEn
            if let selectedConditionIsNew = isNewCondition {
                targetItem?.condition = selectedConditionIsNew ? 1 : 2
                targetItem?.isNew = selectedConditionIsNew
            }
            targetItem?.price = PPMarketNumericInput.parse(priceString) ?? 0
            targetItem?.quantity = quantity
        }

        guard let selectedConditionIsNew = isNewCondition else {
            errorMessage = Language.get("MarketItemConditionRequired", alter: "اختر حالة المنتج قبل الحفظ.")
            return
        }

        if let item = targetItem {
            let accessoryDraft = item.asPetAccessory()
            accessoryDraft.condition = selectedConditionIsNew ? .new : .used
            accessoryDraft.isNew = selectedConditionIsNew
            let host = PPAccessoryVariantStudioHostController(accessory: accessoryDraft)
            host.onSaved = { accessory in
                isNewCondition = accessory.isNew
                belongsToVariantFamily = true
                variantFamilyID = accessory.productFamilyId ?? ""
                variantCombinationLabel = accessory.sku ?? ""
                if accessory.price.doubleValue > 0 {
                    priceString = String(format: "%.2f", accessory.price.doubleValue)
                }
                quantity = accessory.quantity
            }
            let nav = UINavigationController(rootViewController: host)
            nav.modalPresentationStyle = .pageSheet
            rootVC.present(nav, animated: true)
        }
    }

    // MARK: - Save & Firebase Persistence Engine

    private func saveMarketProduct() {
        guard !isSaving else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)

        let trimmedName = nameAr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            errorMessage = Language.isRTL() ? "يرجى كتابة اسم المنتج باللغة العربية" : "Please enter the Arabic product name"
            return
        }

        let basePrice = PPMarketNumericInput.parse(priceString) ?? 0
        guard basePrice.isFinite, basePrice > 0 else {
            errorMessage = Language.isRTL() ? "يرجى تحديد سعر بيع صحيح للمنتج" : "Please enter a valid price"
            return
        }

        guard let selectedConditionIsNew = isNewCondition else {
            errorMessage = Language.get("MarketItemConditionRequired", alter: "اختر حالة المنتج قبل الحفظ.")
            return
        }

        let wholesale = wholesalePriceString.isEmpty ? 0 : (PPMarketNumericInput.parse(wholesalePriceString) ?? .nan)
        let discount = discountType == .percent ? PPMarketNumericInput.parse(discountPercentString) : PPMarketNumericInput.parse(discountAmountString)
        guard wholesale.isFinite, wholesale >= 0,
              !hasOffer || (discount.map { $0.isFinite && $0 > 0 && $0 <= (discountType == .percent ? 100 : basePrice) } ?? false) else {
            errorMessage = Language.isRTL() ? "تحقق من سعر الجملة وقيمة الخصم." : "Check the wholesale price and discount amount."
            return
        }
        isSaving = true
        errorMessage = nil
        savingStatusMessage = Language.isRTL() ? "جارٍ إعداد بيانات المنتج..." : "Preparing product payload..."

        Task {
            do {
                // 1. Upload new local images to Firebase Storage
                var finalUploadedURLs = cloudImageURLs
                if !localImages.isEmpty {
                    await MainActor.run {
                        savingStatusMessage = Language.isRTL() ? "جارٍ رفع صور المنتج السحابية..." : "Uploading product images..."
                    }
                    let newURLs = try await uploadImagesToFirebaseStorage(images: localImages)
                    finalUploadedURLs.append(contentsOf: newURLs)
                }

                // 2. Build Authoritative Fields Payload
                let dp = (hasOffer && discountType == .percent) ? (PPMarketNumericInput.parse(discountPercentString) ?? 0) : 0
                let da = (hasOffer && discountType == .fixed) ? (PPMarketNumericInput.parse(discountAmountString) ?? 0) : 0
                let wp = PPMarketNumericInput.parse(wholesalePriceString) ?? 0

                var fields: [String: Any] = [
                    "condition": selectedConditionIsNew ? 1 : 2,
                    "isNew": selectedConditionIsNew,
                    "name": trimmedName,
                    "nameEn": nameEn.trimmingCharacters(in: .whitespacesAndNewlines),
                    "desc": descAr,
                    "descEn": descEn,
                    "price": basePrice,
                    "quantity": quantity,
                    "petMainCategoryID": selectedSpeciesID,
                    "petMainCategoryName": selectedSpeciesLocalizedName,
                    "petSubCategoryID": selectedSubCategoryID,
                    "accessKindType": accessKindType.rawValue,
                    "hasOffer": hasOffer && (dp > 0 || da > 0),
                    "imageURLsArray": finalUploadedURLs,
                    "discountPercent": dp,
                    "discountAmount": da
                ]

                if !sku.trimmingCharacters(in: .whitespaces).isEmpty {
                    fields["sku"] = sku.trimmingCharacters(in: .whitespaces)
                }
                if !barcode.trimmingCharacters(in: .whitespaces).isEmpty {
                    fields["barcode"] = barcode.trimmingCharacters(in: .whitespaces)
                }
                if wp > 0 {
                    fields["wholesalePrice"] = wp
                }
                if !isEditing {
                    fields["showInAppMarket"] = showInAppMarket
                }

                // 3. Commit through PPProviderMarketplaceManager
                await MainActor.run {
                    savingStatusMessage = Language.isRTL() ? "جارٍ نشر المنتج في السوق الرقمي..." : "Publishing to catalog..."
                }

                if let existingItem = itemToEdit, !existingItem.itemID.isEmpty {
                    let itemID = existingItem.itemID
                    // Update
                    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                        PPProviderMarketplaceManager.shared().updateMarketItem(itemID, fields: fields) { success, msg, error in
                            if success {
                                continuation.resume()
                            } else {
                                continuation.resume(throwing: error ?? NSError(domain: "PPMarket", code: 500, userInfo: [NSLocalizedDescriptionKey: msg ?? "Failed to update item"]))
                            }
                        }
                    }
                } else {
                    // Create
                    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                        PPProviderMarketplaceManager.shared().createMarketItem(fields) { success, itemID, msg, error in
                            if success && itemID != nil {
                                continuation.resume()
                            } else {
                                continuation.resume(throwing: error ?? NSError(domain: "PPMarket", code: 500, userInfo: [NSLocalizedDescriptionKey: msg ?? "Failed to create item"]))
                            }
                        }
                    }
                }

                // Success
                await MainActor.run {
                    self.isSaving = false
                    self.initialDraft = self.draftFingerprint
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    PPToast.toast(Language.isRTL() ? "تم نشر المنتج في السوق بنجاح" : "Product published successfully", style: .success, haptic: true, duration: 2.0)
                    self.onSaved()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        self.onDismiss()
                    }
                }
            } catch {
                await MainActor.run {
                    self.isSaving = false
                    self.errorMessage = error.localizedDescription
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                }
            }
        }
    }

    private func uploadImagesToFirebaseStorage(images: [UIImage]) async throws -> [String] {
        guard !images.isEmpty else { return [] }
        guard let uid = PPProSessionCoordinator.shared().activeUID,
              !uid.isEmpty,
              let storage = PPProSessionCoordinator.shared().activeStorage() else {
            throw NSError(
                domain: PPProSessionCoordinatorErrorDomain,
                code: PPProSessionCoordinatorErrorCode.transitionRequired.rawValue,
                userInfo: [NSLocalizedDescriptionKey: Language.isRTL() ? "انتهت الجلسة النشطة. يرجى إعادة المحاولة." : "Active session unavailable. Please sign in again."]
            )
        }
        let storageRef = storage.reference()
        var uploadedURLs: [String] = []

        for (idx, image) in images.enumerated() {
            guard let data = image.jpegData(compressionQuality: 0.82) else { continue }
            let filename = "\(uid)_\(Int(Date().timeIntervalSince1970 * 1000))_\(idx).jpg"
            let imagePath = "marketplace_items/\(uid)/images/\(filename)"
            let ref = storageRef.child(imagePath)

            let metadata = StorageMetadata()
            metadata.contentType = "image/jpeg"
            metadata.customMetadata = [
                "uploaded_by": uid,
                "media_type": "marketplace_product_image"
            ]

            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                ref.putData(data, metadata: metadata) { _, error in
                    if let error = error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(returning: ())
                    }
                }
            }
            let downloadURL: URL = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
                ref.downloadURL { url, error in
                    if let error = error {
                        continuation.resume(throwing: error)
                    } else if let url = url {
                        continuation.resume(returning: url)
                    } else {
                        continuation.resume(throwing: NSError(domain: "PPStorage", code: -1, userInfo: [NSLocalizedDescriptionKey: "Missing download URL"]))
                    }
                }
            }
            uploadedURLs.append(downloadURL.absoluteString)
        }
        return uploadedURLs
    }
}

// MARK: - UIKit Objective-C Hosting Bridge Controller

@objc(PPProviderMarketItemStudioHostingController)
public final class PPProviderMarketItemStudioHostingController: UIViewController {
    private let itemToEdit: PPProviderMarketItem?
    private let initialAccessKindType: NSInteger
    private let onDismissHandler: (() -> Void)?
    private let onSavedHandler: (() -> Void)?
    private var hostingController: UIHostingController<PPProviderMarketItemStudioScreen>?

    @objc public init(
        marketItem: PPProviderMarketItem?,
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

    public override func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = UIColor.systemGroupedBackground

        let studioView = PPProviderMarketItemStudioScreen(
            itemToEdit: self.itemToEdit,
            initialAccessKindType: Int(self.initialAccessKindType),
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
