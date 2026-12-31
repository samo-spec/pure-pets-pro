//
//  PPProviderInventoryQuantityPad.swift
//  PurePetsPro
//

import SwiftUI
import UIKit

/// Owns just the pending count. A conflicting balance never replays a save automatically.
struct PPMarketQuantitySheet: View {
    let initial: PPMarketItemContext
    let unconfirmed: PPMarketCountAttempt?
    @State private var reviewedAttempt = false
    let commit: (Int, PPInventoryItemModel) -> PPMarketItemContext?
    @State private var revised: PPMarketItemContext?
    @State private var conflict: Conflict?
    @Environment(\.dismiss) private var dismiss

    private struct Conflict {
        let latest: PPMarketItemContext
        let previous: Int
        let proposed: Int
        let uncertain: Bool
    }

    private var review: Conflict? {
        if let conflict { return conflict }
        guard !reviewedAttempt, let attempt = unconfirmed else { return nil }
        return Conflict(latest: initial, previous: attempt.previous, proposed: attempt.entered, uncertain: true)
    }

    var body: some View {
        let context = revised ?? initial
        if let conflict = review {
            NavigationStack {
                PPMarketPage {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.title).foregroundStyle(PPMarketStyle.accent)
                        .frame(width: 60, height: 60)
                        .background(PPMarketStyle.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 18))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(marketText("MarketSheet_CheckAgain")).font(PPFont.bold(23, relativeTo: .title2))
                            .accessibilityAddTraits(.isHeader)
                        Text(marketText(conflict.uncertain ? "MarketSheet_PendingBody" : "MarketSheet_NotSaved")).font(PPFont.medium(17)).foregroundStyle(.secondary)
                    }
                    PPMarketItemIdentity(context: conflict.latest)
                    VStack(spacing: 0) {
                        if !conflict.latest.branch.isEmpty {
                            PPMarketFact(label: marketText("MarketSheet_Branch"), value: conflict.latest.branch)
                            Divider()
                        }
                        PPMarketFact(label: marketText("MarketSheet_Previous"), value: String(conflict.previous))
                        Divider()
                        PPMarketFact(label: marketText("MarketSheet_Current"), value: String(conflict.latest.item.stock))
                        Divider()
                        PPMarketFact(label: marketText("MarketSheet_Entered"), value: String(conflict.proposed))
                    }
                    .padding(.horizontal, 16).padding(.vertical, 6)
                    .background(PPMarketStyle.inset, in: RoundedRectangle(cornerRadius: 18))
                } controls: {
                    Button(marketText("MarketSheet_ReviewCount")) {
                        reviewedAttempt = true
                        revised = conflict.latest
                        self.conflict = nil
                    }.buttonStyle(PPMarketPrimaryButton())
                }
                .navigationTitle(marketText(conflict.uncertain ? "MarketSheet_PendingTitle" :
                    (conflict.previous == conflict.latest.item.stock ? "MarketSheet_Updated" : "MarketSheet_SaveChanged")))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(marketText("Cancel")) { dismiss() }
                    }
                }
            }.tint(PPMarketStyle.accent)
        } else {
            PPProviderInventoryQuantityPad(title: context.title, imageURL: context.imageURL,
                                           sku: context.item.sku, quantity: context.item.stock, market: context) { total in
                if let latest = commit(total, context.item) {
                    conflict = Conflict(latest: latest, previous: context.item.stock, proposed: total, uncertain: false)
                }
            }
        }
    }
}


/// The quantity mode of Admin's inventory pad. Only the owning inventory can
/// validate the snapshot and send a command. No cost or ledger data is needed.
struct PPProviderInventoryQuantityPad: View {
    static let limit = 9_007_199_254_740_991
    static let height: CGFloat = 585

    let title: String
    let imageURL: URL?
    let sku: String
    let reference: Int
    let onCommit: (Int) -> Void
    let market: PPMarketItemContext?
    @State private var replaceOnDigit = true

