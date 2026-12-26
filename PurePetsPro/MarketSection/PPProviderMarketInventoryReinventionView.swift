//
//  PPProviderMarketInventoryReinventionView.swift
//  PurePetsPro
//
//  Unified Admin-Pattern Inventory Cockpit for Pure Pets Pro
//  - Same petAccessories contract & Admin v2 UI pattern (Products / Food / Medicines)
//  - Horizon taxonomy tabs with live per-kind badge counts
//  - Variant family grouping with color swatches, aggregate stock, and expandable variant rows
//  - Admin-style item action menu sheet (Edit, Stock, Offer, Publish/Hide, Duplicate, Archive)
//  - Official Super Admin branch switcher with full write control
//  - Full Arabic (RTL) & English (LTR) support with Beiruti typography & Dynamic Type reflow
//  - 100% backward-compatible Objective-C bridge (PPProviderMarketInventoryHostingController)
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

// MARK: - Hex Color Helper for Variant Swatches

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

// MARK: - Taxonomy & Kind Representation

public enum PPInventoryKind: Int, CaseIterable, Identifiable {
    case all = 0
    case food = 1
    case liveAnimal = 2
    case medicine = 3
    case accessory = 4

    public var id: Int { rawValue }

    public func title(isRTL: Bool) -> String {
        switch self {
        case .all:
            return isRTL ? "الكل" : "All"
        case .food:
            return isRTL ? "طعام" : "Food"
        case .liveAnimal:
            return isRTL ? "حيوانات حية" : "Live Animals"
        case .medicine:
            return isRTL ? "أدوية" : "Medicines"
        case .accessory:
            return isRTL ? "منتجات" : "Products"
        }
    }

    public var iconName: String {
        switch self {
        case .all: return "square.grid.2x2.fill"
        case .food: return "fork.knife"
        case .liveAnimal: return "pawprint.fill"
        case .medicine: return "cross.case.fill"
        case .accessory: return "bag.fill"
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

// MARK: - Stock Health Status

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
        case .outOfStock:
            return isRTL ? "نفد المخزون" : "Out of Stock"
        case .critical(let c):
            return isRTL ? "منخفض: \(c)" : "Low: \(c)"
        case .healthy(let c):
            return isRTL ? "متوفر: \(c)" : "In Stock: \(c)"
        }
    }

    public var badgeColor: Color {
        switch self {
        case .outOfStock:
            return Color(red: 0.90, green: 0.15, blue: 0.25)
        case .critical:
            return Color(red: 0.95, green: 0.55, blue: 0.12)
        case .healthy:
            return Color(red: 0.05, green: 0.72, blue: 0.50)
        }
    }

    public var requiresUrgentAttention: Bool {
        switch self {
        case .outOfStock, .critical: return true
        case .healthy: return false
        }
    }
}

// MARK: - Inventory Item Domain Model

public struct PPInventoryItemModel: Identifiable, Equatable {
    public let id: String
    public var nameAr: String
    public var nameEn: String
    public var kind: PPInventoryKind
    public var price: Double
    public var originalPrice: Double?
    public var stock: Int
    public var isListedInApp: Bool
    public var hasActiveOffer: Bool
    public var imageURL: String?
    public var sku: String
    public var barcode: String?
    public var updatedAt: Date

    // Domain Specific Metadata
    public var petCategoryName: String?
    public var isLiveAnimal: Bool
    public var requiresPrescription: Bool

    // Admin Variant Family & Ownership Metadata
    public var productFamilyId: String?
    public var isVariant: Bool
    public var isDefaultVariant: Bool
    public var variantSortOrder: Int
    public var variantOptionLabel: String
    public var hasRealColor: Bool
    public var variantColorHex: String
    public var variantColorName: String
    public var revision: Int
    public var isOfficialCatalog: Bool

    public var health: PPStockHealth {
        if stock <= 0 {
            return .outOfStock
        } else if stock <= 5 {
            return .critical(count: stock)
        } else {
            return .healthy(count: stock)
        }
    }

    public var discountPercent: Int? {
        guard let orig = originalPrice, orig > price, orig > 0 else { return nil }
        return Int(round(((orig - price) / orig) * 100))
    }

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
        requiresPrescription: Bool = false,
        productFamilyId: String? = nil,
        isVariant: Bool = false,
        isDefaultVariant: Bool = false,
        variantSortOrder: Int = 0,
        variantOptionLabel: String = "",
        hasRealColor: Bool = false,
        variantColorHex: String = "",
        variantColorName: String = "",
        revision: Int = 0,
        isOfficialCatalog: Bool = false
    ) {
        self.id = id
        self.nameAr = nameAr
        self.nameEn = nameEn
        self.kind = kind
        self.price = price
        self.originalPrice = originalPrice
        self.stock = stock
        self.isListedInApp = isListedInApp
        self.hasActiveOffer = hasActiveOffer
        self.imageURL = imageURL
        self.sku = sku
        self.barcode = barcode
        self.updatedAt = updatedAt
        self.petCategoryName = petCategoryName
        self.isLiveAnimal = isLiveAnimal
        self.requiresPrescription = requiresPrescription
        self.productFamilyId = productFamilyId
        self.isVariant = isVariant
        self.isDefaultVariant = isDefaultVariant
        self.variantSortOrder = variantSortOrder
        self.variantOptionLabel = variantOptionLabel
        self.hasRealColor = hasRealColor
        self.variantColorHex = variantColorHex
        self.variantColorName = variantColorName
        self.revision = revision
        self.isOfficialCatalog = isOfficialCatalog
    }
}

// MARK: - Admin Display Group (Standalone vs Variant Family)

public enum PPInventoryDisplayGroup: Identifiable, Equatable {
    case standalone(PPInventoryItemModel)
    case family(familyId: String, primary: PPInventoryItemModel, variants: [PPInventoryItemModel])

