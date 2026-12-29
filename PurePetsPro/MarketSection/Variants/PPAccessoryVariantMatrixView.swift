//
//  PPAccessoryVariantMatrixView.swift
//  PurePetsAdmin
//
//  Variant Matrix — Phase 6 of the Product Variants System.
//  Provides Apple-grade, studio-crafted matrix management for all sellable
//  combinations (Cartesian product of option definitions), supporting:
//  - Grouping by primary option (e.g. Color with nested Size rows).
//  - Clear status distinction: In Stock, Out of Stock, Inactive (Archived), Unconfigured (Not Created).
//  - Inline pricing, SKU, barcode, active state, and default variant controls.
//  - Bulk pricing across all combinations or per option group.
//  - Incomplete variant warnings and strict identity preservation.
//

import SwiftUI
import UIKit
import AVFoundation
import PhotosUI

// MARK: - Active Matrix Sheet Enum

enum PPAccessoryMatrixSheetItem: Identifiable {
    case bulkPricing(group: PPAccessoryMatrixGroup?)
    case createCombination(combination: PPAccessoryMatrixCombination)
    case editVariant(variant: PPAccessoryVariant)
    case manageLots(variant: PPAccessoryVariant, title: String)

    var id: String {
        switch self {
        case .bulkPricing(let group):
            return "bulkPricing-\(group?.id ?? "all")"
        case .createCombination(let combination):
            return "createCombination-\(combination.combinationKey)"
        case .editVariant(let variant):
            return "editVariant-\(variant.productId)"
        case .manageLots(let variant, _):
            return "manageLots-\(variant.productId)"
        }
    }
}

// MARK: - Main Matrix View

