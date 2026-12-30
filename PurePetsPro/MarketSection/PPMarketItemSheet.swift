//
//  PPMarketItemSheet.swift
//  PurePetsPro
//

import SwiftUI
import UIKit

/// Presentation only. The cockpit rechecks scope, revision and eligibility after dismissal.
struct PPMarketItemContext {
    let item: PPInventoryItemModel
    let branch: String
    let option: String
    let details: String
    let imageURL: URL?

    init(item: PPInventoryItemModel, product: PetAccessory?, branch: String, selectedOption: String = "") {
        self.item = item
        self.branch = branch
        let ar = Language.isRTL()
        let title = item.displayName(isRTL: ar)
        let variant = selectedOption.isEmpty
            ? (product?.resolvedOptionDisplayTitle ?? item.variantOptionSummary ?? "") : selectedOption
        option = variant == title ? "" : variant
        let descriptions = [product?.desc ?? "", product?.descEn ?? ""]
        details = (ar ? descriptions : Array(descriptions.reversed()))
            .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? ""
        imageURL = product.flatMap { PetAccessory.firstImageURL(for: $0) }
            ?? item.imageURL.flatMap { URL(string: $0) }
    }

    var title: String { item.displayName(isRTL: Language.isRTL()) }
    var branchStock: String {
        branch.isEmpty ? marketText("MarketSheet_Stock") :
            String(format: marketText("MarketSheet_BranchStock"), branch)
    }
}

func marketText(_ key: String) -> String { Language.get(key, alter: nil) }

func marketUnit(_ quantity: Int) -> String {
    if quantity == 1 { return marketText("MarketSheet_OneUnit") }
    if (3...10).contains(quantity % 100) { return marketText("MarketSheet_FewUnits") }
    return marketText("MarketSheet_Unit")
}

func marketCount(_ quantity: Int) -> String {
    String(format: marketText("MarketSheet_Units"), String(quantity), marketUnit(quantity))
}

enum PPMarketStyle {
    static let paper = Color(uiColor: .systemBackground)
    static let inset = Color(uiColor: .secondarySystemBackground)
    static let action = Color(red: 0.75, green: 0.09, blue: 0.27)
    static let accent = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark ? UIColor(red: 1, green: 0.49, blue: 0.62, alpha: 1) :
            UIColor(red: 0.72, green: 0.07, blue: 0.25, alpha: 1)
    })
    static let available = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark ? UIColor(red: 0.35, green: 0.88, blue: 0.66, alpha: 1) :
            UIColor(red: 0.02, green: 0.44, blue: 0.28, alpha: 1)
    })
    static let gold = Color(red: 1, green: 0.88, blue: 0.65)
}

struct PPMarketPrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var destructive = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(PPFont.bold(17, relativeTo: .headline))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(enabled ? Color.white : Color.secondary)
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(enabled ? (destructive ? Color(red: 0.74, green: 0.15, blue: 0.18) : PPMarketStyle.action)
                        : PPMarketStyle.inset, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .opacity(configuration.isPressed ? 0.82 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.13), value: configuration.isPressed)
    }
}

struct PPMarketPortrait: View {
    let url: URL?
    let size: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
        AdminRemoteImage(url: url, contentMode: .fit, targetSize: CGSize(width: size, height: size)) {
            Image(systemName: "shippingbox").font(.system(size: size * 0.37, weight: .light))
                .foregroundStyle(.secondary)
        }
        .padding(6).frame(width: size, height: size)
        .background(PPMarketStyle.paper).clipShape(shape)
        .overlay(shape.strokeBorder(Color(uiColor: .separator).opacity(0.55), lineWidth: 0.75))
        .accessibilityHidden(true)
    }
}

