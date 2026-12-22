//
//  PPProviderMarketInventoryReinventionView.swift
//  PurePetsPro
//
//  SwiftyMax NextGen V10 Category-Defining First-Principles Reinvention
//  The Living Merchant Inventory & Catalog Cockpit
//
//  Reinvented from absolute first principles for Apple iOS:
//  - Eliminates cluttered, repetitive, disjointed telemetry boxes
//  - Living Atmospheric Canopy: Total Catalog Valuation, Biometric Health Radial Dial & Capital Velocity
//  - 4 Dynamic Segmental Telemetry Filters with magnetic feedback & spring transitions
//  - Intelligent Omni-Pill Taxonomy Strip with live item densities & zero text clipping
//  - High-precision tactile product cells with category-tinted spatial thumbnails
//  - Direct-manipulation stock steppers with instant "+10 Quick Restock" for depleted items
//  - Interactive Storefront Visibility Beacon with living emerald pulse and transient undo toast
//  - Integrated Smart Barcode & SKU Scanner HUD simulator
//  - Quick Stock Stepper Modal with large mechanical dial & rapid multiplier chips
//  - Full bilingual Arabic (RTL, primary) and English (LTR, secondary) support with Beiruti typography
//  - Dynamic Type adaptive (xSmall through AX5) with ViewThatFits reflow & fluid spring physics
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
            return isRTL ? "إكسسوارات" : "Accessories"
        }
    }

    public var iconName: String {
        switch self {
        case .all: return "square.grid.2x2.fill"
        case .food: return "fork.knife"
        case .liveAnimal: return "pawprint.fill"
        case .medicine: return "cross.case.fill"
        case .accessory: return "sparkles"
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
        requiresPrescription: Bool = false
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
    }
}

