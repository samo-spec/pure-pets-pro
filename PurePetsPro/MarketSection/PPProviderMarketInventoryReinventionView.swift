//
//  PPProviderMarketInventoryReinventionView.swift
//  PurePetsPro
//
//  Exact Pure Pets Admin Inventory UI & Behavior Parity for Pure Pets Pro
//  - Sovereign Top Navigation Bar (back, title + live count subtitle, crimson +, branches button)
//  - Collapsible Branch Inventory Hero Card (valuation, availability %, 3-segment health bar,
//    4 KPI filter columns, 5 catalog filter tiles, low-stock footnote, visible count)
//  - FlagshipInventoryCard & Expandable Variant Family Rows with unified (- / pencil / +)
//    stepper capsule, tactile quantity pad, and item action menu sheet
//  - Floating Bottom Search Dock with live match count, clear, keyboard dismiss & PPBarcodeScannerSheet
//  - 100% server-confirmed stock commands via onCommandRequested & backward-compatible Obj-C bridge
//

import SwiftUI
import UIKit

// MARK: - Reusable PurePets Font System (Beiruti Family)

public enum PPFont {
    public static func bold(_ size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        PPBrandFont.registerIfNeeded()
        return Font.custom("Beiruti-Bold", size: size, relativeTo: style)
    }

    public static func medium(_ size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        PPBrandFont.registerIfNeeded()
        return Font.custom("Beiruti-Medium", size: size, relativeTo: style)
    }

    public static func regular(_ size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        PPBrandFont.registerIfNeeded()
        return Font.custom("Beiruti-Regular", size: size, relativeTo: style)
    }
}

// MARK: - Admin Surface Palette & Hex Helper

private enum PPAdminPalette {
    static let background = Color(uiColor: .systemGroupedBackground)
    static let surface = Color(uiColor: .secondarySystemGroupedBackground)
    static let control = Color(uiColor: .tertiarySystemGroupedBackground)
    static let primaryText = Color(uiColor: .label)
    static let secondaryText = Color(uiColor: .secondaryLabel)
    static let tertiaryText = Color(uiColor: .tertiaryLabel)
    static let borderSubtle = Color(uiColor: .separator).opacity(0.32)
    static let crimson = Color(red: 0.78, green: 0.12, blue: 0.30)
    static let crimsonPressed = Color(red: 0.66, green: 0.09, blue: 0.24)
    static let crimsonSoft = Color(red: 0.78, green: 0.12, blue: 0.30).opacity(0.11)
    static let success = Color(red: 0.14, green: 0.72, blue: 0.38)
    static let warning = Color(red: 0.94, green: 0.56, blue: 0.12)
    static let error = Color(red: 0.88, green: 0.22, blue: 0.26)
}

