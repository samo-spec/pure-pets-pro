//
//  PPProviderMarketInventoryReinventionView.swift
//  PurePetsPro
//
//  Provider catalog, branch inventory and server-confirmed stock actions.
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
    var ppEnglishDigits: String { String(self) }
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
    public var inventoryTrackingPolicy: String?
    public var usesTrackedStock: Bool { inventoryTrackingPolicy == "unit" || inventoryTrackingPolicy == "lot" }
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
        inventoryTrackingPolicy: String? = nil,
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
        self.inventoryTrackingPolicy = inventoryTrackingPolicy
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
            inventoryTrackingPolicy: m.inventoryTrackingPolicy,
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
    var manageVariants: ((String) -> Void)?
    var openLots: ((String) -> Void)?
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

    @MainActor public func toggleFilter(_ filter: PPAdminInventoryFilter) {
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
        if !expandedFamilies.insert(familyId).inserted { expandedFamilies.remove(familyId) }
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
        if action == "set_stock" || action == "stock" || action == "delta" {
            let requested = Set(ids)
            guard !items.contains(where: { $0.usesTrackedStock && requested.contains($0.id) }) else {
                finish(false, Language.get("Rx_Tracked", alter: nil))
                return
            }
        }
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

// MARK: - Inventory navigation, aligned with Users Order Details

// The same four-step navigation and customer-facing decision belong to both catalog editors.
struct PPCustomerFirstHeader: View {
    let title: String
    let step: String
    let position: Int
    let count: Int
    let backLabel: String
    let stepsLabel: String
    let back: () -> Void
    let showSteps: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 5) {
                Button(action: back) {
                    Image(systemName: "chevron.backward")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(backLabel)
                Text(verbatim: title)
                    .font(PPFont.bold(20, relativeTo: .headline))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Button(action: showSteps) {
                    HStack(spacing: 7) {
                        if typeSize < .xxLarge {
                            Text(verbatim: step).font(PPFont.medium(16, relativeTo: .callout))
                                .lineLimit(2).multilineTextAlignment(.trailing)
                        }
                        Image(systemName: "list.bullet").font(.subheadline.weight(.medium))
                    }
                    .foregroundStyle(Color(uiColor: .ppTextSecondary))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(stepsLabel)
                .accessibilityValue(step)
            }
            .padding(.leading, 7).padding(.trailing, 18)
            HStack(spacing: 5) {
                ForEach(0..<count, id: \.self) { index in
                    Capsule()
                        .fill(Color(uiColor: .ppPrimary).opacity(index == position ? 1 : 0.14))
                        .frame(height: 3)
                }
            }
            .padding(.horizontal, 20)
            .accessibilityHidden(true)
        }
        .padding(.vertical, 6)
        .frame(maxWidth: 700).frame(maxWidth: .infinity)
        .background(Color(uiColor: .systemBackground).ignoresSafeArea(edges: .top))
        .foregroundStyle(Color(uiColor: .ppTextPrimary))
        .buttonStyle(.plain)
    }
}

struct PPCustomerFirstOutcome: View {
    let description: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(Language.get("PPFirst_ReviewQuestion", alter: nil))
                .font(PPFont.bold(31, relativeTo: .largeTitle))
                .foregroundStyle(Color(uiColor: .ppTextPrimary))
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: description)
                .font(PPFont.regular(17, relativeTo: .body))
                .foregroundStyle(Color(uiColor: .ppTextSecondary))
                .contentTransition(.opacity)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: description)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .multilineTextAlignment(.leading)
    }
}


struct PPInventoryHeader<Content: View>: View {
    @Environment(\.horizontalSizeClass) private var width
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 6, content: content)
            .buttonStyle(.plain)
            .padding(.leading, width == .regular ? 20 : 7)
            .padding(.trailing, width == .regular ? 24 : 18)
            .padding(.vertical, 7)
            .frame(maxWidth: 760).frame(maxWidth: .infinity)
            .background(Color(uiColor: .systemBackground).ignoresSafeArea(edges: .top))
    }
}

struct PPInventoryHeaderIcon: View {
    let symbol: String
    var primary = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: primary ? 20 : 18, weight: .semibold))
            .foregroundStyle(primary ? Color.white : Color(uiColor: .ppTextPrimary))
            .frame(width: 44, height: 44)
            .background(primary ? Color(uiColor: .ppPrimary) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
    }
}