struct PPAccessoryVariantMatrixView: View {
    @ObservedObject var model: PPAccessoryVariantSectionModel
    var onOpenVariantProduct: ((String) -> Void)?
    var onConfigurePharmacyOptions: (() -> Void)? = nil
    var branchName: String = ""
    @State private var showingMatrix = false

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var activeSheet: PPAccessoryMatrixSheetItem?
    @State private var collapsedGroupIds: Set<String> = []
    @State private var copiedTextBanner: String?
    @State private var variantToDelete: PPAccessoryVariant? = nil
    @State private var lotsChanged = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let configure = onConfigurePharmacyOptions, let draft = model.draft {
                if showingMatrix {
                    Button {
                        showingMatrix = false
                    } label: {
                        Label(Language.get("Rx_VariantSizes", alter: nil), systemImage: "chevron.backward")
                            .font(AdminType.bodyBold).frame(minHeight: 44)
                    }
                    fullMatrix
                } else {
                    pharmacyList(draft, configure: configure)
                }
            } else {
                fullMatrix
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(item: $activeSheet, onDismiss: {
            guard lotsChanged else { return }
            lotsChanged = false
            Task { await model.refreshAfterLots() }
        }) { item in
            Group {
                switch item {
                case .bulkPricing(let group):
                    PPAccessoryBulkPricingSheet(
                        group: group,
                        allVariants: model.draft?.variants ?? [],
                        onApply: { retail, cost, wholesale, productIds in
                            Task {
                                _ = await model.applyBulkPricing(
                                    retailPrice: retail,
                                    wholesalePrice: wholesale,
                                    costPrice: cost,
                                    forProductIds: productIds
                                )
                                activeSheet = nil
                            }
                        }
                    )
                case .createCombination(let combination):
                    PPAccessoryCreateCombinationSheet(
                        combination: combination,
                        family: model.draft,
                        errorMessage: { model.failure?.message },
                        onCreate: { sku, barcode, retail, cost, wholesale, quantity, images in
                                let resolvedColor = combination.colorValue.flatMap { PPAccessoryVariantColor(optionValue: $0) }
                                let succeeded = await model.createAndAttachCombinationVariant(
                                    selectedOptions: combination.selectedOptions,
                                    color: resolvedColor,
                                    sku: sku,
                                    barcode: barcode,
                                    retailPrice: retail,
                                    wholesalePrice: wholesale,
                                    costPrice: cost,
                                    quantity: quantity,
                                    images: images
                                )
                                if succeeded { activeSheet = nil }
                                return succeeded
                        },
                        pharmacyCosts: onConfigurePharmacyOptions != nil && !showingMatrix ? model.canViewCosts : nil
                    )
                case .editVariant(let variant):
                    PPAccessoryVariantStudioSheet(
                        mode: .edit(variant),
                        usedColorIdentifiers: model.usedColorIdentifiers,
                        isSubmitting: model.isCreatingVariant || model.isSaving,
                        existingStagedImages: (model.stagedImages[variant.productId] ?? []).map(\.image),
                        existingVariants: model.draft?.variants ?? [],
                        onCreate: { _, _, _, _, _, _, _, _, _ in false },
                        onUpdate: { productId, color, options, sku, barcode, retail, cost, wholesale, quantity, newImages, retainedURLs, primaryImage in
                            await model.updateVariant(
                                productId: productId,
                                color: color,
                                selectedOptions: options,
                                sku: sku,
                                barcode: barcode,
                                retailPrice: retail,
                                wholesalePrice: wholesale,
                                costPrice: cost,
                                quantity: quantity,
                                newImages: newImages,
                                retainedURLs: retainedURLs,
                                preferredPrimaryStagedImage: primaryImage,
                                pharmacy: onConfigurePharmacyOptions != nil
                            )
                        },
                        onOpenFullRecord: openFullRecord,
                        errorMessage: {
                            model.failure?.message
                        },
                        optionDefinitions: model.draft?.optionDefinitions ?? [],
                        canViewCosts: model.canViewCosts
                    )
                case .manageLots(let variant, let title):
                    if let scope = model.lotScope(for: variant.productId) {
                        PPInventoryLotsScreen(scope: scope, productName: title, branchName: branchName,
                                              allowChanges: model.canChangeLots,
                                              onChange: { lotsChanged = true }, close: { activeSheet = nil })
                    } else {
                        ContentUnavailableView(Language.get("Rx_ScopeChanged", alter: nil), systemImage: "lock")
                    }
                }
            }
            .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
        }
        .confirmationDialog(
            Language.get("Variant_Delete_Confirm_Title", alter: "حذف المتغير من المجموعة"),
            isPresented: Binding<Bool>(
                get: { variantToDelete != nil },
                set: { if !$0 { variantToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(Language.get("Delete", alter: "حذف"), role: .destructive) {
                if let v = variantToDelete {
                    model.removeVariant(productId: v.productId)
                }
                variantToDelete = nil
            }
            Button(Language.get("Cancel", alter: "إلغاء"), role: .cancel) {
                variantToDelete = nil
            }
        } message: {
            Text(Language.get(
                "Variant_Delete_Confirm_Message",
                alter: "هل أنت متأكد من إزالة هذا المتغير من مجموعة المنتج؟ لن يتم حذف المنتج نفسه من النظام بل سيفك ارتباطه بالمجموعة."
            ))
        }
    }

    private var openFullRecord: ((String) -> Void)? {
        if onConfigurePharmacyOptions != nil && onOpenVariantProduct == nil { return nil }
        return { productId in
            activeSheet = nil
            onOpenVariantProduct?(productId)
        }
    }

    @ViewBuilder private var fullMatrix: some View {
        matrixHeaderBar
        if let banner = copiedTextBanner {
            copiedToast(banner)
        }
        if let draft = model.draft {
            let groups = draft.generateMatrixGroups()
            if groups.isEmpty {
                emptyMatrixState
            } else {
                matrixGroupsStack(groups: groups, draft: draft)
            }
        }
    }

    // The list and the full matrix share one sheet router, including creation
    // from the exact combination selected and the existing write callbacks.
    private func pharmacyList(_ draft: PPAccessoryVariantFamily, configure: @escaping () -> Void) -> some View {
        let combinations = draft.generateMatrixCombinations()
        let available = combinations.filter { !$0.isCreated }
        let configured = combinations.filter(\.isCreated)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text(Language.get("Rx_VariantSizes", alter: nil))
                    .font(AdminType.title3).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Text(configured.count.formatted()).font(AdminType.callout).foregroundStyle(AdminCommandInk.secondary)
                Menu {
                    if model.canManageVariants {
                        Button(Language.get("Rx_ManageOptions", alter: nil), action: configure)
                    }
                    Button(Language.get("Options_Tab_Variants_Matrix", alter: nil)) {
                        showingMatrix = true
                    }
                    if model.canManageVariants && !draft.variants.isEmpty {
                        Button(Language.get("Variant_Bulk_Pricing_Action", alter: nil)) {
                            activeSheet = .bulkPricing(group: nil)
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
                }
                .accessibilityLabel(Language.get(model.canManageVariants ? "Rx_ManageOptions" : "Options_Tab_Variants_Matrix", alter: nil))
            }
            LazyVStack(spacing: 0) {
                ForEach(configured, id: \.productId) { item in
                    if let variant = item.existingVariant {
                        HStack(spacing: 8) {
                            if model.canManageVariants {
                                Button {
                                    activeSheet = .editVariant(variant: variant)
                                } label: {
                                    pharmacyRow(item)
                                }
                                .buttonStyle(.plain)
                                .accessibilityElement(children: .combine)
                                .accessibilityHint(Language.get("Rx_VariantEdit", alter: nil))
                            } else {
                                pharmacyRow(item).accessibilityElement(children: .combine)
                            }
                            Button {
                                activeSheet = .manageLots(variant: variant, title: item.localizedTitle)
                            } label: {
                                Image(systemName: "shippingbox").frame(width: 44, height: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Language.get("PharmacyAdmin_LotsExpiry", alter: nil) + ", " + item.localizedTitle)
                            .accessibilityIdentifier("pro.pharmacy.variant.lots." + variant.productId)
                        }
                        Divider()
                    }
                }
            }
            Label(Language.get("Rx_VariantHint", alter: nil), systemImage: "info.circle")
                .font(AdminType.callout)
                .foregroundStyle(AdminCommandInk.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if model.canManageVariants {
                if available.count > 1 {
                    Menu {
                        ForEach(available) { item in
                            Button(item.localizedTitle) {
                                activeSheet = .createCombination(combination: item)
                            }
                        }
                        Button(Language.get("Rx_ManageOptions", alter: nil), action: configure)
                    } label: { pharmacyAddLabel }
                } else {
                    Button {
                        if let item = available.first {
                            activeSheet = .createCombination(combination: item)
                        } else {
                            configure()
                        }
                    } label: { pharmacyAddLabel }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var pharmacyAddLabel: some View {
        Label(Language.get("Rx_VariantAdd", alter: nil), systemImage: "plus")
            .font(AdminType.title3Bold)
            .foregroundStyle(Color.white)
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(AdminSurface.primary, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
    }

    private func pharmacyRow(_ item: PPAccessoryMatrixCombination) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            AdminRemoteImage(urlString: item.primaryImageURL, contentMode: .fit,
                             targetSize: CGSize(width: 64, height: 64)) {
                Image(systemName: "pills").foregroundStyle(AdminCommandInk.secondary)
            }
            .frame(width: 64, height: 64)
            .background(PPPharmacyOptionInk.paper)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if let color = item.colorValue?.uiColor {
                        Circle().fill(Color(uiColor: color)).frame(width: 14, height: 14)
                            .overlay(Circle().strokeBorder(AdminSurface.hairline))
                    }
                    Text(item.localizedTitle).font(AdminType.bodyBold)
                }
                if !item.sku.isEmpty {
                    Text(item.sku).font(AdminType.callout)
                        .foregroundStyle(AdminCommandInk.secondary)
                        .environment(\.layoutDirection, .leftToRight)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: dynamicTypeSize.isAccessibilitySize ? .leading : .trailing, spacing: 4) {
                if let retail = item.retailPrice {
                    Text(PetAccessory.formatCurrency(retail)).font(AdminType.bodyBold)
                }
                Text(item.isArchived ? Language.get("Variant_Status_Inactive", alter: nil)
                     : String(format: Language.get("Rx_VariantStock", alter: nil), item.quantity))
                    .font(AdminType.callout).foregroundStyle(AdminCommandInk.secondary)
            }
            if model.canManageVariants && !dynamicTypeSize.isAccessibilitySize {
                Image(systemName: "chevron.forward").foregroundStyle(AdminCommandInk.secondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 14)
        .contentShape(Rectangle())
    }

    // MARK: - Header & Telemetry Bar

    private var matrixHeaderBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(AdminSurface.primary.opacity(0.12))
                        .frame(width: 38, height: 38)

                    Image(systemName: "square.grid.3x3.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(AdminSurface.primary)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(Language.get("Variant_Matrix_Title", alter: "مصفوفة المتغيرات"))
                        .font(AdminType.headlineBold)
                        .foregroundStyle(AdminSurface.primaryText)
                        .lineLimit(1)

                    Text(Language.get("Variant_Matrix_Subtitle", alter: "إدارة أسعار ورموز وحالات التوليفات الناتجة عن الخيارات."))
                        .font(AdminType.caption2)
                        .foregroundStyle(AdminCommandInk.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .layoutPriority(0)

                Spacer(minLength: 8)

                if model.canManageVariants, let draft = model.draft, !draft.variants.isEmpty {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        activeSheet = .bulkPricing(group: nil)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 13, weight: .bold))
                            Text(Language.get("Variant_Bulk_Pricing_Action", alter: "تسعير جماعي"))
                                .font(AdminType.caption1Bold)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(AdminSurface.primary.opacity(0.12), in: Capsule())
                        .overlay(Capsule().strokeBorder(AdminSurface.primary.opacity(0.25), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(AdminSurface.primary)
                    .layoutPriority(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityLabel(Language.get("Variant_Bulk_Pricing_Action", alter: "تسعير جماعي لكافة المتغيرات"))
                }
            }

            if let draft = model.draft {
                matrixTelemetryStrip(for: draft)
            }
        }
    }

    private func matrixTelemetryStrip(for draft: PPAccessoryVariantFamily) -> some View {
        let allCombinations = draft.generateMatrixCombinations()
        let totalCount = allCombinations.count
        let configuredCount = allCombinations.filter(\.isCreated).count
        let isFullyConfigured = totalCount > 0 && configuredCount == totalCount

        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // Combinations Count Pill
                HStack(spacing: 5) {
                    Circle()
                        .fill(isFullyConfigured ? AdminSurface.emerald : AdminSurface.amber)
                        .frame(width: 7, height: 7)

                    Text(String(
                        format: Language.get("Variant_Matrix_Combinations_Count", alter: "%@ / %@ مهيأة"),
                        NSNumber(value: configuredCount),
                        NSNumber(value: totalCount)
                    ))
                    .font(AdminType.caption2Bold)
                    .foregroundStyle(AdminSurface.primaryText)
                    .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(AdminSurface.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(AdminSurface.hairline, lineWidth: 0.75))

                // Total Available Stock Pill
                HStack(spacing: 5) {
                    Circle()
                        .fill(draft.totalAvailableQuantity > 0 ? AdminSurface.emerald : AdminSurface.crimson)
                        .frame(width: 7, height: 7)

                    Text(String(
                        format: Language.get("Inventory_Family_TotalAvailable", alter: "%@ متوفر"),
                        NSNumber(value: draft.totalAvailableQuantity)
                    ))
                    .font(AdminType.caption2Bold)
                    .foregroundStyle(draft.totalAvailableQuantity > 0 ? AdminSurface.emerald : AdminSurface.crimson)
                    .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(AdminSurface.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(AdminSurface.hairline, lineWidth: 0.75))

                // Price Range Pill
                if let summary = familyPriceSummary(draft) {
                    HStack(spacing: 4) {
                        Image(systemName: "tag.fill")
                            .font(.system(size: 8))
                            .foregroundStyle(AdminSurface.amber)
                        Text(summary)
                            .font(AdminType.caption2Bold)
                            .foregroundStyle(AdminSurface.primaryText)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(AdminSurface.surface, in: Capsule())
                    .overlay(Capsule().strokeBorder(AdminSurface.hairline, lineWidth: 0.75))
                }
            }
            .padding(.vertical, 1)
        }
    }

    private func familyPriceSummary(_ family: PPAccessoryVariantFamily) -> String? {
        let prices = family.activeVariants.compactMap { v -> Double? in
            guard v.hasResolvedRetailPrice, let p = v.retailPrice?.doubleValue, p >= 0 else { return nil }
            return p
        }.sorted()
        guard let minimum = prices.first, let maximum = prices.last else { return nil }
        if abs(maximum - minimum) < 0.005 {
            return PetAccessory.formatCurrency(NSNumber(value: minimum))
        }
        return String(
            format: Language.get("Inventory_Family_PriceRange_Format", alter: "%@ – %@"),
            PetAccessory.formatCurrency(NSNumber(value: minimum)),
            PetAccessory.formatCurrency(NSNumber(value: maximum))
        )
    }

    // MARK: - Groups Stack

    private func matrixGroupsStack(groups: [PPAccessoryMatrixGroup], draft: PPAccessoryVariantFamily) -> some View {
        VStack(spacing: 14) {
            ForEach(groups) { group in
                matrixGroupCard(group: group, isSingleGroup: groups.count == 1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func matrixGroupCard(group: PPAccessoryMatrixGroup, isSingleGroup: Bool) -> some View {
        let isCollapsed = collapsedGroupIds.contains(group.id) && !isSingleGroup

        return VStack(alignment: .leading, spacing: 0) {
            // Group Header
            if !isSingleGroup {
                groupHeaderView(group: group, isCollapsed: isCollapsed)
                    .padding(14)
            }

            // Combinations List
            if !isCollapsed {
                if !isSingleGroup {
                    Divider().overlay(AdminSurface.hairline)
                }

                VStack(spacing: 10) {
                    ForEach(group.combinations) { combination in
                        matrixCombinationRow(combination: combination)
                    }
                }
                .padding(14)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(AdminSurface.hairline, lineWidth: 1)
        )
    }

    private func groupHeaderView(group: PPAccessoryMatrixGroup, isCollapsed: Bool) -> some View {
        HStack(alignment: .center, spacing: 10) {
            // Color Swatch or Option Glyph
            if let colorVal = group.colorValue {
                ZStack {
                    Circle()
                        .fill(Color(uiColor: colorVal.uiColor ?? .gray))
                        .frame(width: 32, height: 32)

                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0.35), Color.clear, Color.black.opacity(0.15)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 32, height: 32)

                    Circle()
                        .strokeBorder(
                            colorVal.requiresContrastBorder
                                ? AdminSurface.primaryText.opacity(0.30)
                                : Color.white.opacity(0.20),
                            lineWidth: 1
                        )
                        .frame(width: 32, height: 32)
                }
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(AdminSurface.control)
                        .frame(width: 32, height: 32)

                    Image(systemName: "circle.grid.2x1.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(AdminSurface.primary)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(group.localizedTitle)
                    .font(AdminType.calloutBold)
                    .foregroundStyle(AdminSurface.primaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)

                HStack(spacing: 6) {
                    Text(String(
                        format: Language.get("Variant_Matrix_Group_Configured", alter: "%@ / %@ مهيأة"),
                        NSNumber(value: group.configuredCount),
                        NSNumber(value: group.totalCombinationsCount)
                    ))
                    .font(AdminType.caption2)
                    .foregroundStyle(AdminCommandInk.secondary)
                    .lineLimit(1)

                    Text("•")
                        .font(AdminType.caption2)
                        .foregroundStyle(AdminCommandInk.tertiary)

                    Text(String(
                        format: Language.get("Inventory_Family_TotalAvailable", alter: "%@ متوفر"),
                        NSNumber(value: group.totalStock)
                    ))
                    .font(AdminType.caption2Bold)
                    .foregroundStyle(group.totalStock > 0 ? AdminSurface.emerald : AdminSurface.crimson)
                    .lineLimit(1)
                }
            }
            .layoutPriority(0)

            Spacer(minLength: 8)

            // Group-level Bulk Pricing Action
            if model.canManageVariants && group.configuredCount > 0 {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    activeSheet = .bulkPricing(group: group)
                } label: {
                    Image(systemName: "plus.circle")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AdminSurface.primary)
                        .frame(width: 32, height: 32)
                        .background(AdminSurface.control, in: Circle())
                }
                .buttonStyle(.plain)
                .layoutPriority(1)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel(String(
                    format: Language.get("Variant_Group_BulkPrice_A11y", alter: "تسعير متغيرات %@"),
                    group.localizedTitle
                ))
            }

            // Collapse/Expand Toggle
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.78)) {
                    if isCollapsed {
                        collapsedGroupIds.remove(group.id)
                    } else {
                        collapsedGroupIds.insert(group.id)
                    }
                }
            } label: {
                Image(systemName: "chevron.up")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AdminCommandInk.secondary)
                    .rotationEffect(.degrees(isCollapsed ? 180 : 0))
                    .frame(width: 32, height: 32)
                    .background(AdminSurface.control, in: Circle())
            }
            .buttonStyle(.plain)
            .layoutPriority(1)
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel(isCollapsed
                ? Language.get("Expand", alter: "توسيع")
                : Language.get("Collapse", alter: "طي")
            )
        }
    }

    // MARK: - Combination Row

    private func matrixCombinationRow(combination: PPAccessoryMatrixCombination) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header: Title & Default on Leading, Price & Stock on Trailing
            HStack(alignment: .center, spacing: 8) {
                HStack(spacing: 6) {
                    if let color = combination.colorValue, let uiColor = color.uiColor {
                        Circle()
                            .fill(Color(uiColor: uiColor))
                            .frame(width: 10, height: 10)
                            .overlay(Circle().strokeBorder(color.requiresContrastBorder ? AdminSurface.primaryText.opacity(0.25) : Color.clear, lineWidth: 0.5))
                    }

                    Text(combination.localizedTitle)
                        .font(AdminType.calloutBold)
                        .foregroundStyle(AdminSurface.primaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .minimumScaleFactor(0.85)

                    if combination.isDefault {
                        HStack(spacing: 3) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 8))
                            Text(Language.get("Variant_Default_Badge", alter: "الافتراضي"))
                                .font(AdminType.caption2Bold)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.yellow.opacity(0.18), in: Capsule())
                        .foregroundStyle(Color.orange)
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .layoutPriority(0)

                Spacer(minLength: 8)

                // Price & Stock Display
                if let variant = combination.existingVariant {
                    HStack(spacing: 6) {
                        if let retail = variant.retailPrice {
                            Text(PetAccessory.formatCurrency(retail))
                                .font(AdminType.calloutBold)
                                .foregroundStyle(AdminSurface.primaryText)
                                .lineLimit(1)
                                .environment(\.layoutDirection, .leftToRight)
                        }

                        statusBadge(for: combination)
                    }
                    .layoutPriority(1)
                    .fixedSize(horizontal: true, vertical: false)
                } else {
                    statusBadge(for: combination)
                        .layoutPriority(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }

            // Identifiers & Actions Row
            if let variant = combination.existingVariant {
                if horizontalSizeClass == .regular {
                    HStack(alignment: .center, spacing: 8) {
                        matrixIdentifiersStrip(variant: variant)
                        Spacer(minLength: 6)
                        matrixActionsToolbar(combination: combination, variant: variant)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        matrixIdentifiersStrip(variant: variant)
                        HStack(alignment: .center, spacing: 6) {
                            Spacer(minLength: 0)
                            matrixActionsToolbar(combination: combination, variant: variant)
                        }
                    }
                }
            } else {
                HStack(alignment: .center, spacing: 8) {
                    Text(Language.get("Variant_Not_Created_Yet", alter: "لم يتم إنشاء الصنف بعد في المخزون."))
                        .font(AdminType.caption2)
                        .foregroundStyle(AdminCommandInk.tertiary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .layoutPriority(0)

                    Spacer(minLength: 8)

                    if model.canManageVariants {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            activeSheet = .createCombination(combination: combination)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "plus.circle.fill")
                                    .font(.system(size: 12, weight: .bold))
                                Text(Language.get("Variant_Create_Combination", alter: "إنشاء"))
                                    .font(AdminType.caption1Bold)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(AdminSurface.primary, in: Capsule())
                            .foregroundStyle(Color.white)
                        }
                        .buttonStyle(.plain)
                        .layoutPriority(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .accessibilityLabel(String(
                            format: Language.get("Variant_Create_Combination_A11y", alter: "إنشاء متغير جديد للتوليفة %@"),
                            combination.localizedTitle
                        ))
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(combination.isCreated ? AdminSurface.control.opacity(0.6) : AdminSurface.control.opacity(0.25))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    combination.isCreated ? AdminSurface.hairline : AdminSurface.hairline.opacity(0.6),
                    lineWidth: 1
                )
        )
    }

    @ViewBuilder
    private func matrixIdentifiersStrip(variant: PPAccessoryVariant) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if !variant.sku.isEmpty {
                    Button {
                        copyToClipboard(variant.sku, hint: Language.get("SKU_Copied", alter: "تم نسخ SKU"))
                    } label: {
                        HStack(spacing: 4) {
                            Text("SKU")
                                .font(.system(size: 9, weight: .bold, design: .rounded))
                                .foregroundStyle(AdminCommandInk.tertiary)
                            Text(variant.sku)
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundStyle(AdminSurface.primaryText)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 8))
                                .foregroundStyle(AdminCommandInk.tertiary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4.5)
                        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(AdminSurface.hairline, lineWidth: 0.6)
                        )
                    }
                    .buttonStyle(.plain)
                    .lineLimit(1)
                    .environment(\.layoutDirection, .leftToRight)
                }

                if !variant.barcode.isEmpty {
                    Button {
                        copyToClipboard(variant.barcode, hint: Language.get("Barcode_Copied", alter: "تم نسخ الباركود"))
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "barcode")
                                .font(.system(size: 10))
                            Text(variant.barcode)
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundStyle(AdminSurface.primaryText)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 8))
                                .foregroundStyle(AdminCommandInk.tertiary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4.5)
                        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(AdminSurface.hairline, lineWidth: 0.6)
                        )
                    }
                    .buttonStyle(.plain)
                    .lineLimit(1)
                    .environment(\.layoutDirection, .leftToRight)
                }

                if variant.sku.isEmpty && variant.barcode.isEmpty {
                    Text(Language.get("Variant_No_Identifiers", alter: "بدون باركود أو SKU"))
                        .font(AdminType.caption2)
                        .foregroundStyle(AdminSurface.amber)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(AdminSurface.amber.opacity(0.12), in: Capsule())
                }
            }
            .padding(.vertical, 1)
        }
    }

    @ViewBuilder
    private func matrixActionsToolbar(combination: PPAccessoryMatrixCombination, variant: PPAccessoryVariant) -> some View {
        HStack(spacing: 5) {
            // Quick Active / Inactive Toggle
            if model.canManageVariants {
                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    model.toggleArchive(forProductId: variant.productId)
                } label: {
                    Image(systemName: variant.isArchived ? "eye.slash.fill" : "eye.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(variant.isArchived ? AdminCommandInk.tertiary : AdminSurface.primary)
                        .frame(width: 32, height: 32)
                        .background(AdminSurface.surface, in: Circle())
                        .overlay(Circle().strokeBorder(AdminSurface.hairline, lineWidth: 0.6))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(variant.isArchived
                    ? Language.get("Variant_Activate", alter: "تفعيل المتغير")
                    : Language.get("Variant_Deactivate", alter: "تعطيل المتغير")
                )

                // Set Default Variant Action
                if !variant.isDefault && !variant.isArchived {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        model.setDefault(productId: variant.productId)
                    } label: {
                        Image(systemName: "star")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(AdminCommandInk.secondary)
                            .frame(width: 32, height: 32)
                            .background(AdminSurface.surface, in: Circle())
                            .overlay(Circle().strokeBorder(AdminSurface.hairline, lineWidth: 0.6))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Language.get("Variant_Set_Default", alter: "تعيين كافتراضي"))
                }
            }

            if onConfigurePharmacyOptions == nil || model.canManageVariants {
                // Edit in Studio Button
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    activeSheet = .editVariant(variant: variant)
                } label: {
                    Image(systemName: "slider.horizontal.2.square")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(AdminSurface.primary)
                        .frame(width: 32, height: 32)
                        .background(AdminSurface.primary.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(AdminSurface.primary.opacity(0.2), lineWidth: 0.6))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(
                    format: Language.get("Variant_Edit_A11y", alter: "تعديل متغير %@"),
                    combination.localizedTitle
                ))
            }

            // Lots & Inventory Studio Button
            Button {
                activeSheet = .manageLots(variant: variant, title: combination.localizedTitle)
            } label: {
                Image(systemName: "shippingbox")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AdminSurface.primary)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("pro.market.variant.lots." + variant.productId)
            .accessibilityLabel(String(format: Language.get("Variant_Lots_A11y", alter: nil), combination.localizedTitle))

            // Delete / Detach Variant from Family
            if model.canManageVariants && (model.draft?.variants.count ?? 0) > 1 && !variant.isDefault {
                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    variantToDelete = variant
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AdminSurface.crimson)
                        .frame(width: 32, height: 32)
                        .background(AdminSurface.crimson.opacity(0.10), in: Circle())
                        .overlay(Circle().strokeBorder(AdminSurface.crimson.opacity(0.2), lineWidth: 0.6))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Language.get("Variant_Delete_From_Family", alter: "حذف المتغير من المجموعة"))
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    @ViewBuilder
    private func statusBadge(for combination: PPAccessoryMatrixCombination) -> some View {
        switch combination.status {
        case .inStock:
            Text(String(
                format: Language.get("Variant_Stock_InStock_Count", alter: "%@ متوفر"),
                NSNumber(value: combination.quantity)
            ))
            .font(AdminType.caption2Bold)
            .foregroundStyle(AdminSurface.emerald)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(AdminSurface.emerald.opacity(0.12), in: Capsule())

        case .outOfStock:
            Text(Language.get("Variant_Stock_OutOfStock", alter: "نفد من المخزون"))
                .font(AdminType.caption2Bold)
                .foregroundStyle(AdminSurface.crimson)
                .lineLimit(1)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(AdminSurface.crimson.opacity(0.12), in: Capsule())

        case .inactive:
            Text(Language.get("Variant_Status_Inactive", alter: "معطل"))
                .font(AdminType.caption2Bold)
                .foregroundStyle(AdminCommandInk.tertiary)
                .lineLimit(1)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(AdminSurface.control, in: Capsule())

        case .unconfigured:
            Text(Language.get("Variant_Status_Unconfigured", alter: "غير مهيأ"))
                .font(AdminType.caption2Bold)
                .foregroundStyle(AdminSurface.amber)
                .lineLimit(1)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(AdminSurface.amber.opacity(0.12), in: Capsule())
                .overlay(Capsule().strokeBorder(AdminSurface.amber.opacity(0.4), lineWidth: 0.75))
        }
    }

    // MARK: - Empty State

    private var emptyMatrixState: some View {
        VStack(spacing: 12) {
            Image(systemName: "square.grid.3x3.fill")
                .font(.system(size: 40))
                .foregroundStyle(AdminCommandInk.tertiary)

            Text(Language.get("Variant_Matrix_Empty_Title", alter: "لا توجد خيارات لتوليد المصفوفة"))
                .font(AdminType.headlineBold)
                .foregroundStyle(AdminSurface.primaryText)

            Text(Language.get("Variant_Matrix_Empty_Subtitle", alter: "أضف خيارات للمنتج (مثل الألوان أو المقاسات) من تبويب الخيارات أولاً."))
                .font(AdminType.subheadline)
                .foregroundStyle(AdminCommandInk.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(32)
        .background(AdminSurface.control.opacity(0.5), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: - Toast / Feedback

    private func copiedToast(_ message: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(AdminSurface.emerald)
            Text(message)
                .font(AdminType.caption1Bold)
                .foregroundStyle(AdminSurface.primaryText)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(AdminSurface.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(AdminSurface.emerald.opacity(0.3), lineWidth: 1))
        .shadow(color: Color.black.opacity(0.08), radius: 8, x: 0, y: 3)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    private func copyToClipboard(_ text: String, hint: String) {
        UIPasteboard.general.string = text
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
            copiedTextBanner = hint
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            withAnimation { copiedTextBanner = nil }
        }
    }
}

// MARK: - Category-Defining Bulk Pricing Command Studio

struct PPAccessoryBulkPricingSheet: View {
    let group: PPAccessoryMatrixGroup?
    let allVariants: [PPAccessoryVariant]
    let onApply: (Double, Double?, Double?, [String]) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.layoutDirection) private var layoutDirection

    @State private var retailPriceText: String = ""
    @State private var costPriceText: String = ""
    @State private var wholesalePriceText: String = ""
    @State private var isSubmitting: Bool = false

    private var targetVariants: [PPAccessoryVariant] {
        if let group {
            let found = group.combinations.compactMap(\.existingVariant)
            if !found.isEmpty {
                return found
            }
        }
        return allVariants
    }

    private var retailPrice: Double {
        Double(retailPriceText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    }

    private var costPrice: Double? {
        let trimmed = costPriceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return Double(trimmed)
    }

    private var wholesalePrice: Double? {
        let trimmed = wholesalePriceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return Double(trimmed)
    }

    private var isPriceValid: Bool {
        retailPrice > 0
    }

    private var totalStockImpacted: Int {
        targetVariants.reduce(0) { $0 + max(0, $1.quantity) }
    }

    private var currentAvgRetailPrice: Double {
        let priced = targetVariants.compactMap { $0.retailPrice?.doubleValue }.filter { $0 > 0 }
        guard !priced.isEmpty else { return 0 }
        return priced.reduce(0, +) / Double(priced.count)
    }

    private var currentAvgCostPrice: Double {
        let costed = targetVariants.compactMap { $0.costPrice?.doubleValue }.filter { $0 > 0 }
        guard !costed.isEmpty else { return 0 }
        return costed.reduce(0, +) / Double(costed.count)
    }

    private var currentAvgWholesalePrice: Double {
        let costed = targetVariants.compactMap { $0.wholesalePrice?.doubleValue }.filter { $0 > 0 }
        guard !costed.isEmpty else { return 0 }
        return costed.reduce(0, +) / Double(costed.count)
    }

    private var isCostExceedingRetail: Bool {
        guard let cost = costPrice, cost > retailPrice && retailPrice > 0 else {
            return false
        }
        return true
    }

    private var isWholesaleExceedingRetail: Bool {
        guard let wholesale = wholesalePrice, wholesale > retailPrice && retailPrice > 0 else {
            return false
        }
        return true
    }

    private var effectiveCostBasis: Double? {
        costPrice ?? wholesalePrice
    }

    private var unitProfit: Double {
        guard let basis = effectiveCostBasis else { return 0 }
        return retailPrice - basis
    }

    private var grossMarginPct: Double {
        guard retailPrice > 0, let basis = effectiveCostBasis else { return 0 }
        return ((retailPrice - basis) / retailPrice) * 100.0
    }

    private var costMarkup: Double {
        guard let basis = effectiveCostBasis, basis > 0 else { return 0 }
        return retailPrice / basis
    }

    private var avgPriceShift: Double {
        guard retailPrice > 0, currentAvgRetailPrice > 0 else { return 0 }
        return retailPrice - currentAvgRetailPrice
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                // Background
                AdminSurface.background
                    .ignoresSafeArea()

                // Main Scrollable Atelier Canvas
                ScrollView {
                    VStack(spacing: 18) {
                        // 1. Hero Scope & Command Identity Surface
                        scopeIdentitySurface

                        // 2. Target Variants Horizon Carousel
                        targetVariantsHorizonSurface

                        // 3. Sculpted Commercial Pricing Engine
                        commercialPricingEngineSurface

                        // 4. Valuation Shift Projection Card
                        batchValuationProjectionSurface

                        // Clearance for pinned bottom dock
                        Spacer()
                            .frame(height: 110)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                }

                // 5. Frosted Glass Action Dock
                studioActionDock
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(Language.get("Variant_Bulk_Pricing_Title", alter: "تسعير جماعي"))
                        .font(PPBrandFont.bold(size: 18, relativeTo: .headline))
                        .foregroundStyle(AdminSurface.primaryText)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        dismiss()
                    } label: {
                        Text(Language.get("Cancel", alter: "إلغاء"))
                            .font(PPBrandFont.medium(size: 15, relativeTo: .callout))
                            .foregroundStyle(AdminSurface.secondaryText)
                    }
                }
            }
            .onAppear {
                PPBrandFont.registerIfNeeded()
                setupInitialValues()
            }
        }
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
    }

    // MARK: - 1. Scope & Command Identity Surface

    private var scopeIdentitySurface: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                // Chromatic Halo
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [AdminSurface.primary, AdminSurface.primary.opacity(0.8)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 48, height: 48)
                        .shadow(color: AdminSurface.primary.opacity(0.3), radius: 8, x: 0, y: 4)

                    Image(systemName: group != nil ? "slider.horizontal.2.square" : "tag.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(group?.localizedTitle ?? Language.get("Variant_BulkPricing_All", alter: "كافة المتغيرات"))
                            .font(AdminType.title3Bold)
                            .foregroundStyle(AdminSurface.primaryText)
                            .lineLimit(1)

                        if let hex = group?.colorValue?.hex {
                            Circle()
                                .fill(Color(hex: hex))
                                .frame(width: 14, height: 14)
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.8), lineWidth: 1.5))
                                .shadow(color: Color(hex: hex).opacity(0.4), radius: 4, x: 0, y: 2)
                        }
                    }

                    Text(Language.get("Variant_Bulk_Subtitle", alter: "تسعير ذكي موحد للمتغيرات مع تحليل فوري للهوامش والأرباح."))
                        .font(AdminType.captionRegular)
                        .foregroundStyle(AdminSurface.secondaryText)
                        .lineLimit(2)
                }

                Spacer()
            }

            Divider()
                .background(AdminSurface.hairline)

            // Telemetry Badges Row
            HStack(spacing: 8) {
                // Target Count Pill
                HStack(spacing: 5) {
                    Image(systemName: "square.grid.2x2.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(AdminSurface.primary)
                    Text(String(format: Language.get("Variant_Bulk_Target_Count_Format", alter: "%d صنف مستهدف"), targetVariants.count))
                        .font(AdminType.captionRegular)
                        .foregroundStyle(AdminSurface.primaryText)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(AdminSurface.control, in: Capsule())

                // Impacted Stock Pill
                HStack(spacing: 5) {
                    Image(systemName: "shippingbox.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(AdminSurface.emerald)
                    Text(String(format: Language.get("Variant_Bulk_Total_Stock_Format", alter: "%d وحدة متأثرة"), totalStockImpacted))
                        .font(AdminType.captionRegular)
                        .foregroundStyle(AdminSurface.primaryText)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(AdminSurface.control, in: Capsule())

                Spacer()

                // Benchmark average if available
                if currentAvgRetailPrice > 0 {
                    HStack(spacing: 4) {
                        Text(String(format: Language.get("Variant_Bulk_Current_Avg_Format", alter: "متوسط: %.2f %@"), currentAvgRetailPrice, Language.get("QAR", alter: "ر.ق")))
                            .font(AdminType.captionRegular)
                            .foregroundStyle(AdminSurface.secondaryText)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(AdminSurface.control.opacity(0.6), in: Capsule())
                }
            }
        }
        .padding(16)
        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 1))
    }

    // MARK: - 2. Target Variants Horizon Carousel

    private var targetVariantsHorizonSurface: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "rectangle.stack.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(AdminSurface.primary)
                    Text(Language.get("Variant_Bulk_Target_List_Header", alter: "الأصناف المشمولة بالتسعير"))
                        .font(AdminType.headlineBold)
                        .foregroundStyle(AdminSurface.primaryText)
                }

                Spacer()

                Text("\(targetVariants.count)")
                    .font(AdminType.captionRegular)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(AdminSurface.control, in: Capsule())
                    .foregroundStyle(AdminSurface.secondaryText)
            }

            if targetVariants.isEmpty {
                HStack {
                    Spacer()
                    Text(Language.get("Variant_Matrix_Empty_Title", alter: "لا توجد أصناف في هذا النطاق"))
                        .font(AdminType.footnote)
                        .foregroundStyle(AdminSurface.secondaryText)
                    Spacer()
                }
                .padding(20)
                .background(AdminSurface.control.opacity(0.5), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(targetVariants, id: \.productId) { variant in
                            variantHorizonCard(variant)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(16)
        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 1))
    }

    private func variantHorizonCard(_ variant: PPAccessoryVariant) -> some View {
        let currentPrice = variant.retailPrice?.doubleValue ?? 0
        let qar = Language.get("QAR", alter: "ر.ق")

        return VStack(alignment: .leading, spacing: 8) {
            // Swatch & Label
            HStack(spacing: 6) {
                let hex = variant.color.hex
                if !hex.isEmpty {
                    Circle()
                        .fill(Color(hex: hex))
                        .frame(width: 12, height: 12)
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.7), lineWidth: 1))
                } else {
                    Circle()
                        .fill(AdminSurface.control)
                        .frame(width: 12, height: 12)
                }

                Text(variant.color.localizedName)
                    .font(AdminType.captionRegular)
                    .foregroundStyle(AdminSurface.primaryText)
                    .lineLimit(1)

                Spacer()

                // Stock Badge
                Text("\(variant.quantity)")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(variant.quantity > 0 ? AdminSurface.control : AdminSurface.amber.opacity(0.15), in: Capsule())
                    .foregroundStyle(variant.quantity > 0 ? AdminSurface.secondaryText : AdminSurface.amber)
            }

            // SKU if present
            if !variant.sku.isEmpty {
                Text(variant.sku)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(AdminSurface.secondaryText)
                    .lineLimit(1)
            }

            Divider()
                .background(AdminSurface.hairline)

            // Price Transition Live Display
            VStack(alignment: .leading, spacing: 3) {
                // Previous price
                HStack(spacing: 4) {
                    Text(currentPrice > 0 ? String(format: "%.2f %@", currentPrice, qar) : Language.get("Price_Unset", alter: "غير محدد"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(AdminSurface.secondaryText)
                        .strikethrough(retailPrice > 0 && currentPrice > 0)

                    if retailPrice > 0 {
                        Image(systemName: layoutDirection == .rightToLeft ? "arrow.backward" : "arrow.forward")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(AdminSurface.primary)

                        Text(String(format: "%.2f %@", retailPrice, qar))
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(AdminSurface.primary)
                    }
                }

                // Delta tag
                if retailPrice > 0 && currentPrice > 0 {
                    let delta = retailPrice - currentPrice
                    if abs(delta) > 0.01 {
                        Text(String(format: "%@%.2f %@", delta > 0 ? "+" : "", delta, qar))
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .foregroundStyle(delta >= 0 ? AdminSurface.emerald : AdminSurface.amber)
                    }
                }
            }
        }
        .padding(10)
        .frame(width: 148)
        .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 1))
    }

    // MARK: - 3. Sculpted Commercial Pricing Engine

    private var commercialPricingEngineSurface: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "tag.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(AdminSurface.primary)
                    Text(Language.get("Variant_BulkPricing_Values", alter: "الأسعار الجديدة"))
                        .font(AdminType.headlineBold)
                        .foregroundStyle(AdminSurface.primaryText)
                }

                Spacer()

                if currentAvgRetailPrice > 0 {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        retailPriceText = String(format: "%.2f", currentAvgRetailPrice)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 10, weight: .bold))
                            Text(Language.get("Variant_Studio_Match_Base_Price", alter: "مطابقة متوسط السعر"))
                                .font(AdminType.captionRegular)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(AdminSurface.control, in: Capsule())
                        .foregroundStyle(AdminSurface.primary)
                    }
                }
            }

            // Hero Retail Price Input Card
            VStack(alignment: .leading, spacing: 8) {
                Text(Language.get("Price_Retail", alter: "سعر البيع"))
                    .font(AdminType.footnote)
                    .foregroundStyle(AdminSurface.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    Text(Language.get("QAR", alter: "ر.ق"))
                        .font(AdminType.calloutBold)
                        .foregroundStyle(AdminSurface.primary)

                    TextField("0.00", text: $retailPriceText)
                        .keyboardType(.decimalPad)
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundStyle(AdminSurface.primaryText)
                        .multilineTextAlignment(.leading)

                    if !retailPriceText.isEmpty {
                        Button {
                            retailPriceText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(AdminSurface.secondaryText)
                        }
                    }
                }
                .padding(12)
                .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 1))

                // Micro-Stepper Touch Buttons Row
                HStack(spacing: 8) {
                    ForEach([-5.0, -1.0, 1.0, 5.0], id: \.self) { step in
                        Button {
                            applyPriceStep(step)
                        } label: {
                            Text(String(format: "%@%.2f", step > 0 ? "+" : "", step))
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(AdminSurface.primaryText)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 0.5))
                        }
                    }
                }
                .padding(.top, 2)

                // Quick Commercial Percentage Presets
                HStack(spacing: 6) {
                    ForEach([5, 10, 15, 20], id: \.self) { pct in
                        Button {
                            applyPercentagePreset(Double(pct))
                        } label: {
                            Text("+\(pct)%")
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(AdminSurface.primary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(AdminSurface.primary.opacity(0.1), in: Capsule())
                        }
                    }

                    Spacer()

                    // .99 Ending Button
                    Button {
                        applyPsychologicalEnding(0.99)
                    } label: {
                        Text(".99")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(AdminSurface.secondaryText)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(AdminSurface.control, in: Capsule())
                    }

                    // .00 Ending Button
                    Button {
                        applyPsychologicalEnding(0.00)
                    } label: {
                        Text(".00")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(AdminSurface.secondaryText)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(AdminSurface.control, in: Capsule())
                    }
                }
                .padding(.top, 4)
            }

            // Cost Price Section (Primary Cost Basis)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(Language.get("Price_Cost", alter: "سعر التكلفة (اختياري)"))
                        .font(AdminType.footnote)
                        .foregroundStyle(AdminSurface.secondaryText)

                    Spacer()

                    if currentAvgCostPrice > 0 && costPriceText.isEmpty {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            costPriceText = String(format: "%.2f", currentAvgCostPrice)
                        } label: {
                            Text(Language.get("Variant_Studio_Match_Base_Price", alter: "مطابقة التكلفة"))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(AdminSurface.primary)
                        }
                    }
                }

                HStack(spacing: 8) {
                    Text(Language.get("QAR", alter: "ر.ق"))
                        .font(AdminType.calloutBold)
                        .foregroundStyle(AdminSurface.secondaryText)

                    TextField("0.00", text: $costPriceText)
                        .keyboardType(.decimalPad)
                        .font(.system(size: 18, weight: .medium, design: .rounded))
                        .foregroundStyle(AdminSurface.primaryText)
                        .multilineTextAlignment(.leading)

                    if !costPriceText.isEmpty {
                        Button {
                            costPriceText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(AdminSurface.secondaryText)
                        }
                    }
                }
                .padding(12)
                .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 1))
            }

            // Wholesale Price Section (Optional Wholesale Pricing)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(Language.get("Price_Wholesale", alter: "سعر الجملة (اختياري)"))
                        .font(AdminType.footnote)
                        .foregroundStyle(AdminSurface.secondaryText)

                    Spacer()

                    if currentAvgWholesalePrice > 0 && wholesalePriceText.isEmpty {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            wholesalePriceText = String(format: "%.2f", currentAvgWholesalePrice)
                        } label: {
                            Text(Language.get("Variant_Studio_Match_Base_Price", alter: "مطابقة سعر الجملة"))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(AdminSurface.primary)
                        }
                    }
                }

                HStack(spacing: 8) {
                    Text(Language.get("QAR", alter: "ر.ق"))
                        .font(AdminType.calloutBold)
                        .foregroundStyle(AdminSurface.secondaryText)

                    TextField("0.00", text: $wholesalePriceText)
                        .keyboardType(.decimalPad)
                        .font(.system(size: 18, weight: .medium, design: .rounded))
                        .foregroundStyle(AdminSurface.primaryText)
                        .multilineTextAlignment(.leading)

                    if !wholesalePriceText.isEmpty {
                        Button {
                            wholesalePriceText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(AdminSurface.secondaryText)
                        }
                    }
                }
                .padding(12)
                .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 1))
            }

            // Live Profit & Margin Telemetry Deck
            liveProfitTelemetryDeck
        }
        .padding(16)
        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 1))
    }

    // MARK: - Live Profit Telemetry Deck

    @ViewBuilder
    private var liveProfitTelemetryDeck: some View {
        if let basis = effectiveCostBasis, basis > 0 && retailPrice > 0 {
            if basis > retailPrice {
                // Hazard Warning Pill
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(AdminSurface.amber)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(costPrice != nil
                            ? Language.get("Variant_Studio_Cost_Exceeds_Retail", alter: "تنبيه: سعر التكلفة أعلى من سعر البيع!")
                            : Language.get("Variant_Bulk_Wholesale_Warning_Title", alter: "تنبيه: سعر الجملة يتجاوز سعر البيع!"))
                            .font(AdminType.captionRegular)
                            .foregroundStyle(AdminSurface.amber)
                        Text(String(format: Language.get("Variant_Bulk_Wholesale_Loss_Format", alter: "خسارة لكل وحدة: -%.2f %@"), basis - retailPrice, Language.get("QAR", alter: "ر.ق")))
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(AdminSurface.amber)
                    }
                    Spacer()
                }
                .padding(10)
                .background(AdminSurface.amber.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(AdminSurface.amber.opacity(0.3), lineWidth: 1))
            } else {
                HStack(spacing: 12) {
                    // Margin Pct
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Image(systemName: "chart.line.uptrend.xyaxis")
                                .font(.system(size: 10, weight: .bold))
                            Text(Language.get("Variant_Bulk_Margin_Percent", alter: "نسبة الهامش"))
                                .font(AdminType.captionRegular)
                        }
                        .foregroundStyle(AdminSurface.secondaryText)

                        Text(String(format: "%.1f%%", grossMarginPct))
                            .font(AdminType.calloutBold)
                            .foregroundStyle(AdminSurface.emerald)
                    }

                    Spacer()

                    // Unit Profit
                    VStack(alignment: .center, spacing: 2) {
                        HStack(spacing: 4) {
                            Image(systemName: "banknote.fill")
                                .font(.system(size: 10, weight: .bold))
                            Text(Language.get("Variant_Bulk_Unit_Profit", alter: "الربح الصافي"))
                                .font(AdminType.captionRegular)
                        }
                        .foregroundStyle(AdminSurface.secondaryText)

                        Text(String(format: "+%.2f %@", unitProfit, Language.get("QAR", alter: "ر.ق")))
                            .font(AdminType.calloutBold)
                            .foregroundStyle(AdminSurface.emerald)
                    }

                    Spacer()

                    // Markup Multiplier
                    VStack(alignment: .trailing, spacing: 2) {
                        HStack(spacing: 4) {
                            Image(systemName: "multiply.circle.fill")
                                .font(.system(size: 10, weight: .bold))
                            Text(Language.get("Variant_Bulk_Cost_Multiplier", alter: "مضاعف التكلفة"))
                                .font(AdminType.captionRegular)
                        }
                        .foregroundStyle(AdminSurface.secondaryText)

                        Text(String(format: "%.2fx", costMarkup))
                            .font(AdminType.calloutBold)
                            .foregroundStyle(AdminSurface.primary)
                    }
                }
                .padding(12)
                .background(AdminSurface.emerald.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AdminSurface.emerald.opacity(0.2), lineWidth: 1))
            }
        } else if retailPrice > 0 {
            HStack(spacing: 6) {
                Image(systemName: "info.circle")
                    .font(.system(size: 12))
                    .foregroundStyle(AdminSurface.secondaryText)
                Text(Language.get("Variant_Bulk_Cost_Tip", alter: "أدخل سعر التكلفة لعرض هامش الربح والتحليلات المالية فورياً."))
                    .font(AdminType.captionRegular)
                    .foregroundStyle(AdminSurface.secondaryText)
                Spacer()
            }
            .padding(.horizontal, 4)
        }
    }

    // MARK: - 4. Valuation Shift Projection Card

    @ViewBuilder
    private var batchValuationProjectionSurface: some View {
        if retailPrice > 0 {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    Image(systemName: "chart.bar.xaxis")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(AdminSurface.primary)
                    Text(Language.get("Variant_Bulk_Projection_Title", alter: "أثر التسعير على المحفظة"))
                        .font(AdminType.headlineBold)
                        .foregroundStyle(AdminSurface.primaryText)
                }

                HStack(spacing: 12) {
                    // Average Price Shift
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Language.get("Variant_Bulk_Shift_Title", alter: "التغير في متوسط السعر"))
                            .font(.system(size: 11, weight: .regular))
                            .foregroundStyle(AdminSurface.secondaryText)

                        let delta = avgPriceShift
                        Text(String(format: "%@%.2f %@", delta >= 0 ? "+" : "", delta, Language.get("QAR", alter: "ر.ق")))
                            .font(AdminType.calloutBold)
                            .foregroundStyle(delta >= 0 ? AdminSurface.emerald : AdminSurface.amber)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    // Total Valuation
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Language.get("Variant_Bulk_Total_Value_Title", alter: "إجمالي قيمة المخزون"))
                            .font(.system(size: 11, weight: .regular))
                            .foregroundStyle(AdminSurface.secondaryText)

                        let totalValuation = retailPrice * Double(totalStockImpacted)
                        Text(String(format: "%.2f %@", totalValuation, Language.get("QAR", alter: "ر.ق")))
                            .font(AdminType.calloutBold)
                            .foregroundStyle(AdminSurface.primary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            .padding(16)
            .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 1))
        }
    }

    // MARK: - 5. Frosted Glass Action Dock

    private var studioActionDock: some View {
        VStack(spacing: 0) {
            Divider()
                .background(AdminSurface.hairline)

            HStack(spacing: 12) {
                // Secondary Cancel Button
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    dismiss()
                } label: {
                    Text(Language.get("Cancel", alter: "إلغاء"))
                        .font(AdminType.calloutBold)
                        .foregroundStyle(AdminSurface.primaryText)
                        .frame(width: 84, height: 52)
                        .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 1))
                }

                // Primary Apply Button
                Button {
                    guard isPriceValid && !isSubmitting else { return }
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    isSubmitting = true
                    onApply(retailPrice, costPrice, wholesalePrice, targetVariants.map(\.productId))
                } label: {
                    HStack(spacing: 8) {
                        if isSubmitting {
                            ProgressView()
                                .tint(.white)
                            Text(Language.get("Variant_Bulk_Applying", alter: "جاري تطبيق الأسعار..."))
                                .font(AdminType.calloutBold)
                        } else {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 16, weight: .bold))

                            let title = targetVariants.count > 1
                                ? String(format: Language.get("Variant_Bulk_Apply_Action_Format", alter: "تطبيق السعر على %d أصناف"), targetVariants.count)
                                : Language.get("Variant_Bulk_Apply_Single", alter: "تطبيق السعر على الصنف المستهدف")

                            Text(title)
                                .font(AdminType.calloutBold)
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(
                        isPriceValid
                            ? AdminSurface.primary
                            : AdminSurface.primary.opacity(0.4),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                    )
                    .shadow(
                        color: isPriceValid ? AdminSurface.primary.opacity(0.3) : Color.clear,
                        radius: 8, x: 0, y: 4
                    )
                }
                .disabled(!isPriceValid || isSubmitting)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .background(.ultraThinMaterial)
    }

    // MARK: - Business Logic & Helpers

    private func setupInitialValues() {
        if currentAvgRetailPrice > 0 && retailPriceText.isEmpty {
            retailPriceText = String(format: "%.2f", currentAvgRetailPrice)
        }
        if currentAvgCostPrice > 0 && costPriceText.isEmpty {
            costPriceText = String(format: "%.2f", currentAvgCostPrice)
        }
        if currentAvgWholesalePrice > 0 && wholesalePriceText.isEmpty {
            wholesalePriceText = String(format: "%.2f", currentAvgWholesalePrice)
        }
    }

    private func applyPriceStep(_ step: Double) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let current = retailPrice > 0 ? retailPrice : (currentAvgRetailPrice > 0 ? currentAvgRetailPrice : 10.0)
        let newPrice = max(1.0, current + step)
        retailPriceText = String(format: "%.2f", newPrice)
    }

    private func applyPercentagePreset(_ percent: Double) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let base = currentAvgRetailPrice > 0 ? currentAvgRetailPrice : (retailPrice > 0 ? retailPrice : 50.0)
        let newPrice = base * (1.0 + (percent / 100.0))
        retailPriceText = String(format: "%.2f", newPrice)
    }

    private func applyPsychologicalEnding(_ ending: Double) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let current = retailPrice > 0 ? retailPrice : (currentAvgRetailPrice > 0 ? currentAvgRetailPrice : 50.0)
        let whole = floor(current)
        let newPrice = whole + ending
        retailPriceText = String(format: "%.2f", newPrice)
    }
}