private extension Color {
    init?(ppHex: String) {
        let cleaned = ppHex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else { return nil }
        let r = Double((value & 0xFF0000) >> 16) / 255.0
        let g = Double((value & 0x00FF00) >> 8) / 255.0
        let b = Double(value & 0x0000FF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}

private extension String {
    var ppEnglishDigits: String {
        let map: [Character: Character] = [
            "٠": "0", "١": "1", "٢": "2", "٣": "3", "٤": "4",
            "٥": "5", "٦": "6", "٧": "7", "٨": "8", "٩": "9",
            "۰": "0", "۱": "1", "۲": "2", "۳": "3", "۴": "4",
            "۵": "5", "۶": "6", "۷": "7", "۸": "8", "۹": "9"
        ]
        return String(self.map { map[$0] ?? $0 })
    }
}

private extension Int {
    var ppEnglishDigits: String {
        let fmt = NumberFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.numberStyle = .none
        return fmt.string(from: NSNumber(value: self)) ?? "\(self)"
    }
}

// MARK: - Taxonomy & Filter Models (Exact Admin Parity)

public enum PPInventoryKind: Int, CaseIterable, Identifiable {
    case all = 0
    case accessory = 1
    case food = 2
    case liveAnimal = 3
    case medicine = 4

    public var id: Int { rawValue }

    public func title(isRTL: Bool) -> String {
        switch self {
        case .all: return isRTL ? "إدارة المخزون" : "Inventory"
        case .food: return isRTL ? "إدارة الطعام" : "Food Management"
        case .liveAnimal: return isRTL ? "الحيوانات الأليفة" : "Live Pets"
        case .medicine: return isRTL ? "إدارة الأدوية" : "Medicines Management"
        case .accessory: return isRTL ? "إدارة الإكسسوارات" : "Accessories Management"
        }
    }

    public func badgeTitle(isRTL: Bool) -> String {
        switch self {
        case .all: return isRTL ? "إكسسوارات عامة" : "General Accessories"
        case .food: return isRTL ? "طعام وغذاء" : "Pet Food"
        case .liveAnimal: return isRTL ? "حيوانات أليفة" : "Live Pets"
        case .medicine: return isRTL ? "أدوية وعناية" : "Medicine & Care"
        case .accessory: return isRTL ? "إكسسوارات عامة" : "General Accessories"
        }
    }

    public var iconName: String {
        switch self {
        case .all: return "tag"
        case .food: return "leaf"
        case .liveAnimal: return "pawprint"
        case .medicine: return "cross.case"
        case .accessory: return "tag"
        }
    }

    public var themeColor: Color {
        switch self {
        case .all: return Color(red: 0.32, green: 0.36, blue: 0.44)
        case .food: return Color(red: 0.95, green: 0.55, blue: 0.15)
        case .liveAnimal: return Color(red: 0.05, green: 0.72, blue: 0.50)
        case .medicine: return Color(red: 0.20, green: 0.58, blue: 0.95)
        case .accessory: return Color(red: 0.88, green: 0.18, blue: 0.38)
        }
    }
}

public enum PPAdminInventoryFilter: String, CaseIterable, Identifiable {
    case all
    case available
    case lowStock
    case outOfStock
    case discounted
    case conditionNew
    case conditionUsed
    case hasOptions
    case noOptions

    public var id: String { rawValue }
}

public enum PPStockHealth: Equatable {
    case outOfStock
    case critical(count: Int)
    case healthy(count: Int)

    public var count: Int {
        switch self {
        case .outOfStock: return 0
        case .critical(let c): return c
        case .healthy(let c): return c
        }
    }

    public func label(isRTL: Bool) -> String {
        switch self {
        case .outOfStock: return isRTL ? "نفذ" : "Out"
        case .critical: return isRTL ? "منخفض" : "Low"
        case .healthy: return isRTL ? "متوفر" : "In Stock"
        }
    }

    public var symbol: String {
        switch self {
        case .outOfStock: return "minus.circle"
        case .critical: return "exclamationmark.circle"
        case .healthy: return "checkmark.circle"
        }
    }

    public var tintColor: Color {
        switch self {
        case .outOfStock: return PPAdminPalette.error
        case .critical: return PPAdminPalette.warning
        case .healthy: return PPAdminPalette.success
        }
    }
}

// MARK: - Product Model

public struct PPInventoryItemModel: Identifiable, Hashable {
    public let id: String
    public var nameAr: String
    public var nameEn: String
    public var categoryAr: String
    public var categoryEn: String
    public var price: Double
    public var originalPrice: Double?
    public var finalPrice: Double
    public var costPrice: Double
    public var wholesalePrice: Double
    public var hasOffer: Bool
    public var discountPercent: Int?
    public var discountAmount: Double
    public var stock: Int
    public var kind: PPInventoryKind
    public var isNew: Bool
    public var hasCondition: Bool
    public var isListedInApp: Bool
    public var isArchived: Bool
    public var imageURLs: [String]
    public var sku: String
    public var barcode: String?
    public var sizeText: String
    public var revision: Int
    public var updatedAt: Date
    public var petCategoryName: String?
    public var isLiveAnimal: Bool
    public var requiresPrescription: Bool

    // Variant Family Metadata
    public var productFamilyId: String?
    public var isVariant: Bool
    public var isDefaultVariant: Bool
    public var variantSortOrder: Int
    public var variantColorHex: String?
    public var variantColorNameAr: String?
    public var variantColorNameEn: String?
    public var variantOptionSummary: String?

    public var showInAppMarket: Bool {
        get { isListedInApp }
        set { isListedInApp = newValue }
    }

    public var hasActiveOffer: Bool {
        get { hasOffer }
        set { hasOffer = newValue }
    }

    public var imageURL: String? { imageURLs.first }

    public init(
        id: String,
        nameAr: String,
        nameEn: String,
        categoryAr: String = "",
        categoryEn: String = "",
        price: Double,
        originalPrice: Double? = nil,
        finalPrice: Double = 0,
        costPrice: Double = 0,
        wholesalePrice: Double = 0,
        hasOffer: Bool = false,
        discountPercent: Int? = nil,
        discountAmount: Double = 0,
        stock: Int,
        kind: PPInventoryKind,
        isNew: Bool = true,
        hasCondition: Bool = true,
        isListedInApp: Bool = true,
        isArchived: Bool = false,
        imageURLs: [String] = [],
        sku: String = "",
        barcode: String? = nil,
        sizeText: String = "",
        revision: Int = 0,
        updatedAt: Date = Date(),
        petCategoryName: String? = nil,
        isLiveAnimal: Bool = false,
        requiresPrescription: Bool = false,
        productFamilyId: String? = nil,
        isVariant: Bool = false,
        isDefaultVariant: Bool = false,
        variantSortOrder: Int = 0,
        variantColorHex: String? = nil,
        variantColorNameAr: String? = nil,
        variantColorNameEn: String? = nil,
        variantOptionSummary: String? = nil
    ) {
        self.id = id
        self.nameAr = nameAr
        self.nameEn = nameEn
        self.categoryAr = categoryAr
        self.categoryEn = categoryEn
        self.price = price
        self.originalPrice = originalPrice
        self.finalPrice = finalPrice > 0 ? finalPrice : price
        self.costPrice = costPrice
        self.wholesalePrice = wholesalePrice
        self.hasOffer = hasOffer
        self.discountPercent = discountPercent
        self.discountAmount = discountAmount
        self.stock = stock
        self.kind = kind
        self.isNew = isNew
        self.hasCondition = hasCondition
        self.isListedInApp = isListedInApp
        self.isArchived = isArchived
        self.imageURLs = imageURLs
        self.sku = sku
        self.barcode = barcode
        self.sizeText = sizeText
        self.revision = revision
        self.updatedAt = updatedAt
        self.petCategoryName = petCategoryName
        self.isLiveAnimal = isLiveAnimal
        self.requiresPrescription = requiresPrescription
        self.productFamilyId = productFamilyId
        self.isVariant = isVariant
        self.isDefaultVariant = isDefaultVariant
        self.variantSortOrder = variantSortOrder
        self.variantColorHex = variantColorHex
        self.variantColorNameAr = variantColorNameAr
        self.variantColorNameEn = variantColorNameEn
        self.variantOptionSummary = variantOptionSummary
    }

    // Legacy initializer preserved for PPProviderMarketItemDetailHostingController
    public init(
        id: String,
        nameAr: String,
        nameEn: String,
        kind: PPInventoryKind,
        price: Double,
        originalPrice: Double? = nil,
        stock: Int,
        isListedInApp: Bool = true,
        hasActiveOffer: Bool = false,
        imageURL: String? = nil,
        sku: String = "",
        barcode: String? = nil,
        updatedAt: Date = Date(),
        petCategoryName: String? = nil,
        isLiveAnimal: Bool = false,
        requiresPrescription: Bool = false
    ) {
        self.init(
            id: id,
            nameAr: nameAr,
            nameEn: nameEn,
            categoryAr: petCategoryName ?? "",
            categoryEn: petCategoryName ?? "",
            price: price,
            originalPrice: originalPrice,
            finalPrice: price,
            hasOffer: hasActiveOffer,
            stock: stock,
            kind: kind,
            isListedInApp: isListedInApp,
            imageURLs: imageURL.map { [$0] } ?? [],
            sku: sku,
            barcode: barcode,
            updatedAt: updatedAt,
            petCategoryName: petCategoryName,
            isLiveAnimal: isLiveAnimal,
            requiresPrescription: requiresPrescription
        )
    }

    public var stockHealth: PPStockHealth {
        if stock <= 0 { return .outOfStock }
        if stock <= 3 { return .critical(count: stock) }
        return .healthy(count: stock)
    }

    public var effectivePrice: Double {
        if finalPrice > 0 { return finalPrice }
        return price
    }

    public var hasActiveDiscount: Bool {
        if hasOffer && ((discountPercent ?? 0) > 0 || discountAmount > 0) { return true }
        return finalPrice > 0 && price > finalPrice + 0.001
    }

    public var hasVariantOptions: Bool {
        if isVariant { return true }
        if let family = productFamilyId, !family.isEmpty { return true }
        if let summary = variantOptionSummary, !summary.isEmpty { return true }
        if let hex = variantColorHex, !hex.isEmpty { return true }
        return false
    }

    public var isNewCondition: Bool {
        hasCondition ? isNew : true
    }

    public var isUsedCondition: Bool {
        hasCondition && !isNew
    }

    public func displayName(isRTL: Bool) -> String {
        let primary = isRTL ? nameAr : nameEn
        let fallback = isRTL ? nameEn : nameAr
        let cleaned = primary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleaned.isEmpty { return cleaned }
        let fb = fallback.trimmingCharacters(in: .whitespacesAndNewlines)
        return fb.isEmpty ? (isRTL ? "صنف بدون اسم" : "Unnamed Item") : fb
    }

    public func displayCategory(isRTL: Bool) -> String {
        let primary = (isRTL ? categoryAr : categoryEn).trimmingCharacters(in: .whitespacesAndNewlines)
        if !primary.isEmpty { return primary }
        return kind.badgeTitle(isRTL: isRTL)
    }

    public func variantLabel(isRTL: Bool) -> String {
        if let summary = variantOptionSummary, !summary.isEmpty { return summary }
        let color = isRTL ? variantColorNameAr : variantColorNameEn
        if let color, !color.isEmpty { return color }
        return isRTL ? "خيارات" : "Options"
    }

    public func formattedPrice(isRTL: Bool) -> String {
        let val = effectivePrice
        let isWhole = abs(val.rounded() - val) < 0.005
        let num = isWhole ? String(format: "%.0f", val) : String(format: "%.2f", val)
        return isRTL ? "\(num.ppEnglishDigits) ر.ق" : "QAR \(num.ppEnglishDigits)"
    }

    public func formattedOriginalPrice(isRTL: Bool) -> String {
        let val = price
        let isWhole = abs(val.rounded() - val) < 0.005
        let num = isWhole ? String(format: "%.0f", val) : String(format: "%.2f", val)
        return isRTL ? "\(num.ppEnglishDigits) ر.ق" : "QAR \(num.ppEnglishDigits)"
    }

    public static func from(_ m: PPProviderMarketItem) -> PPInventoryItemModel {
        let kindVal = PPInventoryKind(rawValue: Int(m.accessKindType)) ?? .accessory
        let catName = (m.petMainCategoryName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let colorDict = m.variantColorDictionary
        let colorHex = (colorDict?["hex"] as? String) ?? (colorDict?["colorHex"] as? String)
        let colorAr = (colorDict?["nameAr"] as? String) ?? (colorDict?["name"] as? String)
        let colorEn = (colorDict?["nameEn"] as? String) ?? colorAr

        var summaryParts: [String] = []
        if let snapshots = m.selectedOptionsSnapshot {
            for snap in snapshots {
                if let val = snap["valueName"] as? String, !val.isEmpty {
                    summaryParts.append(val)
                } else if let val = snap["label"] as? String, !val.isEmpty {
                    summaryParts.append(val)
                }
            }
        }
        if summaryParts.isEmpty, let c = (Language.isRTL() ? colorAr : colorEn), !c.isEmpty {
            summaryParts.append(c)
        }
        let summary = summaryParts.isEmpty ? nil : summaryParts.joined(separator: " • ")

        let urls = m.imageURLsArray.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let cleanFamily: String? = {
            let f = (m.productFamilyId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return f.isEmpty ? nil : f
        }()

        let cleanBarcode = (m.barcode ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let dpInt: Int? = m.discountPercent.map { Int($0.doubleValue.rounded()) }
        return PPInventoryItemModel(
            id: m.itemID.isEmpty ? UUID().uuidString : m.itemID,
            nameAr: m.name,
            nameEn: m.nameEn ?? "",
            categoryAr: catName,
            categoryEn: catName,
            price: m.price,
            originalPrice: m.hasOffer ? m.price : nil,
            finalPrice: m.finalPrice > 0 ? m.finalPrice : m.price,
            costPrice: m.costPrice?.doubleValue ?? 0,
            wholesalePrice: m.wholesalePrice?.doubleValue ?? 0,
            hasOffer: m.hasOffer,
            discountPercent: dpInt,
            discountAmount: m.discountAmount?.doubleValue ?? 0,
            stock: max(0, Int(m.quantity)),
            kind: kindVal,
            isNew: m.isNew,
            hasCondition: m.hasCondition,
            isListedInApp: m.showInAppMarket,
            isArchived: m.isArchived,
            imageURLs: urls,
            sku: (m.sku ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            barcode: cleanBarcode.isEmpty ? nil : cleanBarcode,
            sizeText: "",
            revision: Int(m.revision),
            updatedAt: m.updatedAt ?? Date(),
            petCategoryName: m.petMainCategoryName,
            isLiveAnimal: m.accessKindType == 3,
            requiresPrescription: false,
            productFamilyId: cleanFamily,
            isVariant: m.isVariant,
            isDefaultVariant: m.isDefaultVariant,
            variantSortOrder: Int(m.variantSortOrder),
            variantColorHex: colorHex,
            variantColorNameAr: colorAr,
            variantColorNameEn: colorEn,
            variantOptionSummary: summary
        )
    }
}

public enum PPInventoryDisplayEntry: Identifiable {
    case single(PPInventoryItemModel)
    case family(familyId: String, primary: PPInventoryItemModel, variants: [PPInventoryItemModel])

    public var id: String {
        switch self {
        case .single(let item): return "single:\(item.id)"
        case .family(let familyId, _, _): return "family:\(familyId)"
        }
    }
}

// MARK: - Cockpit ViewModel

public final class PPInventoryCockpitViewModel: ObservableObject {
    @Published public var items: [PPInventoryItemModel] = []
    @Published public var searchText: String = ""
    @Published public var activeFilter: PPAdminInventoryFilter = .all
    @Published public var selectedKind: PPInventoryKind = .all
    @Published public var status: String = "loading"
    @Published public var statusMessage: String = ""
    @Published public var branchTitle: String = ""
    @Published var canTransfer = false
    @Published var scope = UUID()
    var transfer: ((String, Int) -> Void)?
    @Published public var isReadOnly: Bool = false
    @Published public var isSubmitting: Bool = false
    @Published public var bannerMessage: String = ""
    @Published public var bannerIsError: Bool = false
    @Published public var expandedFamilies: Set<String> = []
    @Published public var isHeroCollapsed: Bool {
        didSet {
            UserDefaults.standard.set(isHeroCollapsed, forKey: "pp_pro_inventory_hero_collapsed")
        }
    }

    var create: (() -> Void)?
    var edit: ((String) -> Void)?
    var offer: ((String) -> Void)?
    var branches: (() -> Void)?
    var selectBranch: (() -> Void)?
    var refresh: (() -> Void)?
    var command: ((String, [String], Int) -> Void)?

    public init() {
        self.isHeroCollapsed = UserDefaults.standard.bool(forKey: "pp_pro_inventory_hero_collapsed")
    }

    // MARK: Live Metrics (Exact Admin Formulas)

    public var activeItems: [PPInventoryItemModel] {
        items.filter { !$0.isArchived }
    }

    public var totalCount: Int { activeItems.count }

    public var availableCount: Int {
        activeItems.filter { $0.stock > 0 }.count
    }

    public var lowStockCount: Int {
        activeItems.filter { $0.stock > 0 && $0.stock <= 3 }.count
    }

    public var outOfStockCount: Int {
        activeItems.filter { $0.stock <= 0 }.count
    }

    public var healthyCount: Int {
        max(0, availableCount - lowStockCount)
    }

    public var discountedCount: Int {
        activeItems.filter { $0.hasActiveDiscount }.count
    }

    public var conditionNewCount: Int {
        activeItems.filter { $0.isNewCondition }.count
    }

    public var conditionUsedCount: Int {
        activeItems.filter { $0.isUsedCondition }.count
    }

    public var hasOptionsCount: Int {
        activeItems.filter { $0.hasVariantOptions }.count
    }

    public var noOptionsCount: Int {
        activeItems.filter { !$0.hasVariantOptions }.count
    }

    public var availabilityPercent: Int {
        guard totalCount > 0 else { return 0 }
        return Int((Double(availableCount) / Double(totalCount) * 100.0).rounded())
    }

    public var totalValuation: Double {
        activeItems.reduce(0.0) { $0 + ($1.effectivePrice * Double(max(0, $1.stock))) }
    }

    public var formattedValuation: String {
        let fmt = NumberFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.numberStyle = .decimal
        fmt.minimumFractionDigits = 2
        fmt.maximumFractionDigits = 2
        return fmt.string(from: NSNumber(value: totalValuation)) ?? String(format: "%.2f", totalValuation)
    }

    public var filteredItems: [PPInventoryItemModel] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return activeItems.filter { item in
            let filterMatches: Bool = {
                switch activeFilter {
                case .all: return true
                case .available: return item.stock > 0
                case .lowStock: return item.stock > 0 && item.stock <= 3
                case .outOfStock: return item.stock <= 0
                case .discounted: return item.hasActiveDiscount
                case .conditionNew: return item.isNewCondition
                case .conditionUsed: return item.isUsedCondition
                case .hasOptions: return item.hasVariantOptions
                case .noOptions: return !item.hasVariantOptions
                }
            }()
            guard filterMatches else { return false }

            if q.isEmpty { return true }
            return item.nameAr.lowercased().contains(q)
                || item.nameEn.lowercased().contains(q)
                || item.sku.lowercased().contains(q)
                || (item.barcode ?? "").lowercased().contains(q)
                || item.id.lowercased().contains(q)
                || item.categoryAr.lowercased().contains(q)
                || branchTitle.lowercased().contains(q)
        }
    }

    public var displayEntries: [PPInventoryDisplayEntry] {
        let list = filteredItems
        var grouped: [String: [PPInventoryItemModel]] = [:]
        var order: [String] = []

        for item in list {
            if let fid = item.productFamilyId, !fid.isEmpty {
                if grouped[fid] == nil { order.append("F:\(fid)") }
                grouped[fid, default: []].append(item)
            } else {
                order.append("S:\(item.id)")
            }
        }

        let byId = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0) })
        var entries: [PPInventoryDisplayEntry] = []

        for token in order {
            if token.hasPrefix("F:") {
                let fid = String(token.dropFirst(2))
                guard let members = grouped[fid], !members.isEmpty else { continue }
                if members.count == 1 {
                    entries.append(.single(members[0]))
                } else {
                    let sorted = members.sorted { lhs, rhs in
                        if lhs.isDefaultVariant != rhs.isDefaultVariant { return lhs.isDefaultVariant }
                        if lhs.variantSortOrder != rhs.variantSortOrder { return lhs.variantSortOrder < rhs.variantSortOrder }
                        return lhs.id < rhs.id
                    }
                    entries.append(.family(familyId: fid, primary: sorted[0], variants: sorted))
                }
            } else {
                let itemId = String(token.dropFirst(2))
                if let item = byId[itemId] {
                    entries.append(.single(item))
                }
            }
        }
        return entries
    }

    public func toggleFilter(_ filter: PPAdminInventoryFilter) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
            if activeFilter == filter && filter != .all {
                activeFilter = .all
            } else {
                activeFilter = filter
            }
        }
    }