struct PPInventoryHeaderTitle: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let title: String
    let subtitle: String
    var branchPicker = false
    var status: Color? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(PPFont.bold(20, relativeTo: .headline))
                .foregroundStyle(Color(uiColor: .ppTextPrimary))
                .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
            if !subtitle.isEmpty {
                HStack(spacing: 4) {
                    if let status { Circle().fill(status).frame(width: 6, height: 6).accessibilityHidden(true) }
                    Text(subtitle)
                        .font(PPFont.medium(15, relativeTo: .subheadline))
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                        .fixedSize(horizontal: false, vertical: true)
                    if branchPicker {
                        Image(systemName: "chevron.down").font(.caption2.bold()).accessibilityHidden(true)
                    }
                }
                .foregroundStyle(Color(uiColor: .ppTextSecondary))
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

// Product and medicine variants both require a confirmed catalog ID.
struct PPInventoryVariantEntry: View {
    let medicine: Bool
    @Binding var afterSave: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(Language.get(medicine ? "MedicineOptions_Title" : "Variant_Section_Title", alter: nil),
                  systemImage: medicine ? "pills" : "paintpalette")
                .font(AdminType.title3).accessibilityAddTraits(.isHeader)
            Text(Language.get(medicine ? "MedicineOptions_Subtitle" : "Options_Section_Subtitle", alter: nil))
                .font(PPFont.medium(15, relativeTo: .footnote))
                .foregroundStyle(Color(uiColor: .ppTextSecondary))
                .fixedSize(horizontal: false, vertical: true)
            Toggle(isOn: $afterSave) {
                Text(Language.get("Rx_OptionsNext", alter: nil)).font(PPFont.bold(17, relativeTo: .headline))
            }
            .toggleStyle(.switch).tint(PPAdminPalette.crimson).frame(minHeight: 44)
            .accessibilityIdentifier(medicine ? "pro.pharmacy.variants" : "pro.market.variants")
        }
    }
}

// MARK: - Provider inventory

public struct PPProviderMarketInventoryView: View {
    @ObservedObject var viewModel: PPInventoryCockpitViewModel
    let onDismiss: () -> Void