// MARK: - Category-Defining Variant Studio Workbench

struct PPAccessoryCreateCombinationSheet: View {
    let combination: PPAccessoryMatrixCombination
    let family: PPAccessoryVariantFamily?
    let errorMessage: () -> String?
    let onCreate: (String, String, Double, Double?, Double?, Int, [UIImage]) async -> Bool
    var pharmacyCosts: Bool? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.layoutDirection) private var layoutDirection

    @State private var skuText = ""
    @State private var barcodeText = ""
    @State private var retailPriceText = ""
    @State private var costPriceText = ""
    @State private var wholesalePriceText = ""
    @State private var quantity = 0
    @State private var stagedImages: [UIImage] = []
    @State private var isPresentingPhotoPicker = false
    @State private var showPhotoSourceDialog = false
    @State private var showCameraPicker = false
    @State private var showCameraAccessAlert = false
    @State private var cameraAlertMessage = ""

    private func requestCamera() {
        PPCameraPermissionHelper.requestCameraAccess(
            onAuthorized: {
                showCameraPicker = true
            },
            onDenied: { msg in
                cameraAlertMessage = msg
                showCameraAccessAlert = true
            }
        )
    }
    @State private var isSubmitting = false
    @State private var showSkuCopiedToast = false
    @State private var showBarcodeCopiedToast = false

    private var retailPrice: Double {
        Double(retailPriceText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    }

    private var costPrice: Double? {
        let trimmed = costPriceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return Double(trimmed)
    }

    private var wholesalePrice: Double? {
        let trimmed = wholesalePriceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return Double(trimmed)
    }

    private var isPriceValid: Bool {
        retailPrice > 0
    }

    private var isCostExceedingRetail: Bool {
        if let cost = costPrice, cost > retailPrice && retailPrice > 0 {
            return true
        }
        return false
    }

    private var isWholesaleExceedingRetail: Bool {
        if let wholesale = wholesalePrice, wholesale > retailPrice && retailPrice > 0 {
            return true
        }
        return false
    }

    private var effectiveCostBasis: Double? {
        costPrice ?? wholesalePrice
    }

    var body: some View {
        if let pharmacyCosts {
            PPAccessoryVariantStudioSheet(
                mode: .create,
                usedColorIdentifiers: [],
                isSubmitting: isSubmitting,
                existingVariants: family?.variants ?? [],
                onCreate: { _, _, sku, barcode, retail, cost, wholesale, quantity, images in
                    await onCreate(sku, barcode, retail, cost, wholesale, quantity, images)
                },
                onUpdate: { _, _, _, _, _, _, _, _, _, _, _, _ in false },
                errorMessage: errorMessage,
                optionDefinitions: family?.optionDefinitions ?? [],
                canViewCosts: pharmacyCosts,
                pharmacyCombination: combination
            )
        } else {
            standardCreation
        }
    }

    private var standardCreation: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                // Background
                AdminSurface.background
                    .ignoresSafeArea()

                // Main Scrollable Canvas
                ScrollView {
                    VStack(spacing: 20) {
                        // 1. Luminous Combination Identity Card (Hero DNA)
                        combinationHeroDNASurface

                        // 2. Commercial Pricing & Live Profit Engine
                        commercialPricingSurface

                        // 3. Tactile Stock & Inventory Vault
                        inventoryVaultSurface

                        // 4. Studio Identification & Barcode Lab
                        identificationBarcodeSurface

                        // 5. Variant Media Atelier
                        mediaAtelierSurface

                        if let message = errorMessage() {
                            Label(message, systemImage: "exclamationmark.circle")
                                .font(AdminType.callout)
                                .foregroundStyle(AdminSurface.primaryText)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14)
                                .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                                .accessibilityIdentifier("options.create.failure")
                        }

                        // Extra bottom clearance for floating action dock
                        Spacer()
                            .frame(height: 100)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                }

                // Sticky Frosted Studio Action Dock
                studioActionDock
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(Language.get("Variant_Studio_Hero_Title", alter: "إنشاء وتثبيت المتغير"))
                        .font(PPBrandFont.bold(size: 18, relativeTo: .headline))
                        .foregroundStyle(AdminSurface.primaryText)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        dismiss()
                    } label: {
                        Text(Language.get("Cancel", alter: "إلغاء"))
                            .font(PPBrandFont.medium(size: 15, relativeTo: .callout))
                            .foregroundStyle(AdminSurface.secondaryText)
                    }
                }
            }
            .confirmationDialog(
                Language.get("Inventory_PhotoSource_Title", alter: "إضافة صور"),
                isPresented: $showPhotoSourceDialog,
                titleVisibility: .visible
            ) {
                Button(Language.get("Inventory_PhotoSource_Camera", alter: "التقاط بالكاميرا")) {
                    requestCamera()
                }
                Button(Language.get("Inventory_PhotoSource_Library", alter: "اختيار من مكتبة الصور")) {
                    isPresentingPhotoPicker = true
                }
                Button(Language.get("Cancel", alter: "إلغاء"), role: .cancel) {}
            } message: {
                Text(Language.get("Inventory_PhotoSource_Message", alter: "اختر التقاط صورة جديدة بالكاميرا أو اختيار صور من المكتبة."))
            }
            .fullScreenCover(isPresented: $showCameraPicker) {
                PPLivePetCameraPicker { image in
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
                        if stagedImages.count < 6 {
                            stagedImages.append(image)
                        }
                    }
                }
            }
            .alert(
                Language.get("Inventory_CameraPermission_Title", alter: "السماح باستخدام الكاميرا"),
                isPresented: $showCameraAccessAlert
            ) {
                Button(Language.get("LivePetIntake_OpenSettings", alter: "فتح الإعدادات")) {
                    guard let settingsURL = URL(string: UIApplication.openSettingsURLString) else { return }
                    UIApplication.shared.open(settingsURL)
                }
                Button(Language.get("Cancel", alter: "إلغاء"), role: .cancel) {}
            } message: {
                let defaultCameraMsg = Language.get("Inventory_CameraPermission_Message", alter: "يحتاج التطبيق إذن الوصول للكاميرا لالتقاط الصور. يمكنك تفعيل الإذن من إعدادات الجهاز.")
                Text(cameraAlertMessage.isEmpty ? defaultCameraMsg : cameraAlertMessage)
            }
            .sheet(isPresented: $isPresentingPhotoPicker) {
                let remaining = max(1, 6 - stagedImages.count)
                PPVariantImagePickerSheet(maxSelection: remaining) { picked in
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
                        stagedImages.append(contentsOf: picked)
                    }
                    isPresentingPhotoPicker = false
                }
            }
            .onAppear {
                PPBrandFont.registerIfNeeded()
                setupDefaults()
            }
        }
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
    }

    // MARK: - 1. Luminous Combination Identity Card (Hero DNA)

    private var combinationHeroDNASurface: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Parent Family Context Header
            HStack(spacing: 8) {
                Image(systemName: "square.grid.2x2.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(AdminSurface.primary)
                Text(family?.name ?? Language.get("Variant_Combination_Details", alter: "تفاصيل التوليفة"))
                    .font(AdminType.footnote)
                    .foregroundStyle(AdminSurface.secondaryText)
                    .lineLimit(1)
                Spacer()
                Text(Language.get("Variant_Studio_Option_Capsule", alter: "خصائص التوليفة"))
                    .font(AdminType.captionRegular)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(AdminSurface.control, in: Capsule())
                    .foregroundStyle(AdminSurface.secondaryText)
            }

            // Hero Combination Representation
            HStack(spacing: 14) {
                // Swatch / Glyph Halo
                if let colorValue = combination.colorValue,
                   let hex = colorValue.hex {
                    ZStack {
                        Circle()
                            .fill(Color(hex: hex))
                            .frame(width: 44, height: 44)
                            .shadow(color: Color(hex: hex).opacity(0.35), radius: 8, x: 0, y: 4)
                        Circle()
                            .strokeBorder(Color.white.opacity(0.8), lineWidth: 2)
                            .frame(width: 44, height: 44)
                    }
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(AdminSurface.control)
                            .frame(width: 44, height: 44)
                        Image(systemName: "sparkles")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(AdminSurface.primary)
                    }
                }

                // Combination Title & Subtitle
                VStack(alignment: .leading, spacing: 4) {
                    Text(combination.localizedTitle)
                        .font(AdminType.title3Bold)
                        .foregroundStyle(AdminSurface.primaryText)
                        .lineLimit(2)

                    if !combination.secondaryOptionsSummary.isEmpty {
                        Text(combination.secondaryOptionsSummary)
                            .font(AdminType.captionRegular)
                            .foregroundStyle(AdminSurface.secondaryText)
                    }
                }

                Spacer()
            }

            // Option Pills Grid
            if !combination.optionValues.isEmpty {
                Divider()
                    .background(AdminSurface.hairline)

                FlowLayout(spacing: 8) {
                    ForEach(combination.optionValues) { optionValue in
                        HStack(spacing: 6) {
                            if let hex = optionValue.hex {
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 10, height: 10)
                            } else {
                                Image(systemName: iconForOptionValue(optionValue))
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(AdminSurface.primary)
                            }

                            Text(optionValue.localizedName)
                                .font(AdminType.captionRegular)
                                .foregroundStyle(AdminSurface.primaryText)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }
        }
        .padding(16)
        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 1))
    }

    // MARK: - 2. Commercial Pricing & Live Profit Engine

    private var commercialPricingSurface: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header with Match Base Price Chip
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "tag.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(AdminSurface.primary)
                    Text(Language.get("Variant_Pricing_Stock", alter: "السعر والمخزون"))
                        .font(AdminType.headlineBold)
                        .foregroundStyle(AdminSurface.primaryText)
                }

                Spacer()

                if let baseRetail = family?.variants.first?.retailPrice?.doubleValue, baseRetail > 0 {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        retailPriceText = String(format: "%.2f", baseRetail)
                        if let baseCost = family?.variants.first?.costPrice?.doubleValue, baseCost > 0 {
                            costPriceText = String(format: "%.2f", baseCost)
                        }
                        if let baseWholesale = family?.variants.first?.wholesalePrice?.doubleValue, baseWholesale > 0 {
                            wholesalePriceText = String(format: "%.2f", baseWholesale)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 10, weight: .bold))
                            Text(Language.get("Variant_Studio_Match_Base_Price", alter: "مطابقة سعر الأساس"))
                                .font(AdminType.captionRegular)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(AdminSurface.control, in: Capsule())
                        .foregroundStyle(AdminSurface.primary)
                    }
                }
            }

            // Retail Price Field (Hero Input)
            VStack(alignment: .leading, spacing: 6) {
                Text(Language.get("Price_Retail", alter: "سعر البيع"))
                    .font(AdminType.footnote)
                    .foregroundStyle(AdminSurface.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    Text(Language.get("QAR", alter: "ر.ق"))
                        .font(AdminType.calloutBold)
                        .foregroundStyle(AdminSurface.primary)

                    TextField("0.00", text: $retailPriceText)
                        .keyboardType(.decimalPad)
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(AdminSurface.primaryText)
                        .multilineTextAlignment(.leading)

                    if !retailPriceText.isEmpty {
                        Button {
                            retailPriceText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(AdminSurface.secondaryText)
                        }
                    }
                }
                .padding(12)
                .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 1))
            }

            // Cost Price Field (Primary Profit Basis)
            VStack(alignment: .leading, spacing: 6) {
                Text(Language.get("Price_Cost", alter: "سعر التكلفة (اختياري)"))
                    .font(AdminType.footnote)
                    .foregroundStyle(AdminSurface.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    Text(Language.get("QAR", alter: "ر.ق"))
                        .font(AdminType.calloutBold)
                        .foregroundStyle(AdminSurface.secondaryText)

                    TextField("0.00", text: $costPriceText)
                        .keyboardType(.decimalPad)
                        .font(.system(size: 18, weight: .medium, design: .rounded))
                        .foregroundStyle(AdminSurface.primaryText)
                        .multilineTextAlignment(.leading)

                    if !costPriceText.isEmpty {
                        Button {
                            costPriceText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(AdminSurface.secondaryText)
                        }
                    }
                }
                .padding(12)
                .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 1))
            }

            // Wholesale Price Field (Optional)
            VStack(alignment: .leading, spacing: 6) {
                Text(Language.get("Price_Wholesale", alter: "سعر الجملة (اختياري)"))
                    .font(AdminType.footnote)
                    .foregroundStyle(AdminSurface.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    Text(Language.get("QAR", alter: "ر.ق"))
                        .font(AdminType.calloutBold)
                        .foregroundStyle(AdminSurface.secondaryText)

                    TextField("0.00", text: $wholesalePriceText)
                        .keyboardType(.decimalPad)
                        .font(.system(size: 18, weight: .medium, design: .rounded))
                        .foregroundStyle(AdminSurface.primaryText)
                        .multilineTextAlignment(.leading)

                    if !wholesalePriceText.isEmpty {
                        Button {
                            wholesalePriceText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(AdminSurface.secondaryText)
                        }
                    }
                }
                .padding(12)
                .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 1))
            }

            // Live Profit Engine Card
            if let basis = effectiveCostBasis, basis > 0 && retailPrice > 0 {
                if basis > retailPrice {
                    // Warning Pill
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(AdminSurface.amber)
                        Text(costPrice != nil
                            ? Language.get("Variant_Studio_Cost_Exceeds_Retail", alter: "تنبيه: سعر التكلفة أعلى من سعر البيع!")
                            : Language.get("Variant_Studio_Margin_Warning", alter: "تنبيه: سعر الجملة أعلى من سعر البيع!"))
                            .font(AdminType.captionRegular)
                            .foregroundStyle(AdminSurface.amber)
                        Spacer()
                    }
                    .padding(10)
                    .background(AdminSurface.amber.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(AdminSurface.amber.opacity(0.3), lineWidth: 1))
                } else {
                    let profit = retailPrice - basis
                    let marginPct = (profit / retailPrice) * 100
                    let markup = retailPrice / basis

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Language.get("Variant_Studio_Margin_Profit", alter: "هامش الربح"))
                                .font(AdminType.captionRegular)
                                .foregroundStyle(AdminSurface.secondaryText)
                            Text(String(format: "+%.2f %@", profit, Language.get("QAR", alter: "ر.ق")))
                                .font(AdminType.calloutBold)
                                .foregroundStyle(AdminSurface.emerald)
                        }

                        Spacer()

                        VStack(alignment: .center, spacing: 2) {
                            Text("%")
                                .font(AdminType.captionRegular)
                                .foregroundStyle(AdminSurface.secondaryText)
                            Text(String(format: "%.1f%%", marginPct))
                                .font(AdminType.calloutBold)
                                .foregroundStyle(AdminSurface.emerald)
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: 2) {
                            Text(Language.get("Variant_Studio_Margin_Markup", alter: "مضاعف التكلفة"))
                                .font(AdminType.captionRegular)
                                .foregroundStyle(AdminSurface.secondaryText)
                            Text(String(format: "%.2fx", markup))
                                .font(AdminType.calloutBold)
                                .foregroundStyle(AdminSurface.primary)
                        }
                    }
                    .padding(12)
                    .background(AdminSurface.emerald.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AdminSurface.emerald.opacity(0.2), lineWidth: 1))
                }
            }
        }
        .padding(16)
        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 1))
    }

    // MARK: - 3. Tactile Stock & Inventory Vault

    private var inventoryVaultSurface: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "shippingbox.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(AdminSurface.primary)
                    Text(Language.get("Inventory_Initial_Quantity", alter: "الكمية الأولية"))
                        .font(AdminType.headlineBold)
                        .foregroundStyle(AdminSurface.primaryText)
                }

                Spacer()

                // Health Badge
                if quantity == 0 {
                    Text(Language.get("Variant_Studio_Stock_Out", alter: "غير متوفر بالمخزن"))
                        .font(AdminType.captionRegular)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(AdminSurface.control, in: Capsule())
                        .foregroundStyle(AdminSurface.secondaryText)
                } else if quantity <= 5 {
                    Text(Language.get("Variant_Studio_Stock_Low", alter: "مخزون محدود"))
                        .font(AdminType.captionRegular)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(AdminSurface.amber.opacity(0.15), in: Capsule())
                        .foregroundStyle(AdminSurface.amber)
                } else {
                    Text(Language.get("Variant_Studio_Stock_Good", alter: "مخزون وافر"))
                        .font(AdminType.captionRegular)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(AdminSurface.emerald.opacity(0.15), in: Capsule())
                        .foregroundStyle(AdminSurface.emerald)
                }
            }

            // Stepper Counter Row
            HStack(spacing: 16) {
                // Minus Button
                Button {
                    if quantity > 0 {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        quantity -= 1
                    }
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(quantity > 0 ? AdminSurface.primaryText : AdminSurface.secondaryText.opacity(0.5))
                        .frame(width: 44, height: 44)
                        .background(AdminSurface.control, in: Circle())
                }
                .disabled(quantity <= 0)

                Spacer()

                // Display
                VStack(spacing: 2) {
                    Text(verbatim: "\(quantity.englishDigits)")
                        .font(PPBrandFont.bold(size: 30, relativeTo: .title))
                        .foregroundStyle(quantity > 0 ? AdminSurface.primaryText : AdminSurface.secondaryText)
                        .monospacedDigit()
                    Text(Language.get("Piece", alter: "حبة"))
                        .font(PPBrandFont.medium(size: 11, relativeTo: .caption2))
                        .foregroundStyle(AdminSurface.secondaryText)
                }

                Spacer()

                // Plus Button
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    quantity += 1
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(AdminSurface.primary)
                        .frame(width: 44, height: 44)
                        .background(AdminSurface.control, in: Circle())
                }
            }
            .padding(.horizontal, 12)

            // Quick Stock Increment Chips
            HStack(spacing: 8) {
                ForEach([0, 5, 10, 25, 50, 100], id: \.self) { amount in
                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        if amount == 0 {
                            quantity = 0
                        } else {
                            quantity += amount
                        }
                    } label: {
                        Text(verbatim: amount == 0 ? "0" : "+\(amount.englishDigits)")
                            .font(PPBrandFont.medium(size: 13, relativeTo: .caption))
                            .foregroundStyle(amount == 0 && quantity == 0 ? AdminSurface.primary : AdminSurface.primaryText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(amount == 0 && quantity == 0 ? AdminSurface.primary : AdminSurface.hairline, lineWidth: 1)
                            )
                    }
                }
            }
        }
        .padding(16)
        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 1))
    }

    // MARK: - 4. Studio Identification & Barcode Lab

    private var identificationBarcodeSurface: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "barcode.viewfinder")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(AdminSurface.primary)
                    Text(Language.get("Variant_Identifiers", alter: "الرموز والباركود"))
                        .font(AdminType.headlineBold)
                        .foregroundStyle(AdminSurface.primaryText)
                }

                Spacer()
            }

            // SKU Input Row
            VStack(alignment: .leading, spacing: 6) {
                Text("SKU")
                    .font(AdminType.footnote)
                    .foregroundStyle(AdminSurface.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    Image(systemName: "number")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(AdminSurface.secondaryText)

                    TextField(Language.get("SKU_Placeholder", alter: "رمز الصنف"), text: $skuText)
                        .font(.system(size: 14, weight: .medium, design: .monospaced))
                        .foregroundStyle(AdminSurface.primaryText)
                        .multilineTextAlignment(.leading)

                    if !skuText.isEmpty {
                        Button {
                            UIPasteboard.general.string = skuText
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            showSkuCopiedToast = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                showSkuCopiedToast = false
                            }
                        } label: {
                            Image(systemName: showSkuCopiedToast ? "checkmark.circle.fill" : "doc.on.doc")
                                .font(.system(size: 14))
                                .foregroundStyle(showSkuCopiedToast ? AdminSurface.emerald : AdminSurface.secondaryText)
                        }
                    }
                }
                .padding(12)
                .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 1))
            }

            // International Barcode Input Row
            VStack(alignment: .leading, spacing: 6) {
                Text(Language.get("Barcode", alter: "الباركود"))
                    .font(AdminType.footnote)
                    .foregroundStyle(AdminSurface.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    Image(systemName: "barcode")
                        .font(.system(size: 14))
                        .foregroundStyle(AdminSurface.secondaryText)

                    TextField(Language.get("CatalogIntake_BarcodePlaceholder", alter: "امسح أو اكتب الباركود"), text: $barcodeText)
                        .font(.system(size: 14, weight: .medium, design: .monospaced))
                        .englishAlphanumericInput(text: $barcodeText)
                        .foregroundStyle(AdminSurface.primaryText)
                        .multilineTextAlignment(.leading)

                    if !barcodeText.isEmpty {
                        Button {
                            barcodeText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 14))
                                .foregroundStyle(AdminSurface.secondaryText)
                                .frame(width: 28, height: 36)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Language.get("Clear", alter: "مسح"))

                        Button {
                            UIPasteboard.general.string = barcodeText
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            showBarcodeCopiedToast = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                showBarcodeCopiedToast = false
                            }
                        } label: {
                            Image(systemName: showBarcodeCopiedToast ? "checkmark.circle.fill" : "doc.on.doc")
                                .font(.system(size: 14))
                                .foregroundStyle(showBarcodeCopiedToast ? AdminSurface.emerald : AdminSurface.secondaryText)
                                .frame(width: 28, height: 36)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Language.get("Copy", alter: "نسخ"))
                    }

                    Button {
                        generatePPBarcode()
                    } label: {
                        HStack(spacing: 2) {
                            Text("PP")
                                .font(.system(size: 11, weight: .black, design: .rounded))
                            Image(systemName: "sparkles")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .foregroundColor(AdminSurface.primary)
                        .frame(height: 36)
                        .padding(.horizontal, 7)
                        .background(AdminSurface.primarySoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Language.get("CatalogIntake_GeneratePPBarcode", alter: "توليد باركود PP"))

                    AdminBarcodeScanButton { scanned in
                        barcodeText = scanned
                    }
                }
                .padding(.leading, 12)
                .padding(.trailing, 6)
                .frame(minHeight: 48)
                .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 1))
            }

            // Simulated Barcode Hologram
            if !barcodeText.isEmpty {
                VStack(spacing: 6) {
                    SimulatedBarcodeGraphic(barcode: barcodeText)
                        .frame(height: 38)
                        .padding(.top, 4)

                    Text(barcodeText)
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(AdminSurface.primaryText)
                        .tracking(2)
                }
                .frame(maxWidth: .infinity)
                .padding(12)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 1))
                .shadow(color: Color.black.opacity(0.04), radius: 6, x: 0, y: 2)
            }
        }
        .padding(16)
        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 1))
    }

    // MARK: - 5. Variant Media Atelier

    private var mediaAtelierSurface: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "photo.stack.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(AdminSurface.primary)
                    Text(Language.get("Variant_Studio_Media_Title", alter: "صور المتغير"))
                        .font(AdminType.headlineBold)
                        .foregroundStyle(AdminSurface.primaryText)
                }

                Spacer()

                // Add Photo Button
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    showPhotoSourceDialog = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .bold))
                        Text(Language.get("Variant_Studio_Media_Add", alter: "إضافة صور"))
                            .font(AdminType.captionRegular)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(AdminSurface.control, in: Capsule())
                    .foregroundStyle(AdminSurface.primary)
                }
            }

            // Image Thumbnails Scroll
            if !stagedImages.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(Array(stagedImages.enumerated()), id: \.offset) { index, image in
                            ZStack(alignment: .topTrailing) {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 72, height: 72)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .stroke(AdminSurface.hairline, lineWidth: 1)
                                    )

                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
                                        _ = stagedImages.remove(at: index)
                                    }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 18))
                                        .foregroundStyle(AdminSurface.crimson, Color.white)
                                }
                                .offset(x: 6, y: -6)
                            }
                            .padding(.top, 6)
                        }
                    }
                    .padding(.vertical, 4)
                }
            } else {
                // Empty Media Strip / Add Prompt
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    showPhotoSourceDialog = true
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 20))
                            .foregroundStyle(AdminSurface.secondaryText)
                        Text(Language.get("Variant_Studio_Media_Add", alter: "إضافة صور للمتغير (اختياري)"))
                            .font(AdminType.footnote)
                            .foregroundStyle(AdminSurface.secondaryText)
                        Spacer()
                    }
                    .padding(14)
                    .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(AdminSurface.hairline, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(AdminSurface.hairline, lineWidth: 1))
    }

    // MARK: - 6. Sticky Studio Action Dock

    private var studioActionDock: some View {
        VStack(spacing: 0) {
            Divider()
                .background(AdminSurface.hairline)

            HStack(spacing: 12) {
                // Confirmation / Create Button
                Button {
                    guard isPriceValid && !isSubmitting else { return }
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    isSubmitting = true
                    Task {
                        _ = await onCreate(skuText, barcodeText, retailPrice, costPrice, wholesalePrice, quantity, stagedImages)
                        isSubmitting = false
                    }
                } label: {
                    HStack(spacing: 8) {
                        if isSubmitting {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 16, weight: .bold))
                        }

                        Text(Language.get("Variant_Studio_Create_Action", alter: "إنشاء المتغير وتثبيته في المصفوفة"))
                            .font(AdminType.calloutBold)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(
                        isPriceValid
                            ? AdminSurface.primary
                            : AdminSurface.primary.opacity(0.4),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                    )
                    .shadow(
                        color: isPriceValid ? AdminSurface.primary.opacity(0.3) : Color.clear,
                        radius: 8, x: 0, y: 4
                    )
                }
                .disabled(!isPriceValid || isSubmitting)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .background(.ultraThinMaterial)
    }

    // MARK: - Helpers

    private func setupDefaults() {
        if let first = family?.variants.first {
            if let retail = first.retailPrice?.doubleValue, retailPriceText.isEmpty {
                retailPriceText = String(format: "%.2f", retail)
            }
            if let cost = first.costPrice?.doubleValue, costPriceText.isEmpty {
                costPriceText = String(format: "%.2f", cost)
            }
            if let wholesale = first.wholesalePrice?.doubleValue, wholesalePriceText.isEmpty {
                wholesalePriceText = String(format: "%.2f", wholesale)
            }
            if !first.sku.isEmpty && skuText.isEmpty {
                let suffix = combination.optionValues.map(\.canonicalValue).joined(separator: "-")
                skuText = "\(first.sku)-\(suffix)"
            }
        }

        if barcodeText.isEmpty {
            generatePPBarcode()
        }
    }

    private func generatePPBarcode() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        let timestamp = Int(Date().timeIntervalSince1970) % 1_000_000_000
        let randomDigit = Int.random(in: 0...9)
        barcodeText = String(format: "PP%09d%d", timestamp, randomDigit)
    }

    private func iconForOptionValue(_ value: PPAccessoryOptionValue) -> String {
        let canonical = value.canonicalValue.lowercased()
        if canonical.contains("size") || ["xs", "s", "m", "l", "xl", "xxl"].contains(canonical) {
            return "ruler"
        }
        if canonical.contains("kg") || canonical.contains("g") || canonical.contains("lb") {
            return "scalemass"
        }
        if value.unit != nil {
            return "scalemass"
        }
        return "slider.horizontal.2.square"
    }
}