    public var id: String {
        switch self {
        case .standalone(let item):
            return "item:\(item.id)"
        case .family(let familyId, _, _):
            return "family:\(familyId)"
        }
    }
}

// MARK: - Sovereign V11: Server-Confirmed Inventory Cockpit ViewModel

@MainActor
public final class PPInventoryCockpitViewModel: ObservableObject {
    private static let officialSuperAdminUID = "PUIDPOFFICILAL20262214"

    @Published public private(set) var items: [PPInventoryItemModel] = []
    @Published public private(set) var status = "loading"
    @Published public private(set) var message = ""
    @Published public private(set) var busy = false
    @Published public var searchText = ""
    @Published public var kind: PPInventoryKind = .all
    @Published public var filter = "all"
    @Published public var sort = "newest"
    @Published public var selection = Set<String>()
    @Published public var selecting = false
    @Published public var stockItem: PPInventoryItemModel?
    @Published public var stockText = ""
    @Published public var actionSheetItem: PPInventoryItemModel?
    @Published public var expandedFamilyIDs = Set<String>()
    @Published public var confirmArchive = false
    @Published public var archiveIDs: [String] = []
    @Published public var branchTitle: String = ""
    @Published public var isReadOnly: Bool = false

    var selectBranch: (() -> Void)?
    var command: ((String, [String], Int) -> Void)?
    var refresh: (() -> Void)?
    var branches: (() -> Void)?
    var create: (() -> Void)?
    var edit: ((String) -> Void)?
    var offer: ((String) -> Void)?

    public init() {}

    public var ready: Bool { status == "ready" && !busy && !isReadOnly }

    public var isOfficialSession: Bool {
        !branchTitle.isEmpty || items.contains(where: \.isOfficialCatalog)
    }

    public func count(for targetKind: PPInventoryKind) -> Int {
        if targetKind == .all { return items.count }
        return items.filter { $0.kind == targetKind }.count
    }

    public var filteredItems: [PPInventoryItemModel] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let rows = items.filter { item in
            (kind == .all || item.kind == kind) &&
            (filter == "all" || (filter == "low" && item.health.requiresUrgentAttention) ||
             (filter == "hidden" && !item.isListedInApp) || (filter == "offer" && item.hasActiveOffer)) &&
            (q.isEmpty || [item.nameAr, item.nameEn, item.sku, item.barcode ?? "", item.variantOptionLabel].contains {
                $0.localizedCaseInsensitiveContains(q)
            })
        }
        switch sort {
        case "price": return rows.sorted { $0.price > $1.price }
        case "stock": return rows.sorted { $0.stock < $1.stock }
        default: return rows.sorted { $0.updatedAt > $1.updatedAt }
        }
    }

    public var displayGroups: [PPInventoryDisplayGroup] {
        let ordered = filteredItems
        var familyBuckets: [String: [PPInventoryItemModel]] = [:]
        for item in ordered {
            if let fid = item.productFamilyId, !fid.isEmpty {
                familyBuckets[fid, default: []].append(item)
            }
        }
        var emittedFamilies = Set<String>()
        var groups: [PPInventoryDisplayGroup] = []
        for item in ordered {
            if let fid = item.productFamilyId, !fid.isEmpty, let bucket = familyBuckets[fid], bucket.count > 1 {
                guard !emittedFamilies.contains(fid) else { continue }
                emittedFamilies.insert(fid)
                let sortedVariants = bucket.sorted { lhs, rhs in
                    if lhs.isDefaultVariant != rhs.isDefaultVariant { return lhs.isDefaultVariant }
                    if lhs.variantSortOrder != rhs.variantSortOrder { return lhs.variantSortOrder < rhs.variantSortOrder }
                    return lhs.variantOptionLabel.localizedCompare(rhs.variantOptionLabel) == .orderedAscending
                }
                if let primary = sortedVariants.first {
                    groups.append(.family(familyId: fid, primary: primary, variants: sortedVariants))
                }
            } else {
                groups.append(.standalone(item))
            }
        }
        return groups
    }

    public func toggleFamilyExpansion(_ familyId: String) {
        if expandedFamilyIDs.contains(familyId) {
            expandedFamilyIDs.remove(familyId)
        } else {
            expandedFamilyIDs.insert(familyId)
        }
    }

    public func reset(_ newStatus: String, message: String = "") {
        items = []
        selection = []
        selecting = false
        searchText = ""
        kind = .all
        filter = "all"
        stockItem = nil
        actionSheetItem = nil
        expandedFamilyIDs = []
        confirmArchive = false
        archiveIDs = []
        busy = false
        self.message = message
        status = newStatus
    }

    public func updateFromMarketItems(_ marketItems: [PPProviderMarketItem]) {
        items = marketItems.compactMap { item in
            guard !item.itemID.isEmpty else { return nil }
            let k: PPInventoryKind
            switch item.accessKindType {
            case 1: k = .accessory
            case 2: k = .food
            case 4: k = .medicine
            default: return nil
            }
            let discounted = item.hasOffer && item.finalPrice >= 0 && item.finalPrice < item.price
            let familyID = (item.productFamilyId?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                ? item.productFamilyId?.trimmingCharacters(in: .whitespacesAndNewlines)
                : nil
            return PPInventoryItemModel(
                id: item.itemID,
                nameAr: item.name,
                nameEn: (item.nameEn?.isEmpty == false ? item.nameEn! : item.name),
                kind: k,
                price: discounted ? item.finalPrice : item.price,
                originalPrice: discounted ? item.price : nil,
                stock: max(0, Int(item.quantity)),
                isListedInApp: item.showInAppMarket && !item.isArchived,
                hasActiveOffer: discounted,
                imageURL: item.imageURLsArray.first,
                sku: item.sku ?? "",
                barcode: item.barcode,
                updatedAt: item.updatedAt ?? .distantPast,
                petCategoryName: item.petMainCategoryName,
                requiresPrescription: k == .medicine,
                productFamilyId: familyID,
                isVariant: item.isVariant || item.belongsToVariantFamily,
                isDefaultVariant: item.isDefaultVariant,
                variantSortOrder: Int(item.variantSortOrder),
                variantOptionLabel: item.pos_variantOptionLabel,
                hasRealColor: item.pos_hasRealColor,
                variantColorHex: item.pos_variantColorHex,
                variantColorName: item.pos_variantColorName,
                revision: Int(item.revision),
                isOfficialCatalog: item.ownerID == Self.officialSuperAdminUID
            )
        }
        selection.formIntersection(Set(items.map(\.id)))
        status = "ready"
    }

    func execute(_ action: String, ids: [String], quantity: Int = 0) {
        guard ready, !ids.isEmpty, Set(ids).isSubset(of: Set(items.map(\.id))), let command else { return }
        busy = true
        message = ""
        command(action, ids, quantity)
    }

    func finish(_ success: Bool, _ detail: String) {
        busy = false
        message = detail
        if success { selection = []; selecting = false }
    }

    func requestArchive(_ ids: [String]) {
        guard ready else { return }
        archiveIDs = ids
        confirmArchive = true
    }
}

