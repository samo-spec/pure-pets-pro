//
//  PPProviderInventoryCard.swift
//  PurePetsPro
//
//  Shared presentation of a confirmed provider record. All actions resolve
//  back to the inventory that owns the branch, permissions and revision.
//

import SwiftUI
import UIKit

@objc public enum PPProInventoryAction: Int {
    case details, edit, decrease, quantity, increase, lots, variants, more
}

struct PPProviderInventoryCard: View {
    let item: PetAccessory
    let sellingPrice: NSNumber?
    let branchName: String
    let isChild: Bool
    let canManageStock: Bool
    let isBusy: Bool
    let canManageOptions: Bool
    let supportsLots: Bool
    let isListed: Bool
    let perform: (PPProInventoryAction) -> Void
    var showCondition = false
    var groupName: String?
    var medicineFacts: [String] = []
    var salesPaused = false
    var medicinePrice: String?
    var trackedMedicine = false

    private var categoryName: String {
        let key = item.isPetMedicine ? "ProInventory_Medicines" :
            (item.isLivePet ? "LivePets" : (item.isFood ? "Food" : "Accessories"))
        return Language.get(key, alter: nil)
    }

    private var listingTitle: String {
        Language.get(isListed ? "PharmacyAdmin_Listed" : "PharmacyAdmin_NotListed", alter: nil)
    }

    private var conditionText: String { Language.get(item.isNew ? "New" : "Used", alter: nil) }
    private var quantity: Int? {
        (0...PPProviderInventoryQuantityPad.limit).contains(item.quantity) ? item.quantity : nil
    }
    private var stockState: PPInventoryCellStockState { isBusy ? .pending : (quantity == nil ? .missing : .ready) }
    private var tracksUnits: Bool { item.inventoryTrackingPolicy == "unit" }
    private var tracksLots: Bool { trackedMedicine || item.inventoryTrackingPolicy == "lot" }
    private var isInactive: Bool { item.isArchived || item.isDeleted || item.isDisabled || item.isBlocked }
    private var canAdjust: Bool {
        canManageStock && stockState == .ready && !isInactive && !item.isLivePet && !tracksLots && !tracksUnits
    }
    private var canIncrease: Bool { canAdjust && (quantity ?? 0) < PPProviderInventoryQuantityPad.limit }
    private var trackingTitle: String {
        Language.get(item.isLivePet ? "LivePets" : "InventoryCell_LotTracking", alter: nil)
    }
    private var onManageLots: (() -> Void)? {
        guard supportsLots else { return nil }
        return { perform(.lots) }
    }
    private func onTap() { perform(.details) }
    private func onEdit() { perform(.edit) }
    private func onMore() { perform(.more) }
    private func presentQuantityPad() {
        guard canAdjust else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        perform(.quantity)
    }
    private func onAdjustQuantity(_ delta: Int) {
        guard canAdjust, (delta > 0 ? canIncrease : (quantity ?? 0) > 0) else { return }
        perform(delta > 0 ? .increase : .decrease)
    }

    var body: some View {
        Group {
            if isChild { optionInspector } else { productCard }
        }
        .disabled(isBusy)
        .contextMenu { contextActions }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var contextActions: some View {
        Button(action: onTap) { Label(Language.get("ViewDetails", alter: nil), systemImage: "eye") }
        if canManageStock {
            Button(action: onEdit) { Label(Language.get("Edit", alter: nil), systemImage: "pencil") }
        }
        if canAdjust {
            Button(action: presentQuantityPad) { Label(Language.get("EditQuantity", alter: nil), systemImage: "number") }
        }
        if canManageOptions {
            Button { perform(.variants) } label: {
                Label(Language.get("Variant_Studio_Title", alter: nil), systemImage: "square.stack.3d.up")
            }
            .accessibilityIdentifier((medicinePrice != nil ? "pro.pharmacy.variants." : "pro.market.row.variants.") + item.accessoryID)
        }
        if let onManageLots {
            Button(action: onManageLots) { Label(Language.get("InventoryCell_Lots", alter: nil), systemImage: "shippingbox") }
        }
        Button(action: onMore) { Label(Language.get("MoreActions", alter: nil), systemImage: "ellipsis") }
    }

    @State private var isHovered = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var title: String {
        let primary = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let english = (item.nameEn ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let preferred = Language.isRTL() ? primary : english
        let fallback = Language.isRTL() ? english : primary
        return !preferred.isEmpty ? preferred : (!fallback.isEmpty ? fallback : Language.get("InventoryCell_Unnamed", alter: nil))
    }

    private var imageURL: URL? { PetAccessory.firstImageURL(for: item) }
    private var hasDiscount: Bool {
        guard let sellingPrice else { return false }
        return item.price.doubleValue > sellingPrice.doubleValue
    }

    private var productCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    accessibleIdentity
                } else {
                    ViewThatFits(in: .horizontal) {
                        wideIdentity.frame(minWidth: 620)
                        compactIdentity
                    }
                }
            }
            .padding(AdminSpacing.base)