// MARK: - FlowLayout & Simulated Barcode Visualizer

private struct FlowLayout<Content: View>: View {
    var spacing: CGFloat = 8
    let content: Content

    init(spacing: CGFloat = 8, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 75), spacing: spacing)], alignment: .leading, spacing: spacing) {
            content
        }
    }
}

private struct SimulatedBarcodeGraphic: View {
    let barcode: String

    var body: some View {
        GeometryReader { proxy in
            let bars = generateBars(width: proxy.size.width)
            HStack(spacing: 2) {
                ForEach(Array(bars.enumerated()), id: \.offset) { _, width in
                    Rectangle()
                        .fill(Color.black.opacity(0.85))
                        .frame(width: max(1, width))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func generateBars(width: CGFloat) -> [CGFloat] {
        var seed: UInt64 = 5381
        for byte in barcode.utf8 {
            seed = ((seed << 5) &+ seed) &+ UInt64(byte)
        }

        var result: [CGFloat] = []
        var total: CGFloat = 0
        var state = seed

        while total < width - 10 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let barWidth: CGFloat = CGFloat((state % 3) + 1)
            result.append(barWidth)
            total += barWidth + 2
        }
        return result
    }
}

private extension Color {
    init(hex: String) {
        let ui = PPAccessoryVariantColor.color(fromHex: hex) ?? .systemGray
        self.init(uiColor: ui)
    }
}

// MARK: - Branch lots, shared by products, medicines and saved variants

@MainActor
private func lotCopy(_ arabic: String, _ english: String) -> String {
    Language.isRTL() ? arabic : english
}

@objc(PPInventoryLotsController)
public final class PPInventoryLotsController: UIViewController {
    private let scope: PPInventoryLotScope
    private let productName: String
    private let branchName: String
    private var onChange: (() -> Void)?
    private var changed = false

    @objc(initWithProductID:branchID:title:branchName:onChange:)
    public init(productID: String, branchID: String, title: String, branchName: String,
                onChange: @escaping () -> Void) {
        let session = PPProSessionCoordinator.shared()
        scope = PPInventoryLotScope(productID: productID, branchID: branchID,
                                    ownerID: session.activeUID ?? "", generation: session.sessionGeneration)
        productName = title
        self.branchName = branchName
        self.onChange = onChange
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    public override func viewDidLoad() {
        super.viewDidLoad()
        let screen = PPInventoryLotsScreen(scope: scope, productName: productName, branchName: branchName,
            allowChanges: true, onChange: { [weak self] in self?.changed = true },
            close: { [weak self] in self?.dismiss(animated: true) })
        let host = UIHostingController(rootView: screen)
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        host.didMove(toParent: self)
    }

    public override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard changed, isBeingDismissed || presentingViewController == nil, let callback = onChange else { return }
        onChange = nil
        DispatchQueue.main.async { callback() }
    }
}

private enum PPLotAction: String {
    case receive, assign, remove

    @MainActor var title: String {
        switch self {
        case .receive: return lotCopy("استلام دفعة جديدة", "Receive stock")
        case .assign: return lotCopy("تخصيص المخزون الحالي", "Assign existing stock")
        case .remove: return lotCopy("خصم من الدفعة", "Remove units")
        }
    }
}

private struct PPInventoryLotsScreen: View {
    let scope: PPInventoryLotScope
    let productName: String
    let branchName: String
    let allowChanges: Bool
    let onChange: () -> Void
    let close: () -> Void
    @State private var snapshot: PPInventoryLotSnapshot?
    @State private var loading = true
    @State private var loadFailure = false
    @State private var receipt: String?
    @State private var action: PPLotAction?
    @State private var selected: PPInventoryLot?
    @State private var busy = false
    @State private var reload = 0
    @Environment(\.scenePhase) private var scene

    var body: some View {
        NavigationStack {
            Group {
                if let snapshot, let action {
                    PPInventoryLotForm(scope: scope, productName: productName, branchName: branchName,
                                       snapshot: snapshot, action: action, existing: selected,
                                       busy: $busy, cancel: { self.action = nil }, onChange: onChange) { saved in
                        self.action = nil
                        receipt = saved ? lotCopy("تم تحديث الدفعة", "Lot updated") : nil
                        refresh()
                    }
                } else {
                    listView
                }
            }
            .navigationTitle(action?.title ?? Language.get("PharmacyAdmin_LotsExpiry", alter: nil))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if action == nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(Language.get("Done", alter: nil), action: close)
                    }
                }
            }
        }
        .tint(Color(uiColor: .ppPrimary))
        .interactiveDismissDisabled(busy || action != nil)
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
        .task(id: reload) { await load() }
        .onChange(of: scene) { _, phase in
            if phase == .active && !busy && action == nil { refresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("PPProSessionTransitionWillBeginNotification"))) { _ in close() }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("PPProSessionDidSuspendNotification"))) { _ in close() }
    }

    private var listView: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 2) {
                    Text(productName).font(PPFont.bold(20, relativeTo: .title3))
                    if !branchName.isEmpty {
                        Text(branchName).font(PPFont.medium(16)).foregroundStyle(.secondary)
                    }
                }.accessibilityElement(children: .combine)
                if let receipt {
                    Label(receipt, systemImage: "checkmark.circle").foregroundStyle(Color(uiColor: .ppSuccess))
                }
                if loading {
                    ProgressView(Language.get("Rx_LoadingLots", alter: nil))
                } else if loadFailure {
                    Text(lotCopy("تعذّر تحميل الدفعات. تحقق من الفرع والاتصال.", "Couldn’t load lots. Check the branch and connection."))
                    Button(Language.get("PharmacyAdmin_Retry", alter: nil), action: refresh)
                } else if let snapshot {
                    LabeledContent(Language.get("Rx_CurrentUnits", alter: nil), value: snapshot.quantity.formatted())
                    if !snapshot.official && snapshot.hasLotData {
                        LabeledContent(lotCopy("بدون دفعة", "Unassigned"), value: snapshot.unassigned.formatted())
                    }
                }
            }
            if let snapshot, !loading && !loadFailure {
                if snapshot.editable && allowChanges {
                    Section {
                        Button { begin(.receive) } label: {
                            Label(PPLotAction.receive.title, systemImage: "plus.circle").frame(minHeight: 44)
                        }.accessibilityIdentifier("pro.lots.receive")
                        if snapshot.unassigned > 0 {
                            Button { begin(.assign) } label: {
                                Label(PPLotAction.assign.title, systemImage: "tag").frame(minHeight: 44)
                            }.accessibilityIdentifier("pro.lots.assign")
                        }
                    } footer: {
                        Text(lotCopy("الاستلام يزيد الرصيد. التخصيص يربط الوحدات الموجودة بدفعة دون زيادة الرصيد.",
                                     "Receive adds units. Assign labels existing units without increasing stock."))
                    }
                } else {
                    Section {
                        Label(readOnlyMessage(snapshot), systemImage: "lock").foregroundStyle(.secondary)
                    }
                }
                Section(Language.get("PharmacyAdmin_LotsExpiry", alter: nil)) {
                    if snapshot.lots.isEmpty {
                        Text(Language.get("Rx_NoLots", alter: nil)).foregroundStyle(.secondary)
                    }
                    ForEach(snapshot.lots) { lot in
                        lotRow(lot, editable: allowChanges && snapshot.editable)
                    }
                }
                if !snapshot.legacyBatch.isEmpty || snapshot.legacyExpiry != nil {
                    Section(lotCopy("بيانات العبوة في الكتالوج", "Catalog label")) {
                        if !snapshot.legacyBatch.isEmpty { Text(snapshot.legacyBatch) }
                        if let date = snapshot.legacyExpiry {
                            LabeledContent(Language.get("Rx_Expiry", alter: nil), value: date.formatted(date: .abbreviated, time: .omitted))
                        }
                    }
                }
            }
        }
        .refreshable { if !loading { refresh() } }
    }

    private func readOnlyMessage(_ snapshot: PPInventoryLotSnapshot) -> String {
        if !allowChanges { return lotCopy("احفظ تغييرات الخيارات أولًا.", "Save option changes before editing stock.") }
        if !snapshot.official && !snapshot.hasLotData {
            return lotCopy("إدارة الدفعات غير متاحة لهذا الفرع حاليًا.", "Lot management is currently unavailable for this branch.")
        }
        return lotCopy("هذه الدفعات للعرض فقط.", "These lots are read-only.")
    }

    private func lotRow(_ lot: PPInventoryLot, editable: Bool) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(lot.number.isEmpty ? Language.get("Rx_Batch", alter: nil) : lot.number).font(PPFont.bold(18))
                if let date = lot.expiry {
                    Text(date.formatted(date: .abbreviated, time: .omitted)).foregroundStyle(.secondary)
                }
                if lot.isExpired {
                    Text(lotCopy("منتهية الصلاحية", "Expired")).foregroundStyle(Color(uiColor: .systemRed))
                } else if lot.status.lowercased() == "quarantined" {
                    Text(lotCopy("محجوزة للفحص", "Quarantined"))
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            Text(lot.quantity.formatted()).font(PPFont.bold(20, relativeTo: .title3)).monospacedDigit()
            if editable {
                Menu {
                    if !lot.isExpired {
                        Button(PPLotAction.receive.title) { begin(.receive, lot) }
                        if (snapshot?.unassigned ?? 0) > 0 {
                            Button(PPLotAction.assign.title) { begin(.assign, lot) }
                        }
                    }
                    if lot.quantity > 0 {
                        Button(PPLotAction.remove.title, role: .destructive) { begin(.remove, lot) }
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(Language.get("PharmacyAdmin_LotsExpiry", alter: nil) + ", " + lot.number)
                .disabled(lot.isExpired && lot.quantity == 0)
            }
        }
    }

    private func begin(_ next: PPLotAction, _ lot: PPInventoryLot? = nil) {
        selected = lot
        action = next
    }

    private func refresh() {
        snapshot = nil
        loading = true
        reload += 1
    }

    private func load() async {
        do {
            let result = try await PPAccessoryVariantService.shared.inventoryLots(scope)
            guard !Task.isCancelled else { return }
            snapshot = result
            loadFailure = false
        } catch {
            guard !Task.isCancelled else { return }
            snapshot = nil
            loadFailure = true
        }
        loading = false
    }
}