// MARK: - Main Inventory View (Admin Pattern)

public struct PPProviderMarketInventoryView: View {
    @ObservedObject public var viewModel: PPInventoryCockpitViewModel
    @Environment(\.layoutDirection) private var direction
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var scanner = false
    @State private var loadingPulse = false
    public var onDismiss: (() -> Void)?

    private var ar: Bool { direction == .rightToLeft }
    private var brand: Color { Color(uiColor: .ppPrimary) }
    private func tr(_ arabic: String, _ english: String) -> String { ar ? arabic : english }

    public init(viewModel: PPInventoryCockpitViewModel, onDismiss: (() -> Void)? = nil) {
        self.viewModel = viewModel
        self.onDismiss = onDismiss
    }

    public var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if viewModel.status == "ready" {
                        catalogLedger
                        tools
                        if viewModel.selecting { batchBar }
                        if viewModel.displayGroups.isEmpty {
                            statePanel(
                                icon: "shippingbox",
                                title: viewModel.items.isEmpty
                                    ? tr("كتالوجك فارغ", "Your catalog is empty")
                                    : tr("لا توجد نتائج", "No matching products"),
                                detail: viewModel.items.isEmpty
                                    ? (viewModel.isReadOnly
                                       ? tr("لا توجد منتجات معروضة في هذا الفرع حالياً.", "No products are currently listed for this branch.")
                                       : tr("أضف منتجات منشأتك للبدء.", "Add your own products to get started."))
                                    : tr("غيّر البحث أو التصفية.", "Change the search or filters.")
                            )
                            if viewModel.items.isEmpty {
                                if !viewModel.isReadOnly {
                                    Button { viewModel.create?() } label: {
                                        Label(tr("إضافة منتج", "Add product"), systemImage: "plus")
                                            .font(PPFont.bold(17)).frame(maxWidth: .infinity, minHeight: 48)
                                    }.buttonStyle(.borderedProminent).tint(brand).disabled(!viewModel.ready)
                                }
                            } else {
                                Button {
                                    viewModel.searchText = ""; viewModel.kind = .all; viewModel.filter = "all"
                                } label: {
                                    Text(tr("مسح التصفية", "Clear filters")).font(PPFont.medium(16)).frame(minHeight: 44)
                                }
                                .buttonStyle(.plain).foregroundStyle(brand)
                            }
                        } else {
                            ForEach(viewModel.displayGroups) { group in
                                switch group {
                                case .standalone(let item):
                                    productCard(item)
                                case .family(let familyId, let primary, let variants):
                                    familyCard(familyId: familyId, primary: primary, variants: variants)
                                }
                            }
                        }
                    } else if viewModel.status == "loading" {
                        loadingSkeleton
                    } else {
                        statePanel(
                            icon: "lock.shield",
                            title: tr("المخزون غير متاح", "Inventory unavailable"),
                            detail: viewModel.message.isEmpty
                                ? tr("اتصل بالخادم للتحقق من صلاحية الوصول.", "Connect to verify your access.")
                                : viewModel.message
                        )
                        Button(tr("إعادة المحاولة", "Retry")) { viewModel.refresh?() }
                            .buttonStyle(.borderedProminent).tint(brand).frame(minHeight: 44)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .padding(.bottom, 90)
            }
            .refreshable { viewModel.refresh?() }