// MARK: - Sovereign V11: server-confirmed provider catalog
@MainActor
public final class PPInventoryCockpitViewModel: ObservableObject {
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
    public var filteredItems: [PPInventoryItemModel] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let rows = items.filter { item in
            (kind == .all || item.kind == kind) &&
            (filter == "all" || (filter == "low" && item.health.requiresUrgentAttention) ||
             (filter == "hidden" && !item.isListedInApp) || (filter == "offer" && item.hasActiveOffer)) &&
            (q.isEmpty || [item.nameAr, item.nameEn, item.sku, item.barcode ?? ""].contains { $0.localizedCaseInsensitiveContains(q) })
        }
        switch sort {
        case "price": return rows.sorted { $0.price > $1.price }
        case "stock": return rows.sorted { $0.stock < $1.stock }
        default: return rows.sorted { $0.updatedAt > $1.updatedAt }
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
            return PPInventoryItemModel(id: item.itemID, nameAr: item.name,
                nameEn: (item.nameEn?.isEmpty == false ? item.nameEn! : item.name), kind: k,
                price: discounted ? item.finalPrice : item.price,
                originalPrice: discounted ? item.price : nil,
                stock: max(0, Int(item.quantity)), isListedInApp: item.showInAppMarket && !item.isArchived,
                hasActiveOffer: discounted, imageURL: item.imageURLsArray.first,
                sku: item.sku ?? "", barcode: item.barcode, updatedAt: item.updatedAt ?? .distantPast,
                petCategoryName: item.petMainCategoryName, requiresPrescription: k == .medicine)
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

public struct PPProviderMarketInventoryView: View {
    @ObservedObject public var viewModel: PPInventoryCockpitViewModel
    @Environment(\.layoutDirection) private var direction
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scanner = false
    @State private var loadingPulse = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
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
                        if viewModel.filteredItems.isEmpty {
                            statePanel(icon: "shippingbox", title: viewModel.items.isEmpty ? tr("كتالوجك فارغ", "Your catalog is empty") : tr("لا توجد نتائج", "No matching products"),
                                       detail: viewModel.items.isEmpty ? (viewModel.isReadOnly ? tr("لا توجد منتجات معروضة في هذا الفرع حالياً.", "No products are currently listed for this branch.") : tr("أضف منتجات منشأتك للبدء.", "Add your own products to get started.")) : tr("غيّر البحث أو التصفية.", "Change the search or filters."))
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
                                } label: { Text(tr("مسح التصفية", "Clear filters")).font(PPFont.medium(16)).frame(minHeight: 44) }
                                    .buttonStyle(.plain).foregroundStyle(brand)
                            }
                        } else {
                            ForEach(viewModel.filteredItems) { item in product(item) }
                        }
                    } else if viewModel.status == "loading" {
                        loadingSkeleton
                    } else {
                        statePanel(icon: "lock.shield", title: tr("المخزون غير متاح", "Inventory unavailable"),
                                   detail: viewModel.message.isEmpty ? tr("اتصل بالخادم للتحقق من صلاحية الوصول.", "Connect to verify your access.") : viewModel.message)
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
            NavigationStack {
                Form {
                    Section(item.nameAr) {
                        Text(tr("الكمية الحالية", "Current quantity") + ": \(item.stock)")
                        TextField(tr("الكمية الجديدة", "New quantity"), text: $viewModel.stockText)
                            .keyboardType(.numberPad)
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
        .confirmationDialog(tr("أرشفة المنتجات المحددة؟", "Archive selected products?"),
                            isPresented: $viewModel.confirmArchive, titleVisibility: .visible) {
            Button(tr("أرشفة وإخفاء", "Archive and hide"), role: .destructive) {
                viewModel.execute("archive", ids: viewModel.archiveIDs)
            }
            Button(tr("إلغاء", "Cancel"), role: .cancel) {}
        } message: { Text(tr("لن تُحذف سجلات الطلبات أو المخزون.", "Order and inventory history will be retained.")) }
        .onChange(of: viewModel.status) { _, value in if value != "ready" { scanner = false } }
    }

    // AION catalog ledger: a quiet identity header, actionable facts and a separate search workspace.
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
                Button {
                    viewModel.selectBranch?()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "building.2").font(.system(size: 12, weight: .semibold))
                        Text(viewModel.branchTitle)
                            .font(PPFont.medium(13, relativeTo: .caption))
                            .lineLimit(1)
                        Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                    }
                    .foregroundStyle(Color(uiColor: .ppTextSecondary))
                    .padding(.horizontal, 11).padding(.vertical, 7)
                    .background(Color(uiColor: .ppBackground), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("pro.inventory.branch-selector")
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
                Text(tr("كتالوج المنشأة", "Provider catalog"))
                    .font(PPFont.medium(12, relativeTo: .caption))
                    .foregroundStyle(Color(uiColor: .ppTextSecondary))
                Text(tr("منتجاتي", "My products"))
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
            Text(tr("منتج في كتالوجك", "Products in your catalog"))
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
        // Four equal slots on wide screens; two columns on phones; one at accessibility sizes.
        LazyVGrid(columns: dynamicTypeSize.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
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
            }.padding(.leading, 12).padding(.trailing, 3).padding(.vertical, 3)
                .background(Color(uiColor: .ppCard), in: RoundedRectangle(cornerRadius: 15))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach([PPInventoryKind.all, .accessory, .food, .medicine]) { kind in
                        Button { viewModel.kind = kind } label: {
                            Label(kind.title(isRTL: ar), systemImage: kind.iconName)
                                .font(PPFont.medium(14, relativeTo: .subheadline)).padding(.horizontal, 12).frame(minHeight: 44)
                                .foregroundStyle(viewModel.kind == kind ? Color.white : Color(uiColor: .ppTextPrimary))
                                .background(viewModel.kind == kind ? brand : Color(uiColor: .ppCard), in: RoundedRectangle(cornerRadius: 12))
                        }.buttonStyle(.plain).accessibilityAddTraits(viewModel.kind == kind ? .isSelected : [])
                    }
                }
            }
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("المنتجات", "Products")).font(PPFont.bold(20, relativeTo: .title3)).accessibilityAddTraits(.isHeader)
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
            Button(tr("تحديد النتائج", "Select results")) { viewModel.selection = Set(viewModel.filteredItems.map(\.id)) }
            Text("\(viewModel.selection.count)").monospacedDigit()
            ViewThatFits {
                HStack { batchActions }
                VStack(alignment: .leading) { batchActions }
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
    private func product(_ item: PPInventoryItemModel) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                if viewModel.selecting {
                    iconButton(viewModel.selection.contains(item.id) ? "checkmark.circle.fill" : "circle", tr("تحديد", "Select")) {
                        if viewModel.selection.contains(item.id) { viewModel.selection.remove(item.id) }
                        else { viewModel.selection.insert(item.id) }
                    }
                }
                Group {
                    if let raw = item.imageURL, let url = URL(string: raw), url.scheme == "https" {
                        AsyncImage(url: url) { phase in
                            if let image = phase.image { image.resizable().scaledToFill() }
                            else { Image(systemName: item.kind.iconName).foregroundStyle(.secondary) }
                        }
                    } else { Image(systemName: item.kind.iconName).foregroundStyle(.secondary) }
                }.frame(width: 64, height: 64).background(item.kind.themeColor.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 14)).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(ar ? item.nameAr : item.nameEn).font(PPFont.bold(17, relativeTo: .headline))
                    Text(item.kind.title(isRTL: ar)).font(PPFont.medium(12)).foregroundStyle(.secondary)
                    productVisibility(item)
                }.frame(maxWidth: .infinity, alignment: .leading)
                if !viewModel.isReadOnly {
                    Menu {
                        Button(tr("تعديل المنتج", "Edit product")) { viewModel.edit?(item.id) }
                        Button(tr("إدارة العرض", "Manage offer")) { viewModel.offer?(item.id) }
                        Button(tr("نسخ كمسودة فارغة", "Duplicate as empty draft")) { viewModel.execute("duplicate", ids: [item.id]) }
                        if item.isListedInApp { Button(tr("أرشفة وإخفاء", "Archive and hide"), role: .destructive) { viewModel.requestArchive([item.id]) } }
                        else { Button(tr("نشر", "Publish")) { viewModel.execute("publish", ids: [item.id]) } }
                    } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44).foregroundStyle(Color.primary) }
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
        }.padding(12).background(Color(uiColor: .ppCard), in: RoundedRectangle(cornerRadius: 18))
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
            Text(item.price.formatted(.currency(code: "QAR"))).font(PPFont.bold(18)).monospacedDigit()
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

            // Ledger skeleton matching catalogLedger geometry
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
            iconButton("minus", tr("إنقاص", "Decrease stock")) { viewModel.execute("delta", ids: [item.id], quantity: -1) }.disabled(item.stock <= 0)
            Button {
                viewModel.stockText = String(item.stock)
                viewModel.stockItem = item
            } label: {
                Text("\(item.stock)").font(PPFont.bold(17)).monospacedDigit().frame(minWidth: 44, minHeight: 44)
            }.accessibilityLabel(tr("تعديل الكمية", "Set stock quantity"))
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
