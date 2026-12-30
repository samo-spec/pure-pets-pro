//
//  PPInventoryFamilyGrouping.swift
//  PurePetsPro
//
//  Collapses the provider marketplace inventory list so logical product families
//  appear as unified, category-defining cards with options swatches, size pills,
//  aggregated stock, and price ranges, with expandable sub-variant inspectors.
//

import Foundation
import UIKit
import SwiftUI

@objc public final class PPProviderMarketDisplayGroup: NSObject {
    @objc public let isFamily: Bool
    @objc public let familyId: String?
    @objc public let singleItem: PPProviderMarketItem?
    @objc public let members: [PPProviderMarketItem]
    @objc public var isExpanded: Bool = false

    @objc public init(single item: PPProviderMarketItem) {
        self.isFamily = false
        self.familyId = nil
        self.singleItem = item
        self.members = [item]
        super.init()
    }

    @objc public init(familyId: String, members: [PPProviderMarketItem]) {
        self.isFamily = true
        self.familyId = familyId
        self.singleItem = nil
        self.members = members
        super.init()
    }

    // MARK: - Computed Properties for UI

    @objc public var defaultMember: PPProviderMarketItem {
        members.first { $0.isDefaultVariant } ?? members.first ?? PPProviderMarketItem()
    }

    @objc public var activeMembers: [PPProviderMarketItem] {
        members.filter { !$0.isArchived }
    }

    @objc public var totalStock: Int {
        activeMembers.reduce(0) { $0 + max(0, $1.quantity) }
    }

    @objc public var hasLowStock: Bool {
        activeMembers.contains { $0.quantity > 0 && $0.quantity <= 5 }
    }

    @objc public var hasOutOfStock: Bool {
        activeMembers.contains { $0.noStock || $0.quantity <= 0 }
    }

    @objc public var priceRangeString: String {
        let prices = activeMembers.map { $0.finalPrice > 0 ? $0.finalPrice : $0.price }.filter { $0 > 0 }.sorted()
        guard let minPrice = prices.first, let maxPrice = prices.last else {
            let p = defaultMember.finalPrice > 0 ? defaultMember.finalPrice : defaultMember.price
            return String(format: "%.0f QAR", p)
        }
        if abs(maxPrice - minPrice) < 0.01 {
            return String(format: "%.0f QAR", minPrice)
        }
        return String(format: "%.0f – %.0f QAR", minPrice, maxPrice)
    }

    @objc public var optionsBadgeString: String {
        guard isFamily else { return "" }
        let count = activeMembers.count
        var badges: [String] = []

        // Colors count
        let uniqueColors = Set(activeMembers.compactMap {
            let hex = $0.pos_variantColorHex.trimmingCharacters(in: .whitespacesAndNewlines)
            return ($0.pos_hasRealColor && !hex.isEmpty) ? hex : nil
        }).count
        if uniqueColors > 1 {
            badges.append(String(format: Language.get("Variant_Badge_Colors_Format", alter: "%ld ألوان"), uniqueColors))
        }

        // Total variants count
        badges.append(String(format: Language.get("Variant_Badge_Variants_Format", alter: "%ld خياراً"), count))
        return badges.joined(separator: " • ")
    }

    @objc public var swatchesHexes: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for m in activeMembers {
            let hex = m.pos_variantColorHex.trimmingCharacters(in: .whitespacesAndNewlines)
            if !hex.isEmpty && m.pos_hasRealColor && seen.insert(hex).inserted {
                result.append(hex)
            }
        }
        return result
    }

    @objc public var sizePillsTexts: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for m in activeMembers {
            let label = m.pos_variantOptionLabel.trimmingCharacters(in: .whitespacesAndNewlines)
            if !label.isEmpty && seen.insert(label).inserted {
                result.append(label)
            }
        }
        return result
    }

    // MARK: - Grouping Engine

    @objc public static func groupedItems(_ items: [PPProviderMarketItem]) -> [PPProviderMarketDisplayGroup] {
        var order: [String] = []
        var byFamily: [String: [PPProviderMarketItem]] = [:]
        var singles: [String: PPProviderMarketItem] = [:]

        for item in items {
            let familyId = (item.productFamilyId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if familyId.isEmpty {
                let key = "item:\(item.itemID.isEmpty ? UUID().uuidString : item.itemID)"
                order.append(key)
                singles[key] = item
            } else {
                let key = "family:\(familyId)"
                if byFamily[familyId] == nil {
                    order.append(key)
                    byFamily[familyId] = []
                }
                byFamily[familyId]?.append(item)
            }
        }

        return order.compactMap { key in
            if let item = singles[key] {
                return PPProviderMarketDisplayGroup(single: item)
            }
            let familyId = String(key.dropFirst("family:".count))
            guard let members = byFamily[familyId], !members.isEmpty else { return nil }
            if members.count == 1 {
                return PPProviderMarketDisplayGroup(single: members[0])
            }
            let sorted = members.sorted { lhs, rhs in
                lhs.variantSortOrder == rhs.variantSortOrder
                    ? lhs.itemID < rhs.itemID
                    : lhs.variantSortOrder < rhs.variantSortOrder
            }
            return PPProviderMarketDisplayGroup(familyId: familyId, members: sorted)
        }
    }
}