            if viewModel.busy {
                ProgressView(tr("جارٍ تنفيذ الطلب", "Applying changes"))
                    .padding(10)
            }
            if viewModel.status == "ready" && !viewModel.message.isEmpty {
                Text(viewModel.message).font(PPFont.medium(13)).padding(10)
                    .frame(maxWidth: .infinity).background(.thinMaterial)
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .background(Color(uiColor: .ppBackground))
        .sheet(isPresented: $scanner) {
            PPBarcodeScannerSheet(onScanned: { code in
                scanner = false
                if viewModel.ready { viewModel.searchText = code }
            }, onCancel: { scanner = false })
        }
        .sheet(item: $viewModel.stockItem) { item in
            stockAdjustmentSheet(item)
        }
        .sheet(item: $viewModel.actionSheetItem) { item in
            itemActionMenuSheet(item)
        }
        .confirmationDialog(
            tr("أرشفة المنتجات المحددة؟", "Archive selected products?"),
            isPresented: $viewModel.confirmArchive,
            titleVisibility: .visible
        ) {
            Button(tr("أرشفة وإخفاء", "Archive and hide"), role: .destructive) {
                viewModel.execute("archive", ids: viewModel.archiveIDs)
            }
            Button(tr("إلغاء", "Cancel"), role: .cancel) {}
        } message: {
            Text(tr("لن تُحذف سجلات الطلبات أو المخزون.", "Order and inventory history will be retained."))
        }
        .onChange(of: viewModel.status) { _, value in
            if value != "ready" { scanner = false }
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { headerIdentity; Spacer(minLength: 4); headerActions }
                VStack(alignment: .leading, spacing: 10) { headerIdentity; headerActions }
            }
            if viewModel.branchTitle.isEmpty {
                Text(tr("مخزون المنشأة بالكامل · إدارة الفروع منفصلة", "Provider-wide stock · branch management is separate"))
                    .font(PPFont.regular(13, relativeTo: .caption))
                    .foregroundStyle(Color(uiColor: .ppTextSecondary))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(spacing: 8) {
                    Button {
                        viewModel.selectBranch?()
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "building.2.fill").font(.system(size: 12, weight: .semibold))
                            Text(viewModel.branchTitle)
                                .font(PPFont.medium(13, relativeTo: .caption))
                                .lineLimit(1)
                            Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                        }
                        .foregroundStyle(Color(uiColor: .ppTextPrimary))
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Color(uiColor: .ppBackground), in: Capsule())
                        .overlay(Capsule().strokeBorder(brand.opacity(0.28), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("pro.inventory.branch-selector")

                    if !viewModel.isReadOnly {
                        Label(tr("تحكم كامل", "Full control"), systemImage: "checkmark.seal.fill")
                            .font(PPFont.medium(11.5, relativeTo: .caption2))
                            .foregroundStyle(brand)
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(brand.opacity(0.10), in: Capsule())
                    }
                }
            }
            if viewModel.isReadOnly {
                Text(tr("كتالوج بيور بتس الرسمي · عرض فقط", "Official Pure Pets catalog · view only"))
                    .font(PPFont.regular(11, relativeTo: .caption2))
                    .foregroundStyle(Color(uiColor: .ppTextTertiary))
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(Color(uiColor: .ppCard))
        .overlay(alignment: .bottom) { Divider() }
    }

    private var headerIdentity: some View {
        HStack(spacing: 10) {
            iconButton(ar ? "chevron.right" : "chevron.left", tr("رجوع", "Back")) { onDismiss?() }
            VStack(alignment: .leading, spacing: 2) {
                Text(viewModel.isOfficialSession
                     ? tr("كتالوج بيور بتس الرسمي", "Official Pure Pets Catalog")
                     : tr("كتالوج المنشأة", "Provider catalog"))
                    .font(PPFont.medium(12, relativeTo: .caption))
                    .foregroundStyle(Color(uiColor: .ppTextSecondary))
                Text(tr("المخزون", "Inventory"))
                    .font(PPFont.bold(26, relativeTo: .title2))
                    .accessibilityAddTraits(.isHeader)
            }.fixedSize(horizontal: true, vertical: false)
        }
    }

    private var headerActions: some View {
        HStack(spacing: 8) {
            if viewModel.isReadOnly {
                Label(tr("عرض فقط", "View only"), systemImage: "eye")
                    .font(PPFont.medium(12, relativeTo: .caption))
                    .foregroundStyle(Color(uiColor: .ppTextSecondary))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color(uiColor: .ppBackground), in: Capsule())
                    .accessibilityLabel(tr("عرض فقط", "View only"))
            } else {
                iconButton("building.2", tr("إدارة الفروع", "Manage branches")) { viewModel.branches?() }
                    .disabled(!viewModel.ready)
                Button { viewModel.create?() } label: {
                    Image(systemName: "plus").font(.system(size: 20, weight: .semibold))
                        .frame(width: 44, height: 44).foregroundStyle(.white)
                        .background(brand, in: RoundedRectangle(cornerRadius: 13))
                }.buttonStyle(.plain).accessibilityLabel(tr("إضافة منتج", "Add product")).disabled(!viewModel.ready)
            }
        }
    }

    // MARK: - Catalog Ledger & Status Filter Rail