struct PPMarketItemIdentity: View {
    let context: PPMarketItemContext
    var showsLink = false
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let layout = size.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        layout {
            PPMarketPortrait(url: context.imageURL, size: 72)
                .overlay(alignment: .bottomTrailing) {
                    if context.item.imageURLs.count > 1 {
                        Label(String(context.item.imageURLs.count), systemImage: "photo.on.rectangle")
                            .font(.caption2.bold()).foregroundStyle(.white)
                            .padding(.vertical, 2).padding(.horizontal, 5)
                            .background(.black.opacity(0.72), in: Capsule())
                    }
                }
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: context.title).font(PPFont.bold(21, relativeTo: .title3))
                if !context.option.isEmpty {
                    Text(verbatim: context.option).font(PPFont.medium(16, relativeTo: .subheadline))
                }
                if let barcode = context.item.barcode, !barcode.isEmpty {
                    Label {
                        Text(verbatim: barcode).environment(\.layoutDirection, .leftToRight)
                    } icon: { Image(systemName: "barcode") }
                    .font(PPFont.medium(15, relativeTo: .footnote)).foregroundStyle(.secondary)
                    .accessibilityLabel(marketText("CatalogIntake_ReviewBarcode") + " " + barcode)
                }
                if !context.item.sku.isEmpty && context.item.sku != context.item.barcode {
                    Text(verbatim: marketText("CatalogIntake_ReviewSKU") + "  \u{2066}" + context.item.sku + "\u{2069}")
                        .font(PPFont.medium(15, relativeTo: .footnote)).foregroundStyle(.secondary)
                }
                if showsLink {
                    HStack(spacing: 5) {
                        Text(marketText("MarketSheet_ViewDetails"))
                        Image(systemName: "chevron.forward").font(.caption2.bold())
                    }
                    .font(PPFont.bold(15, relativeTo: .footnote)).foregroundStyle(PPMarketStyle.accent)
                }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}


/// Compact identity shared by the selected item's tools. It never reads or edits inventory.
struct PPMarketToolHeader: View {
    let title: String
    let branch: String
    let url: URL?
    var option: String = ""
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) :
            AnyLayout(HStackLayout(spacing: 12))
        layout {
            PPMarketPortrait(url: url, size: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: title).font(PPFont.bold(18, relativeTo: .headline))
                if !option.isEmpty && option != title {
                    Text(verbatim: option).font(PPFont.medium(16, relativeTo: .callout))
                        .accessibilityLabel(marketText("MarketSheet_SelectedOption") + " " + option)
                }
                if !branch.isEmpty {
                    Label(branch, systemImage: "building.2")
                        .font(PPFont.medium(15, relativeTo: .subheadline)).foregroundStyle(.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct PPMarketFact: View {
    let label: String
    let value: String
    var code = false
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let layout = size >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) :
            AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            Text(verbatim: label).font(PPFont.medium(16, relativeTo: .subheadline))
                .foregroundStyle(.secondary)
            if size < .xxLarge { Spacer(minLength: 0) }
            Text(verbatim: code ? "\u{2066}" + value + "\u{2069}" : value)
                .font(PPFont.bold(17)).monospacedDigit()
        }
        .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

private struct PPMarketSeam: Shape {
    func path(in rect: CGRect) -> Path {
        var line = Path()
        line.move(to: CGPoint(x: rect.minX, y: rect.midY))
        line.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return line
    }
}

// The seam stays attached to its contents as labels and numbers wrap.
struct PPMarketTicket<Balance: View, Footer: View>: View {
    let title: String
    @ViewBuilder let balance: Balance
    @ViewBuilder let footer: Footer

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label(title, systemImage: "building.2")
                .font(PPFont.bold(16, relativeTo: .subheadline))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 18)
            balance.frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 9)
            PPMarketSeam()
                .stroke(style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .foregroundStyle(.white.opacity(0.34)).frame(height: 1)
                .overlay {
                    HStack {
                        Circle().frame(width: 14, height: 14).offset(x: -7)
                        Spacer()
                        Circle().frame(width: 14, height: 14).offset(x: 7)
                    }
                    .environment(\.layoutDirection, .leftToRight)
                    .foregroundStyle(PPMarketStyle.paper).frame(height: 14).padding(.horizontal, -20)
                }
            footer.frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                .padding(.vertical, 2)
        }
        .padding(.horizontal, 20)
        .foregroundStyle(.white)
        .multilineTextAlignment(.leading)
        .background(LinearGradient(colors: [Color(red: 0.49, green: 0.09, blue: 0.22),
                                            Color(red: 0.64, green: 0.13, blue: 0.28)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 22))
    }
}