// MARK: - Admin inventory family and selected option

/// The controllers remember selection across cell reuse. SwiftUI owns the disclosure
/// animation and keeps one exact SKU inspector alive below the option shelf.
struct PPProviderInventoryFamily<Inspector: View>: View {
    let members: [PetAccessory]
    let retailPrice: (PetAccessory) -> Double?
    let onSelection: (String?) -> Void
    let inspector: (PetAccessory) -> Inspector
    @State private var selection: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(members: [PetAccessory], selection: String?, retailPrice: @escaping (PetAccessory) -> Double?,
         onSelection: @escaping (String?) -> Void, @ViewBuilder inspector: @escaping (PetAccessory) -> Inspector) {
        self.members = members
        self.retailPrice = retailPrice
        self.onSelection = onSelection
        self.inspector = inspector
        _selection = State(initialValue: selection)
    }

    var body: some View {
        if let fallback = members.first(where: { $0.isDefaultVariant }) ?? members.first {
            let selected = members.first { $0.accessoryID == selection } ?? fallback
            let isExpanded = selection != nil
            let selectedAccentColor: Color = {
                guard selected.pos_hasRealColor, let colour = selected.pos_variantColor else { return AdminSurface.primary }
                return colour.requiresContrastBorder ? AdminSurface.primaryText.opacity(0.85) : Color(uiColor: colour.uiColor)
            }()

            VStack(alignment: .leading, spacing: 0) {
                PPInventoryFamilyRow(
                    members: members,
                    isExpanded: Binding(
                        get: { selection != nil },
                        set: { selection = $0 ? (selection ?? fallback.accessoryID) : nil }
                    ),
                    selectedProductId: Binding(get: { selection ?? "" }, set: { selection = $0 }),
                    availability: { member in
                        let valid = (0...PPProviderInventoryQuantityPad.limit).contains(member.quantity)
                        return PPInventoryFamilyStockSnapshot(
                            quantity: valid ? member.quantity : nil,
                            caption: valid ? nil : Language.get("InventoryCell_Unconfirmed", alter: nil)
                        )
                    },
                    retailPrice: retailPrice,
                    lowStockThreshold: 3
                )

                // One product family unfolds into one exact-option workspace.
                // Changing the rail selection swaps this child in place rather
                // than stacking full duplicate product cards down the list.
                if isExpanded {
                    Rectangle()
                        .fill(AdminSurface.hairline)
                        .frame(height: AdminStroke.hairline)
                        .padding(.horizontal, AdminSpacing.base)
                        .accessibilityHidden(true)

                    inspector(selected)
                        // Retain the live control tree while changing member.
                        // An outgoing inspector must never remain tappable
                        // during an identity transition with old closures.
                        .transition(.opacity)
                }
            }
            .padding(.leading, isExpanded ? AdminSpacing.md : 0)
            .background {
                if isExpanded {
                    RoundedRectangle(cornerRadius: AdminRadius.large, style: .continuous)
                        .fill(AdminSurface.surface)
                        .shadow(color: .black.opacity(0.04), radius: 12, y: 4)
                }
            }
            .overlay {
                if isExpanded {
                    RoundedRectangle(cornerRadius: AdminRadius.large, style: .continuous)
                        .strokeBorder(AdminSurface.borderSubtle, lineWidth: AdminStroke.thin)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .leading) {
                if isExpanded {
                    FamilyExpandedAccentSpineView(color: selectedAccentColor)
                        .padding(.leading, AdminSpacing.xs)
                        .padding(.vertical, AdminSpacing.lg)
                        .transition(.opacity)
                }
            }
            .animation(
                AdminAnimation.motion(AdminAnimation.fast, reduceMotion: reduceMotion),
                value: selectedAccentColor
            )
            // The whole group animates as one unit on disclosure, so the
            // rows below it move with the child rather than jumping after it.
            .animation(
                AdminAnimation.motion(AdminAnimation.disclosure, reduceMotion: reduceMotion),
                value: isExpanded
            )
            .onChange(of: selection) { _, value in onSelection(value) }
        }
    }
}

/// A missing quantity is unresolved state, never stock zero.
private struct PPInventoryFamilyStockSnapshot {
    let quantity: Int?
    let caption: String?
}

/// One inventory family and its exact sellable options.
///
/// The family overview never mutates stock. Selecting an option opens the
/// existing exact-product inspector owned by the inventory list.
private struct PPInventoryFamilyRow: View {
    private struct PositionedMember: Identifiable {
        let member: PetAccessory
        let index: Int
        var id: String { member.accessoryID }
    }