            operationalPanel
        }
        .background(AdminSurface.surface)
        .clipShape(RoundedRectangle(cornerRadius: AdminRadius.large, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: AdminRadius.large, style: .continuous)
                .strokeBorder(
                    isHovered ? AdminSurface.primary.opacity(0.4) : AdminSurface.borderSubtle,
                    lineWidth: AdminStroke.hairline
                )
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.035), radius: 10, x: 0, y: 4)
        .onHover { hovering in
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { isHovered = hovering }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("inventory.product.\(item.accessoryID)")
    }

    private var compactIdentity: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: AdminSpacing.md) {
                HStack(alignment: .top, spacing: AdminSpacing.md) {
                    portrait(size: dynamicTypeSize >= .xxLarge ? 64 : 84)

                    VStack(alignment: .leading, spacing: AdminSpacing.xs) {
                        HStack(alignment: .center, spacing: AdminSpacing.xs) {
                            categoryLine
                            Spacer(minLength: AdminSpacing.xs)
                            optionBadgeView
                        }
                        productTitle
                        priceReadout
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                metadata
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(CatalogPressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(identityAccessibilityLabel)
        .accessibilityHint(Language.get("InventoryCell_OpenHint", alter: nil))
        .accessibilityIdentifier(medicinePrice != nil ? "pro.pharmacy.record." + item.accessoryID : "inventory.product.details." + item.accessoryID)
    }

    private var wideIdentity: some View {
        Button(action: onTap) {
            HStack(alignment: .center, spacing: AdminSpacing.base) {
                portrait(size: 104)
                VStack(alignment: .leading, spacing: AdminSpacing.sm) {
                    HStack(alignment: .center, spacing: AdminSpacing.xs) {
                        categoryLine
                        Spacer(minLength: AdminSpacing.xs)
                        optionBadgeView
                    }
                    productTitle
                    metadata
                    technicalIdentity
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                priceReadout
                    .frame(width: 180, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(CatalogPressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(identityAccessibilityLabel)
        .accessibilityHint(Language.get("InventoryCell_OpenHint", alter: nil))
        .accessibilityIdentifier(medicinePrice != nil ? "pro.pharmacy.record." + item.accessoryID : "inventory.product.details." + item.accessoryID)
    }

    private var accessibleIdentity: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: AdminSpacing.md) {
                portrait(size: 80)
                HStack(alignment: .center, spacing: AdminSpacing.xs) {
                    categoryLine
                    Spacer(minLength: AdminSpacing.xs)
                    optionBadgeView
                }
                productTitle
                priceReadout
                metadata
                technicalIdentity
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(CatalogPressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(identityAccessibilityLabel)
        .accessibilityHint(Language.get("InventoryCell_OpenHint", alter: nil))
        .accessibilityIdentifier(medicinePrice != nil ? "pro.pharmacy.record." + item.accessoryID : "inventory.product.details." + item.accessoryID)
    }

    private var identityAccessibilityLabel: String {
        var parts = [title, categoryName, branchName, formattedPrice]
        if item.hasVariantOptions {
            if let title = item.resolvedOptionDisplayTitle {
                parts.append("\(Language.get("Inventory_HasOptions", alter: nil)): \(title)")
            } else {
                parts.append(Language.get("Inventory_HasOptions", alter: nil))
            }
            if item.isDefaultVariant {
                parts.append(Language.get("Inventory_Family_DefaultOption", alter: nil))
            }
        } else {
            parts.append(Language.get("Inventory_NoOptions", alter: nil))
        }
        if showCondition { parts.append(conditionText) }
        parts.append(contentsOf: [item.size, item.weightText, item.sku, item.barcode].compactMap { $0 })
        if hasDiscount {
            parts.append("\(Language.get("InventoryCell_PreviousPrice", alter: nil)) \(PetAccessory.formatCurrency(item.price))")
        }
        if item.imageURLsArray.count > 1 {
            parts.append(String(format: Language.get("InventoryCell_PhotoCount", alter: nil), item.imageURLsArray.count.englishDigits))
        }
        if let wholesale = item.wholesalePrice, wholesale.doubleValue > 0 {
            parts.append("\(Language.get("Wholesale_Short", alter: nil)) \(PetAccessory.formatCurrency(wholesale))")
        }
        parts.append(listingTitle)
        parts.append(contentsOf: medicineFacts)
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    @ViewBuilder
    private var optionBadgeView: some View {
        if item.hasVariantOptions {
            HStack(spacing: 4) {
                if item.pos_hasRealColor, let color = item.pos_variantColor {
                    Circle()
                        .fill(Color(uiColor: color.uiColor))
                        .overlay(
                            Circle()
                                .strokeBorder(
                                    AdminSurface.primaryText.opacity(color.requiresContrastBorder ? 0.4 : 0.15),
                                    lineWidth: 1
                                )
                        )
                        .frame(width: 8, height: 8)
                } else {
                    Image(systemName: item.pos_variantDimension.sfSymbolName)
                        .font(.system(size: 9, weight: .bold))
                }
                Text(item.resolvedOptionDisplayTitle ?? Language.get("Inventory_HasOptions", alter: nil))
                    .font(AdminType.caption1Bold)
                    .lineLimit(1)
                if item.isDefaultVariant {
                    Text("•")
                        .font(AdminType.caption1)
                        .opacity(0.6)
                    Text(Language.get("POS_DefaultVariant", alter: nil))
                        .font(AdminType.caption2)
                }
            }
            .foregroundStyle(AdminSurface.primary)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(AdminSurface.primarySoft, in: Capsule())
            .accessibilityElement(children: .combine)
        } else {
            HStack(spacing: 3) {
                Image(systemName: "square.dashed")
                    .font(.system(size: 8, weight: .semibold))
                Text(Language.get("Inventory_NoOptions", alter: nil))
                    .font(AdminType.caption1)
            }
            .foregroundStyle(AdminCommandInk.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(AdminSurface.control, in: Capsule())
            .accessibilityElement(children: .combine)
        }
    }

    private var categoryLine: some View {
        Label(categoryName, systemImage: item.isLivePet ? "pawprint" : (item.isFood ? "leaf" : (item.isPetMedicine ? "cross.case" : "tag")))
            .font(AdminType.captionBold)
            .foregroundStyle(AdminSurface.secondaryText)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var productTitle: some View {
        Text(verbatim: title)
            .font(AdminType.title3Bold)
            .foregroundStyle(AdminSurface.primaryText)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func portrait(size: CGFloat) -> some View {
        AdminRemoteImage(url: imageURL, contentMode: .fill, targetSize: CGSize(width: size, height: size)) {
            ZStack {
                AdminSurface.control
                RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous)
                    .strokeBorder(AdminSurface.borderSubtle, lineWidth: AdminStroke.hairline)
                    .padding(AdminSpacing.sm)
                Image(systemName: item.isLivePet ? "pawprint" : (item.isFood ? "leaf" : (item.isPetMedicine ? "cross.case" : "shippingbox")))
                    .font(.system(size: size * 0.3, weight: .light))
                    .foregroundStyle(AdminSurface.secondaryText)
            }
            // The shared loader uses this for both loading and failure. A quiet
            // category placeholder cannot become a permanent progress spinner.
        }
        .frame(width: size, height: size)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: AdminRadius.card, style: .continuous))
        .overlay(alignment: .bottomTrailing) {
            if item.imageURLsArray.count > 1 {
                Label(item.imageURLsArray.count.englishDigits, systemImage: "photo.on.rectangle")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(6)
                    .background(.black.opacity(0.65), in: Capsule())
                    .padding(6)
            }
        }
        .accessibilityHidden(true)
    }

    private func metadataBadge(_ text: String, systemImage: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: systemImage)
                .imageScale(.small)
                .accessibilityHidden(true)
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private var metadata: some View {
        PPInventoryMetadataLayout(spacing: 10, lineSpacing: 6, direction: layoutDirection) {
            if let group = groupName ?? item.accessoryCategoryName ?? item.category, !group.isEmpty, group != categoryName {
                metadataBadge(group, systemImage: "square.grid.2x2")
            }
            if !branchName.isEmpty {
                metadataBadge(branchName, systemImage: "building.2")
            }
            if showCondition {
                Text(conditionText)
            }
            if let size = item.size?.trimmingCharacters(in: .whitespacesAndNewlines), !size.isEmpty {
                metadataBadge(size, systemImage: "ruler")
            }
            if let weight = item.weightText?.trimmingCharacters(in: .whitespacesAndNewlines), !weight.isEmpty {
                metadataBadge(weight, systemImage: "scalemass")
            }
            metadataBadge(listingTitle, systemImage: isListed ? "eye" : "eye.slash")
            ForEach(medicineFacts, id: \.self) { fact in Text(fact) }
            if item.hasVariantOptions {
                if item.pos_hasRealColor, let color = item.pos_variantColor {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color(uiColor: color.uiColor))
                            .overlay(
                                Circle()
                                    .strokeBorder(
                                        AdminSurface.primaryText.opacity(color.requiresContrastBorder ? 0.4 : 0.15),
                                        lineWidth: 1
                                    )
                            )
                            .frame(width: 9, height: 9)
                        Text(color.localizedName)
                    }
                }
                if let snapshots = item.selectedOptionsSnapshot, !snapshots.isEmpty {
                    ForEach(snapshots.indices, id: \.self) { idx in
                        let snap = snapshots[idx]
                        if let name = snap["valueName"] as? String, !name.isEmpty {
                            metadataBadge(name, systemImage: "slider.horizontal.3")
                        }
                    }
                }
            }
        }
        .font(AdminType.caption)
        .foregroundStyle(AdminSurface.secondaryText)
        .multilineTextAlignment(.leading)
    }

    private var technicalIdentity: some View {
        PPInventoryMetadataLayout(spacing: 8, lineSpacing: 6, direction: layoutDirection) {
            if let sku = item.sku?.trimmingCharacters(in: .whitespacesAndNewlines), !sku.isEmpty {
                HStack(spacing: 4) {
                    Image(systemName: "number")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(AdminCommandInk.tertiary)
                    Text(sku)
                        .font(AdminType.caption.monospaced())
                        .foregroundStyle(AdminSurface.secondaryText)
                        .lineLimit(1)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
                .background(AdminSurface.control.opacity(0.7), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .environment(\.layoutDirection, .leftToRight)
            }
            if let barcode = item.barcode?.trimmingCharacters(in: .whitespacesAndNewlines), !barcode.isEmpty {
                HStack(spacing: 4) {
                    Image(systemName: "barcode")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(AdminCommandInk.tertiary)
                    Text(barcode)
                        .font(AdminType.caption.monospaced())
                        .foregroundStyle(AdminSurface.secondaryText)
                        .lineLimit(1)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
                .background(AdminSurface.control.opacity(0.7), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .environment(\.layoutDirection, .leftToRight)
            }
        }
        .font(AdminType.caption)
    }

    private var priceReadout: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: sellingPrice != nil
                 ? "\u{2066}\(formattedPrice.normalizedEnglishDigits)\u{2069}"
                 : formattedPrice)
                .font(sellingPrice != nil ? AdminType.title2 : AdminType.footnoteBold)
                .foregroundStyle(sellingPrice != nil ? AdminSurface.primary : AdminSurface.secondaryText)
                .monospacedDigit()
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            if hasDiscount {
                Text(verbatim: "\u{2066}\(PetAccessory.formatCurrency(item.price).normalizedEnglishDigits)\u{2069}")
                    .font(AdminType.caption)
                    .strikethrough()
                    .foregroundStyle(AdminSurface.secondaryText)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let wholesale = item.wholesalePrice, wholesale.doubleValue > 0 {
                supportingPrice(Language.get("Wholesale_Short", alter: nil), value: wholesale)
                if let price = sellingPrice?.doubleValue, price.isFinite, price > wholesale.doubleValue {
                    let margin = Int(round((price - wholesale.doubleValue) / price * 100))
                    Text(String(format: Language.get("InventoryCell_WholesaleMargin", alter: nil), margin.englishDigits))
                        .font(AdminType.caption)
                        .foregroundStyle(AdminSurface.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func supportingPrice(_ label: String, value: NSNumber) -> some View {
        Text(verbatim: "\(label) \u{2066}\(PetAccessory.formatCurrency(value).normalizedEnglishDigits)\u{2069}")
            .font(AdminType.caption)
            .foregroundStyle(AdminSurface.secondaryText)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var operationalPanel: some View {
        VStack(alignment: .leading, spacing: AdminSpacing.sm) {
            if dynamicTypeSize.isAccessibilitySize {
                availabilityReadout
                operationControls
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: AdminSpacing.md) {
                        availabilityReadout.fixedSize(horizontal: true, vertical: false)
                        Rectangle()
                            .fill(AdminSurface.borderSubtle)
                            .frame(width: AdminStroke.hairline, height: 32)
                            .accessibilityHidden(true)
                        operationControls
                            .fixedSize(horizontal: true, vertical: false)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    VStack(alignment: .leading, spacing: AdminSpacing.sm) {
                        availabilityReadout
                        operationControls
                    }
                }
            }

            if let caption = stockState.caption {
                Label(caption, systemImage: stockState == .unconfirmed ? "wifi.exclamationmark" : "info.circle")
                    .font(AdminType.caption)
                    .foregroundStyle(AdminSurface.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !canManageStock || isInactive {
                Label(
                    !canManageStock ? Language.get("InventoryCell_ReadOnly", alter: nil) : Language.get("InventoryCell_Inactive", alter: nil),
                    systemImage: !canManageStock ? "lock" : "pause.circle"
                )
                .font(AdminType.caption)
                .foregroundStyle(AdminSurface.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            }
            if tracksLots && onManageLots == nil {
                Label(trackingTitle, systemImage: "shippingbox")
                    .font(AdminType.caption)
                    .foregroundStyle(AdminSurface.secondaryText)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(AdminSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AdminSurface.control)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(AdminSurface.borderSubtle)
                .frame(height: AdminStroke.hairline)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private var availabilityReadout: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(HStackLayout(alignment: .center, spacing: AdminSpacing.md))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: AdminSpacing.xxs))
        return layout {
            Text(verbatim: quantity.map { $0.englishDigits } ?? "—")
                .font(AdminType.title2)
                .monospacedDigit()
                .foregroundStyle(AdminSurface.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .modifier(PPInventoryCellCountTransition(value: quantity, isConfirmed: stockState == .ready))
            HStack(alignment: .firstTextBaseline, spacing: AdminSpacing.xs) {
                Image(systemName: statusSymbol)
                    .foregroundStyle(statusColor)
                    .accessibilityHidden(true)
                Text(statusTitle)
                    .foregroundStyle(AdminSurface.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(AdminType.caption)
        }
        .padding(.horizontal, AdminSpacing.xs)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(statusTitle)
        .accessibilityValue(quantity.map { $0.englishDigits } ?? Language.get("InventoryCell_Missing", alter: nil))
    }

    private var operationControls: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: AdminSpacing.sm))
            : AnyLayout(HStackLayout(alignment: .center, spacing: AdminSpacing.sm))
        return layout {
            if item.isLivePet || tracksUnits {
                detailAction
            } else if tracksLots {
                if let action = onManageLots {
                    lotAction(action: action, compact: false)
                }
            } else if canManageStock {
                quantityControl
            }

            if !tracksLots, !tracksUnits, !item.isLivePet, canManageStock,
               (item.isFood || item.isPetMedicine), let action = onManageLots {
                lotAction(action: action, compact: true)
            }
            Button(action: onMore) {
                Group {
                    if dynamicTypeSize.isAccessibilitySize {
                        Label(Language.get("MoreActions", alter: nil), systemImage: "ellipsis")
                            .font(AdminType.footnoteBold)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, minHeight: AdminTouchTarget.minimum, alignment: .leading)
                            .padding(.horizontal, AdminSpacing.md)
                    } else {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 18, weight: .semibold))
                            .frame(width: AdminTouchTarget.comfortable, height: AdminTouchTarget.comfortable)
                    }
                }
                .foregroundStyle(AdminSurface.primaryText)
                .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous)
                        .strokeBorder(AdminSurface.borderSubtle, lineWidth: AdminStroke.hairline)
                }
                .contentShape(RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous))
            }
            .buttonStyle(CatalogPressStyle())
            .accessibilityLabel(Language.get("MoreActions", alter: nil))
            .accessibilityIdentifier("inventory.product.actions.\(item.accessoryID)")
        }
    }

    private var quantityControl: some View {
        HStack(spacing: 0) {
            adjustmentButton(symbol: "minus", delta: -1, key: "InventoryCell_Decrease")
                .disabled(!canAdjust || (quantity ?? 0) <= 0)
            Button(action: presentQuantityPad) {
                HStack(spacing: AdminSpacing.xs) {
                    if stockState.isBusy {
                        ProgressView().tint(AdminSurface.primary)
                    } else {
                        Image(systemName: "pencil")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(canAdjust ? AdminSurface.primary : AdminSurface.secondaryText)
                    }
                    if dynamicTypeSize.isAccessibilitySize {
                        Text(Language.get("EditQuantity", alter: nil))
                            .font(AdminType.footnoteBold)
                            .foregroundStyle(canAdjust ? AdminSurface.primary : AdminSurface.secondaryText)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .environment(\.layoutDirection, layoutDirection)
                .frame(minWidth: AdminTouchTarget.comfortable, minHeight: AdminTouchTarget.comfortable)
                .contentShape(Rectangle())
            }
            .buttonStyle(CatalogPressStyle())
            .disabled(!canAdjust)
            .accessibilityLabel(Language.get("EditQuantity", alter: nil))
            .accessibilityValue(quantity.map { $0.englishDigits } ?? "")
            .accessibilityHint(Language.get("InventoryCell_QuantityHint", alter: nil))
            .accessibilityIdentifier(medicinePrice != nil ? "pro.pharmacy.balance." + item.accessoryID : "inventory.product.quantity." + item.accessoryID)
            adjustmentButton(symbol: "plus", delta: 1, key: "InventoryCell_Increase")
                .disabled(!canIncrease)
        }
        // Arithmetic order is stable; the containing panel follows the app language.
        .environment(\.layoutDirection, .leftToRight)
        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous).strokeBorder(AdminSurface.borderSubtle, lineWidth: AdminStroke.hairline))
    }

    private func adjustmentButton(symbol: String, delta: Int, key: String) -> some View {
        Button {
            guard canAdjust, delta > 0 || (quantity ?? 0) > 0 else { return }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onAdjustQuantity(delta)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(canAdjust && (delta > 0 ? canIncrease : (quantity ?? 0) > 0) ? AdminSurface.primaryText : AdminSurface.secondaryText.opacity(0.4))
                .frame(width: AdminTouchTarget.comfortable, height: AdminTouchTarget.comfortable)
                .contentShape(Rectangle())
        }
        .buttonStyle(CatalogPressStyle())
        .accessibilityLabel(Language.get(key, alter: nil))
        .accessibilityIdentifier("inventory.product.\(symbol).\(item.accessoryID)")
    }

    private var detailAction: some View {
        Button(action: onTap) {
            railActionLabel(
                item.isLivePet && tracksUnits
                    ? Language.get("InventoryCell_AnimalRecords", alter: nil)
                    : Language.get("ViewDetails", alter: nil),
                systemImage: item.isLivePet ? "pawprint" : "tag"
            )
        }
        .buttonStyle(CatalogPressStyle())
    }

    private func lotAction(action: @escaping () -> Void, compact: Bool) -> some View {
        Button(action: action) {
            Group {
                if compact {
                    Image(systemName: "shippingbox")
                        .font(.system(size: 17, weight: .medium))
                        .frame(width: AdminTouchTarget.comfortable, height: AdminTouchTarget.comfortable)
                        .foregroundStyle(AdminSurface.primary)
                        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous))
                } else {
                    railActionLabel(Language.get("InventoryCell_Lots", alter: nil), systemImage: "shippingbox")
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(CatalogPressStyle())
        .accessibilityLabel(Language.get("Manage_Lots", alter: nil))
        .accessibilityIdentifier((medicinePrice != nil ? "pro.pharmacy.lots." : "pro.market.row.lots.") + item.accessoryID)
    }

    private func railActionLabel(_ title: String, systemImage: String) -> some View {
        HStack(spacing: AdminSpacing.sm) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .medium))
                .accessibilityHidden(true)
            Text(title)
                .font(AdminType.footnoteBold)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
            Image(systemName: "chevron.forward")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(AdminSurface.secondaryText)
                .accessibilityHidden(true)
        }
        .foregroundStyle(AdminSurface.primary)
        .padding(.horizontal, AdminSpacing.md)
        .padding(.vertical, AdminSpacing.sm)
        .frame(maxWidth: .infinity, minHeight: AdminTouchTarget.comfortable, alignment: .leading)
        .background(AdminSurface.surface, in: RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous)
                .strokeBorder(AdminSurface.borderSubtle, lineWidth: AdminStroke.hairline)
        }
        .contentShape(RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous))
    }

    // MARK: - Selected family member

    private var colour: PPAccessoryVariantColor? {
        item.variantColorDictionary.flatMap { PPAccessoryVariantColor(dictionary: $0) }
    }

    private var editTreatment: (fill: Color, ink: Color, border: Color) {
        let standard = (AdminSurface.primary.opacity(0.09), AdminSurface.primary, Color.clear)
        guard item.pos_hasRealColor, let colour,
              PPAccessoryVariantColor.isValidHex(colour.hex) else { return standard }

        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard colour.uiColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha),
              alpha >= 0.95 else { return standard }

        // Compare black/white text against the actual opaque sRGB variant fill.
        // Semantic label colors would invert independently in dark appearance.
        func linear(_ channel: CGFloat) -> Double {
            let value = Double(channel)
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        let blackContrast = (luminance + 0.05) / 0.05
        let whiteContrast = 1.05 / (luminance + 0.05)
        return (
            Color(uiColor: colour.uiColor),
            blackContrast >= whiteContrast ? Color.black : Color.white,
            AdminSurface.primaryText.opacity(0.24)
        )
    }

    private var variantTitle: String {
        if let title = item.resolvedOptionDisplayTitle { return title }
        let name = item.pos_variantDisplayName
        if !name.isEmpty && name != item.accessoryID { return name }
        if let colour, !colour.localizedName.isEmpty { return colour.localizedName }
        if let sku = item.sku?.trimmingCharacters(in: .whitespacesAndNewlines), !sku.isEmpty { return sku }
        return item.accessoryID
    }

    private var formattedPrice: String {
        medicinePrice ?? sellingPrice.map { PetAccessory.formatCurrency($0) }
            ?? Language.get("Inventory_Price_Unavailable", alter: nil)
    }

    private var statusColor: Color {
        if isInactive || salesPaused { return AdminCommandInk.secondary }
        guard stockState == .ready, let quantity else { return AdminCommandInk.secondary }
        if quantity <= 0 { return AdminSurface.crimson }
        if quantity <= 3 { return AdminSurface.amber }
        return AdminSurface.emerald
    }

    private var statusTitle: String {
        if let caption = stockState.caption { return caption }
        if salesPaused { return Language.get("PharmacyAdmin_SalesPaused", alter: nil) }
        if item.isArchived { return Language.get("Variant_State_Archived", alter: nil) }
        if isInactive { return Language.get("Inventory_Family_InactiveOption", alter: nil) }
        guard let quantity else { return Language.get("InventoryCell_Available", alter: nil) }
        if quantity <= 0 { return Language.get("OutOfStock", alter: nil) }
        if quantity <= 3 { return Language.get("InventoryCell_Low", alter: nil) }
        return Language.get("InventoryCell_Available", alter: nil)
    }

    private var statusSymbol: String {
        switch stockState {
        case .ready:
            if isInactive || salesPaused { return item.isArchived ? "archivebox" : "pause.circle" }
            guard let quantity else { return "clock" }
            if isChild {
                return quantity <= 0 ? "minus.circle.fill" : (quantity <= 3 ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
            }
            return quantity <= 0 ? "minus.circle" : (quantity <= 3 ? "exclamationmark.circle" : "checkmark.circle")
        case .pending: return "clock.badge.checkmark"
        case .loading: return "arrow.triangle.2.circlepath"
        case .selectBranch: return "building.2"
        case .unconfirmed, .missing: return "exclamationmark.circle"
        }
    }

    private var accessibilitySummary: String {
        var parts = [variantTitle, formattedPrice, statusTitle]
        if let quantity, stockState == .ready {
            parts.append(String(
                format: Language.get("Variant_State_AvailableCount", alter: nil),
                NSNumber(value: quantity)
            ))
        }
        if item.isDefaultVariant {
            parts.append(Language.get("Inventory_Family_DefaultOption", alter: nil))
        }
        return parts.joined(separator: ", ")
    }

    private var optionInspector: some View {
        VStack(alignment: .leading, spacing: AdminSpacing.base) {
            Button(action: onTap) {
                HStack(alignment: .top, spacing: AdminSpacing.md) {
                    variantMark

                    VStack(alignment: .leading, spacing: AdminSpacing.xs) {
                        Text(Language.get("Inventory_Family_SelectedOption", alter: nil))
                            .font(AdminType.caption)
                            .foregroundStyle(AdminCommandInk.secondary)

                        Text(variantTitle)
                            .font(AdminType.title3Bold)
                            .foregroundStyle(AdminSurface.primaryText)
                            .fixedSize(horizontal: false, vertical: true)

                        if item.isDefaultVariant {
                            Label(Language.get("Inventory_Family_DefaultOption", alter: nil),
                                  systemImage: "star.fill")
                                .font(AdminType.caption)
                                .foregroundStyle(AdminCommandInk.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Image(systemName: "chevron.forward")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AdminCommandInk.tertiary)
                        .frame(width: 20, height: AdminTouchTarget.minimum)
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, minHeight: AdminTouchTarget.minimum, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(CatalogPressStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilitySummary)
            .accessibilityHint(Language.get("InventoryCell_OpenHint", alter: nil))
            .accessibilityIdentifier("inventory.family.selected.open")

            identifiers

            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: AdminSpacing.base) {
                    priceMetric
                    quantityMetric
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: AdminSpacing.lg) {
                        priceMetric.fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 0)
                        quantityMetric.fixedSize(horizontal: true, vertical: false)
                    }
                    VStack(alignment: .leading, spacing: AdminSpacing.base) {
                        priceMetric
                        quantityMetric
                    }
                }
            }

            if stockState != .ready || (quantity ?? 0) <= 3 || isInactive || salesPaused {
                statusNotice
            }

            if tracksLots, let onManageLots { lotAction(action: onManageLots, compact: false) }
            secondaryActions
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AdminSpacing.base)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("inventory.family.selected")
    }

    private var variantMark: some View {
        ZStack {
            Circle().fill(AdminSurface.control)
            if item.pos_hasRealColor, let colour {
                Circle()
                    .fill(Color(uiColor: colour.uiColor))
                    .overlay {
                        Circle().strokeBorder(AdminSurface.primaryText.opacity(0.24), lineWidth: 1)
                    }
                    .padding(7)
            } else {
                Image(systemName: item.pos_variantDimension.sfSymbolName)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(AdminSurface.primary)
            }
        }
        .frame(width: AdminTouchTarget.comfortable, height: AdminTouchTarget.comfortable)
        .accessibilityHidden(true)
    }

    private var identifiers: some View {
        VStack(alignment: .leading, spacing: AdminSpacing.xs) {
            if let sku = item.sku?.trimmingCharacters(in: .whitespacesAndNewlines), !sku.isEmpty {
                identifierRow(Language.get("CatalogIntake_ReviewSKU", alter: nil), value: sku)
            }
            if let barcode = item.barcode?.trimmingCharacters(in: .whitespacesAndNewlines), !barcode.isEmpty {
                identifierRow(Language.get("CatalogIntake_ReviewBarcode", alter: nil), value: barcode)
            }
            ForEach(medicineFacts, id: \.self) { fact in
                Text(fact).font(AdminType.caption).foregroundStyle(AdminCommandInk.secondary)
            }
            if !branchName.isEmpty {
                Label(branchName, systemImage: "building.2")
                    .font(AdminType.caption)
                    .foregroundStyle(AdminCommandInk.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func identifierRow(_ label: String, value: String) -> some View {
        // The label follows the app's reading direction. Only the code is LTR;
        // putting that override on the entire row would reverse Arabic alignment.
        VStack(alignment: .leading, spacing: AdminSpacing.xxs) {
            if dynamicTypeSize.isAccessibilitySize {
                Text(label).font(AdminType.caption)
                identifierValue(value)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: AdminSpacing.sm) {
                    Text(label).font(AdminType.caption)
                    identifierValue(value)
                }
            }
        }
        .foregroundStyle(AdminCommandInk.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value)
    }

    private func identifierValue(_ value: String) -> some View {
        Text(verbatim: value)
            .font(AdminType.caption.monospaced())
            .fixedSize(horizontal: false, vertical: true)
            .environment(\.layoutDirection, .leftToRight)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var priceMetric: some View {
        VStack(alignment: .leading, spacing: AdminSpacing.xs) {
            Text(Language.get("SellingPriceTitle", alter: nil))
                .font(AdminType.caption)
                .foregroundStyle(AdminCommandInk.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if sellingPrice != nil {
                Text(formattedPrice.normalizedEnglishDigits)
                    .font(Font.custom("Beiruti-Bold", size: 28, relativeTo: .title2))
                    .foregroundStyle(AdminSurface.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .environment(\.layoutDirection, .leftToRight)
                    .frame(minHeight: AdminTouchTarget.minimum, alignment: .leading)
            } else {
                Text(formattedPrice)
                    .font(AdminType.callout)
                    .foregroundStyle(AdminCommandInk.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: AdminTouchTarget.minimum, alignment: .leading)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var quantityMetric: some View {
        VStack(alignment: .leading, spacing: AdminSpacing.xs) {
            Text(Language.get("InventoryCell_Available", alter: nil))
                .font(AdminType.caption)
                .foregroundStyle(AdminCommandInk.secondary)
                .fixedSize(horizontal: false, vertical: true)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: AdminSpacing.xs) {
                    decreaseQuantity
                    quantityValue.fixedSize(horizontal: true, vertical: false)
                    increaseQuantity
                }
                VStack(alignment: .leading, spacing: AdminSpacing.xs) {
                    quantityValue
                    HStack(spacing: AdminSpacing.sm) {
                        decreaseQuantity
                        increaseQuantity
                    }
                }
            }
        }
    }

    private var quantityValue: some View {
        Button(action: presentQuantityPad) {
            // A missing/loading branch projection is not a confirmed zero.
            Text(stockState == .ready ? (quantity?.englishDigits ?? "—") : "—")
                .font(Font.custom("Beiruti-Bold", size: 28, relativeTo: .title2))
                .monospacedDigit()
                .foregroundStyle(stockState == .ready ? AdminSurface.primaryText : AdminCommandInk.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minWidth: AdminTouchTarget.minimum, minHeight: AdminTouchTarget.minimum)
                .contentShape(Rectangle())
        }
        .buttonStyle(CatalogPressStyle())
        .disabled(!canAdjust)
        .accessibilityLabel(Language.get("EditQuantity", alter: nil))
        .accessibilityValue(stockState == .ready ? (quantity?.englishDigits ?? statusTitle) : statusTitle)
        .accessibilityHint(Language.get("InventoryCell_QuantityHint", alter: nil))
        .accessibilityIdentifier("inventory.family.selected.quantity")
    }

    private var decreaseQuantity: some View {
        quantityButton(
            systemImage: "minus",
            label: Language.get("InventoryCell_Decrease", alter: nil),
            enabled: canAdjust && (quantity ?? 0) > 0,
            delta: -1
        )
    }

    private var increaseQuantity: some View {
        quantityButton(
            systemImage: "plus",
            label: Language.get("InventoryCell_Increase", alter: nil),
            enabled: canIncrease,
            delta: 1
        )
    }

    private var statusNotice: some View {
        HStack(alignment: .top, spacing: AdminSpacing.sm) {
            if stockState.isBusy {
                ProgressView().tint(statusColor)
            } else {
                Image(systemName: statusSymbol)
                    .font(.system(size: 14, weight: .semibold))
                    .accessibilityHidden(true)
            }
            Text(statusTitle)
                .font(AdminType.footnote)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(statusColor)
        .padding(AdminSpacing.md)
        .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: AdminRadius.medium))
        .accessibilityElement(children: .combine)
    }

    private var secondaryActions: some View {
        let treatment = editTreatment
        return HStack(spacing: AdminSpacing.sm) {
            Button(action: onEdit) {
                Label(Language.get("Edit", alter: nil), systemImage: "pencil")
                    .font(AdminType.footnoteBold)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: AdminTouchTarget.minimum)
                    .padding(.horizontal, AdminSpacing.md)
                    .background(treatment.fill,
                                in: RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous)
                            .strokeBorder(treatment.border, lineWidth: AdminStroke.thin)
                    }
                    .contentShape(RoundedRectangle(cornerRadius: AdminRadius.medium))
            }
            .buttonStyle(CatalogPressStyle())
            .foregroundStyle(treatment.ink)
            .disabled(!canManageStock)
            .opacity(canManageStock ? 1 : 0.45)

            Button(action: onMore) {
                Image(systemName: "ellipsis")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(AdminSurface.primaryText)
                    .frame(width: AdminTouchTarget.minimum, height: AdminTouchTarget.minimum)
                    .background(AdminSurface.control,
                                in: RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: AdminRadius.medium))
            }
            .buttonStyle(CatalogPressStyle())
            .accessibilityLabel(Language.get("MoreActions", alter: nil))
        }
    }

    private func quantityButton(systemImage: String, label: String, enabled: Bool, delta: Int) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onAdjustQuantity(delta)
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(enabled ? AdminSurface.primaryText : AdminCommandInk.tertiary)
                .frame(width: AdminTouchTarget.minimum, height: AdminTouchTarget.minimum)
                .background(AdminSurface.control,
                            in: RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: AdminRadius.medium))
        }
        .buttonStyle(CatalogPressStyle())
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

// MARK: - Inventory product cells

/// A cell receives the screen's existing projection; it never starts a listener
/// or invents availability from an image, a health label, or a catalog total.
private enum PPInventoryCellStockState: Equatable {
    case ready, selectBranch, loading, unconfirmed, missing, pending

    var caption: String? {
        switch self {
        case .ready: return nil
        case .selectBranch: return Language.get("InventoryCell_SelectBranch", alter: nil)
        case .loading: return Language.get("InventoryCell_Loading", alter: nil)
        case .unconfirmed: return Language.get("InventoryCell_Unconfirmed", alter: nil)
        case .missing: return Language.get("InventoryCell_Missing", alter: nil)
        case .pending: return Language.get("Inventory_AdjustmentPending", alter: nil)
        }
    }

    var isBusy: Bool { self == .loading || self == .pending }
}

@available(iOS 16.0, *)
private struct PPInventoryCellCountTransition: ViewModifier {
    let value: Int?
    let isConfirmed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 17.0, *), !reduceMotion, isConfirmed {
            content.contentTransition(.numericText())
                .animation(.easeOut(duration: 0.18), value: value)
        } else {
            content
        }
    }
}

/// Content-sized metadata wraps as a unit, including at accessibility sizes.
/// Placement is logical-leading in both languages; identifiers keep their own
/// semantic direction inside each subview.
@available(iOS 16.0, *)
private struct PPInventoryMetadataLayout: Layout {
    let spacing: CGFloat
    let lineSpacing: CGFloat
    let direction: LayoutDirection

    private func frames(width: CGFloat, subviews: Subviews) -> [CGRect] {
        guard !subviews.isEmpty else { return [] }
        let maxLineWidth = width > 0 ? width : .greatestFiniteMagnitude
        var result: [CGRect] = []
        result.reserveCapacity(subviews.count)
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let ideal = subview.sizeThatFits(.unspecified)
            let proposedWidth = min(ceil(ideal.width), maxLineWidth)
            let measured = subview.sizeThatFits(ProposedViewSize(width: proposedWidth, height: nil))
            let size = CGSize(
                width: min(ceil(measured.width), maxLineWidth),
                height: ceil(measured.height)
            )
            if x > 0 && x + size.width > maxLineWidth {
                x = 0
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            result.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return result
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let idealWidth = subviews.reduce(CGFloat.zero) { $0 + ceil($1.sizeThatFits(.unspecified).width) }
            + CGFloat(max(0, subviews.count - 1)) * spacing
        let finiteWidth = proposal.width.flatMap { ($0.isFinite && $0 > 0) ? $0 : nil }
        let width = finiteWidth ?? idealWidth
        let frames = frames(width: width, subviews: subviews)
        let maxX = frames.map(\.maxX).max() ?? 0
        let maxY = frames.map(\.maxY).max() ?? 0
        return CGSize(width: finiteWidth ?? maxX, height: maxY)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty, bounds.width > 0 else { return }
        for (index, frame) in frames(width: bounds.width, subviews: subviews).enumerated() {
            let x = direction == .rightToLeft ? bounds.maxX - frame.maxX : bounds.minX + frame.minX
            subviews[index].place(
                at: CGPoint(x: x, y: bounds.minY + frame.minY), anchor: .topLeading,
                proposal: ProposedViewSize(width: frame.width, height: frame.height)
            )
        }
    }
}

private struct CatalogPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1.0)
            .opacity(configuration.isPressed ? 0.85 : 1.0)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: configuration.isPressed)
    }
}


// MARK: - Pharmacy table adapter

/// A reused table cell carries only the currently displayed medicines. Keep the
/// original objects for the controller's identity and branch checks, and retain
/// the displayed revision separately so a later edit cannot retarget a tap.
@MainActor
@objc(PPPharmacyInventoryEntry)
public final class PPPharmacyInventoryEntry: NSObject {
    @objc public let medicine: PPVetMedicineModel
    @objc public let revision: Int
    @objc public let quantity: Int
    private let product: PetAccessory
    private let formattedPrice: String
    private let groupName: String
    private let facts: [String]
    private let canManageOptions: Bool

    @objc(initWithMedicine:price:group:facts:canManageOptions:)
    public init(medicine: PPVetMedicineModel, price: String, group: String, facts: [String], canManageOptions: Bool) {
        self.medicine = medicine
        revision = medicine.revision
        quantity = medicine.stockQuantity
        product = medicine.asPetAccessory()
        formattedPrice = price
        groupName = group
        self.facts = facts
        self.canManageOptions = canManageOptions
        super.init()
        product.isDisabled = medicine.isDisabled
    }

    private func card(branch: String, child: Bool, perform: @escaping (PPPharmacyInventoryEntry, PPProInventoryAction) -> Void) -> some View {
        PPProviderInventoryCard(
            item: product, sellingPrice: product.price.doubleValue > 0 ? product.price : nil,
            branchName: branch, isChild: child, canManageStock: !medicine.isDisabled, isBusy: false,
            canManageOptions: canManageOptions, supportsLots: true,
            isListed: medicine.isPublished && !medicine.isDisabled && (!product.belongsToVariantFamily || product.isDefaultVariant),
            perform: { action in perform(self, action) },
            groupName: groupName, medicineFacts: facts,
            salesPaused: medicine.stockPaused, medicinePrice: formattedPrice, trackedMedicine: medicine.usesTrackedStock
        )
    }

    @objc(presentQuantityFrom:title:onCommit:)
    public func presentQuantity(from presenter: UIViewController, title: String, onCommit: @escaping (Int) -> Void) {
        guard presenter.presentedViewController == nil, !medicine.usesTrackedStock,
              !medicine.isDisabled, medicine.pharmacyScopeIsCurrent,
              (0...PPProviderInventoryQuantityPad.limit).contains(quantity) else { return }
        // The pad lives on the controller, independent of a reusable table cell.
        // Handle a commit only after this exact presentation has been dismissed.
        let host = UIHostingController(rootView: AnyView(EmptyView()))
        host.rootView = AnyView(PPProviderInventoryQuantityPad(
            title: title, imageURL: PetAccessory.firstImageURL(for: product), sku: product.sku, quantity: quantity
        ) { [weak host] value in
            guard let host, host.presentingViewController != nil else { return }
            host.dismiss(animated: true) { onCommit(value) }
        }.environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight))
        host.modalPresentationStyle = .pageSheet
        host.sheetPresentationController?.detents = [
            .custom { min($0.maximumDetentValue, PPProviderInventoryQuantityPad.height) }, .large()
        ]
        presenter.present(host, animated: true)
    }

    @objc(configureCell:entries:branch:selectedID:onSelection:perform:)
    public static func configure(cell: UITableViewCell, entries: [PPPharmacyInventoryEntry], branch: String,
                                 selectedID: String?, onSelection: @escaping (String?) -> Void,
                                 perform: @escaping (PPPharmacyInventoryEntry, PPProInventoryAction) -> Void) {
        guard let first = entries.first else { cell.contentConfiguration = nil; return }
        let byID = Dictionary(entries.map { ($0.product.accessoryID, $0) }, uniquingKeysWith: { original, _ in original })
        cell.contentConfiguration = UIHostingConfiguration {
            Group {
                if entries.count > 1 {
                    PPProviderInventoryFamily(
                        members: entries.map(\.product), selection: selectedID,
                        retailPrice: { $0.price.doubleValue > 0 ? $0.price.doubleValue : nil },
                        onSelection: onSelection
                    ) { product in
                        if let entry = byID[product.accessoryID] {
                            entry.card(branch: branch, child: true, perform: perform)
                        }
                    }
                } else {
                    first.card(branch: branch, child: false, perform: perform)
                }
            }
            .id(ObjectIdentifier(first))
            .padding(.horizontal, AdminSpacing.base)
            .padding(.vertical, AdminSpacing.md / 2)
            .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
        }.margins(.all, 0)
    }
}