    private var catalogLedger: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 9) {
                Label(tr("المخزون المؤكد", "Verified inventory"), systemImage: "checkmark.shield")
                    .font(PPFont.medium(13, relativeTo: .caption))
                    .foregroundStyle(Color(uiColor: .ppTextSecondary))
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 16) {
                        catalogCount
                        Spacer(minLength: 10)
                        catalogValue
                    }
                    VStack(alignment: .leading, spacing: 10) { catalogCount; catalogValue }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .ppCard), in: RoundedRectangle(cornerRadius: 20))
            catalogFilterRail
        }
    }

    private var catalogCount: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(viewModel.items.count)").font(PPFont.bold(34, relativeTo: .largeTitle)).monospacedDigit()
            Text(tr("منتج في الكتالوج", "Items in catalog"))
                .font(PPFont.medium(13, relativeTo: .caption)).foregroundStyle(Color(uiColor: .ppTextSecondary))
        }
    }

    private var catalogValue: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(tr("قيمة البيع للمخزون", "Stock retail value"))
                .font(PPFont.medium(13, relativeTo: .caption)).foregroundStyle(Color(uiColor: .ppTextSecondary))
            Text(viewModel.items.reduce(0.0) { $0 + $1.price * Double($1.stock) }.formatted(.currency(code: "QAR")))
                .font(PPFont.bold(23, relativeTo: .title2)).monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var catalogFilterRail: some View {
        LazyVGrid(
            columns: dynamicTypeSize.isAccessibilitySize
                ? [GridItem(.flexible())]
                : [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
            spacing: 8
        ) {
            metric("all", tr("الكل", "All"), viewModel.items.count, "square.grid.2x2")
            metric("low", tr("تنبيه المخزون", "Stock alerts"), viewModel.items.filter { $0.health.requiresUrgentAttention }.count, "exclamationmark.triangle")
            metric("hidden", tr("مخفي", "Hidden"), viewModel.items.filter { !$0.isListedInApp }.count, "eye.slash")
            metric("offer", tr("العروض", "Offers"), viewModel.items.filter(\.hasActiveOffer).count, "tag")
        }
    }

    private func metric(_ key: String, _ label: String, _ count: Int, _ icon: String) -> some View {
        let selected = viewModel.filter == key
        return Button { viewModel.filter = key } label: {
            HStack(spacing: 9) {
                Image(systemName: icon).font(.system(size: 16, weight: .medium)).accessibilityHidden(true)
                Text(label).font(PPFont.medium(14, relativeTo: .caption)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 2)
                Text("\(count)").font(PPFont.bold(19, relativeTo: .headline)).monospacedDigit()
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .foregroundStyle(selected ? Color(uiColor: .ppAccentText) : Color(uiColor: .ppTextPrimary))
            .background(selected ? brand.opacity(0.09) : Color(uiColor: .ppCard), in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(selected ? brand.opacity(0.65) : Color.clear, lineWidth: 1))
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: - Search, Admin Horizon Tabs & Sort Toolbar

    private var tools: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField(tr("اسم المنتج، الرمز أو الباركود", "Name, SKU or barcode"), text: $viewModel.searchText)
                    .font(PPFont.regular(16)).submitLabel(.search)
                    .accessibilityIdentifier("pro.catalog.search")
                if !viewModel.searchText.isEmpty {
                    Button { viewModel.searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(width: 44, height: 44)
                    }.buttonStyle(.plain).accessibilityIdentifier("clearSearch").accessibilityLabel(tr("مسح البحث", "Clear search"))
                }
                iconButton("barcode.viewfinder", tr("مسح الباركود", "Scan barcode")) { scanner = true }
                    .disabled(!viewModel.ready)
            }
            .padding(.leading, 12).padding(.trailing, 3).padding(.vertical, 3)
            .background(Color(uiColor: .ppCard), in: RoundedRectangle(cornerRadius: 15))

            // Admin Horizon Taxonomy Capsule Tabs with Live Counts
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach([PPInventoryKind.all, .accessory, .food, .medicine]) { kind in
                        let isSelected = viewModel.kind == kind
                        let kindCount = viewModel.count(for: kind)
                        Button {
                            withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.82)) {
                                viewModel.kind = kind
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: kind.iconName)
                                    .font(.system(size: 13, weight: .semibold))
                                Text(kind.title(isRTL: ar))
                                    .font(PPFont.medium(14, relativeTo: .subheadline))
                                Text("\(kindCount)")
                                    .font(PPFont.bold(12, relativeTo: .caption2))
                                    .monospacedDigit()
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(
                                        isSelected ? Color.white.opacity(0.24) : Color(uiColor: .tertiarySystemFill),
                                        in: Capsule()
                                    )
                            }
                            .padding(.horizontal, 13)
                            .frame(minHeight: 42)
                            .foregroundStyle(isSelected ? Color.white : Color(uiColor: .ppTextPrimary))
                            .background(isSelected ? brand : Color(uiColor: .ppCard), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
            }

            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(viewModel.kind == .all ? tr("المنتجات", "Products") : viewModel.kind.title(isRTL: ar))
                        .font(PPFont.bold(20, relativeTo: .title3)).accessibilityAddTraits(.isHeader)
                    Text(tr("النتائج", "Results") + " · \(viewModel.filteredItems.count)")
                        .font(PPFont.medium(13, relativeTo: .caption)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Menu {
                    Button(tr("الأحدث", "Newest")) { viewModel.sort = "newest" }
                    Button(tr("السعر", "Price")) { viewModel.sort = "price" }
                    Button(tr("الأقل مخزوناً", "Lowest stock")) { viewModel.sort = "stock" }
                } label: {
                    Image(systemName: "arrow.up.arrow.down").frame(width: 44, height: 44)
                        .background(Color(uiColor: .ppCard), in: RoundedRectangle(cornerRadius: 12))
                }.accessibilityLabel(tr("ترتيب المنتجات", "Sort products"))
                if !viewModel.isReadOnly {
                    iconButton("checklist", tr("تحديد متعدد", "Select products")) {
                        viewModel.selecting.toggle()
                        viewModel.selection = []
                    }.disabled(!viewModel.ready).accessibilityAddTraits(viewModel.selecting ? .isSelected : [])
                }
            }.foregroundStyle(Color.primary)
        }
    }

    private var batchBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button(tr("تحديد النتائج", "Select results")) { viewModel.selection = Set(viewModel.filteredItems.map(\.id)) }
                Spacer()
                Text("\(viewModel.selection.count)").font(PPFont.bold(15)).monospacedDigit()
            }
            ViewThatFits {
                HStack(spacing: 12) { batchActions }
                VStack(alignment: .leading, spacing: 8) { batchActions }
            }.disabled(!viewModel.ready || viewModel.selection.isEmpty)
        }.font(PPFont.medium(14)).padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder private var batchActions: some View {
        Button(tr("نشر", "Publish")) { viewModel.execute("publish", ids: Array(viewModel.selection).sorted()) }
        Button(tr("أرشفة", "Archive"), role: .destructive) { viewModel.requestArchive(Array(viewModel.selection).sorted()) }
        Button(tr("إضافة 10 وحدات", "Restock +10")) { viewModel.execute("delta", ids: Array(viewModel.selection).sorted(), quantity: 10) }
    }

    // MARK: - Standalone Product Card (Admin Pattern)

    private func productCard(_ item: PPInventoryItemModel) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                if viewModel.selecting {
                    iconButton(viewModel.selection.contains(item.id) ? "checkmark.circle.fill" : "circle", tr("تحديد", "Select")) {
                        if viewModel.selection.contains(item.id) { viewModel.selection.remove(item.id) }
                        else { viewModel.selection.insert(item.id) }
                    }
                }
                itemThumbnail(item, size: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text(ar ? item.nameAr : item.nameEn)
                        .font(PPFont.bold(17, relativeTo: .headline))
                        .lineLimit(2)
                    HStack(spacing: 6) {
                        Text(item.kind.title(isRTL: ar))
                            .font(PPFont.medium(11.5))
                            .foregroundStyle(item.kind.themeColor)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(item.kind.themeColor.opacity(0.11), in: Capsule())
                        if !item.sku.isEmpty {
                            Text(item.sku)
                                .font(PPFont.regular(11.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    HStack(spacing: 8) {
                        productVisibility(item)
                        if let pct = item.discountPercent, pct > 0 {
                            Text("-\(pct)%")
                                .font(PPFont.bold(11, relativeTo: .caption2))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Color(red: 0.90, green: 0.15, blue: 0.25), in: Capsule())
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)

                if !viewModel.isReadOnly {
                    Button {
                        viewModel.actionSheetItem = item
                    } label: {
                        Image(systemName: "ellipsis")
                            .frame(width: 44, height: 44)
                            .foregroundStyle(Color.primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tr("خيارات المنتج", "Product actions"))
                    .disabled(!viewModel.ready)
                }
            }

            ViewThatFits(in: .horizontal) {
                HStack {
                    stockAndPrice(item)
                    Spacer(minLength: 6)
                    if viewModel.isReadOnly {
                        readOnlyStockBadge(item)
                    } else {
                        stockActions(item)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    stockAndPrice(item)
                    if viewModel.isReadOnly {
                        readOnlyStockBadge(item)
                    } else {
                        stockActions(item)
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .ppSecondarySurface), in: RoundedRectangle(cornerRadius: 13))
        }
        .padding(12)
        .background(Color(uiColor: .ppCard), in: RoundedRectangle(cornerRadius: 18))
    }

    // MARK: - Admin Variant Family Card (Expandable)

    private func familyCard(familyId: String, primary: PPInventoryItemModel, variants: [PPInventoryItemModel]) -> some View {
        let isExpanded = viewModel.expandedFamilyIDs.contains(familyId)
        let totalStock = variants.reduce(0) { $0 + $1.stock }
        let minPrice = variants.map(\.price).min() ?? primary.price
        let maxPrice = variants.map(\.price).max() ?? primary.price
        let realColorHexes = Array(Set(variants.filter(\.hasRealColor).map(\.variantColorHex))).prefix(4)
        let hasLowVariant = variants.contains { $0.health.requiresUrgentAttention }

        return VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.85)) {
                    viewModel.toggleFamilyExpansion(familyId)
                }
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    itemThumbnail(primary, size: 64)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(ar ? primary.nameAr : primary.nameEn)
                            .font(PPFont.bold(17, relativeTo: .headline))
                            .foregroundStyle(Color(uiColor: .ppTextPrimary))
                            .lineLimit(2)
                        HStack(spacing: 6) {
                            Label(
                                ar ? "\(variants.count) خيارات" : "\(variants.count) variants",
                                systemImage: "square.stack.3d.up.fill"
                            )
                            .font(PPFont.medium(11.5, relativeTo: .caption2))
                            .foregroundStyle(brand)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(brand.opacity(0.10), in: Capsule())

                            Text(primary.kind.title(isRTL: ar))
                                .font(PPFont.medium(11.5))
                                .foregroundStyle(primary.kind.themeColor)
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(primary.kind.themeColor.opacity(0.11), in: Capsule())
                        }
                        HStack(spacing: 6) {
                            if !realColorHexes.isEmpty {
                                HStack(spacing: 4) {
                                    ForEach(Array(realColorHexes), id: \.self) { hex in
                                        Circle()
                                            .fill(Color(ppHex: hex) ?? .secondary)
                                            .frame(width: 12, height: 12)
                                            .overlay(Circle().strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.8))
                                    }
                                }
                            }
                            Text(minPrice == maxPrice
                                 ? minPrice.formatted(.currency(code: "QAR"))
                                 : "\(minPrice.formatted(.currency(code: "QAR"))) – \(maxPrice.formatted(.currency(code: "QAR")))")
                                .font(PPFont.bold(14.5))
                                .foregroundStyle(Color(uiColor: .ppTextPrimary))
                                .monospacedDigit()
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .trailing, spacing: 6) {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))
                            .frame(width: 32, height: 32)
                            .background(Color(uiColor: .tertiarySystemFill), in: Circle())

                        Text(ar ? "إجمالي: \(totalStock)" : "Total: \(totalStock)")
                            .font(PPFont.bold(12, relativeTo: .caption2))
                            .monospacedDigit()
                            .foregroundStyle(hasLowVariant ? Color(uiColor: .ppAccentText) : Color(uiColor: .ppTextSecondary))
                    }
                }
            }
            .buttonStyle(.plain)

            if isExpanded {
                VStack(spacing: 8) {
                    ForEach(variants) { variant in
                        variantRow(variant)
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(12)
        .background(Color(uiColor: .ppCard), in: RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(isExpanded ? brand.opacity(0.32) : Color.clear, lineWidth: 1)
        )
    }

    private func variantRow(_ variant: PPInventoryItemModel) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                if viewModel.selecting {
                    iconButton(viewModel.selection.contains(variant.id) ? "checkmark.circle.fill" : "circle", tr("تحديد", "Select")) {
                        if viewModel.selection.contains(variant.id) { viewModel.selection.remove(variant.id) }
                        else { viewModel.selection.insert(variant.id) }
                    }
                }
                if variant.hasRealColor, let swatch = Color(ppHex: variant.variantColorHex) {
                    Circle()
                        .fill(swatch)
                        .frame(width: 16, height: 16)
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.22), lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(variant.variantOptionLabel.isEmpty
                         ? (ar ? variant.nameAr : variant.nameEn)
                         : variant.variantOptionLabel)
                        .font(PPFont.bold(14.5, relativeTo: .subheadline))
                        .foregroundStyle(Color(uiColor: .ppTextPrimary))
                        .lineLimit(1)
                    HStack(spacing: 8) {
                        Text(variant.price.formatted(.currency(code: "QAR")))
                            .font(PPFont.bold(13.5))
                            .monospacedDigit()
                        productVisibility(variant)
                        if !variant.sku.isEmpty {
                            Text(variant.sku)
                                .font(PPFont.regular(11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                Spacer(minLength: 4)
                if !viewModel.isReadOnly {
                    Button {
                        viewModel.actionSheetItem = variant
                    } label: {
                        Image(systemName: "ellipsis")
                            .frame(width: 36, height: 36)
                            .foregroundStyle(Color.primary)
                    }
                    .buttonStyle(.plain)
                    .disabled(!viewModel.ready)
                }
            }

            HStack {
                productStockStatus(variant)
                Spacer(minLength: 6)
                if viewModel.isReadOnly {
                    readOnlyStockBadge(variant)
                } else {
                    stockActions(variant)
                }
            }
        }
        .padding(10)
        .background(Color(uiColor: .ppSecondarySurface), in: RoundedRectangle(cornerRadius: 13))
    }

    // MARK: - Admin Action Menu Sheet

    private func itemActionMenuSheet(_ item: PPInventoryItemModel) -> some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        itemThumbnail(item, size: 54)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(ar ? item.nameAr : item.nameEn)
                                .font(PPFont.bold(16, relativeTo: .headline))
                                .lineLimit(2)
                            if !item.variantOptionLabel.isEmpty {
                                Text(item.variantOptionLabel)
                                    .font(PPFont.medium(12.5))
                                    .foregroundStyle(brand)
                            }
                            HStack(spacing: 8) {
                                Text(item.price.formatted(.currency(code: "QAR")))
                                    .font(PPFont.bold(14))
                                    .monospacedDigit()
                                Text("·")
                                    .foregroundStyle(.secondary)
                                Text(item.health.label(isRTL: ar))
                                    .font(PPFont.medium(12.5))
                                    .foregroundStyle(item.health.badgeColor)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    Button {
                        viewModel.actionSheetItem = nil
                        viewModel.edit?(item.id)
                    } label: {
                        Label(tr("تعديل المنتج", "Edit product"), systemImage: "pencil")
                    }

                    Button {
                        viewModel.actionSheetItem = nil
                        viewModel.stockText = String(item.stock)
                        viewModel.stockItem = item
                    } label: {
                        Label(tr("تعديل المخزون", "Adjust stock"), systemImage: "shippingbox")
                    }

                    Button {
                        viewModel.actionSheetItem = nil
                        viewModel.offer?(item.id)
                    } label: {
                        Label(tr("إدارة العرض", "Manage offer"), systemImage: "tag")
                    }

                    if item.isListedInApp {
                        Button {
                            viewModel.actionSheetItem = nil
                            viewModel.requestArchive([item.id])
                        } label: {
                            Label(tr("إخفاء وأرشفة", "Hide & archive"), systemImage: "eye.slash")
                        }
                    } else {
                        Button {
                            viewModel.actionSheetItem = nil
                            viewModel.execute("publish", ids: [item.id])
                        } label: {
                            Label(tr("نشر في المتجر", "Publish to storefront"), systemImage: "eye")
                        }
                    }

                    if !item.isVariant {
                        Button {
                            viewModel.actionSheetItem = nil
                            viewModel.execute("duplicate", ids: [item.id])
                        } label: {
                            Label(tr("نسخ كمسودة فارغة", "Duplicate as empty draft"), systemImage: "doc.on.doc")
                        }
                    }
                }

                Section {
                    Button(role: .destructive) {
                        viewModel.actionSheetItem = nil
                        viewModel.requestArchive([item.id])
                    } label: {
                        Label(tr("أرشفة وإخفاء", "Archive and hide"), systemImage: "archivebox")
                    }
                }
            }
            .navigationTitle(tr("خيارات المنتج", "Product actions"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("إغلاق", "Close")) { viewModel.actionSheetItem = nil }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - Stock Adjustment Sheet

    private func stockAdjustmentSheet(_ item: PPInventoryItemModel) -> some View {
        NavigationStack {
            Form {
                Section(ar ? item.nameAr : item.nameEn) {
                    Text(tr("الكمية الحالية", "Current quantity") + ": \(item.stock)")
                    TextField(tr("الكمية الجديدة", "New quantity"), text: $viewModel.stockText)
                        .keyboardType(.numberPad)
                }
                Section(tr("تعديل سريع", "Quick adjust")) {
                    HStack(spacing: 10) {
                        ForEach([5, 10, 25, 50], id: \.self) { delta in
                            Button("+\(delta)") {
                                let base = Int(viewModel.stockText) ?? item.stock
                                viewModel.stockText = String(max(0, base + delta))
                            }
                            .buttonStyle(.bordered)
                            .tint(brand)
                        }
                    }
                }
            }
            .navigationTitle(tr("تعديل المخزون", "Adjust stock"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("إلغاء", "Cancel")) { viewModel.stockItem = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("حفظ", "Save")) {
                        guard let qty = Int(viewModel.stockText), qty >= 0 else { return }
                        viewModel.stockItem = nil
                        viewModel.execute("stock", ids: [item.id], quantity: qty)
                    }.disabled(Int(viewModel.stockText).map { $0 < 0 } ?? true)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - Shared Row Helpers

    private func itemThumbnail(_ item: PPInventoryItemModel, size: CGFloat) -> some View {
        Group {
            if let raw = item.imageURL, let url = URL(string: raw), url.scheme == "https" {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                    else { Image(systemName: item.kind.iconName).foregroundStyle(.secondary) }
                }
            } else {
                Image(systemName: item.kind.iconName).foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .background(item.kind.themeColor.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .accessibilityHidden(true)
    }

    private func productVisibility(_ item: PPInventoryItemModel) -> some View {
        Label(item.isListedInApp ? tr("منشور", "Published") : tr("مخفي", "Hidden"),
              systemImage: item.isListedInApp ? "eye" : "eye.slash")
            .font(PPFont.medium(12, relativeTo: .caption))
            .foregroundStyle(Color(uiColor: .ppTextSecondary))
    }

    private func productStockStatus(_ item: PPInventoryItemModel) -> some View {
        Label(item.health.label(isRTL: ar), systemImage: item.stock == 0 ? "exclamationmark.circle" : "shippingbox")
            .font(PPFont.medium(13, relativeTo: .caption))
            .foregroundStyle(item.health.requiresUrgentAttention ? Color(uiColor: .ppAccentText) : Color(uiColor: .ppTextSecondary))
    }

    private func stockAndPrice(_ item: PPInventoryItemModel) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(item.price.formatted(.currency(code: "QAR"))).font(PPFont.bold(18)).monospacedDigit()
                if let orig = item.originalPrice, orig > item.price {
                    Text(orig.formatted(.currency(code: "QAR")))
                        .font(PPFont.regular(12.5))
                        .strikethrough()
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            productStockStatus(item)
        }
    }

    private func readOnlyStockBadge(_ item: PPInventoryItemModel) -> some View {
        HStack(spacing: 6) {
            Image(systemName: item.stock == 0 ? "exclamationmark.circle" : "shippingbox")
                .font(.system(size: 13, weight: .semibold))
                .accessibilityHidden(true)
            Text("\(item.stock)")
                .font(PPFont.bold(16, relativeTo: .headline))
                .monospacedDigit()
            Text(tr("بالمخزون", "in stock"))
                .font(PPFont.medium(12, relativeTo: .caption))
        }
        .foregroundStyle(item.health.requiresUrgentAttention ? Color(uiColor: .ppAccentText) : Color(uiColor: .ppTextSecondary))
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(uiColor: .ppCard), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(tr("المخزون", "Stock"))
        .accessibilityValue(Text(String(item.stock)))
    }

    private var loadingSkeleton: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ProgressView().tint(brand).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("جارٍ التحقق من المخزون", "Verifying your inventory"))
                        .font(PPFont.bold(15, relativeTo: .subheadline))
                        .foregroundStyle(Color(uiColor: .ppTextPrimary))
                    Text(tr("جارٍ مزامنة بيانات الخادم المؤكدة…", "Syncing server-verified catalog data…"))
                        .font(PPFont.regular(12.5, relativeTo: .caption))
                        .foregroundStyle(Color(uiColor: .ppTextSecondary))
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .ppCard), in: RoundedRectangle(cornerRadius: 18))
            .accessibilityElement(children: .combine)

            VStack(alignment: .leading, spacing: 12) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(uiColor: .tertiarySystemFill))
                    .frame(width: 128, height: 14)
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color(uiColor: .tertiarySystemFill))
                            .frame(width: 64, height: 28)
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color(uiColor: .tertiarySystemFill))
                            .frame(width: 120, height: 12)
                    }
                    Spacer(minLength: 8)
                    VStack(alignment: .leading, spacing: 6) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color(uiColor: .tertiarySystemFill))
                            .frame(width: 96, height: 12)
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color(uiColor: .tertiarySystemFill))
                            .frame(width: 112, height: 24)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .ppCard), in: RoundedRectangle(cornerRadius: 20))
            .opacity(reduceMotion ? 0.72 : (loadingPulse ? 0.50 : 0.92))
            .accessibilityHidden(true)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(0..<4, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 13)
                        .fill(Color(uiColor: .ppCard))
                        .frame(height: 48)
                }
            }
            .opacity(reduceMotion ? 0.72 : (loadingPulse ? 0.50 : 0.92))
            .accessibilityHidden(true)

            ForEach(0..<3, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 12) {
                        RoundedRectangle(cornerRadius: 14)
                            .fill(Color(uiColor: .tertiarySystemFill))
                            .frame(width: 64, height: 64)
                        VStack(alignment: .leading, spacing: 7) {
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color(uiColor: .tertiarySystemFill))
                                .frame(height: 16)
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color(uiColor: .tertiarySystemFill))
                                .frame(width: 110, height: 12)
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color(uiColor: .tertiarySystemFill))
                                .frame(width: 78, height: 12)
                        }
                    }
                    RoundedRectangle(cornerRadius: 13)
                        .fill(Color(uiColor: .ppSecondarySurface))
                        .frame(height: 46)
                }
                .padding(12)
                .background(Color(uiColor: .ppCard), in: RoundedRectangle(cornerRadius: 18))
                .opacity(reduceMotion ? 0.72 : (loadingPulse ? 0.50 : 0.92))
                .accessibilityHidden(true)
            }
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.95).repeatForever(autoreverses: true)) {
                loadingPulse = true
            }
        }
        .onDisappear { loadingPulse = false }
    }

    private func stockActions(_ item: PPInventoryItemModel) -> some View {
        HStack(spacing: 4) {
            iconButton("minus", tr("إنقاص", "Decrease stock")) {
                viewModel.execute("delta", ids: [item.id], quantity: -1)
            }.disabled(item.stock <= 0)
            Button {
                viewModel.stockText = String(item.stock)
                viewModel.stockItem = item
            } label: {
                Text("\(item.stock)").font(PPFont.bold(17)).monospacedDigit().frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(tr("تعديل الكمية", "Set stock quantity"))
            .accessibilityValue(Text(String(item.stock)))
            iconButton(item.stock == 0 ? "plus.circle" : "plus", tr("زيادة المخزون", "Increase stock")) {
                viewModel.execute("delta", ids: [item.id], quantity: item.stock == 0 ? 10 : 1)
            }
        }.disabled(!viewModel.ready)
    }

    private func statePanel(icon: String, title: String, detail: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 32, weight: .light)).foregroundStyle(brand)
            Text(title).font(PPFont.bold(20))
            Text(detail).font(PPFont.regular(14)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }.frame(maxWidth: .infinity).padding(28)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
    }

    private func iconButton(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 17, weight: .semibold))
                .frame(width: 44, height: 44).foregroundStyle(Color.primary)
                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 13))
        }.buttonStyle(.plain).accessibilityLabel(label)
    }
}

// MARK: - Objective-C Hosting Bridge (100% Backward Compatible)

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