    let members: [PetAccessory]
    @Binding var isExpanded: Bool
    @Binding var selectedProductId: String
    /// Availability for one option, supplied by the list from the inspector's
    /// branch projection or its catalog quantity when no branch is selected.
    let availability: (PetAccessory) -> PPInventoryFamilyStockSnapshot
    /// Branch-effective default retail price for this exact product.
    /// Returning nil means the price is unresolved and must not be invented.
    let retailPrice: (PetAccessory) -> Double?
    let lowStockThreshold: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var defaultMember: PetAccessory {
        members.first { $0.isDefaultVariant } ?? members[0]
    }

    private var positionedMembers: [PositionedMember] {
        members.enumerated().map { PositionedMember(member: $0.element, index: $0.offset) }
    }

    /// While expanded, the parent image follows the selected sellable product.
    /// Collapsed families return to the default marketplace member so the list
    /// remains stable and immediately recognizable.
    private var heroMember: PetAccessory {
        guard isExpanded else { return defaultMember }
        return members.first { $0.accessoryID == selectedProductId } ?? defaultMember
    }

    private var familyDimension: PPAccessoryVariantDimensionType {
        PetAccessory.detectFamilyDimension(members: members)
    }

    private var activeMembers: [PetAccessory] {
        members.filter { !$0.isArchived }
    }

    private var totalAvailable: Int? {
        guard !activeMembers.isEmpty else { return 0 }
        let quantities = activeMembers.map { availability($0).quantity }
        guard quantities.allSatisfy({ $0 != nil }) else { return nil }
        var total = 0
        for value in quantities {
            guard let value, value >= 0, value <= Int.max - total else { return nil }
            total += value
        }
        return total
    }

    private var stockContextCaption: String? {
        for member in activeMembers {
            if let caption = availability(member).caption { return caption }
        }
        return nil
    }

    private var archivedCount: Int {
        members.count - activeMembers.count
    }

    private var resolvedPrices: [Double] {
        activeMembers.compactMap(retailPrice).filter { $0.isFinite && $0 >= 0 }.sorted()
    }

    private var priceSummary: String? {
        guard !activeMembers.isEmpty, resolvedPrices.count == activeMembers.count else { return nil }
        guard let minimum = resolvedPrices.first, let maximum = resolvedPrices.last else { return nil }
        if abs(maximum - minimum) < 0.005 {
            return PetAccessory.formatCurrency(NSNumber(value: minimum))
        }
        return String(
            format: Language.get("Inventory_Family_PriceRange_Format", alter: nil),
            PetAccessory.formatCurrency(NSNumber(value: minimum)),
            PetAccessory.formatCurrency(NSNumber(value: maximum))
        )
    }

    private var hasLowStockOption: Bool {
        activeMembers.contains { member in
            guard let quantity = availability(member).quantity else { return false }
            return quantity > 0 && quantity <= lowStockThreshold
        }
    }

    private var hasOutOfStockOption: Bool {
        activeMembers.contains { (availability($0).quantity ?? Int.max) <= 0 }
    }