    @State private var showScanner = false
    @State private var actionSheetItem: PPInventoryItemModel?
    @State private var pendingVariants: String?
    @State private var pendingLots: String?
    @State private var pendingQuantity: String?
    @State private var pendingTransfer: PPInventoryItemModel?
    @State private var quantityPadItem: PPInventoryItemModel?
    @State private var quantityPadInput: String = ""
    @FocusState private var isSearchFocused: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var stackRows: Bool { typeSize >= .xxLarge }
    private var summaryLayout: AnyLayout {
        stackRows ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) :
            AnyLayout(HStackLayout(alignment: .center, spacing: 8))
    }

    private var ar: Bool { Language.isRTL() }
    private func tr(_ arabic: String, _ english: String) -> String { ar ? arabic : english }

    public var body: some View {
        VStack(spacing: 0) {
            inventoryNavigation
            ScrollView {
                LazyVStack(spacing: 12) {
                    branchOverview.padding(.top, 12)
                    if !viewModel.bannerMessage.isEmpty { statusBanner }
                    contentSection
                }
                .padding(.horizontal, 16).padding(.bottom, 20)
                .frame(maxWidth: 760).frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .refreshable { viewModel.refresh?() }
        }
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                if isSearchFocused {
                    Spacer()
                    Button(tr("تم", "Done")) { isSearchFocused = false }
                }
            }
        }
        .accessibilityIdentifier("pro.market.inventory")
        .sheet(isPresented: $showScanner) {
            PPBarcodeScannerSheet(onScanned: { code in
                viewModel.searchText = code
                showScanner = false
            }, onCancel: {
                showScanner = false
            })
        }
        .onChange(of: viewModel.scope) { _, _ in
            showScanner = false
            pendingVariants = nil
            pendingLots = nil
            pendingQuantity = nil
            pendingTransfer = nil
            quantityPadItem = nil
            actionSheetItem = nil
        }
        .sheet(item: $actionSheetItem, onDismiss: {
            if let id = pendingVariants {
                pendingVariants = nil
                guard let item = viewModel.items.first(where: { $0.id == id }), canManageVariants(item) else { return }
                viewModel.manageVariants?(id)
                return
            }
            if let id = pendingLots {
                pendingLots = nil
                openLots(id)
                return
            }
            if let id = pendingQuantity {
                pendingQuantity = nil
                guard let item = viewModel.items.first(where: { $0.id == id }),
                      !viewModel.isReadOnly, !viewModel.isSubmitting, !item.usesTrackedStock else { return }
                quantityPadInput = item.stock.ppEnglishDigits
                quantityPadItem = item
                return
            }
            guard let pending = pendingTransfer else { return }
            pendingTransfer = nil
            requestTransfer(pending)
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

    // MARK: Branch and catalog

    private var inventoryNavigation: some View {
        PPInventoryHeader {
            Button(action: onDismiss) {
                PPInventoryHeaderIcon(symbol: "chevron.backward")
            }.accessibilityLabel(tr("رجوع", "Back"))
            Button { viewModel.selectBranch?() } label: {
                PPInventoryHeaderTitle(
                    title: tr("المخزون", "Inventory"),
                    subtitle: viewModel.branchTitle.isEmpty ? tr("اختر الفرع", "Select branch") : viewModel.branchTitle,
                    branchPicker: true
                )
            }
            .accessibilityHint(tr("تغيير الفرع", "Change branch"))
            Menu {
                Button { viewModel.branches?() } label: {
                    Label(tr("إدارة الفروع", "Manage branches"), systemImage: "building.2")
                }
                Button { viewModel.refresh?() } label: {
                    Label(tr("تحديث", "Refresh"), systemImage: "arrow.clockwise")
                }
            } label: {
                PPInventoryHeaderIcon(symbol: "ellipsis")
            }.accessibilityLabel(tr("خيارات المخزون", "Inventory options"))
            if !viewModel.isReadOnly && !(viewModel.status == "ready" && viewModel.items.isEmpty) {
                Button { viewModel.create?() } label: {
                    PPInventoryHeaderIcon(symbol: "plus", primary: true)
                }
                .accessibilityLabel(tr("إضافة صنف", "Add item"))
                .disabled(viewModel.isSubmitting)
                .opacity(viewModel.isSubmitting ? 0.5 : 1)
            }
        }
    }

    private func filterName(_ filter: PPAdminInventoryFilter) -> String {
        switch filter {
        case .all: return tr("الكل", "All items")
        case .available: return tr("متوفر", "Available")
        case .lowStock: return tr("مخزون منخفض", "Low stock")
        case .outOfStock: return tr("نافد", "Out of stock")
        case .discounted: return tr("تخفيضات", "Offers")
        case .conditionNew: return tr("جديد", "New")
        case .conditionUsed: return tr("مستعمل", "Used")
        case .hasOptions: return tr("بخيارات", "With options")
        case .noOptions: return tr("بدون خيارات", "No options")
        }
    }

    private func filterCount(_ filter: PPAdminInventoryFilter) -> Int {
        switch filter {
        case .all: return viewModel.totalCount
        case .available: return viewModel.availableCount
        case .lowStock: return viewModel.lowStockCount
        case .outOfStock: return viewModel.outOfStockCount
        case .discounted: return viewModel.discountedCount
        case .conditionNew: return viewModel.conditionNewCount
        case .conditionUsed: return viewModel.conditionUsedCount
        case .hasOptions: return viewModel.hasOptionsCount
        case .noOptions: return viewModel.noOptionsCount
        }
    }

    private var branchOverview: some View {
        let items = viewModel.activeItems
        let listed = items.lazy.filter { $0.isListedInApp }.count
        let hidden = items.count - listed
        return VStack(alignment: .leading, spacing: 8) {
            if !items.isEmpty {
                if !isSearchFocused && viewModel.searchText.isEmpty && viewModel.activeFilter == .all {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(Language.get("PPFirst_InventoryQuestion", alter: nil))
                            .font(PPFont.bold(29, relativeTo: .title))
                            .accessibilityAddTraits(.isHeader)
                        Text(Language.get("PPFirst_InventoryScope", alter: nil))
                            .font(PPFont.regular(16, relativeTo: .callout))
                            .foregroundStyle(Color(uiColor: .ppTextSecondary))
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 4)
                    .accessibilityIdentifier("pro.market.customerFirst")
                }
                Text(ar ? "\(listed) معروض على المتجر · \(hidden) مخفي" :
                        "\(listed) listed on the storefront · \(hidden) hidden")
                    .font(PPFont.medium(16, relativeTo: .callout)).monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("pro.market.listingSummary")
            }
            catalogSearch
            if !items.isEmpty && (!viewModel.searchText.isEmpty || viewModel.activeFilter != .all) {
                let count = viewModel.filteredItems.count
                Text(ar ? "النتائج \(count)" : "Results \(count)")
                    .font(PPFont.medium(15, relativeTo: .footnote)).foregroundStyle(.secondary)
            }
            if !items.isEmpty {
                summaryLayout {
                    Menu {
                        Picker(tr("تصفية المخزون", "Filter inventory"), selection: $viewModel.activeFilter) {
                            ForEach(PPAdminInventoryFilter.allCases) { filter in
                                Text("\(filterName(filter)) (\(filterCount(filter)))").tag(filter)
                            }
                        }
                    } label: {
                        Label(filterName(viewModel.activeFilter), systemImage: "line.3.horizontal.decrease.circle")
                            .font(PPFont.bold(16, relativeTo: .callout)).frame(minHeight: 44)
                    }.accessibilityIdentifier("pro.market.filter")
                    if !stackRows { Spacer(minLength: 4) }
                    Button {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) {
                            viewModel.isHeroCollapsed.toggle()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(tr("ملخص الفرع", "Branch summary"))
                            Image(systemName: viewModel.isHeroCollapsed ? "chevron.down" : "chevron.up")
                                .font(.caption).accessibilityHidden(true)
                        }.font(PPFont.medium(16, relativeTo: .callout)).frame(minHeight: 44)
                    }
                    .accessibilityValue(viewModel.isHeroCollapsed ? tr("مطوي", "Collapsed") : tr("مفتوح", "Expanded"))
                }
                .buttonStyle(.plain)
                if !viewModel.isHeroCollapsed {
                    VStack(alignment: .leading, spacing: 6) {
                        LabeledContent(tr("قيمة المخزون", "Inventory value"),
                            value: viewModel.formattedValuation + tr(" ر.ق", " QAR"))
                        LabeledContent(tr("متوفر", "Available"),
                            value: "\(viewModel.availableCount) / \(items.count) · \(viewModel.availabilityPercent)%")
                        Text(ar ? "\(viewModel.lowStockCount) منخفض ضمن المتوفر · \(viewModel.outOfStockCount) نافد" :
                             "\(viewModel.lowStockCount) low among available · \(viewModel.outOfStockCount) out of stock")
                            .font(PPFont.regular(15, relativeTo: .footnote)).foregroundStyle(.secondary)
                    }
                    .font(PPFont.medium(17)).monospacedDigit().padding(.bottom, 6)
                }
            }
        }
        .padding(.horizontal, 4)
    }

    private var catalogSearch: some View {
        HStack(spacing: 4) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(tr("الاسم أو الباركود أو الرمز", "Name, barcode or SKU"), text: $viewModel.searchText)
                .font(PPFont.regular(17)).focused($isSearchFocused).submitLabel(.search)
                .autocorrectionDisabled()
                .onSubmit { isSearchFocused = false }
                .accessibilityLabel(tr("بحث في المخزون", "Search inventory"))
            if !viewModel.searchText.isEmpty {
                Button { viewModel.searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                }.accessibilityLabel(tr("مسح البحث", "Clear search"))
                    .accessibilityIdentifier("pro.market.clearSearch")
            }
            Button {
                isSearchFocused = false
                showScanner = true
            } label: {
                Image(systemName: "barcode.viewfinder").frame(width: 44, height: 44)
            }.accessibilityLabel(tr("مسح الباركود", "Scan barcode"))
        }
        .buttonStyle(.plain).padding(.leading, 12).padding(.trailing, 4)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("إغلاق", "Dismiss"))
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
        } else {
            let entries = viewModel.displayEntries
            if entries.isEmpty {
                emptyStatePanel(
                    icon: "shippingbox",
                    title: viewModel.searchText.isEmpty && viewModel.activeFilter == .all
                        ? tr("لا توجد أصناف مسجلة بعد", "No Items Registered Yet")
                        : tr("لا توجد نتائج مطابقة", "No Matching Items"),
                    detail: viewModel.searchText.isEmpty && viewModel.activeFilter == .all
                        ? (viewModel.isReadOnly
                            ? tr("لا توجد أصناف في هذا الفرع.", "There are no items in this branch.")
                            : tr("أضف أول صنف إلى مخزون هذا الفرع.", "Add the first item for this branch."))
                        : tr("جرّب تغيير البحث أو إزالة الفلتر النشط.", "Try adjusting your search or clearing the active filter."),
                    showRetry: false
                )
            } else {
                ForEach(entries) { entry in
                    switch entry {
                    case .single(let item):
                        flagshipInventoryCard(item)
                    case .family(let familyId, let primary, let variants):
                        variantFamilyCard(familyId: familyId, primary: primary, variants: variants)
                    }
                }
            }
        }
    }

    // MARK: Storefront identity and branch stock

    private func listingState(_ item: PPInventoryItemModel, variants: [PPInventoryItemModel]) -> String {
        if variants.contains(where: { $0.isListedInApp != item.isListedInApp }) {
            return tr("يختلف الظهور حسب الخيار", "Listing varies by option")
        }
        return item.isListedInApp ? tr("معروض على المتجر", "Listed on storefront") :
            tr("مخفي عن العملاء", "Hidden from customers")
    }

    private func catalogIdentity(_ item: PPInventoryItemModel, variants: [PPInventoryItemModel] = []) -> some View {
        let portraitLayout = stackRows ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) :
            AnyLayout(HStackLayout(alignment: .center, spacing: 14))
        let name = item.displayName(isRTL: ar)
        let alternate = (ar ? item.nameEn : item.nameAr).trimmingCharacters(in: .whitespacesAndNewlines)
        let mixed = variants.contains { $0.isListedInApp != item.isListedInApp }
        let details = [item.displayCategory(isRTL: ar),
                       item.hasCondition ? (item.isNew ? tr("جديد", "New") : tr("مستعمل", "Used")) : "",
                       item.sizeText, item.sku].filter { !$0.isEmpty }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 10) {
            portraitLayout {
                productPortrait(item, size: stackRows ? 118 : 104)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: name)
                        .font(PPFont.bold(23, relativeTo: .title2)).fixedSize(horizontal: false, vertical: true)
                    if !alternate.isEmpty && alternate != name {
                        Text(verbatim: alternate)
                            .font(PPFont.medium(16, relativeTo: .callout))
                            .foregroundStyle(Color(uiColor: .ppTextSecondary))
                            .environment(\.layoutDirection, ar ? .leftToRight : .rightToLeft)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !details.isEmpty {
                        Text(verbatim: details)
                            .font(PPFont.regular(15, relativeTo: .footnote))
                            .foregroundStyle(Color(uiColor: .ppTextSecondary))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if variants.isEmpty && item.hasVariantOptions {
                        Text(item.variantLabel(isRTL: ar)).font(PPFont.medium(15, relativeTo: .footnote))
                    }
                    if let lowest = variants.min(by: { $0.effectivePrice < $1.effectivePrice }),
                       let highest = variants.max(by: { $0.effectivePrice < $1.effectivePrice }),
                       lowest.formattedPrice(isRTL: ar) != highest.formattedPrice(isRTL: ar) {
                        Text(verbatim: lowest.formattedPrice(isRTL: ar) + " – " + highest.formattedPrice(isRTL: ar))
                            .font(PPFont.bold(24, relativeTo: .title2)).monospacedDigit()
                    } else {
                        summaryLayout {
                            Text(verbatim: item.formattedPrice(isRTL: ar)).font(PPFont.bold(24, relativeTo: .title2))
                            if variants.isEmpty && item.hasActiveDiscount {
                                Text(verbatim: item.formattedOriginalPrice(isRTL: ar))
                                    .font(PPFont.regular(15, relativeTo: .footnote)).strikethrough().foregroundStyle(.secondary)
                            }
                        }.monospacedDigit()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, stackRows ? 0 : 14)
                .overlay(alignment: .leading) {
                    if !stackRows {
                        Rectangle().fill(Color(uiColor: .ppPrimary).opacity(0.16))
                            .frame(width: 2).accessibilityHidden(true)
                    }
                }
            }
            HStack(spacing: 8) {
                Image(systemName: mixed ? "square.stack" : (item.isListedInApp ? "eye" : "eye.slash"))
                    .accessibilityHidden(true)
                Text(listingState(item, variants: variants))
                    .font(PPFont.medium(17, relativeTo: .body))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if variants.isEmpty {
                    Image(systemName: "chevron.forward").font(.footnote).foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(Color(uiColor: .ppTextPrimary))
            .frame(minHeight: 44)
        }
        .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4).padding(.top, 12).padding(.bottom, 4)
        .contentShape(Rectangle())
    }

    private func flagshipInventoryCard(_ item: PPInventoryItemModel) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { viewModel.edit?(item.id) } label: { catalogIdentity(item) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("pro.market.item." + item.id)
            Divider().padding(.horizontal, 4)
            if !viewModel.branchTitle.isEmpty {
                Text(viewModel.branchTitle).font(PPFont.medium(15, relativeTo: .footnote))
                    .foregroundStyle(.secondary).padding(.horizontal, 4).padding(.top, 10)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    stockReadout(for: item).fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 0)
                    stockActions(item)
                }
                VStack(alignment: .leading, spacing: 6) {
                    stockReadout(for: item)
                    stockActions(item)
                }
            }
            .padding(.horizontal, 4).padding(.vertical, 10)
            if supportsLots(item) || canManageVariants(item) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) { inventoryTools(item) }.fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: 0) { inventoryTools(item) }
                }
                .font(PPFont.medium(16, relativeTo: .callout))
                .foregroundStyle(PPAdminPalette.crimson)
                .buttonStyle(.plain)
                .padding(.horizontal, 4).padding(.bottom, 6)
                .disabled(viewModel.isSubmitting)
            }
        }
        .overlay(alignment: .bottom) { Divider().accessibilityHidden(true) }
    }

    @ViewBuilder
    private func inventoryTools(_ item: PPInventoryItemModel) -> some View {
        if canManageVariants(item) {
            Button {
                guard let current = viewModel.items.first(where: { $0.id == item.id }),
                      current.revision == item.revision, canManageVariants(current) else { return }
                viewModel.manageVariants?(current.id)
            } label: {
                Text(Language.get("Variant_Studio_Title", alter: nil)).frame(minHeight: 44).contentShape(Rectangle())
            }.accessibilityIdentifier("pro.market.row.variants." + item.id)
        }
        if supportsLots(item) {
            Button { openLots(item.id) } label: {
                Text(lotsTitle).frame(minHeight: 44).contentShape(Rectangle())
            }.accessibilityIdentifier("pro.market.row.lots." + item.id)
        }
    }

    private var lotsTitle: String { Language.get("PharmacyAdmin_LotsExpiry", alter: nil) }

    private func supportsLots(_ item: PPInventoryItemModel) -> Bool {
        !item.isArchived && !item.isLiveAnimal && item.inventoryTrackingPolicy != "unit" && !item.id.isEmpty
    }

    private func openLots(_ id: String) {
        guard !viewModel.isSubmitting, let item = viewModel.items.first(where: { $0.id == id }),
              supportsLots(item) else { return }
        viewModel.openLots?(item.id)
    }

    private func canTransfer(_ item: PPInventoryItemModel) -> Bool {
        !viewModel.isReadOnly && viewModel.canTransfer && !item.usesTrackedStock && item.stock > 0
    }

    private func requestTransfer(_ item: PPInventoryItemModel) {
        guard !viewModel.isSubmitting,
              let current = viewModel.items.first(where: { $0.id == item.id }),
              current.revision == item.revision, canTransfer(current) else { return }
        viewModel.transfer?(current.id, current.revision)
    }

    @ViewBuilder private func balanceControl(_ item: PPInventoryItemModel) -> some View {
        if item.usesTrackedStock {
            Text(Language.get("Rx_TrackedLabel", alter: nil))
                .font(PPFont.medium(15, relativeTo: .footnote))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHint(Text(Language.get("Rx_Tracked", alter: nil)))
        } else if !viewModel.isReadOnly {
            unifiedStepperCapsule(for: item)
        }
    }

    private func stockActions(_ item: PPInventoryItemModel) -> some View {
        HStack(spacing: 8) {
            balanceControl(item)
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                actionSheetItem = item
            } label: {
                Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("إجراءات إضافية", "More actions") + ", " + item.displayName(isRTL: ar))
        }
    }

    private func canManageVariants(_ item: PPInventoryItemModel) -> Bool {
        !viewModel.isReadOnly && !viewModel.isSubmitting && !item.isArchived && !item.isLiveAnimal &&
            PPAccessoryVariantService.shared.canManageVariants
    }

    private func variantFamilyCard(
        familyId: String,
        primary: PPInventoryItemModel,
        variants: [PPInventoryItemModel]
    ) -> some View {
        let isExpanded = viewModel.expandedFamilies.contains(familyId)
        let totalStock = variants.reduce(0) { $0 + $1.stock }
        let filtering = viewModel.activeFilter != .all || !viewModel.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) {
                    viewModel.toggleFamilyExpansion(familyId)
                }
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    if filtering {
                        Text(ar ? "الخيارات المطابقة فقط (\(variants.count))" : "Matching options only (\(variants.count))")
                            .font(PPFont.medium(15, relativeTo: .callout)).foregroundStyle(.secondary)
                            .padding(.top, 10).padding(.horizontal, 4)
                    }
                    catalogIdentity(primary, variants: variants)
                    Divider().padding(.horizontal, 4)
                    summaryLayout {
                        VStack(alignment: .leading, spacing: 3) {
                            if !viewModel.branchTitle.isEmpty {
                                Text(viewModel.branchTitle).font(PPFont.medium(15, relativeTo: .footnote))
                                    .foregroundStyle(.secondary)
                            }
                            Text(filtering ? tr("رصيد الخيارات المطابقة \(totalStock)", "Matching stock \(totalStock)") :
                                    tr("إجمالي الرصيد \(totalStock)", "Total stock \(totalStock)"))
                                .font(PPFont.bold(17, relativeTo: .body)).monospacedDigit()
                        }.padding(.vertical, 7)
                        if !stackRows { Spacer(minLength: 0) }
                        HStack(spacing: 5) {
                            Text(isExpanded ? tr("إخفاء الخيارات", "Hide options") : tr("عرض الخيارات", "Show options"))
                            Text("(\(variants.count))")
                            Image(systemName: isExpanded ? "chevron.up" : "chevron.down").font(.caption)
                        }.font(PPFont.bold(16, relativeTo: .callout)).foregroundStyle(Color.accentColor)
                    }
                    .padding(.horizontal, 4).frame(minHeight: 50)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("pro.market.family." + familyId)
            .accessibilityValue(isExpanded ? tr("مفتوح", "Expanded") : tr("مطوي", "Collapsed"))
            if isExpanded {
                if canManageVariants(primary) {
                    Divider().padding(.horizontal, 4)
                    Button { viewModel.manageVariants?(primary.id) } label: {
                        Label(tr("إدارة خيارات الصنف", "Manage variants"), systemImage: "square.stack.3d.up")
                            .font(PPFont.bold(16, relativeTo: .callout)).frame(minHeight: 44)
                    }.padding(.horizontal, 4).accessibilityIdentifier("pro.market.family.variants." + familyId)
                }
                ForEach(variants) { variant in
                    Divider().padding(.horizontal, 4)
                    variantChildRow(variant)
                }
            }
        }
        .overlay(alignment: .bottom) { Divider().accessibilityHidden(true) }
    }

    private func variantChildRow(_ variant: PPInventoryItemModel) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { viewModel.edit?(variant.id) } label: {
                HStack(spacing: 8) {
                    if let hex = variant.variantColorHex, let color = Color(ppHex: hex) {
                        Circle().fill(color).frame(width: 16, height: 16)
                            .overlay(Circle().strokeBorder(PPAdminPalette.borderSubtle))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(variant.variantLabel(isRTL: ar)).font(PPFont.bold(17))
                        Text(listingState(variant, variants: []) + " · " + variant.formattedPrice(isRTL: ar))
                            .font(PPFont.medium(15, relativeTo: .footnote)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.forward").font(.caption).foregroundStyle(.secondary)
                }
                .frame(minHeight: 44).multilineTextAlignment(.leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    stockReadout(for: variant).fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 0)
                    variantActions(variant)
                }
                VStack(alignment: .leading, spacing: 6) {
                    stockReadout(for: variant)
                    variantActions(variant)
                }
            }
        }.padding(.horizontal, 16).padding(.vertical, 10)
    }

    private func variantActions(_ variant: PPInventoryItemModel) -> some View {
        HStack(spacing: 4) {
            balanceControl(variant)
            if supportsLots(variant) || canTransfer(variant) {
                Menu {
                    if supportsLots(variant) {
                        Button { openLots(variant.id) } label: {
                            Label(lotsTitle, systemImage: "calendar")
                        }
                    }
                    if canTransfer(variant) {
                        Button { requestTransfer(variant) } label: {
                            Label(tr("نقل المخزون", "Transfer stock"), systemImage: "arrow.left.arrow.right")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(tr("إجراءات إضافية", "More actions") + ", " + variant.variantLabel(isRTL: ar))
                .accessibilityIdentifier("pro.market.variant.actions." + variant.id)
                .disabled(viewModel.isSubmitting)
            }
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
        .accessibilityElement(children: .contain)
        .accessibilityLabel(item.hasVariantOptions ? item.variantLabel(isRTL: ar) : item.displayName(isRTL: ar))
        .background(PPAdminPalette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(PPAdminPalette.borderSubtle, lineWidth: 0.75)
        )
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

                if canManageVariants(item) {
                    sheetActionButton(title: tr("إدارة خيارات الصنف", "Manage variants"),
                                      icon: "square.stack.3d.up", tint: PPAdminPalette.primaryText) {
                        pendingVariants = item.id
                        actionSheetItem = nil
                    }
                }

                if supportsLots(item) {
                    sheetActionButton(title: lotsTitle, icon: "calendar", tint: PPAdminPalette.primaryText) {
                        pendingLots = item.id
                        actionSheetItem = nil
                    }
                    .accessibilityIdentifier("pro.market.lots." + item.id)
                    .disabled(viewModel.isSubmitting)
                }

                if !viewModel.isReadOnly {
                    if !item.usesTrackedStock {
                        sheetActionButton(
                            title: tr("تعديل الكمية", "Adjust Stock Quantity"),
                            icon: "number.square",
                            tint: PPAdminPalette.primaryText
                        ) {
                            pendingQuantity = item.id
                            actionSheetItem = nil
                        }
                        .disabled(viewModel.isSubmitting)
                    }

                    if canTransfer(item) {
                        sheetActionButton(title: tr("نقل إلى فرع آخر", "Transfer to another branch"),
                                          icon: "arrow.left.arrow.right", tint: PPAdminPalette.primaryText) {
                            pendingTransfer = item
                            actionSheetItem = nil
                        }
                        .disabled(viewModel.isSubmitting)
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
            if viewModel.items.isEmpty && viewModel.status == "ready" && !viewModel.isReadOnly && !showRetry {
                Button { viewModel.create?() } label: {
                    Label(tr("إضافة صنف", "Add item"), systemImage: "plus")
                        .font(PPFont.bold(17)).frame(minHeight: 44)
                }
                .buttonStyle(.borderedProminent).tint(PPAdminPalette.crimson)
                .disabled(viewModel.isSubmitting)
            } else if showRetry {
                Button(tr("إعادة المحاولة", "Retry")) {
                    viewModel.refresh?()
                }
                .font(PPFont.bold(16, relativeTo: .subheadline))
                .foregroundStyle(.white)
                .frame(minHeight: 44)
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
    @objc public var onManageVariantsRequested: ((String) -> Void)?
    @objc public var onLotsRequested: ((String) -> Void)?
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
        viewModel.manageVariants = { [weak self] id in self?.onManageVariantsRequested?(id) }
        viewModel.openLots = { [weak self] id in self?.onLotsRequested?(id) }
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