    @Environment(\.dismiss) private var dismiss
    @Environment(\.layoutDirection) private var direction
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var sizeClass
    @FocusState private var focused: Bool
    @GestureState private var scrubSteps = 0
    @State private var input: String
    @State private var submitting = false

    init(title: String, imageURL: URL?, sku: String?, quantity: Int,
         market: PPMarketItemContext? = nil, onCommit: @escaping (Int) -> Void) {
        self.market = market
        self.title = title
        self.imageURL = imageURL
        self.sku = sku ?? ""
        self.reference = quantity
        self.onCommit = onCommit
        _input = State(initialValue: quantity == 0 ? "" : String(quantity))
    }

    private var value: Int { Int(input) ?? 0 }
    private var difference: Int { value - reference }
    private var tone: Color {
        difference == 0 ? AdminSurface.emerald : (difference < 0 ? AdminSurface.crimson : AdminSurface.amber)
    }
    private var wide: Bool {
        sizeClass == .regular && (market == nil ? !typeSize.isAccessibilitySize : typeSize < .xxLarge)
    }
    private var variance: String {
        if difference == 0 { return Language.get("TactilePad_Matched_Badge", alter: nil) }
        let key = difference < 0 ? "TactilePad_Deficit_Badge" : "TactilePad_Surplus_Badge"
        return String(format: Language.get(key, alter: nil), abs(difference).englishDigits,
                      Language.get("Units", alter: nil), "")
    }

    var body: some View {
        Group {
            if let market { marketPad(market) } else { standardPad }
        }
        .disabled(submitting)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear { focused = UIDevice.current.userInterfaceIdiom == .pad }
        .onKeyPress { event in
            if event.key == .delete || event.key == .deleteForward { erase(); return .handled }
            if event.characters.count == 1, let digit = event.characters.first?.wholeNumberValue, (0...9).contains(digit) {
                append(digit)
                return .handled
            }
            return .ignored
        }
    }

    private func marketPad(_ context: PPMarketItemContext) -> some View {
        NavigationStack {
            PPMarketPage {
                if wide {
                    HStack(alignment: .top, spacing: 18) {
                        VStack(spacing: 14) {
                            PPMarketItemIdentity(context: context)
                            comparison(context)
                            marketPresets
                        }
                        .frame(maxWidth: .infinity)
                        keypad.environment(\.layoutDirection, .leftToRight)
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    VStack(spacing: 12) {
                        PPMarketItemIdentity(context: context)
                        comparison(context)
                        marketPresets
                        keypad.environment(\.layoutDirection, .leftToRight)
                    }
                }
            } controls: {
                let title = value == reference ? marketText("MarketSheet_NoChange") :
                    String(format: marketText("MarketSheet_SaveCount"), value.englishDigits)
                Button(title) {
                    commit()
                }
                .buttonStyle(PPMarketPrimaryButton())
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("inventory.quantity.confirm")
            }
            .buttonStyle(QuantityPressStyle())
            .navigationTitle(marketText("MarketSheet_AdjustQuantity"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.backward")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.primary)
                            .frame(width: 34, height: 34).background(PPMarketStyle.inset, in: Circle())
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel(marketText("MarketSheet_Back"))
                    .keyboardShortcut(.cancelAction)
                }
            }
        }
        .tint(PPMarketStyle.accent)
    }

    private var stackCount: Bool {
        typeSize >= .xLarge || max(input.count, String(reference).count) > 4 || wide
    }

    private func comparison(_ context: PPMarketItemContext) -> some View {
        PPMarketTicket {
            VStack(alignment: .leading, spacing: 12) {
                PPMarketBranchLabel(title: context.branchStock)
                comparedCounts
            }
            .padding(.vertical, 16)
        } footer: {
            let sign = difference > 0 ? "+" : ""
            let change = difference == 0 ? marketText("MarketSheet_Matched") :
                String(format: marketText("MarketSheet_Delta"), "\u{2066}" + sign + String(difference) + "\u{2069}")
            Label(change, systemImage: "shippingbox")
                .font(PPFont.bold(16, relativeTo: .headline)).monospacedDigit()
                .accessibilityLabel(difference == 0 ? change : variance)
        }
    }

    private var comparedCounts: some View {
        let layout = stackCount ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) :
            AnyLayout(HStackLayout(alignment: .center, spacing: 8))
        return layout {
            figure(marketText("MarketSheet_CurrentShort"), reference)
                .accessibilityElement(children: .combine)
            if !stackCount { Spacer(minLength: 0) }
            Image(systemName: stackCount ? "arrow.down" : "arrow.forward")
                .foregroundStyle(PPMarketStyle.gold).accessibilityHidden(true)
            if !stackCount { Spacer(minLength: 0) }
            figure(marketText("MarketSheet_New"), value)
                .foregroundStyle(PPMarketStyle.gold)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(marketText("MarketSheet_Entered"))
                .accessibilityValue(value.englishDigits)
                .accessibilityAdjustableAction { action in
                    switch action {
                    case .increment: adjust(1)
                    case .decrement: adjust(-1)
                    @unknown default: break
                    }
                }
        }
        .contentShape(Rectangle())
        .simultaneousGesture(scrub)
        .onChange(of: scrubSteps) { _, next in applyScrub(next) }
    }