    private var familyOptionsSummary: String? {
        let titles = activeMembers.compactMap { member -> String? in
            let title = (member.resolvedOptionDisplayTitle ?? member.pos_variantDisplayName).trimmingCharacters(in: .whitespacesAndNewlines)
            return title.isEmpty ? nil : title
        }
        guard !titles.isEmpty else { return nil }
        var unique: [String] = []
        for t in titles where !unique.contains(t) {
            unique.append(t)
        }
        guard !unique.isEmpty else { return nil }
        if unique.count <= 4 {
            return unique.joined(separator: " • ")
        }
        let head = unique.prefix(3).joined(separator: " • ")
        let remaining = unique.count - 3
        return "\(head) +\(remaining)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                // Single source of truth for the disclosure curve. The list used to
                // wrap this same binding in a different spring, so one tap drove two
                // competing animations.
                withAnimation(AdminAnimation.motion(AdminAnimation.disclosure, reduceMotion: reduceMotion)) {
                    isExpanded.toggle()
                }
            } label: {
                header
                    .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .padding(AdminSpacing.base)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilitySummary)
            .accessibilityHint(isExpanded
                ? familyDimension.collapseHint
                : familyDimension.expandHint)
            .accessibilityAddTraits(.isButton)

            swatchSummary
        }
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(isExpanded ? Color.clear : AdminSurface.surface)
        )
        .clipShape(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(isExpanded ? Color.clear : AdminSurface.borderSubtle.opacity(0.65), lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(isExpanded ? 0 : 0.03), radius: 8, x: 0, y: 3)
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
        .onChange(of: members.map(\.accessoryID), initial: true) { _, productIds in
            // Commit the visible fallback so clearing a filter cannot silently
            // restore a previously hidden product beneath the inspector controls.
            guard isExpanded, !productIds.contains(selectedProductId) else { return }
            selectedProductId = defaultMember.accessoryID
        }
    }

    private var metricsLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: AdminSpacing.sm))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: AdminSpacing.md))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: AdminSpacing.md) {
            HStack(alignment: .top, spacing: AdminSpacing.md) {
                if !dynamicTypeSize.isAccessibilitySize {
                    AdminRemoteImage(
                        url: PetAccessory.firstImageURL(for: heroMember),
                        contentMode: .fill,
                        targetSize: CGSize(width: 68, height: 68)
                    ) {
                        ZStack {
                            AdminSurface.control
                            Image(systemName: "photo")
                                .foregroundStyle(AdminCommandInk.tertiary)
                        }
                    }
                    .frame(width: 68, height: 68)
                    .clipShape(RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous)
                            .strokeBorder(AdminSurface.hairline, lineWidth: AdminStroke.hairline)
                    }
                    .accessibilityHidden(true)
                }

                VStack(alignment: .leading, spacing: AdminSpacing.sm) {
                    Text(expandedFamilyTitle)
                        .font(AdminType.headlineBold)
                        .foregroundStyle(AdminSurface.primaryText)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 3)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    HStack(spacing: AdminSpacing.xs) {
                        Text(String(format: familyDimension.shortCountFormat,
                                    NSNumber(value: activeMembers.count)))
                            .font(AdminType.captionBold)
                            .foregroundStyle(AdminSurface.primary)
                            .padding(.horizontal, AdminSpacing.sm)
                            .padding(.vertical, AdminSpacing.xs)
                            .background(AdminSurface.primarySoft, in: Capsule())

                        if let summary = familyOptionsSummary {
                            Text(summary)
                                .font(AdminType.caption)
                                .foregroundStyle(AdminCommandInk.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                }

                Image(systemName: "chevron.down")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(AdminCommandInk.secondary)
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    .animation(AdminAnimation.motion(AdminAnimation.disclosure,
                                                     reduceMotion: reduceMotion), value: isExpanded)
                    .frame(width: AdminTouchTarget.minimum, height: AdminTouchTarget.minimum)
                    .background(AdminSurface.control, in: Circle())
                    .accessibilityHidden(true)
            }

            metricsLayout {
                HStack(spacing: AdminSpacing.xs) {
                    Circle()
                        .fill(totalAvailable == nil ? AdminCommandInk.secondary
                              : totalAvailable == 0 ? AdminSurface.crimson : AdminSurface.emerald)
                        .frame(width: 7, height: 7)
                        .accessibilityHidden(true)
                    if let totalAvailable {
                        Text(String(format: Language.get("Inventory_Family_TotalAvailable", alter: nil),
                                    NSNumber(value: totalAvailable)))
                            .font(AdminType.footnoteBold)
                            .foregroundStyle(AdminSurface.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(stockContextCaption ?? Language.get("InventoryCell_Unconfirmed", alter: nil))
                            .font(AdminType.footnoteBold)
                            .foregroundStyle(AdminCommandInk.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if !dynamicTypeSize.isAccessibilitySize {
                    Spacer(minLength: 0)
                }

                if let priceSummary {
                    Text(priceSummary.normalizedEnglishDigits)
                        .font(AdminType.footnoteBold)
                        .foregroundStyle(AdminSurface.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .environment(\.layoutDirection, .leftToRight)
                } else {
                    Text(Language.get("Inventory_Price_Unavailable", alter: nil))
                        .font(AdminType.footnoteBold)
                        .foregroundStyle(AdminCommandInk.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if (totalAvailable != nil && stockContextCaption != nil)
                || hasOutOfStockOption || hasLowStockOption || archivedCount > 0 {
                VStack(alignment: .leading, spacing: AdminSpacing.xs) {
                    if totalAvailable != nil, let stockContextCaption {
                        statusNote(stockContextCaption, color: AdminCommandInk.secondary)
                    }
                    if hasOutOfStockOption {
                        statusNote(familyDimension.outOfStockBadgeText, color: AdminSurface.crimson)
                    }
                    if hasLowStockOption {
                        statusNote(Language.get("Inventory_Family_HasLowStock", alter: nil),
                                   color: AdminSurface.amber)
                    }
                    if archivedCount > 0 {
                        statusNote(String(format: Language.get("Inventory_Family_ArchivedCount", alter: nil),
                                          NSNumber(value: archivedCount)),
                                   color: AdminCommandInk.secondary)
                    }
                }
            }
        }
        .multilineTextAlignment(.leading)
    }

    private func statusNote(_ text: String, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: AdminSpacing.sm) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
                .accessibilityHidden(true)
            Text(text)
                .font(AdminType.captionBold)
                .foregroundStyle(AdminSurface.primaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var expandedFamilyTitle: String {
        let primary = (defaultMember.name).trimmingCharacters(in: .whitespacesAndNewlines)
        let english = (defaultMember.nameEn ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let preferred = Language.isRTL() ? primary : english
        let fallback = Language.isRTL() ? english : primary
        return !preferred.isEmpty ? preferred : (!fallback.isEmpty ? fallback
            : Language.get("InventoryCell_Unnamed", alter: nil))

    }

    /// One continuous option shelf in both row states. Selecting a tile opens
    /// the exact product inspector; the shelf never writes inventory itself.
    private var swatchSummary: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(AdminSurface.hairline)
                .frame(height: AdminStroke.hairline)
                .accessibilityHidden(true)

            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: AdminSpacing.sm) {
                    ForEach(positionedMembers) { position in
                        optionTile(position.member, index: position.index)
                    }
                }
                .padding(AdminSpacing.base)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: AdminSpacing.sm) {
                            ForEach(positionedMembers) { position in
                                optionTile(position.member, index: position.index)
                                    .frame(width: horizontalSizeClass == .compact ? 190 : 210)
                                    .id(position.id)
                            }
                        }
                        .padding(.horizontal, AdminSpacing.base)
                        .padding(.vertical, AdminSpacing.md)
                    }
                    .onAppear {
                        if isExpanded {
                            proxy.scrollTo(heroMember.accessoryID, anchor: .center)
                        }
                    }
                    .onChange(of: heroMember.accessoryID) { productId in
                        guard isExpanded else { return }
                        withAnimation(AdminAnimation.motion(AdminAnimation.fast, reduceMotion: reduceMotion)) {
                            proxy.scrollTo(productId, anchor: .center)
                        }
                    }
                    .onChange(of: isExpanded) { expanded in
                        if expanded { proxy.scrollTo(heroMember.accessoryID, anchor: .center) }
                    }
                }
            }
        }
        .background(AdminSurface.backgroundSecondary.opacity(0.55))
        .accessibilityElement(children: .contain)
    }

    private func optionTile(_ member: PetAccessory, index: Int) -> some View {
        // Filtering can remove a selected member. The inspector then falls back
        // to the default product; the rail must follow that same exact identity.
        let selected = isExpanded && member.accessoryID == heroMember.accessoryID
        let stock = availability(member)
        let colour = member.pos_hasRealColor ? member.pos_variantColor : nil
        let stateColor: Color = {
            guard !member.isArchived, stock.caption == nil,
                  let quantity = stock.quantity else { return AdminCommandInk.secondary }
            if quantity <= 0 { return AdminSurface.crimson }
            if quantity <= lowStockThreshold { return AdminSurface.amber }
            return AdminSurface.emerald
        }()
        let shape = RoundedRectangle(cornerRadius: AdminRadius.medium, style: .continuous)

        return Button {
            guard !selected || selectedProductId != member.accessoryID else { return }
            UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(AdminAnimation.motion(AdminAnimation.fast, reduceMotion: reduceMotion)) {
                selectedProductId = member.accessoryID
                isExpanded = true
            }
        } label: {
            VStack(alignment: .leading, spacing: AdminSpacing.md) {
                HStack(alignment: .top, spacing: AdminSpacing.sm) {
                    Group {
                        if let colour {
                            Circle()
                                .fill(Color(uiColor: colour.uiColor))
                                .overlay {
                                    Circle()
                                        .strokeBorder(AdminSurface.primaryText.opacity(
                                            colour.requiresContrastBorder ? 0.4 : 0.15
                                        ), lineWidth: 1)
                                }
                                .frame(width: 18, height: 18)
                        } else {
                            let badge = member.pos_variantShortBadge.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !badge.isEmpty && badge.count <= 4 {
                                Text(badge)
                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                    .foregroundStyle(AdminSurface.primary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            } else {
                                Image(systemName: member.pos_variantDimension.sfSymbolName)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(AdminSurface.primary)
                            }
                        }
                    }
                    .frame(width: 28, height: 28)
                    .background(AdminSurface.control, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)

                    Text(member.pos_variantDisplayName)
                        .font(AdminType.footnoteBold)
                        .foregroundStyle(AdminSurface.primaryText)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .overlay(alignment: .bottom) {
                    // Draw within the existing gap without affecting tile height.
                    Rectangle()
                        .fill(selected ? AdminSurface.primary : AdminSurface.hairline)
                        .frame(height: AdminStroke.hairline)
                        .offset(y: (AdminSpacing.md + AdminStroke.hairline) / 2)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }

                metricsLayout {
                    HStack(alignment: .firstTextBaseline, spacing: AdminSpacing.xs) {
                        Circle()
                            .fill(stateColor)
                            .frame(width: 6, height: 6)
                            .accessibilityHidden(true)

                        Text(optionStockText(member: member, stock: stock))
                            .font(AdminType.captionBold)
                            .foregroundStyle(AdminSurface.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if !dynamicTypeSize.isAccessibilitySize {
                        Spacer(minLength: AdminSpacing.xs)
                    }

                    if let price = retailPrice(member) {
                        Text(PetAccessory.formatCurrency(NSNumber(value: price)).normalizedEnglishDigits)
                            .font(AdminType.captionBold)
                            .foregroundStyle(AdminSurface.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                            .environment(\.layoutDirection, .leftToRight)
                    } else {
                        Text(Language.get("Inventory_Price_Unavailable", alter: nil))
                            .font(AdminType.captionBold)
                            .foregroundStyle(AdminCommandInk.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .multilineTextAlignment(.leading)
            .padding(AdminSpacing.md)
            .frame(maxWidth: .infinity, minHeight: 84, alignment: .leading)
            .background(selected ? AdminSurface.primarySoft : AdminSurface.surface, in: shape)
            .overlay {
                shape.strokeBorder(selected ? AdminSurface.primary : AdminSurface.hairline,
                                   lineWidth: selected || colorSchemeContrast == .increased ? 1.5 : 0.75)
            }
            .overlay(alignment: .top) {
                Capsule()
                    .fill(selected ? AdminSurface.primary : stateColor)
                    .frame(width: 28, height: 3)
                    .padding(.top, 1)
                    .accessibilityHidden(true)
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(optionAccessibilityLabel(member: member, stock: stock))
        .accessibilityHint(familyDimension.selectHint)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("inventory.family.option.\(member.accessoryID)")
    }

    private func optionStockText(member: PetAccessory, stock: PPInventoryFamilyStockSnapshot) -> String {
        if stock.quantity == nil, let caption = stock.caption { return caption }
        if member.isArchived { return Language.get("Variant_State_Archived", alter: nil) }
        guard let quantity = stock.quantity else {
            return stock.caption ?? Language.get("InventoryCell_Unconfirmed", alter: nil)
        }
        if quantity <= 0 { return Language.get("Variant_State_OutOfStock", alter: nil) }
        return String(format: Language.get("Variant_State_AvailableCount", alter: nil),
                      NSNumber(value: quantity))
    }

    private func optionAccessibilityLabel(
        member: PetAccessory,
        stock: PPInventoryFamilyStockSnapshot
    ) -> String {
        var parts: [String] = [member.pos_variantDisplayName]
        parts.append(optionStockText(member: member, stock: stock))
        if stock.quantity != nil, let caption = stock.caption { parts.append(caption) }
        if let price = retailPrice(member) {
            parts.append(String(
                format: Language.get("Variant_Price_A11y", alter: nil),
                PetAccessory.formatCurrency(NSNumber(value: price))
            ))
        } else {
            parts.append(Language.get("Inventory_Price_Unavailable", alter: nil))
        }
        if member.isDefaultVariant {
            parts.append(Language.get("Inventory_Family_DefaultOption", alter: nil))
        }
        return parts.joined(separator: Language.isRTL() ? "، " : ", ")
    }

    private var accessibilitySummary: String {
        var parts = [expandedFamilyTitle,
                     String(format: familyDimension.shortCountFormat, NSNumber(value: activeMembers.count))]
        if let familyOptionsSummary {
            parts.append(String(format: Language.get("Inventory_Family_OptionsSummary_A11y", alter: nil), familyOptionsSummary))
        }
        if let totalAvailable {
            parts.append(String(format: Language.get("Inventory_Family_TotalAvailable", alter: nil),
                                NSNumber(value: totalAvailable)))
        } else {
            parts.append(stockContextCaption ?? Language.get("InventoryCell_Unconfirmed", alter: nil))
        }
        if totalAvailable != nil, let stockContextCaption { parts.append(stockContextCaption) }
        if let priceSummary {
            parts.append(String(format: Language.get("Inventory_Family_Price_A11y", alter: nil),
                                priceSummary))
        } else {
            parts.append(Language.get("Inventory_Price_Unavailable", alter: nil))
        }
        if hasOutOfStockOption { parts.append(familyDimension.outOfStockBadgeText) }
        if hasLowStockOption { parts.append(Language.get("Inventory_Family_HasLowStock", alter: nil)) }
        if archivedCount > 0 {
            parts.append(String(format: Language.get("Inventory_Family_ArchivedCount", alter: nil),
                                NSNumber(value: archivedCount)))
        }
        return parts.joined(separator: Language.isRTL() ? "، " : ", ")
    }
}

/// A quiet binding edge for the one expanded family workspace. Placement is
/// semantic leading at the call site; no physical coordinates or second RTL flip.
/// The round origin and short foot make the extent legible without outlining cards.
private struct FamilyExpandedAccentSpineView: View {
    let color: Color
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.colorScheme) private var colorScheme

    private var spineColor: Color {
        colorScheme == .dark || colorSchemeContrast == .increased ? AdminSurface.primary : color
    }

    var body: some View {
        VStack(spacing: AdminSpacing.xs) {
            Circle()
                .fill(spineColor)
                .overlay { Circle().strokeBorder(AdminSurface.primaryText.opacity(0.24), lineWidth: 0.5) }
                .frame(width: 6, height: 6)

            Capsule(style: .continuous)
                .fill(spineColor.opacity(colorSchemeContrast == .increased ? 0.8 : 0.35))
                .frame(width: colorSchemeContrast == .increased ? 2 : 1)
                .frame(maxHeight: .infinity)

            Capsule(style: .continuous)
                .fill(spineColor)
                .frame(width: 3, height: AdminSpacing.lg)
        }
        .frame(width: AdminSpacing.sm)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