/// Original linework for bird products, drawn in a 140 × 160 coordinate space.
private struct PPMarketParakeet: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 37, y: 116))
        p.addCurve(to: CGPoint(x: 29, y: 57), control1: CGPoint(x: 18, y: 102), control2: CGPoint(x: 16, y: 78))
        p.addCurve(to: CGPoint(x: 38, y: 35), control1: CGPoint(x: 32, y: 51), control2: CGPoint(x: 39, y: 47))
        p.addCurve(to: CGPoint(x: 74, y: 10), control1: CGPoint(x: 38, y: 12), control2: CGPoint(x: 57, y: 3))
        p.addCurve(to: CGPoint(x: 101, y: 51), control1: CGPoint(x: 90, y: 17), control2: CGPoint(x: 97, y: 33))
        for point in [CGPoint(x: 119, y: 127), CGPoint(x: 90, y: 98), CGPoint(x: 112, y: 146),
                      CGPoint(x: 97, y: 140), CGPoint(x: 68, y: 113)] { p.addLine(to: point) }
        p.addCurve(to: CGPoint(x: 40, y: 110), control1: CGPoint(x: 60, y: 115), control2: CGPoint(x: 48, y: 114))
        p.move(to: CGPoint(x: 39, y: 26))
        p.addCurve(to: CGPoint(x: 20, y: 45), control1: CGPoint(x: 27, y: 27), control2: CGPoint(x: 19, y: 36))
        p.addQuadCurve(to: CGPoint(x: 35, y: 41), control: CGPoint(x: 28, y: 39))
        p.addLine(to: CGPoint(x: 28, y: 49))
        p.addLine(to: CGPoint(x: 23, y: 43))
        p.addEllipse(in: CGRect(x: 49, y: 22, width: 6, height: 6))
        p.move(to: CGPoint(x: 46, y: 33))
        p.addQuadCurve(to: CGPoint(x: 67, y: 46), control: CGPoint(x: 49, y: 44))
        p.move(to: CGPoint(x: 57, y: 14))
        p.addCurve(to: CGPoint(x: 95, y: 48), control1: CGPoint(x: 70, y: 9), control2: CGPoint(x: 87, y: 26))
        p.move(to: CGPoint(x: 98, y: 69))
        p.addCurve(to: CGPoint(x: 52, y: 68), control1: CGPoint(x: 75, y: 42), control2: CGPoint(x: 54, y: 53))
        p.addCurve(to: CGPoint(x: 89, y: 106), control1: CGPoint(x: 49, y: 89), control2: CGPoint(x: 79, y: 101))
        p.addLine(to: CGPoint(x: 101, y: 114))
        p.move(to: CGPoint(x: 104, y: 89))
        p.addLine(to: CGPoint(x: 74, y: 66))
        p.addQuadCurve(to: CGPoint(x: 100, y: 100), control: CGPoint(x: 64, y: 79))
        p.move(to: CGPoint(x: 62, y: 79))
        p.addQuadCurve(to: CGPoint(x: 90, y: 98), control: CGPoint(x: 68, y: 92))
        p.move(to: CGPoint(x: 26, y: 98))
        p.addQuadCurve(to: CGPoint(x: 3, y: 94), control: CGPoint(x: 14, y: 91))
        p.addQuadCurve(to: CGPoint(x: 25, y: 107), control: CGPoint(x: 9, y: 109))
        func stroke(_ x: CGFloat, _ y: CGFloat, _ dx: CGFloat, _ dy: CGFloat) {
            p.move(to: CGPoint(x: x, y: y))
            p.addLine(to: CGPoint(x: x + dx, y: y + dy))
        }
        stroke(69, 37, 6, 6)
        stroke(76, 31, 6, 6)
        stroke(82, 26, 5, 6)
        stroke(8, 129, 69, -15)
        stroke(47, 114, -3, 9)
        stroke(62, 113, -4, 8)
        stroke(39, 122, 7, 5)
        stroke(53, 120, 7, 4)
        stroke(99, 18, 20, -7)
        stroke(102, 24, 22, -5)
        stroke(107, 31, 14, -2)
        return p.applying(CGAffineTransform(translationX: rect.minX, y: rect.minY)
            .scaledBy(x: rect.width / 140, y: rect.height / 160))
    }
}