private struct PPInventoryLotForm: View {
    let scope: PPInventoryLotScope
    let productName: String
    let branchName: String
    let snapshot: PPInventoryLotSnapshot
    let action: PPLotAction
    let existing: PPInventoryLot?
    @Binding var busy: Bool
    let cancel: () -> Void
    let onChange: () -> Void
    let finish: (Bool) -> Void
    @State private var number = ""
    @State private var units = ""
    @State private var expiry = Date()
    @State private var dateSet = false
    @State private var pending: PPInventoryLotCommand?
    @State private var confirming = false
    @State private var failed = false

    private var code: String {
        existing?.number ?? number.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var quantity: Int? {
        let digits = units.compactMap(\.wholeNumberValue)
        guard !units.isEmpty, digits.count == units.count,
              units.unicodeScalars.allSatisfy(CharacterSet.decimalDigits.contains),
              let count = Int(digits.map { String($0) }.joined()), count > 0,
              count <= 9_007_199_254_740_991 - (action == .receive ? snapshot.quantity : 0) else { return nil }
        return count
    }

    private var expiryMillis: Int64? {
        if let existing { return existing.expiryMillis }
        let calendar = Calendar.current
        guard dateSet, let next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: expiry)),
              next.timeIntervalSinceNow > 1 else { return nil }
        return Int64(next.timeIntervalSince1970 - 1) * 1000
    }

    private var validation: String? {
        if code.isEmpty || code.utf16.count > 100 || code.rangeOfCharacter(from: .controlCharacters) != nil {
            return lotCopy("أدخل رقم الدفعة حتى ١٠٠ حرف.", "Enter a lot number of up to 100 characters.")
        }
        if existing == nil && snapshot.lots.contains(where: { $0.number == code }) {
            return lotCopy("اختر الدفعة من القائمة لتعديل رصيدها.", "Choose the existing lot from the list to change its balance.")
        }
        guard expiryMillis != nil else { return lotCopy("اختر تاريخ الصلاحية.", "Choose an expiry date.") }
        guard let count = quantity else { return lotCopy("أدخل عددًا صحيحًا موجبًا.", "Enter a positive whole number.") }
        if action == .assign && count > snapshot.unassigned {
            return lotCopy("العدد أكبر من الرصيد غير المخصص.", "This exceeds unassigned stock.")
        }
        if action == .remove && count > (existing?.quantity ?? 0) {
            return lotCopy("العدد أكبر من رصيد الدفعة.", "This exceeds the lot balance.")
        }
        return nil
    }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 3) {
                    Text(productName).font(PPFont.bold(18))
                    Text(branchName.isEmpty ? scope.branchID : branchName).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            Section {
                if existing != nil {
                    LabeledContent(Language.get("Rx_Batch", alter: nil), value: code)
                } else {
                    TextField(Language.get("Rx_Batch", alter: nil), text: $number)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                        .accessibilityIdentifier("pro.lots.number")
                }
                if let date = existing?.expiry {
                    LabeledContent(Language.get("Rx_Expiry", alter: nil), value: date.formatted(date: .abbreviated, time: .omitted))
                } else {
                    DatePicker(Language.get("Rx_Expiry", alter: nil), selection: $expiry,
                               in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date)
                        .onChange(of: expiry) { _, _ in dateSet = true }
                    if !dateSet {
                        Button(lotCopy("استخدام تاريخ اليوم", "Use today’s date")) { expiry = Date(); dateSet = true }
                    }
                }
                TextField(lotCopy("عدد الوحدات", "Number of units"), text: $units)
                    .keyboardType(.numberPad).accessibilityIdentifier("pro.lots.units")
            }.disabled(busy || pending != nil)
            Section {
                if action == .assign {
                    LabeledContent(lotCopy("بدون دفعة", "Unassigned"), value: snapshot.unassigned.formatted())
                }
                LabeledContent(lotCopy("رصيد الفرع الحالي", "Branch stock now"), value: snapshot.quantity.formatted())
                if validation == nil, let quantity {
                    let delta = action == .remove ? -quantity : quantity
                    LabeledContent(lotCopy("رصيد الدفعة بعد الحفظ", "Lot after saving"), value: ((existing?.quantity ?? 0) + delta).formatted())
                    LabeledContent(lotCopy("رصيد الفرع بعد الحفظ", "Branch after saving"), value: (snapshot.quantity + (action == .assign ? 0 : delta)).formatted())
                }
            } footer: {
                if let validation, pending == nil { Text(validation) }
            }
            Section {
                if failed {
                    Text(lotCopy("تعذّر تأكيد العملية. أعد المحاولة بنفس الطلب أو حدّث الرصيد للتحقق.",
                                 "Couldn’t confirm this change. Retry the same request or reload to check the balance."))
                    Button(lotCopy("تحديث الرصيد", "Reload balance")) { finish(false) }
                }
                if busy {
                    ProgressView(lotCopy("جارٍ الحفظ", "Saving"))
                } else {
                    Button(role: action == .remove ? .destructive : nil) {
                        if action == .remove && pending == nil { confirming = true } else { save() }
                    } label: {
                        Text(failed ? Language.get("PharmacyAdmin_Retry", alter: nil) : action.title).frame(minHeight: 44)
                    }
                    .disabled(pending == nil && validation != nil)
                    .accessibilityIdentifier("pro.lots.save")
                    .confirmationDialog(action.title, isPresented: $confirming, titleVisibility: .visible) {
                        Button(action.title, role: .destructive, action: save)
                    } message: {
                        Text(lotCopy("سيتم خصم الوحدات من رصيد الدفعة والفرع.", "This reduces the lot and branch balances."))
                    }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(lotCopy("إلغاء", "Cancel")) {
                    if pending != nil { finish(false) } else { cancel() }
                }.disabled(busy)
            }
        }
    }

    private func save() {
        guard !busy else { return }
        if pending == nil {
            guard validation == nil, let quantity, let expiryMillis else { return }
            pending = PPInventoryLotCommand(action: action.rawValue, number: code, expiryMillis: expiryMillis,
                                            quantity: quantity, revision: snapshot.revision, commandID: UUID().uuidString)
        }
        guard let command = pending else { return }
        busy = true
        failed = false
        onChange()
        Task {
            defer { busy = false }
            do {
                try await PPAccessoryVariantService.shared.changeLot(command, scope: scope)
                finish(true)
            } catch {
                failed = true
            }
        }
    }
}