    public func toggleFamilyExpansion(_ familyId: String) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            if expandedFamilies.contains(familyId) {
                expandedFamilies.remove(familyId)
            } else {
                expandedFamilies.insert(familyId)
            }
        }
    }

    public func reset(_ newStatus: String, message: String = "") {
        scope = UUID()
        expandedFamilies.removeAll()
        canTransfer = false
        branchTitle = ""
        items = []
        status = newStatus
        statusMessage = message
        isSubmitting = false
        bannerMessage = ""
        bannerIsError = false
    }

    public func updateFromMarketItems(_ marketItems: [PPProviderMarketItem]) {
        items = marketItems.map { PPInventoryItemModel.from($0) }
        status = "ready"
        statusMessage = ""
    }

    func execute(_ action: String, ids: [String], quantity: Int = 0) {
        guard !isReadOnly, !isSubmitting, !ids.isEmpty else { return }
        isSubmitting = true
        bannerMessage = ""
        bannerIsError = false
        command?(action, ids, quantity)
    }

    func finish(_ success: Bool, _ detail: String) {
        isSubmitting = false
        bannerIsError = !success
        bannerMessage = detail
    }
}

// MARK: - Main Inventory View (Exact Admin Parity)

public struct PPProviderMarketInventoryView: View {
    @ObservedObject var viewModel: PPInventoryCockpitViewModel
    let onDismiss: () -> Void

    @State private var showScanner = false
    @State private var actionSheetItem: PPInventoryItemModel?
    @State private var pendingTransfer: PPInventoryItemModel?
    @State private var quantityPadItem: PPInventoryItemModel?
    @State private var quantityPadInput: String = ""
    @FocusState private var isSearchFocused: Bool

    private var ar: Bool { Language.isRTL() }
    private func tr(_ arabic: String, _ english: String) -> String { ar ? arabic : english }

    public var body: some View {
        ZStack(alignment: .bottom) {
            PPAdminPalette.background.ignoresSafeArea()

            VStack(spacing: 0) {
                sovereignHeaderBar

                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 14) {
                        branchInventoryHeroCard

                        if !viewModel.bannerMessage.isEmpty {
                            statusBanner
                        }

                        contentSection
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 108)
                }
                .refreshable {
                    viewModel.refresh?()
                }
            }