struct PPMarketBalance: View {
    let context: PPMarketItemContext
    let canAdjust: Bool
    let readOnly: Bool
    @Environment(\.dynamicTypeSize) private var size

    private var isBird: Bool {
        let label = [context.item.petCategoryName ?? "", context.item.nameAr, context.item.nameEn]
            .joined(separator: " ").lowercased()
        return ["طيور", "عصافير", "ببغاء", "باراكيت", "bird", "parakeet", "parrot", "budgie"]
            .contains { label.contains($0) }
    }

    private var count: some View {
        HStack(alignment: .lastTextBaseline, spacing: 5) {
            Text(verbatim: String(context.item.stock))
                .font(PPFont.bold(56, relativeTo: .largeTitle)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.4)
            Text(marketUnit(context.item.stock)).font(PPFont.medium(20, relativeTo: .title3))
        }
    }

    private var wrappedCount: some View {
        Text(verbatim: marketCount(context.item.stock))
            .font(PPFont.bold(30, relativeTo: .title)).fixedSize(horizontal: false, vertical: true)
    }

    var body: some View {
        PPMarketTicket(title: context.branchStock) {
            if size < .xxLarge {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        count.fixedSize()
                        Spacer(minLength: 0)
                        Group {
                            if isBird {
                                PPMarketParakeet()
                                    .stroke(style: StrokeStyle(lineWidth: 1.1, lineCap: .round, lineJoin: .round))
                                    .flipsForRightToLeftLayoutDirection(true)
                                    .frame(width: 91, height: 104)
                            } else {
                                Image(systemName: "shippingbox")
                                    .font(.system(size: 62, weight: .ultraLight))
                            }
                        }
                        .frame(width: 92, height: 80)
                        .foregroundStyle(PPMarketStyle.gold.opacity(0.8)).accessibilityHidden(true)
                    }
                    count.fixedSize()
                    wrappedCount
                }
            } else {
                wrappedCount
            }
        } footer: {
            if canAdjust {
                HStack {
                    Text(marketText("EditQuantity")).font(PPFont.bold(18, relativeTo: .headline))
                    Spacer()
                    Image(systemName: "arrow.forward").foregroundStyle(PPMarketStyle.gold)
                }
            } else {
                Label(marketText(readOnly ? "MarketSheet_ReadOnly" :
                                    (context.item.usesTrackedStock ? "MarketSheet_Tracked" : "MarketSheet_Fixed")),
                      systemImage: readOnly ? "lock" : "info.circle")
                    .font(PPFont.medium(15, relativeTo: .subheadline)).padding(.vertical, 8)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct PPMarketItemSheet: View {
    enum Action {
        case row(PPProInventoryAction), offer, transfer, visibility, archive
    }
    private enum Page: Hashable { case reader, visibility, archive }

    @ObservedObject var model: PPInventoryCockpitViewModel
    let context: PPMarketItemContext
    let canAdjust: Bool
    let canTransfer: Bool
    let canManageVariants: Bool
    let supportsLots: Bool
    let choose: (Action) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size
    @State private var path: [Page] = []
    private var item: PPInventoryItemModel { context.item }
    private var readOnly: Bool { model.isReadOnly || item.isArchived }
    private var adjustable: Bool { canAdjust && !readOnly && !model.isSubmitting }
    private var listed: Bool { item.showInAppMarket }
    private var visibilityAction: String { marketText(listed ? "MarketSheet_Hide" : "MarketSheet_Show") }
    private var isCurrent: Bool {
        guard model.status == "ready", let latest = model.items.first(where: { $0.id == item.id }) else { return false }
        return latest.revision == item.revision && latest.stock == item.stock &&
            latest.showInAppMarket == listed && latest.isArchived == item.isArchived
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if !isCurrent {
                        Label(marketText("MarketSheet_Changed"), systemImage: "arrow.clockwise")
                            .font(PPFont.medium(16, relativeTo: .subheadline))
                    }
                    Button { path.append(.reader) } label: {
                        PPMarketItemIdentity(context: context, showsLink: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("pro.market.details." + item.id)
                    balance
                    actions
                }
                .frame(maxWidth: 560).padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 24)
                .frame(maxWidth: .infinity)
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Page.self) { page in
                Group {
                    if page == .reader { reader } else { review(archive: page == .archive) }
                }
                .toolbar(.visible, for: .navigationBar)
                .navigationBarTitleDisplayMode(.inline)
            }
        }
        .tint(PPMarketStyle.accent)
        .background(PPMarketStyle.paper.ignoresSafeArea())
    }

    private var header: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) :
            AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Text(marketText("MarketSheet_Title")).font(PPFont.bold(19, relativeTo: .headline))
                .accessibilityAddTraits(.isHeader).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                if !readOnly { editButton }
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.primary)
                        .frame(width: 34, height: 34).background(PPMarketStyle.inset, in: Circle())
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(marketText("Close"))
                .keyboardShortcut(.cancelAction)
            }
        }
    }

    private var editButton: some View {
        Button { choose(.row(.edit)) } label: {
            Label(marketText("Edit"), systemImage: "square.and.pencil")
                .font(PPFont.bold(16, relativeTo: .headline)).frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel(marketText("MarketSheet_EditDetails"))
        .disabled(!isCurrent || model.isSubmitting)
    }

    @ViewBuilder private var balance: some View {
        let ticket = PPMarketBalance(context: context, canAdjust: adjustable, readOnly: readOnly)
        if adjustable {
            Button { choose(.row(.quantity)) } label: { ticket }
                .buttonStyle(.plain).disabled(!isCurrent)
                .accessibilityIdentifier("pro.market.adjust." + item.id)
        } else {
            ticket
        }
    }

    private var actions: some View {
        VStack(spacing: 0) {
            if supportsLots {
                row(marketText("PharmacyAdmin_LotsExpiry"), icon: "calendar") { choose(.row(.lots)) }
                    .accessibilityIdentifier("pro.market.lots." + item.id)
                Divider()
            }
            if canTransfer && !readOnly {
                row(marketText("MarketSheet_Transfer"), icon: "arrow.left.arrow.right") { choose(.transfer) }
                Divider()
            }
            if canManageVariants && !readOnly {
                row(marketText("MarketSheet_Options"), icon: "square.stack.3d.up") { choose(.row(.variants)) }
                Divider()
            }
            if readOnly {
                PPMarketFact(label: marketText("MarketSheet_Price"), value: item.formattedPrice(isRTL: Language.isRTL()))
                listingStatus(listed).frame(maxWidth: .infinity, alignment: .leading)
            } else {
                row(marketText("MarketSheet_Offer"), icon: "tag", detail: { price }) { choose(.offer) }
                Divider()
                row(visibilityAction, icon: listed ? "eye.slash" : "eye", detail: { listingStatus(listed) }) {
                    path.append(.visibility)
                }
                Divider()
                row(marketText("MarketSheet_Archive"), icon: "archivebox", destructive: true) {
                    path.append(.archive)
                }
                .padding(.top, 12)
            }
        }
        .disabled(!isCurrent || model.isSubmitting)
    }

    private func row<Detail: View>(_ title: String, icon: String, destructive: Bool = false,
                                   @ViewBuilder detail: () -> Detail = { EmptyView() },
                                   action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: icon).font(.system(size: 18, weight: .medium)).frame(width: 22)
                let layout = size >= .xLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) :
                    AnyLayout(HStackLayout(spacing: 8))
                layout {
                    Text(verbatim: title).font(PPFont.bold(17, relativeTo: .headline))
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    if size < .xLarge { Spacer(minLength: 0) }
                    detail()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !destructive {
                    Image(systemName: "chevron.forward").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(destructive ? PPMarketStyle.accent : Color.primary)
            .padding(.vertical, 10).frame(minHeight: 60).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private var price: some View {
        VStack(alignment: .trailing, spacing: 1) {
            if item.hasActiveDiscount && item.price > item.effectivePrice {
                Text(verbatim: item.formattedOriginalPrice(isRTL: Language.isRTL()))
                    .font(PPFont.medium(14, relativeTo: .caption)).strikethrough().foregroundStyle(.secondary)
                    .accessibilityLabel(marketText("InventoryCell_PreviousPrice") + " " +
                                        item.formattedOriginalPrice(isRTL: Language.isRTL()))
            }
            Text(verbatim: item.formattedPrice(isRTL: Language.isRTL()))
                .font(PPFont.bold(20, relativeTo: .title3))
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func listingStatus(_ visible: Bool) -> some View {
        HStack(spacing: 6) {
            Circle().frame(width: 7, height: 7)
            Text(marketText(visible ? "MarketSheet_Visible" : "MarketSheet_Hidden"))
                .font(PPFont.bold(14, relativeTo: .footnote))
        }
        .multilineTextAlignment(.leading)
        .foregroundStyle(visible ? PPMarketStyle.available : Color.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }


    private var reader: some View {
        PPMarketPage {
            VStack(spacing: 11) {
                PPMarketPortrait(url: context.imageURL, size: 104)
                Text(verbatim: context.title).font(PPFont.bold(24, relativeTo: .title2))
                    .accessibilityAddTraits(.isHeader)
                if !context.option.isEmpty {
                    Text(verbatim: context.option).font(PPFont.medium(17)).foregroundStyle(.secondary)
                }
                let layout = size >= .xxLarge ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 14))
                layout {
                    price.foregroundStyle(PPMarketStyle.accent)
                    if size < .xxLarge { Circle().fill(.secondary).frame(width: 4, height: 4) }
                    Text(verbatim: marketCount(item.stock))
                        .font(PPFont.bold(20, relativeTo: .title3))
                }
                listingStatus(listed)
            }
            .frame(maxWidth: .infinity).multilineTextAlignment(.center)
            VStack(spacing: 0) {
                Divider()
                if !context.branch.isEmpty {
                    PPMarketFact(label: marketText("MarketSheet_Branch"), value: context.branch)
                    Divider()
                }
                if let barcode = item.barcode, !barcode.isEmpty {
                    PPMarketFact(label: marketText("CatalogIntake_ReviewBarcode"), value: barcode, code: true)
                    Divider()
                }
                if !item.sku.isEmpty {
                    PPMarketFact(label: marketText("CatalogIntake_ReviewSKU"), value: item.sku, code: true)
                    Divider()
                }
            }
            .textSelection(.enabled)
            VStack(alignment: .leading, spacing: 10) {
                Text(marketText("MarketSheet_Description")).font(PPFont.bold(19, relativeTo: .headline))
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: context.details.isEmpty ? marketText("MarketSheet_NoDescription") : context.details)
                    .foregroundStyle(context.details.isEmpty ? Color.secondary : Color.primary)
                    .font(PPFont.regular(18)).lineSpacing(5).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } controls: {
            if !isCurrent { changedMessage }
            controlLayout {
                if adjustable {
                    Button { choose(.row(.quantity)) } label: {
                        Label(marketText("EditQuantity"), systemImage: "shippingbox")
                    }
                    .buttonStyle(PPMarketPrimaryButton()).disabled(!isCurrent)
                } else if supportsLots && item.usesTrackedStock {
                    Button(marketText("PharmacyAdmin_LotsExpiry")) { choose(.row(.lots)) }
                        .buttonStyle(PPMarketPrimaryButton()).disabled(!isCurrent || model.isSubmitting)
                }
                Button { path.removeAll() } label: {
                    Label(marketText(readOnly ? "Back" : "MarketSheet_Manage"), systemImage: "ellipsis")
                        .font(PPFont.bold(16, relativeTo: .headline))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .frame(maxWidth: size >= .xLarge ? .infinity : nil, minHeight: 50)
                        .background(PPMarketStyle.inset, in: RoundedRectangle(cornerRadius: 16))
                }.buttonStyle(.plain)
            }
        }
        .navigationTitle(marketText("MarketSheet_Title"))
        .toolbar { ToolbarItem(placement: .topBarTrailing) { if !readOnly { editButton } } }
    }

    private var controlLayout: AnyLayout {
        size >= .xLarge ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
    }

    private var changedMessage: some View {
        Text(marketText("MarketSheet_Changed")).font(PPFont.medium(16, relativeTo: .subheadline))
    }

    private func review(archive: Bool) -> some View {
        let title = archive ? marketText("MarketSheet_Archive") : visibilityAction
        let question = archive ? "MarketSheet_ArchiveQuestion" : (listed ? "MarketSheet_HideQuestion" : "MarketSheet_ShowQuestion")
        let reason = archive ? "MarketSheet_ArchiveReason" : (listed ? "MarketSheet_HideReason" : "MarketSheet_ShowReason")
        return PPMarketPage {
            Image(systemName: archive ? "archivebox" : (listed ? "eye.slash" : "eye"))
                .font(.system(size: 26, weight: .medium)).foregroundStyle(PPMarketStyle.accent)
                .frame(width: 62, height: 62)
                .background(PPMarketStyle.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 20))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 7) {
                Text(marketText(question)).font(PPFont.bold(24, relativeTo: .title2)).accessibilityAddTraits(.isHeader)
                Text(marketText(reason)).font(PPFont.medium(17)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            PPMarketItemIdentity(context: context)
            VStack(spacing: 0) {
                if !context.branch.isEmpty {
                    PPMarketFact(label: marketText("MarketSheet_Branch"), value: context.branch)
                    Divider()
                }
                PPMarketFact(label: marketText("MarketSheet_After"),
                             value: marketText(archive || listed ? "MarketSheet_Hidden" : "MarketSheet_Visible"))
                Divider()
                PPMarketFact(label: marketText("MarketSheet_Stock"), value: String(item.stock))
            }
            .padding(.horizontal, 16).padding(.vertical, 6)
            .background(PPMarketStyle.inset, in: RoundedRectangle(cornerRadius: 18))
        } controls: {
            if !isCurrent { changedMessage }
            if readOnly { Text(marketText("MarketSheet_ReadOnly")).font(PPFont.medium(16)) }
            controlLayout {
                Button(marketText("Cancel")) { path.removeAll() }
                    .font(PPFont.bold(17)).padding(.horizontal, 16).frame(minWidth: 66, minHeight: 50)
                Button(title, role: archive ? .destructive : nil) {
                    guard isCurrent, !readOnly, !model.isSubmitting else { return }
                    choose(archive ? .archive : .visibility)
                }
                .buttonStyle(PPMarketPrimaryButton(destructive: archive))
                .disabled(!isCurrent || readOnly || model.isSubmitting)
                .accessibilityIdentifier(archive ? "pro.market.confirm.archive" : "pro.market.confirm.listing")
            }
        }
        .navigationTitle(title)
    }
}

/// The control bar joins the scroll content when large text or a keyboard leaves little vertical space.
struct PPMarketPage<Content: View, Controls: View>: View {
    @Environment(\.dynamicTypeSize) private var size
    @ViewBuilder let content: Content
    @ViewBuilder let controls: Controls

    var body: some View {
        GeometryReader { proxy in
            let inline = size.isAccessibilitySize || proxy.size.height < 480
            ScrollView {
                VStack(alignment: .leading, spacing: 19) {
                    content
                    if inline { controls }
                }
                .frame(maxWidth: 560, alignment: .leading)
                .padding(20).frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !inline {
                    VStack(spacing: 8) { controls }
                        .frame(maxWidth: 560).padding(.horizontal, 20).padding(.vertical, 12)
                        .frame(maxWidth: .infinity)
                        .background(.regularMaterial).overlay(alignment: .top) { Divider() }
                }
            }
        }
        .background(PPMarketStyle.paper.ignoresSafeArea())
    }
}