    private func figure(_ label: String, _ total: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: label).font(PPFont.medium(16, relativeTo: .subheadline))
            HStack(alignment: .lastTextBaseline, spacing: 3) {
                Text(verbatim: total.englishDigits)
                    .font(PPFont.bold(31, relativeTo: .title)).monospacedDigit()
                    .contentTransition(reduceMotion ? .identity : .numericText())
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: total)
                if !stackCount {
                    Text(marketUnit(total)).font(PPFont.medium(14, relativeTo: .caption))
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var marketPresets: some View {
        let vertical = wide || typeSize >= .xxLarge || String(reference).count > 5
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 7))
        return layout {
            marketPreset(String(format: marketText("MarketSheet_Restore"), reference.englishDigits)) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                input = String(reference)
                replaceOnDigit = true
            }
            marketPreset(marketText("MarketSheet_Zero"), action: clear)
                .accessibilityLabel(marketText("TactilePad_A11y_Clear"))
            marketPreset("\u{2066}+1\u{2069}") { adjust(1) }.disabled(value >= Self.limit)
                .accessibilityLabel(marketText("MarketSheet_PlusOne"))
        }
    }

    private func marketPreset(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: title).font(PPFont.bold(15, relativeTo: .subheadline))
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(PPMarketStyle.accent)
                .padding(.horizontal, 5).padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(PPMarketStyle.inset, in: RoundedRectangle(cornerRadius: 13))
        }
    }

    private var scrub: some Gesture {
        DragGesture(minimumDistance: 12).updating($scrubSteps) { gesture, steps, _ in
            guard steps == 0, abs(gesture.translation.width) > abs(gesture.translation.height) else { return }
            steps = Int(gesture.translation.width / 30)
        }
    }

    private func applyScrub(_ next: Int) {
        if next != 0 { adjust(next * (direction == .rightToLeft ? -1 : 1)) }
    }


    private var standardPad: some View {
        VStack(spacing: 0) {
            Capsule().fill(AdminSurface.hairline).frame(width: 36, height: 4.5)
                .padding(.top, 10).accessibilityHidden(true)
            HStack {
                Text(Language.get("EditQuantity", alter: nil))
                    .font(PPFont.bold(19, relativeTo: .headline)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .bold))
                        .foregroundStyle(AdminSurface.secondaryText)
                        .frame(width: 32, height: 32).background(AdminSurface.cardElevated, in: Circle())
                        .overlay(Circle().stroke(AdminSurface.hairline, lineWidth: 0.8))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(Language.get("Cancel", alter: nil))
                .keyboardShortcut(.cancelAction)
            }
            ScrollView {
                if wide {
                    HStack(alignment: .top, spacing: AdminSpacing.lg) {
                        VStack(spacing: 14) {
                            specimen
                            readout
                            presets
                        }.frame(maxWidth: 340)
                        Divider()
                        keypad
                    }
                } else {
                    VStack(spacing: 8) {
                        specimen
                        readout
                        ScrollView(.horizontal, showsIndicators: false) { presets }
                        keypad
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            confirmation.padding(.top, 12).padding(.bottom, 14)
        }
        .padding(.horizontal, AdminSpacing.screenMargin)
        .foregroundStyle(AdminSurface.primaryText)
        .background(AdminSurface.background.ignoresSafeArea())
        .buttonStyle(QuantityPressStyle())
    }

    private var specimen: some View {
        HStack(spacing: AdminSpacing.md) {
            AdminRemoteImage(url: imageURL, contentMode: .fill, targetSize: CGSize(width: 48, height: 48)) {
                Image(systemName: "shippingbox.fill").foregroundStyle(AdminSurface.primary)
            }
            .frame(width: 48, height: 48)
            .background(AdminSurface.cardElevated)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: title).font(PPFont.bold(16, relativeTo: .headline))
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(spacing: 6))
                layout {
                    if !sku.isEmpty {
                        Text(verbatim: sku).font(AdminType.caption1Bold)
                            .lineLimit(1).truncationMode(.middle)
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(AdminSurface.cardElevated, in: RoundedRectangle(cornerRadius: 4))
                    }
                    Text(verbatim: referenceText).font(AdminType.caption1).layoutPriority(1)
                }.foregroundStyle(AdminSurface.secondaryText)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(AdminSurface.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var referenceText: String {
        String(format: Language.get("TactilePad_Match_Ref", alter: nil),
               Language.get("TactilePad_Book_Stock", alter: nil), reference.englishDigits)
    }

    private var readout: some View {
        VStack(spacing: 6) {
            HStack(alignment: .lastTextBaseline, spacing: 6) {
                Text(verbatim: value.englishDigits)
                    .font(PPFont.bold(wide ? 60 : 48, relativeTo: .largeTitle))
                    .lineLimit(1).minimumScaleFactor(0.3)
                    .contentTransition(reduceMotion ? .identity : .numericText())
                    .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.8), value: input)
                    .accessibilityLabel(Language.get("EditQuantity", alter: nil))
                    .accessibilityValue(value.englishDigits)
                    .accessibilityAdjustableAction { action in
                        switch action {
                        case .increment: adjust(1)
                        case .decrement: adjust(-1)
                        @unknown default: break
                        }
                    }
                Text(Language.get("Units", alter: nil)).font(AdminType.headlineBold)
                    .foregroundStyle(AdminSurface.secondaryText)
                if !input.isEmpty {
                    Button(action: clear) {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(AdminSurface.secondaryText)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel(Language.get("TactilePad_Clear", alter: nil))
                }
            }
            .contentShape(Rectangle())
            .simultaneousGesture(scrub)
            .onChange(of: scrubSteps) { _, next in applyScrub(next) }
            Label(variance, systemImage: difference == 0 ? "checkmark.seal.fill" :
                    (difference < 0 ? "exclamationmark.triangle.fill" : "arrow.up.right.circle.fill"))
                .font(PPFont.bold(13, relativeTo: .caption)).foregroundStyle(tone)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(tone.opacity(0.12), in: Capsule())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(AdminSurface.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(tone.opacity(0.35), lineWidth: 1))
    }

    private var presets: some View {
        let layout = wide ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            preset(referenceText, "equal.circle.fill", AdminSurface.emerald) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                input = String(reference)
            }
            preset(Language.get("TactilePad_Zero_Shelf", alter: nil), "slash.circle.fill", AdminSurface.crimson, clear)
            preset("+1", nil, AdminSurface.primaryText) { adjust(1) }.disabled(value >= Self.limit)
        }
    }

    private func preset(_ title: String, _ symbol: String?, _ color: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol) }
                Text(verbatim: title)
            }
            .font(PPFont.bold(13, relativeTo: .caption)).foregroundStyle(color)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(color.opacity(symbol == nil ? 0.06 : 0.12), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(color.opacity(0.35), lineWidth: 0.8))
            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
    }

    private var keypad: some View {
        Grid(horizontalSpacing: 10, verticalSpacing: 8) {
            ForEach(0..<4, id: \.self) { row in
                GridRow {
                    ForEach(0..<3, id: \.self) { column in
                        key(row * 3 + column + 1)
                    }
                }
            }
        }
    }

    private func key(_ index: Int) -> some View {
        let digit = index == 11 ? 0 : index
        let label: String = switch index {
        case 10: marketText(market == nil ? "TactilePad_A11y_Clear" : "MarketSheet_MinusOne")
        case 12: Language.get("TactilePad_A11y_Backspace", alter: nil)
        default: String(format: Language.get("TactilePad_A11y_Key", alter: nil), digit.englishDigits)
        }
        return Button {
            switch index {
            case 10:
                if market != nil { adjust(-1) } else { clear() }
            case 12: erase()
            default: append(digit)
            }
        } label: {
            Group {
                if index == 10 && market != nil {
                    Image(systemName: "minus").font(.title3.weight(.medium))
                } else if index == 10 {
                    Text(verbatim: "C").font(AdminType.headlineBold).foregroundStyle(AdminSurface.crimson)
                } else if index == 12 {
                    Image(systemName: "delete.left.fill").foregroundStyle(AdminSurface.secondaryText)
                } else {
                    Text(verbatim: digit.englishDigits).font(PPFont.bold(wide ? 28 : 24, relativeTo: .title2))
                }
            }
            .frame(maxWidth: .infinity, minHeight: wide ? 56 : 48)
            .background(keyBackground(index), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(market == nil ? AdminSurface.hairline : .clear, lineWidth: 0.8))
            .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
        .disabled(market != nil && index == 10 && value == 0)
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in
            if index == 12 { clear() }
        })
    }

    private func keyBackground(_ index: Int) -> Color {
        if market != nil { return index == 10 || index == 12 ? .clear : PPMarketStyle.inset }
        return index == 10 ? AdminSurface.crimson.opacity(0.08) :
            (index == 12 ? AdminSurface.cardElevated : AdminSurface.card)
    }

    private func commit() {
        guard !submitting, (0...Self.limit).contains(value) else { return }
        submitting = true
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        onCommit(value)
    }

    private var confirmation: some View {
        let matched = difference == 0
        let title = String(format: Language.get(matched ? "TactilePad_Commit_Matched_Qty" : "TactilePad_Commit_Qty", alter: nil),
                           value.englishDigits)
        return Button(action: commit) {
            Label(title, systemImage: matched ? "checkmark.circle.fill" : "arrow.up.circle.fill")
                .font(AdminType.headlineBold).foregroundStyle(.white)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 48).padding(.horizontal, 10)
                .background(matched ? AdminSurface.emerald : AdminSurface.primary, in: RoundedRectangle(cornerRadius: 14))
        }
        .keyboardShortcut(.defaultAction)
        .accessibilityIdentifier("inventory.quantity.confirm")
    }

    private func append(_ digit: Int) {
        let prefix = market != nil && replaceOnDigit ? "" : input
        guard let number = Int(prefix + String(digit)), number <= Self.limit else {
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            return
        }
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        replaceOnDigit = false
        input = String(number)
    }

    private func adjust(_ delta: Int) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        replaceOnDigit = false
        input = String(min(Self.limit, max(0, value + delta)))
    }

    private func clear() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        replaceOnDigit = false
        input = ""
    }

    private func erase() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        replaceOnDigit = false
        if !input.isEmpty { input.removeLast() }
    }
}

private struct QuantityPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.93 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.16, dampingFraction: 0.65), value: configuration.isPressed)
    }
}