            bottomFloatingSearchDock
        }
        .sheet(isPresented: $showScanner) {
            PPBarcodeScannerSheet(onScanned: { code in
                viewModel.searchText = code
                showScanner = false
            }, onCancel: {
                showScanner = false
            })
        }
        .onChange(of: viewModel.scope) { _ in
            pendingTransfer = nil
            quantityPadItem = nil
            actionSheetItem = nil
        }
        .sheet(item: $actionSheetItem, onDismiss: {
            guard let pending = pendingTransfer else { return }
            pendingTransfer = nil
            viewModel.transfer?(pending.id, pending.revision)
        }) { item in
            ScrollView { itemActionMenuSheet(item) }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $quantityPadItem) { item in
            tactileQuantityPadSheet(item)
                .presentationDetents([.height(340)])
                .presentationDragIndicator(.visible)
        }

    }

    // MARK: 1. Sovereign Top Navigation Bar

    private var sovereignHeaderBar: some View {
        HStack(spacing: 10) {
            Button(action: onDismiss) {
                Image(systemName: "arrow.backward")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(PPAdminPalette.primaryText)
                    .frame(width: 44, height: 44)
                    .background(PPAdminPalette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(PPAdminPalette.borderSubtle, lineWidth: 0.75)
                    )
                    .shadow(color: .black.opacity(0.04), radius: 6, x: 0, y: 2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("رجوع", "Back"))

            VStack(alignment: .leading, spacing: 2) {
                Text(viewModel.selectedKind.title(isRTL: ar))
                    .font(PPFont.bold(20, relativeTo: .title3))
                    .foregroundStyle(PPAdminPalette.primaryText)
                    .lineLimit(1)

                HStack(spacing: 5) {
                    Circle()
                        .fill(PPAdminPalette.success)
                        .frame(width: 6, height: 6)
                    Text(
                        ar
                        ? "مساحة عمل العمليات • \(viewModel.totalCount.ppEnglishDigits) صنف مسجل"
                        : "Operations Workspace • \(viewModel.totalCount.ppEnglishDigits) registered items"
                    )
                    .font(PPFont.medium(12, relativeTo: .caption))
                    .foregroundStyle(PPAdminPalette.success)
                    .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            if !viewModel.isReadOnly {
                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    viewModel.create?()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(
                            LinearGradient(
                                colors: [PPAdminPalette.crimson, PPAdminPalette.crimsonPressed],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                        .shadow(color: PPAdminPalette.crimson.opacity(0.32), radius: 8, x: 0, y: 4)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("إضافة صنف", "Add Item"))
            }

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                viewModel.branches?()
            } label: {
                Image(systemName: "slider.horizontal.2.square.on.square")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(PPAdminPalette.crimson)
                    .frame(width: 44, height: 44)
                    .background(PPAdminPalette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(PPAdminPalette.borderSubtle, lineWidth: 0.75)
                    )
                    .shadow(color: .black.opacity(0.04), radius: 6, x: 0, y: 2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("إدارة الفروع", "Manage Branches"))
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    // MARK: 2. Collapsible Branch Inventory Hero Card

    private var branchInventoryHeroCard: some View {
        VStack(spacing: 0) {
            // Top bar: Active Branch + Switcher + Collapse Chevron + Refresh
            HStack(spacing: 12) {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    viewModel.selectBranch?()
                } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(PPAdminPalette.crimsonSoft)
                                .frame(width: 44, height: 44)
                            Image(systemName: "building.2.fill")
                                .font(.system(size: 19, weight: .semibold))
                                .foregroundStyle(PPAdminPalette.crimson)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(tr("الفرع النشط حالياً", "Currently Active Branch"))
                                .font(PPFont.regular(12, relativeTo: .caption))
                                .foregroundStyle(PPAdminPalette.secondaryText)
                            Text(viewModel.branchTitle.isEmpty ? tr("اختر الفرع", "Select branch") : viewModel.branchTitle)
                                .font(PPFont.bold(16, relativeTo: .headline))
                                .foregroundStyle(PPAdminPalette.primaryText)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 4)

                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(PPAdminPalette.crimson)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                        viewModel.isHeroCollapsed.toggle()
                    }
                } label: {
                    Image(systemName: viewModel.isHeroCollapsed ? "chevron.down" : "chevron.up")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(PPAdminPalette.crimson)
                        .frame(width: 34, height: 34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(viewModel.isHeroCollapsed ? tr("توسيع الملخص", "Expand summary") : tr("طي الملخص", "Collapse summary"))

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    viewModel.refresh?()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(PPAdminPalette.crimson)
                        .frame(width: 34, height: 34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("تحديث", "Refresh"))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            if !viewModel.isHeroCollapsed {
                Divider()
                    .background(PPAdminPalette.borderSubtle)
                    .padding(.horizontal, 16)

                VStack(alignment: .leading, spacing: 16) {
                    // Valuation & Availability Row
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tr("قيمة المخزون", "Inventory Valuation"))
                                .font(PPFont.regular(13, relativeTo: .caption))
                                .foregroundStyle(PPAdminPalette.secondaryText)

                            HStack(alignment: .firstTextBaseline, spacing: 5) {
                                Text(verbatim: viewModel.formattedValuation)
                                    .font(PPFont.bold(32, relativeTo: .largeTitle))
                                    .monospacedDigit()
                                    .foregroundStyle(PPAdminPalette.primaryText)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.65)
                                Text(tr("ر.ق", "QAR"))
                                    .font(PPFont.medium(13, relativeTo: .caption))
                                    .foregroundStyle(PPAdminPalette.secondaryText)
                            }
                        }

                        Spacer(minLength: 8)

                        VStack(alignment: .trailing, spacing: 4) {
                            Text(tr("نسبة التوفر", "Availability"))
                                .font(PPFont.regular(13, relativeTo: .caption))
                                .foregroundStyle(PPAdminPalette.secondaryText)
                            Text(verbatim: "\(viewModel.availabilityPercent.ppEnglishDigits)%")
                                .font(PPFont.bold(26, relativeTo: .title2))
                                .monospacedDigit()
                                .foregroundStyle(PPAdminPalette.primaryText)
                            Text(
                                ar
                                ? "\(viewModel.availableCount.ppEnglishDigits) من \(viewModel.totalCount.ppEnglishDigits) صنف"
                                : "\(viewModel.availableCount.ppEnglishDigits) of \(viewModel.totalCount.ppEnglishDigits) items"
                            )
                            .font(PPFont.regular(12, relativeTo: .caption2))
                            .foregroundStyle(PPAdminPalette.secondaryText)
                        }
                    }

                    // 3-Segment Health Bar
                    threeSegmentHealthBar

                    // 4 Interactive KPI Filter Columns
                    HStack(spacing: 4) {
                        heroKPIColumn(
                            filter: .available,
                            symbol: "checkmark.circle",
                            color: PPAdminPalette.success,
                            count: viewModel.availableCount,
                            title: tr("متوفر", "Available")
                        )
                        heroKPIColumn(
                            filter: .lowStock,
                            symbol: "exclamationmark.triangle",
                            color: PPAdminPalette.warning,
                            count: viewModel.lowStockCount,
                            title: tr("منخفض", "Low")
                        )
                        heroKPIColumn(
                            filter: .outOfStock,
                            symbol: "minus.circle",
                            color: PPAdminPalette.error,
                            count: viewModel.outOfStockCount,
                            title: tr("نافد", "Out")
                        )
                        heroKPIColumn(
                            filter: .discounted,
                            symbol: "tag",
                            color: PPAdminPalette.primaryText,
                            count: viewModel.discountedCount,
                            title: tr("تخفيضات", "Offers")
                        )
                    }

                    // 5 Interactive Catalog Filter Tiles (3-column grid)
                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 8),
                            GridItem(.flexible(), spacing: 8),
                            GridItem(.flexible(), spacing: 8)
                        ],
                        spacing: 8
                    ) {
                        heroCatalogTile(.all, title: tr("الكل", "All"), count: viewModel.totalCount)
                        heroCatalogTile(.conditionNew, title: tr("جديد", "New"), count: viewModel.conditionNewCount)
                        heroCatalogTile(.conditionUsed, title: tr("مستعمل", "Used"), count: viewModel.conditionUsedCount)
                        heroCatalogTile(.hasOptions, title: tr("أصناف بخيارات", "With Options"), count: viewModel.hasOptionsCount)
                        heroCatalogTile(.noOptions, title: tr("أصناف بدون خيارات", "No Options"), count: viewModel.noOptionsCount)
                    }

                    // Footnote & Visible Count
                    VStack(alignment: .leading, spacing: 6) {
                        Text(tr("الأصناف منخفضة المخزون ضمن المتوفر.", "Low-stock items are included in Available."))
                            .font(PPFont.regular(11, relativeTo: .caption2))
                            .foregroundStyle(PPAdminPalette.secondaryText)

                        HStack {
                            Spacer()
                            Text(
                                ar
                                ? "\(viewModel.filteredItems.count.ppEnglishDigits) معروض"
                                : "\(viewModel.filteredItems.count.ppEnglishDigits) shown"
                            )
                            .font(PPFont.medium(12, relativeTo: .caption))
                            .foregroundStyle(PPAdminPalette.secondaryText)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 16)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(PPAdminPalette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(PPAdminPalette.borderSubtle, lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.04), radius: 10, x: 0, y: 4)
    }

    private var threeSegmentHealthBar: some View {
        GeometryReader { geo in
            let total = max(1, viewModel.totalCount)
            let w = geo.size.width
            let healthyW = viewModel.healthyCount > 0 ? max(8, w * CGFloat(viewModel.healthyCount) / CGFloat(total)) : 0
            let lowW = viewModel.lowStockCount > 0 ? max(8, w * CGFloat(viewModel.lowStockCount) / CGFloat(total)) : 0
            let outW = viewModel.outOfStockCount > 0 ? max(8, w * CGFloat(viewModel.outOfStockCount) / CGFloat(total)) : 0

            HStack(spacing: 3) {
                if viewModel.totalCount == 0 {
                    Capsule()
                        .fill(PPAdminPalette.control)
                        .frame(maxWidth: .infinity)
                } else {
                    if healthyW > 0 {
                        Capsule()
                            .fill(PPAdminPalette.success)
                            .frame(width: healthyW)
                    }
                    if lowW > 0 {
                        Capsule()
                            .fill(PPAdminPalette.warning)
                            .frame(width: lowW)
                    }
                    if outW > 0 {
                        Capsule()
                            .fill(PPAdminPalette.error)
                            .frame(width: outW)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 6)
    }

    private func heroKPIColumn(
        filter: PPAdminInventoryFilter,
        symbol: String,
        color: Color,
        count: Int,
        title: String
    ) -> some View {
        let isSelected = viewModel.activeFilter == filter
        return Button {
            viewModel.toggleFilter(filter)
        } label: {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(color)
                Text(verbatim: count.ppEnglishDigits)
                    .font(PPFont.bold(20, relativeTo: .title3))
                    .monospacedDigit()
                    .foregroundStyle(PPAdminPalette.primaryText)
                Text(title)
                    .font(PPFont.medium(12, relativeTo: .caption))
                    .foregroundStyle(isSelected ? PPAdminPalette.primaryText : PPAdminPalette.secondaryText)
                    .lineLimit(1)
                Capsule()
                    .fill(isSelected ? color : Color.clear)
                    .frame(width: 28, height: 2.5)
                    .padding(.top, 2)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? color.opacity(0.08) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func heroCatalogTile(_ filter: PPAdminInventoryFilter, title: String, count: Int) -> some View {
        let isSelected = viewModel.activeFilter == filter
        return Button {
            viewModel.toggleFilter(filter)
        } label: {
            VStack(spacing: 0) {
                HStack(alignment: .center, spacing: 4) {
                    Text(title)
                        .font(PPFont.medium(12, relativeTo: .caption))
                        .foregroundStyle(isSelected ? PPAdminPalette.primaryText : PPAdminPalette.secondaryText)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                    Spacer(minLength: 2)
                    Text(verbatim: count.ppEnglishDigits)
                        .font(PPFont.bold(13, relativeTo: .caption))
                        .monospacedDigit()
                        .foregroundStyle(PPAdminPalette.primaryText)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 10)
                .frame(minHeight: 44)

                Capsule()
                    .fill(isSelected ? PPAdminPalette.crimson : Color.clear)
                    .frame(height: 2.5)
                    .padding(.horizontal, 10)
            }
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? PPAdminPalette.control : PPAdminPalette.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(PPAdminPalette.borderSubtle, lineWidth: 0.75)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: 3. Status Banner & Content Section

    private var statusBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: viewModel.bannerIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(viewModel.bannerIsError ? PPAdminPalette.error : PPAdminPalette.success)
            Text(viewModel.bannerMessage)
                .font(PPFont.medium(13, relativeTo: .footnote))
                .foregroundStyle(PPAdminPalette.primaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                viewModel.bannerMessage = ""
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(PPAdminPalette.secondaryText)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            (viewModel.bannerIsError ? PPAdminPalette.error : PPAdminPalette.success).opacity(0.10),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
    }

    @ViewBuilder
    private var contentSection: some View {
        if viewModel.status == "loading" && viewModel.items.isEmpty {
            VStack(spacing: 12) {
                ProgressView()
                    .tint(PPAdminPalette.crimson)
                Text(tr("جارٍ تحميل المخزون...", "Loading inventory..."))
                    .font(PPFont.medium(14, relativeTo: .subheadline))
                    .foregroundStyle(PPAdminPalette.secondaryText)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 48)
        } else if viewModel.status == "error" && viewModel.items.isEmpty {
            emptyStatePanel(
                icon: "wifi.exclamationmark",
                title: tr("تعذر تحميل المخزون", "Unable to Load Inventory"),
                detail: viewModel.statusMessage.isEmpty ? tr("تحقق من الاتصال ثم أعد المحاولة.", "Check your connection and try again.") : viewModel.statusMessage,
                showRetry: true
            )
        } else if viewModel.displayEntries.isEmpty {
            emptyStatePanel(
                icon: "shippingbox",
                title: viewModel.searchText.isEmpty && viewModel.activeFilter == .all
                    ? tr("لا توجد أصناف مسجلة بعد", "No Items Registered Yet")
                    : tr("لا توجد نتائج مطابقة", "No Matching Items"),
                detail: viewModel.searchText.isEmpty && viewModel.activeFilter == .all
                    ? tr("اضغط على زر + بالأعلى لإضافة أول صنف إلى مخزون الفرع.", "Tap the + button above to add your first item.")
                    : tr("جرّب تغيير البحث أو إزالة الفلتر النشط.", "Try adjusting your search or clearing the active filter."),
                showRetry: false
            )
        } else {
            ForEach(viewModel.displayEntries) { entry in
                switch entry {
                case .single(let item):
                    flagshipInventoryCard(item)
                case .family(let familyId, let primary, let variants):
                    variantFamilyCard(familyId: familyId, primary: primary, variants: variants)
                }
            }
        }
    }

    // MARK: 4. FlagshipInventoryCard (Exact Admin Layout)

    private func flagshipInventoryCard(_ item: PPInventoryItemModel) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Identity Area (opens Edit)
            Button {
                viewModel.edit?(item.id)
            } label: {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 12) {
                        productPortrait(item, size: 84)

                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .center, spacing: 6) {
                                Label(item.displayCategory(isRTL: ar), systemImage: item.kind.iconName)
                                    .font(PPFont.medium(12, relativeTo: .caption))
                                    .foregroundStyle(PPAdminPalette.secondaryText)
                                    .lineLimit(1)

                                Spacer(minLength: 4)

                                optionBadge(for: item)
                            }

                            Text(item.displayName(isRTL: ar))
                                .font(PPFont.bold(17, relativeTo: .headline))
                                .foregroundStyle(PPAdminPalette.primaryText)
                                .multilineTextAlignment(.leading)
                                .lineLimit(2)

                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(verbatim: item.formattedPrice(isRTL: ar))
                                    .font(PPFont.bold(19, relativeTo: .title3))
                                    .monospacedDigit()
                                    .foregroundStyle(PPAdminPalette.crimson)

                                if item.hasActiveDiscount {
                                    Text(verbatim: item.formattedOriginalPrice(isRTL: ar))
                                        .font(PPFont.regular(13, relativeTo: .caption))
                                        .strikethrough()
                                        .foregroundStyle(PPAdminPalette.secondaryText)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    // Secondary Metadata Row (Condition, Branch, Size/SKU)
                    HStack(spacing: 12) {
                        if item.hasCondition {
                            Text(item.isNew ? tr("جديد", "New") : tr("مستعمل", "Used"))
                        }
                        if !viewModel.branchTitle.isEmpty {
                            Label(viewModel.branchTitle, systemImage: "building.2")
                                .lineLimit(1)
                        }
                        if !item.sizeText.isEmpty {
                            Label(item.sizeText, systemImage: "ruler")
                                .lineLimit(1)
                        }
                        if !item.showInAppMarket {
                            Label(tr("مخفي", "Hidden"), systemImage: "eye.slash")
                                .foregroundStyle(PPAdminPalette.warning)
                        }
                        Spacer(minLength: 0)
                    }
                    .font(PPFont.regular(12, relativeTo: .caption))
                    .foregroundStyle(PPAdminPalette.secondaryText)
                }
                .padding(16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider()
                .background(PPAdminPalette.borderSubtle)

            // Bottom Operational Row: Stock Readout | Stepper Capsule + More Actions
            HStack(spacing: 12) {
                stockReadout(for: item)

                Rectangle()
                    .fill(PPAdminPalette.borderSubtle)
                    .frame(width: 0.75, height: 32)

                Spacer(minLength: 4)

                if !viewModel.isReadOnly {
                    unifiedStepperCapsule(for: item)
                }

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    actionSheetItem = item
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(PPAdminPalette.primaryText)
                        .frame(width: 44, height: 44)
                        .background(PPAdminPalette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(PPAdminPalette.borderSubtle, lineWidth: 0.75)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("إجراءات إضافية", "More Actions"))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(PPAdminPalette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(PPAdminPalette.borderSubtle, lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.035), radius: 10, x: 0, y: 4)
    }

    // MARK: 5. Expandable Variant Family Card

    private func variantFamilyCard(
        familyId: String,
        primary: PPInventoryItemModel,
        variants: [PPInventoryItemModel]
    ) -> some View {
        let isExpanded = viewModel.expandedFamilies.contains(familyId)
        let totalStock = variants.reduce(0) { $0 + $1.stock }
        let minPrice = variants.map(\.effectivePrice).min() ?? primary.effectivePrice
        let maxPrice = variants.map(\.effectivePrice).max() ?? primary.effectivePrice

        return VStack(alignment: .leading, spacing: 0) {
            Button {
                viewModel.toggleFamilyExpansion(familyId)
            } label: {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 12) {
                        productPortrait(primary, size: 84)

                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Label(primary.displayCategory(isRTL: ar), systemImage: primary.kind.iconName)
                                    .font(PPFont.medium(12, relativeTo: .caption))
                                    .foregroundStyle(PPAdminPalette.secondaryText)
                                    .lineLimit(1)

                                Spacer(minLength: 4)

                                HStack(spacing: 4) {
                                    Image(systemName: "square.stack.3d.up.fill")
                                        .font(.system(size: 9, weight: .bold))
                                    Text(ar ? "\(variants.count.ppEnglishDigits) خيارات" : "\(variants.count.ppEnglishDigits) options")
                                        .font(PPFont.bold(11, relativeTo: .caption2))
                                }
                                .foregroundStyle(PPAdminPalette.crimson)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(PPAdminPalette.crimsonSoft, in: Capsule())
                            }

                            Text(primary.displayName(isRTL: ar))
                                .font(PPFont.bold(17, relativeTo: .headline))
                                .foregroundStyle(PPAdminPalette.primaryText)
                                .lineLimit(2)

                            let priceText: String = {
                                if abs(maxPrice - minPrice) < 0.01 {
                                    return primary.formattedPrice(isRTL: ar)
                                }
                                let lo = String(format: "%.0f", minPrice).ppEnglishDigits
                                let hi = String(format: "%.0f", maxPrice).ppEnglishDigits
                                return ar ? "\(lo) - \(hi) ر.ق" : "QAR \(lo) - \(hi)"
                            }()
                            Text(verbatim: priceText)
                                .font(PPFont.bold(18, relativeTo: .title3))
                                .monospacedDigit()
                                .foregroundStyle(PPAdminPalette.crimson)
                        }
                    }

                    HStack(spacing: 8) {
                        Text(ar ? "إجمالي المخزون: \(totalStock.ppEnglishDigits)" : "Total stock: \(totalStock.ppEnglishDigits)")
                            .font(PPFont.medium(12, relativeTo: .caption))
                            .foregroundStyle(PPAdminPalette.secondaryText)
                        Spacer()
                        HStack(spacing: 4) {
                            Text(isExpanded ? tr("إخفاء الخيارات", "Hide options") : tr("عرض الخيارات", "Show options"))
                                .font(PPFont.bold(12, relativeTo: .caption))
                            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 11, weight: .bold))
                        }
                        .foregroundStyle(PPAdminPalette.crimson)
                    }
                }
                .padding(16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                Divider().background(PPAdminPalette.borderSubtle)
                VStack(spacing: 0) {
                    ForEach(Array(variants.enumerated()), id: \.element.id) { idx, variant in
                        if idx > 0 {
                            Divider()
                                .background(PPAdminPalette.borderSubtle)
                                .padding(.horizontal, 16)
                        }
                        variantChildRow(variant)
                    }
                }
                .background(PPAdminPalette.control.opacity(0.45))
            }
        }
        .background(PPAdminPalette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(PPAdminPalette.borderSubtle, lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.035), radius: 10, x: 0, y: 4)
    }

    private func variantChildRow(_ variant: PPInventoryItemModel) -> some View {
        HStack(spacing: 10) {
            if let hex = variant.variantColorHex, let color = Color(ppHex: hex) {
                Circle()
                    .fill(color)
                    .overlay(Circle().strokeBorder(PPAdminPalette.borderSubtle, lineWidth: 1))
                    .frame(width: 16, height: 16)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(variant.variantLabel(isRTL: ar))
                    .font(PPFont.bold(14, relativeTo: .subheadline))
                    .foregroundStyle(PPAdminPalette.primaryText)
                Text(verbatim: variant.formattedPrice(isRTL: ar))
                    .font(PPFont.medium(12, relativeTo: .caption))
                    .foregroundStyle(PPAdminPalette.crimson)
            }
            .onTapGesture {
                viewModel.edit?(variant.id)
            }

            Spacer(minLength: 4)

            Text(verbatim: variant.stock.ppEnglishDigits)
                .font(PPFont.bold(16, relativeTo: .headline))
                .monospacedDigit()
                .foregroundStyle(variant.stockHealth.tintColor)
                .frame(minWidth: 26)

            if !viewModel.isReadOnly {
                unifiedStepperCapsule(for: variant)
                if viewModel.canTransfer && variant.stock > 0 {
                    Button { viewModel.transfer?(variant.id, variant.revision) } label: {
                        Image(systemName: "arrow.left.arrow.right").frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tr("نقل المخزون", "Transfer stock") + " " + variant.displayName(isRTL: ar))
                    .disabled(viewModel.isSubmitting)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: 6. Card Subcomponents

    @ViewBuilder
    private func optionBadge(for item: PPInventoryItemModel) -> some View {
        if item.hasVariantOptions {
            HStack(spacing: 4) {
                if let hex = item.variantColorHex, let c = Color(ppHex: hex) {
                    Circle()
                        .fill(c)
                        .overlay(Circle().strokeBorder(PPAdminPalette.primaryText.opacity(0.2), lineWidth: 0.75))
                        .frame(width: 8, height: 8)
                } else {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 9, weight: .bold))
                }
                Text(item.variantLabel(isRTL: ar))
                    .font(PPFont.bold(11, relativeTo: .caption2))
                    .lineLimit(1)
            }
            .foregroundStyle(PPAdminPalette.crimson)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(PPAdminPalette.crimsonSoft, in: Capsule())
        } else {
            HStack(spacing: 3) {
                Image(systemName: "square.dashed")
                    .font(.system(size: 9, weight: .semibold))
                Text(tr("بدون خيارات", "No Options"))
                    .font(PPFont.regular(11, relativeTo: .caption2))
            }
            .foregroundStyle(PPAdminPalette.secondaryText)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(PPAdminPalette.control, in: Capsule())
        }
    }

    private func productPortrait(_ item: PPInventoryItemModel, size: CGFloat) -> some View {
        ZStack {
            if let urlStr = item.imageURL, let url = URL(string: urlStr) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    default:
                        placeholderArtwork(item, size: size)
                    }
                }
            } else {
                placeholderArtwork(item, size: size)
            }
        }
        .frame(width: size, height: size)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(alignment: .bottomTrailing) {
            if item.imageURLs.count > 1 {
                HStack(spacing: 2) {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 9, weight: .bold))
                    Text(verbatim: item.imageURLs.count.ppEnglishDigits)
                        .font(.system(size: 10, weight: .bold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Color.black.opacity(0.65), in: Capsule())
                .padding(5)
            }
        }
    }

    private func placeholderArtwork(_ item: PPInventoryItemModel, size: CGFloat) -> some View {
        ZStack {
            PPAdminPalette.control.opacity(0.65)
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(PPAdminPalette.borderSubtle, lineWidth: 0.75)
                .padding(4)
            Image(systemName: "cube")
                .font(.system(size: size * 0.32, weight: .light))
                .foregroundStyle(PPAdminPalette.secondaryText)
        }
    }

    private func stockReadout(for item: PPInventoryItemModel) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: item.stock.ppEnglishDigits)
                .font(PPFont.bold(20, relativeTo: .title3))
                .monospacedDigit()
                .foregroundStyle(PPAdminPalette.primaryText)

            HStack(spacing: 4) {
                Image(systemName: item.stockHealth.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(item.stockHealth.tintColor)
                Text(item.stockHealth.label(isRTL: ar))
                    .font(PPFont.medium(12, relativeTo: .caption))
                    .foregroundStyle(PPAdminPalette.primaryText)
            }
        }
        .frame(minWidth: 54, alignment: .leading)
    }

    private func unifiedStepperCapsule(for item: PPInventoryItemModel) -> some View {
        let canDecrement = !viewModel.isSubmitting && item.stock > 0
        let canIncrement = !viewModel.isSubmitting && item.stock < Int.max

        return HStack(spacing: 0) {
            Button {
                guard canDecrement else { return }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                viewModel.execute("set_stock", ids: [item.id], quantity: max(0, item.stock - 1))
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(canDecrement ? PPAdminPalette.primaryText : PPAdminPalette.tertiaryText)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canDecrement)
            .accessibilityLabel(tr("إنقاص الكمية", "Decrease quantity"))

            Button {
                guard !viewModel.isSubmitting else { return }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                quantityPadInput = item.stock.ppEnglishDigits
                quantityPadItem = item
            } label: {
                Image(systemName: "pencil")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(PPAdminPalette.crimson)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(viewModel.isSubmitting)
            .accessibilityLabel(tr("تعديل الكمية", "Edit quantity"))

            Button {
                guard canIncrement else { return }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                viewModel.execute("set_stock", ids: [item.id], quantity: item.stock + 1)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(canIncrement ? PPAdminPalette.primaryText : PPAdminPalette.tertiaryText)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canIncrement)
            .accessibilityLabel(tr("زيادة الكمية", "Increase quantity"))
        }
        .environment(\.layoutDirection, .leftToRight)
        .background(PPAdminPalette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(PPAdminPalette.borderSubtle, lineWidth: 0.75)
        )
    }

    // MARK: 7. Floating Bottom Search Dock (Exact Admin Parity)

    private var bottomFloatingSearchDock: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(PPAdminPalette.secondaryText)

            TextField(
                tr("ابحث بالاسم، الباركود، المتجر، أو المعرّف...", "Search by name, barcode, store, or ID..."),
                text: $viewModel.searchText
            )
            .font(PPFont.regular(14, relativeTo: .body))
            .foregroundStyle(PPAdminPalette.primaryText)
            .focused($isSearchFocused)
            .submitLabel(.search)

            if !viewModel.searchText.isEmpty {
                Text(verbatim: viewModel.filteredItems.count.ppEnglishDigits)
                    .font(PPFont.bold(11, relativeTo: .caption2))
                    .foregroundStyle(PPAdminPalette.crimson)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(PPAdminPalette.crimsonSoft, in: Capsule())

                Button {
                    viewModel.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(PPAdminPalette.secondaryText)
                }
                .buttonStyle(.plain)
            }

            if isSearchFocused {
                Button {
                    isSearchFocused = false
                } label: {
                    Image(systemName: "keyboard.chevron.compact.down")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(PPAdminPalette.secondaryText)
                }
                .buttonStyle(.plain)
            }

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                showScanner = true
            } label: {
                Image(systemName: "barcode.viewfinder")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(PPAdminPalette.crimson)
                    .frame(width: 38, height: 38)
                    .background(PPAdminPalette.crimsonSoft, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("مسح الباركود", "Scan Barcode"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(PPAdminPalette.borderSubtle, lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.08), radius: 14, x: 0, y: 4)
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    // MARK: 8. Tactile Quantity Pad Sheet

    private func tactileQuantityPadSheet(_ item: PPInventoryItemModel) -> some View {
        let parsed = Int(quantityPadInput.ppEnglishDigits.trimmingCharacters(in: .whitespacesAndNewlines))
        return NavigationView {
            VStack(spacing: 16) {
                HStack(spacing: 12) {
                    productPortrait(item, size: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.displayName(isRTL: ar))
                            .font(PPFont.bold(15, relativeTo: .headline))
                            .lineLimit(1)
                        Text(ar ? "الرصيد الحالي: \(item.stock.ppEnglishDigits)" : "Current stock: \(item.stock.ppEnglishDigits)")
                            .font(PPFont.regular(13, relativeTo: .caption))
                            .foregroundStyle(PPAdminPalette.secondaryText)
                    }
                    Spacer()
                }
                .padding(12)
                .background(PPAdminPalette.control, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                TextField("0", text: $quantityPadInput)
                    .keyboardType(.numberPad)
                    .font(PPFont.bold(30, relativeTo: .title))
                    .multilineTextAlignment(.center)
                    .padding(.vertical, 12)
                    .background(PPAdminPalette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(PPAdminPalette.crimson.opacity(0.45), lineWidth: 1.2)
                    )

                HStack(spacing: 8) {
                    ForEach([0, 5, 10, 25, 50], id: \.self) { preset in
                        Button {
                            quantityPadInput = preset.ppEnglishDigits
                        } label: {
                            Text(verbatim: preset.ppEnglishDigits)
                                .font(PPFont.bold(13, relativeTo: .caption))
                                .foregroundStyle(PPAdminPalette.primaryText)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(PPAdminPalette.control, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }

                Button {
                    guard let qty = parsed, qty >= 0 else { return }
                    let targetId = item.id
                    quantityPadItem = nil
                    if qty != item.stock {
                        viewModel.execute("set_stock", ids: [targetId], quantity: qty)
                    }
                } label: {
                    Text(tr("حفظ الكمية", "Save Quantity"))
                        .font(PPFont.bold(16, relativeTo: .headline))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(PPAdminPalette.crimson, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(parsed == nil || (parsed ?? -1) < 0)

                Spacer()
            }
            .padding(16)
            .navigationTitle(tr("تعديل الكمية", "Edit Quantity"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("إلغاء", "Cancel")) { quantityPadItem = nil }
                }
            }
        }
    }

    // MARK: 9. Item Action Menu Sheet

    private func itemActionMenuSheet(_ item: PPInventoryItemModel) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                productPortrait(item, size: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.displayName(isRTL: ar))
                        .font(PPFont.bold(16, relativeTo: .headline))
                        .foregroundStyle(PPAdminPalette.primaryText)
                        .lineLimit(2)
                    HStack(spacing: 8) {
                        Text(verbatim: item.formattedPrice(isRTL: ar))
                            .font(PPFont.bold(14, relativeTo: .subheadline))
                            .foregroundStyle(PPAdminPalette.crimson)
                        Text("•")
                            .foregroundStyle(PPAdminPalette.tertiaryText)
                        Text(ar ? "المخزون: \(item.stock.ppEnglishDigits)" : "Stock: \(item.stock.ppEnglishDigits)")
                            .font(PPFont.medium(13, relativeTo: .caption))
                            .foregroundStyle(item.stockHealth.tintColor)
                    }
                }
                Spacer()
            }
            .padding(14)
            .background(PPAdminPalette.control, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            VStack(spacing: 8) {
                sheetActionButton(
                    title: tr("تعديل بيانات الصنف", "Edit Product Details"),
                    icon: "square.and.pencil",
                    tint: PPAdminPalette.crimson
                ) {
                    actionSheetItem = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        viewModel.edit?(item.id)
                    }
                }

                if !viewModel.isReadOnly {
                    sheetActionButton(
                        title: tr("تعديل الكمية", "Adjust Stock Quantity"),
                        icon: "number.square",
                        tint: PPAdminPalette.primaryText
                    ) {
                        actionSheetItem = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                            quantityPadInput = item.stock.ppEnglishDigits
                            quantityPadItem = item
                        }
                    }

                    if viewModel.canTransfer && item.stock > 0 {
                        sheetActionButton(title: tr("نقل إلى فرع آخر", "Transfer to another branch"),
                                          icon: "arrow.left.arrow.right", tint: PPAdminPalette.primaryText) {
                            pendingTransfer = item
                            actionSheetItem = nil
                        }
                    }

                    sheetActionButton(
                        title: tr("إدارة العرض والخصم", "Manage Offer & Discount"),
                        icon: "tag.fill",
                        tint: PPAdminPalette.warning
                    ) {
                        actionSheetItem = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                            viewModel.offer?(item.id)
                        }
                    }

                    sheetActionButton(
                        title: item.showInAppMarket
                            ? tr("إخفاء من متجر التطبيق", "Hide from App Storefront")
                            : tr("إظهار في متجر التطبيق", "Show in App Storefront"),
                        icon: item.showInAppMarket ? "eye.slash" : "eye",
                        tint: PPAdminPalette.primaryText
                    ) {
                        actionSheetItem = nil
                        viewModel.execute(item.showInAppMarket ? "hide" : "publish", ids: [item.id])
                    }

                    sheetActionButton(
                        title: tr("أرشفة الصنف", "Archive Item"),
                        icon: "archivebox",
                        tint: PPAdminPalette.error
                    ) {
                        actionSheetItem = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                            PPAlertHelper.showConfirmation(
                                in: nil,
                                title: tr("تأكيد الأرشفة", "Confirm Archive"),
                                subtitle: tr("سيتم إخفاء الصنف من المخزون النشط ويمكن استعادته لاحقاً.", "This item will be hidden from active inventory and can be restored later."),
                                confirmButton: tr("أرشفة الصنف", "Archive Item"),
                                cancelButton: tr("إلغاء", "Cancel"),
                                icon: nil,
                                confirmBlock: { _, didConfirm in
                                    if didConfirm {
                                        viewModel.execute("archive", ids: [item.id])
                                    }
                                },
                                cancelBlock: nil
                            )
                        }
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(18)
        .background(PPAdminPalette.surface.ignoresSafeArea())
    }

    private func sheetActionButton(title: String, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 28)
                Text(title)
                    .font(PPFont.bold(15, relativeTo: .body))
                    .foregroundStyle(tint == PPAdminPalette.error ? PPAdminPalette.error : PPAdminPalette.primaryText)
                Spacer()
                Image(systemName: "chevron.forward")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(PPAdminPalette.tertiaryText)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .background(PPAdminPalette.control, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func emptyStatePanel(icon: String, title: String, detail: String, showRetry: Bool) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(PPAdminPalette.secondaryText)
            Text(title)
                .font(PPFont.bold(17, relativeTo: .headline))
                .foregroundStyle(PPAdminPalette.primaryText)
            Text(detail)
                .font(PPFont.regular(13, relativeTo: .footnote))
                .foregroundStyle(PPAdminPalette.secondaryText)
                .multilineTextAlignment(.center)
            if showRetry {
                Button(tr("إعادة المحاولة", "Retry")) {
                    viewModel.refresh?()
                }
                .font(PPFont.bold(14, relativeTo: .subheadline))
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(PPAdminPalette.crimson, in: Capsule())
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .padding(.horizontal, 20)
        .background(PPAdminPalette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(PPAdminPalette.borderSubtle, lineWidth: 0.75)
        )
    }
}

// MARK: - Objective-C Hosting Bridge (100% Backward Compatible)

// The same transfer form is used for marketplace SKUs and medicines.
@MainActor
@objc(PPProviderTransferSheet)
public final class PPProviderTransferSheet: NSObject {
    @objc(presentFrom:name:sourceID:available:branches:submit:)
    public static func present(from presenter: UIViewController, name: String, sourceID: String,
                               available: Int, branches: [PPMarketplaceBranch],
                               submit: @escaping (String, Int, String) -> Void) {
        let rtl = Language.isRTL()
        let options = branches.compactMap { branch -> TransferBranch? in
            guard branch.active, !branch.deletedBranch, let id = branch.branchID, !id.isEmpty else { return nil }
            let label = (rtl ? branch.nameAr : branch.nameEn) ?? branch.nameAr ?? branch.nameEn ?? ""
            return TransferBranch(id: id, title: label.isEmpty ? id : label)
        }
        let targets = options.filter { $0.id != sourceID }
        guard let source = options.first(where: { $0.id == sourceID }), !targets.isEmpty, available > 0 else { return }
        let form = ProviderTransferForm(name: name, source: source, targets: targets,
                                        available: available, submit: submit)
            .environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
        let host = UIHostingController(rootView: form)
        host.modalPresentationStyle = .pageSheet
        presenter.present(host, animated: true)
    }
}

private struct TransferBranch: Identifiable {
    let id: String
    let title: String
}

private struct ProviderTransferForm: View {
    let name: String
    let source: TransferBranch
    let targets: [TransferBranch]
    let available: Int
    let submit: (String, Int, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var destination = ""
    @State private var input = ""
    @State private var submitted = false
    @State private var commandID = UUID().uuidString
    private var rtl: Bool { Language.isRTL() }

    private var amount: Int? {
        let digits = input.ppEnglishDigits
        guard digits.allSatisfy({ $0.isNumber }), let units = Int(digits),
              units > 0, units <= available else { return nil }
        return units
    }

    var body: some View {
        NavigationView {
            Form {
                Section {
                    Text(name).font(PPFont.bold(22, relativeTo: .title2))
                    Text(source.title).font(PPFont.medium(17))
                    Text(rtl ? "المتاح  \(available)" : "Available  \(available)")
                        .monospacedDigit().foregroundStyle(.secondary)
                } header: { Text(rtl ? "من فرع" : "From branch") }

                Section {
                    Picker(rtl ? "إلى فرع" : "To branch", selection: $destination) {
                        Text(rtl ? "اختر الفرع" : "Choose a branch").tag("")
                        ForEach(targets) { branch in
                            Text(branch.title).tag(branch.id)
                        }
                    }
                    TextField(rtl ? "الكمية" : "Quantity", text: $input)
                        .keyboardType(.numberPad)
                        .accessibilityLabel(rtl ? "الكمية المراد نقلها" : "Units to transfer")
                } footer: {
                    if let units = amount {
                        Text(rtl ? "المتبقي في الفرع المرسل  \(available - units)" : "Remaining at source  \(available - units)")
                    } else if !input.isEmpty {
                        Text(rtl ? "أدخل عددًا صحيحًا من ١ إلى \(available)" : "Enter a whole number from 1 to \(available)")
                            .foregroundStyle(PPAdminPalette.error)
                    }
                }

                Button {
                    guard !submitted, let units = amount, targets.contains(where: { $0.id == destination }) else { return }
                    submitted = true
                    dismiss()
                    submit(destination, units, commandID)
                } label: {
                    Text(rtl ? "تأكيد النقل" : "Confirm transfer")
                        .font(PPFont.bold(17)).frame(maxWidth: .infinity, minHeight: 44)
                }
                .disabled(submitted || destination.isEmpty || amount == nil)
            }
            .navigationTitle(rtl ? "نقل المخزون" : "Transfer stock")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(rtl ? "إلغاء" : "Cancel") { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
        .tint(PPAdminPalette.crimson)
    }
}

@objc(PPProviderMarketInventoryHostingController)
public final class PPProviderMarketInventoryHostingController: UIViewController {
    private let viewModel = PPInventoryCockpitViewModel()
    @objc public var onAddProductRequested: (() -> Void)?
    @objc public var onEditProductRequested: ((String) -> Void)?
    @objc public var onOfferRequested: ((String) -> Void)?
    @objc public var onBranchesRequested: (() -> Void)?
    @objc public var onBranchSelectionRequested: (() -> Void)?
    @objc public var onRefreshRequested: (() -> Void)?
    @objc public var onCommandRequested: ((String, [String], Int) -> Void)?
    @objc public var onTransferRequested: ((String, Int) -> Void)?
    @objc public func setTransfersEnabled(_ enabled: Bool) { viewModel.canTransfer = enabled }

    @objc public func updateWithItems(_ marketItems: [PPProviderMarketItem]) {
        viewModel.updateFromMarketItems(marketItems)
    }
    @objc public func resetInventory(_ status: String, message: String) {
        viewModel.reset(status, message: message)
    }
    @objc public func updateInventoryBranchTitle(_ title: String) {
        viewModel.branchTitle = title
    }
    @objc public func setInventoryReadOnly(_ readOnly: Bool) {
        viewModel.isReadOnly = readOnly
    }
    @objc public func finishInventoryCommand(_ success: Bool, message: String) {
        viewModel.finish(success, message)
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        viewModel.create = { [weak self] in self?.onAddProductRequested?() }
        viewModel.edit = { [weak self] id in self?.onEditProductRequested?(id) }
        viewModel.offer = { [weak self] id in self?.onOfferRequested?(id) }
        viewModel.branches = { [weak self] in self?.onBranchesRequested?() }
        viewModel.selectBranch = { [weak self] in self?.onBranchSelectionRequested?() }
        viewModel.refresh = { [weak self] in self?.onRefreshRequested?() }
        viewModel.command = { [weak self] action, ids, qty in self?.onCommandRequested?(action, ids, qty) }
        viewModel.transfer = { [weak self] id, revision in self?.onTransferRequested?(id, revision) }

        let root = PPProviderMarketInventoryView(viewModel: viewModel, onDismiss: { [weak self] in
            if let nav = self?.parent?.navigationController { nav.popViewController(animated: true) }
            else { self?.parent?.dismiss(animated: true) }
        }).environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)

        let host = UIHostingController(rootView: root)
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        host.didMove(toParent: self)
    }
}
