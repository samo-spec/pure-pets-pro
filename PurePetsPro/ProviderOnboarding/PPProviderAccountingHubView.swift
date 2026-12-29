import SwiftUI
import UIKit
import ImageIO

// Presentation only. The callable owns totals, permissions, currency grouping and paging.
enum PPFinanceFormat {
    static var locale: Locale { Locale(identifier: Language.isRTL() ? "ar" : "en") }
    static func label(_ key: String) -> String { Language.get("PartnerFinance_" + key, alter: nil) }
    static func money(_ raw: Any?, _ currency: String) -> String {
        guard let amount = raw as? NSNumber, amount.doubleValue.isFinite, currency.count == 3 else { return "—" }
        let format = NumberFormatter()
        format.locale = locale
        format.numberStyle = .currencyISOCode
        format.currencyCode = currency
        return format.string(from: amount) ?? "—"
    }
    static func rate(_ raw: Any?) -> String {
        guard let n = raw as? NSNumber, n.doubleValue.isFinite, (0...100).contains(n.doubleValue) else { return "—" }
        return (n.doubleValue / 100).formatted(.percent.precision(.fractionLength(0...4)).locale(locale))
    }
    static func localized(_ raw: Any?) -> String {
        if let s = raw as? String { return s }
        let pair = raw as? [String: String] ?? [:]
        let keys = Language.isRTL() ? ["ar", "en"] : ["en", "ar"]
        return keys.compactMap { pair[$0] }.first(where: { !$0.isEmpty }) ?? ""
    }
    static func date(_ raw: Any?) -> String {
        let value: Date?
        if let number = raw as? NSNumber {
            value = Date(timeIntervalSince1970: number.doubleValue / 1000)
        } else if let input = raw as? String {
            let parser = ISO8601DateFormatter()
            parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            value = parser.date(from: input) ?? ISO8601DateFormatter().date(from: input)
        } else { value = nil }
        guard let value else { return "—" }
        return value.formatted(.dateTime.day().month(.abbreviated).year().locale(locale))
    }
    static func utcDay(_ value: Date) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = .current
        let day = gregorian.dateComponents([.year, .month, .day], from: value)
        return String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
    }
}

extension Notification.Name {
    static let ppProviderFinanceChanged = Notification.Name("PPProviderFinanceChanged")
}

@MainActor
private final class PPProviderBalance: ObservableObject {
    typealias Row = [String: Any]
    @Published var buckets: [Row] = []
    @Published var summary: Row = [:]
    @Published var failed = false
    @Published var loading = false
    private var generation = UUID()
    func reset() {
        generation = UUID()
        buckets = []
        summary = [:]
        failed = false
        loading = false
    }
    func reload(_ profile: String, owner: String, dates: Row = [:], done: @escaping () -> Void = {}) {
        reset()
        guard !owner.isEmpty, owner == PPDeliveryCompanyService.currentAccountUID() else { failed = true; done(); return }
        let captured = generation
        loading = true
        var payload = dates
        payload["profileId"] = profile
        PPProviderApplicationManager.shared().readFinance("getMyProviderAccountingSummary", payload: payload) { value, error in
            defer { done() }
            guard captured == self.generation else { return }
            self.loading = false
            guard owner == PPDeliveryCompanyService.currentAccountUID(), error == nil,
                  let row = value as? Row, row["profileId"] as? String == profile,
                  let totals = row["totals"] as? [Row] else { self.failed = true; return }
            let codes = totals.compactMap { $0["currency"] as? String }
            guard totals.count == Set(codes).count, codes.allSatisfy({ $0.count == 3 }) else { self.failed = true; return }
            self.buckets = totals
            self.summary = row
        }
    }
}

// The subscription inventory keeps each agreement separate, including accounts with multiple businesses.
@MainActor
struct PPProviderBalanceLink: View {
    let profile: String
    let owner: String
    let open: () -> Void
    @StateObject private var balance = PPProviderBalance()
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 6) {
                Label(PPFinanceFormat.label("title"), systemImage: "banknote")
                    .font(PPBrandFont.bold(17, relativeTo: .headline))
                if balance.loading { ProgressView() }
                else if balance.failed { Text(PPFinanceFormat.label("details")) }
                else if balance.buckets.isEmpty { Text(PPFinanceFormat.label("emptyLedger")) }
                else {
                    ForEach(balance.buckets.indices, id: \.self) { index in
                        let bucket = balance.buckets[index]
                        Text(PPFinanceFormat.label("pending") + " · " +
                             PPFinanceFormat.money(bucket["pendingBalance"], bucket["currency"] as? String ?? ""))
                    }
                }
            }
            .font(PPBrandFont.medium(15, relativeTo: .subheadline))
            .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
            .foregroundStyle(PPProPalette.resolve(scheme).accentText)
            .contentShape(Rectangle())
        }
        .buttonStyle(PPProHomeControlStyle())
        .accessibilityIdentifier("pro.finance.open")
        .onAppear { balance.reload(profile, owner: owner) }
        .onChange(of: phase) { _, state in
            if state == .active { balance.reload(profile, owner: owner) }
            if state == .background { balance.reset() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .ppProviderFinanceChanged)) { _ in
            if phase == .active { balance.reload(profile, owner: owner) }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("PPProSessionTransitionWillBeginNotification"))) { _ in
            balance.reset()
        }
        .privacySensitive()
    }
}

private struct PPFinanceReceipt: Identifiable {
    let id = UUID()
    let data: Data
    let pdf: Bool
}

// Only raster pages are displayed. No file URL, external PDF action or persistent receipt cache.
private struct PPFinanceDocument: View {
    let receipt: PPFinanceReceipt
    @Environment(\.dismiss) private var dismiss
    @State private var index = 1
    @State private var count = 1
    @State private var image: UIImage?
    @State private var failed = false
    var body: some View {
        NavigationStack {
            VStack {
                if let image {
                    ScrollView([.horizontal, .vertical]) {
                        Image(uiImage: image).resizable().scaledToFit()
                            .frame(width: min(820, image.size.width))
                            .accessibilityLabel(PPFinanceFormat.label("receipt"))
                    }
                } else if failed { Text(PPFinanceFormat.label("failure")) }
                else { ProgressView() }
                if count > 1 {
                    Stepper("\(index) / \(count)", value: $index, in: 1...count).padding()
                }
            }
            .navigationTitle(PPFinanceFormat.label("receipt"))
            .toolbar { Button(Language.get("Close", alter: nil)) { dismiss() } }
            .task(id: index) { render() }
        }.privacySensitive()
    }
    private func render() {
        image = nil
        failed = false
        if receipt.pdf, let provider = CGDataProvider(data: receipt.data as CFData),
           let document = CGPDFDocument(provider), let page = document.page(at: index) {
            count = document.numberOfPages
            let raw = page.getBoxRect(.mediaBox)
            let span = max(raw.width, raw.height)
            guard span.isFinite, span > 0, raw.width > 0, raw.height > 0 else { failed = true; return }
            let rotated = page.rotationAngle % 180 != 0
            let size = CGSize(width: max(1, (rotated ? raw.height : raw.width) / span * 1800),
                              height: max(1, (rotated ? raw.width : raw.height) / span * 1800))
            let bounds = CGRect(origin: .zero, size: size)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            image = UIGraphicsImageRenderer(size: size, format: format).image { renderer in
                let cg = renderer.cgContext
                cg.setFillColor(UIColor.white.cgColor)
                cg.fill(bounds)
                cg.translateBy(x: 0, y: size.height)
                cg.scaleBy(x: 1, y: -1)
                cg.concatenate(page.getDrawingTransform(.mediaBox, rect: bounds, rotate: 0, preserveAspectRatio: true))
                cg.drawPDFPage(page)
            }
        } else if !receipt.pdf, let source = CGImageSourceCreateWithData(receipt.data as CFData, nil),
                  let page = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 1800
                  ] as CFDictionary) {
            image = UIImage(cgImage: page)
        } else { failed = true }
    }
}

@MainActor
struct PPProviderAccountingHubView: View {
    typealias Row = [String: Any]
    let profileID: String
    let owner: String
    var initialOrderID = ""
    var payoutsFirst = false
    let showPlan: () -> Void
    let close: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.scenePhase) private var phase
    @StateObject private var balance = PPProviderBalance()
    @State private var generation = UUID()
    @State private var currency = ""
    @State private var status = "all"
    @State private var payouts = false
    @State private var orderID = ""
    @State private var records: [Row] = []
    @State private var cursor: String?
    @State private var loading = false
    @State private var failed = false
    @State private var useDates = false
    @State private var from = Date.now.addingTimeInterval(-29 * 86400)
    @State private var to = Date.now
    @State private var receipt: PPFinanceReceipt?
    @State private var receiptPending = ""
    @State private var receiptFailed = ""
    @State private var copied = ""
    @State private var started = false
    private var palette: PPProPalette { .resolve(scheme) }
    private var current: Bool {
        !owner.isEmpty && owner == PPDeliveryCompanyService.currentAccountUID() &&
        !PPProSessionCoordinator.shared().isSuspendedOrLocked && !PPProSessionCoordinator.shared().isTransitionInProgress
    }
    private var dates: Row {
        useDates ? ["fromDate": PPFinanceFormat.utcDay(from), "toDate": PPFinanceFormat.utcDay(to)] : [:]
    }
    private func label(_ key: String) -> String { PPFinanceFormat.label(key) }
    private var bucket: Row? { balance.buckets.first { ($0["currency"] as? String) == currency } }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: close) { Image(systemName: "xmark").frame(width: 44, height: 44) }
                    .accessibilityLabel(Language.get("Close", alter: nil))
                Text(label("title")).font(PPBrandFont.bold(20, relativeTo: .title2))
                    .frame(maxWidth: .infinity).accessibilityAddTraits(.isHeader)
                Button { refresh() } label: { Image(systemName: "arrow.clockwise").frame(width: 44, height: 44) }
                    .disabled(loading || balance.loading).accessibilityLabel(Language.get("ProSubscriptions_Refresh", alter: nil))
            }.padding(.horizontal, 12)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    if balance.failed {
                        retry { refresh() }
                    } else if balance.loading {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        if balance.buckets.count > 1 {
                            Picker(label("currency"), selection: Binding(get: { currency }, set: { currency = $0; reloadStream() })) {
                                ForEach(balance.buckets.compactMap { $0["currency"] as? String }, id: \.self) { code in
                                    Text(verbatim: code).tag(code)
                                }
                            }.pickerStyle(.menu)
                        }
                        hero
                        filters
                        if records.isEmpty && !loading && !failed {
                            Text(label(payouts ? "emptyPayouts" : "emptyLedger")).foregroundStyle(palette.secondary)
                        }
                        ForEach(records.indices, id: \.self) { index in
                            let row = records[index]
                            if payouts {
                                settlement(row).id(row["settlementId"] as? String)
                            } else {
                                entry(row).id(row["id"] as? String)
                            }
                        }
                        if loading { ProgressView().frame(maxWidth: .infinity) }
                        else if failed { retry { loadPage(cursor) } }
                        else if let cursor {
                            Button(label("more")) { loadPage(cursor) }.frame(minHeight: 48)
                        }
                    }
                }
                .padding(20).frame(maxWidth: 720, alignment: .leading).frame(maxWidth: .infinity)
            }
            .refreshable { await withCheckedContinuation { continuation in
                refresh { continuation.resume() }
            } }
        }
        .background(palette.canvas.ignoresSafeArea())
        .foregroundStyle(palette.text).tint(palette.accentText)
        .font(PPBrandFont.medium(16, relativeTo: .body))
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
        .privacySensitive()
        .accessibilityIdentifier("pro.finance.hub")
        .onAppear {
            guard !started else { return }
            started = true
            payouts = payoutsFirst
            orderID = initialOrderID
            refresh()
        }
        .onDisappear { reset(); started = false }
        .onChange(of: phase) { _, next in
            if next == .background { reset() }
            if next == .active { refresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .ppProviderFinanceChanged)) { _ in
            if phase == .active { refresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("PPProSessionTransitionWillBeginNotification"))) { _ in
            reset()
            close()
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("PPProSessionDidSuspendNotification"))) { _ in
            reset()
        }
        .sheet(item: $receipt) { document in PPFinanceDocument(receipt: document) }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let bucket {
                Text(label("pending")).foregroundStyle(palette.secondary)
                Text(PPFinanceFormat.money(bucket["pendingBalance"], currency))
                    .font(PPBrandFont.bold(34, relativeTo: .largeTitle))
                    .accessibilityIdentifier("pro.finance.pending")
                fact("settled", PPFinanceFormat.money(bucket["settledBalance"], currency))
                fact("gross", PPFinanceFormat.money(bucket["grossSales"], currency))
                fact("commission", PPFinanceFormat.money(bucket["platformCommission"], currency))
            }
            let plan = PPFinanceFormat.localized(balance.summary["activePlanName"])
            let rate = PPFinanceFormat.rate(balance.summary["activeCommissionRate"])
            Button(action: showPlan) {
                Label([plan.isEmpty ? label("plan") : plan, rate == "—" ? "" : rate].filter { !$0.isEmpty }
                    .joined(separator: " · "), systemImage: "doc.text")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).foregroundStyle(palette.accentText)
            }.buttonStyle(PPProHomeControlStyle())
            if let hold = balance.summary["payoutHoldReason"] as? String, !hold.isEmpty {
                Label(label("hold"), systemImage: "lock").foregroundStyle(palette.secondary)
            }
            if balance.summary["lastSettlementAt"] as? String != nil {
                fact("last", PPFinanceFormat.date(balance.summary["lastSettlementAt"]))
            }
        }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 22))
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker(label("activity"), selection: Binding(get: { payouts }, set: { payouts = $0; reloadStream() })) {
                Text(label("ledger")).tag(false)
                Text(label("payouts")).tag(true)
            }.pickerStyle(.segmented)

            if !payouts {
                Picker(label("status"), selection: $status) {
                    ForEach(["all", "pending", "settled", "voided"], id: \.self) { value in
                        Text(label(value == "all" ? value : "state_" + value)).tag(value)
                    }
                }.pickerStyle(.menu).onChange(of: status) { _, _ in reloadStream() }
                if !orderID.isEmpty {
                    Button(label("clearOrder")) { orderID = ""; reloadStream() }.frame(minHeight: 44)
                }
            }
            Toggle(label("dateRange"), isOn: $useDates)
                .onChange(of: useDates) { _, _ in refresh() }
            if useDates {
                DatePicker(label("from"), selection: $from, in: ...to, displayedComponents: .date)
                    .onChange(of: from) { _, _ in refresh() }
                DatePicker(label("to"), selection: $to, in: from...Date.now, displayedComponents: .date)
                    .onChange(of: to) { _, _ in refresh() }
                Text(label("utc")).font(PPBrandFont.regular(14, relativeTo: .footnote)).foregroundStyle(palette.secondary)
            }
        }
    }

    private func fact(_ key: String, _ value: String) -> some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3)) :
            AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
        return layout {
            Text(label(key)).foregroundStyle(palette.secondary)
            Text(verbatim: value).frame(maxWidth: .infinity, alignment: size.isAccessibilitySize ? .leading : .trailing)
        }.accessibilityElement(children: .combine)
    }

    private func entry(_ row: Row) -> some View {
        let state = row["status"] as? String ?? ""
        let title = ["pending", "settled", "voided"].contains(state) ? label("state_" + state) : label("ledger")
        return DisclosureGroup {
            VStack(alignment: .leading, spacing: 10) {
                if let order = row["orderID"] as? String { fact("order", order) }
                fact("gross", PPFinanceFormat.money(row["grossSaleAmount"], currency))
                fact("rate", PPFinanceFormat.rate(row["commissionRatePercent"]))
                fact("commission", PPFinanceFormat.money(row["platformCommissionAmount"], currency))
            }.padding(.top, 12)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(title + " · " + PPFinanceFormat.date(row["createdAt"])).foregroundStyle(palette.secondary)
                Text(PPFinanceFormat.money(row["providerNetAmount"], currency))
                    .font(PPBrandFont.bold(20, relativeTo: .headline))
            }.frame(minHeight: 48)
        }.padding(16).background(palette.surface, in: RoundedRectangle(cornerRadius: 18))
    }

    private func settlement(_ row: Row) -> some View {
        let id = row["settlementId"] as? String ?? ""
        let ref = row["transferReference"] as? String ?? ""
        return VStack(alignment: .leading, spacing: 10) {
            Text(PPFinanceFormat.date(row["settledAt"])).foregroundStyle(palette.secondary)
            Text(PPFinanceFormat.money(row["netPayoutAmount"], currency)).font(PPBrandFont.bold(22, relativeTo: .title2))
            if row["status"] as? String == "reversed" { Text(label("reversed")) }
            fact("orders", (row["entryCount"] as? NSNumber)?.stringValue ?? "—")
            if !ref.isEmpty {
                Button {
                    guard current else { return }
                    UIPasteboard.general.setItems([["public.utf8-plain-text": ref]], options: [.localOnly: true, .expirationDate: Date.now.addingTimeInterval(120)])
                    copied = id
                } label: {
                    Label(copied == id ? label("copied") : ref, systemImage: "doc.on.doc")
                        .foregroundStyle(palette.accentText).frame(minHeight: 44)
                }.accessibilityHint(label("copy"))
            }
            if row["hasReceipt"] as? Bool == true {
                Button(label("receipt")) { openReceipt(id) }.disabled(!receiptPending.isEmpty).frame(minHeight: 44)
                if receiptPending == id { ProgressView() }
                if receiptFailed == id { Text(label("failure")) }
            }
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 18))
    }
    private func retry(_ action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label("failure")).foregroundStyle(palette.secondary)
            Button(Language.get("TryAgain", alter: nil), action: action).frame(minHeight: 44)
        }
    }

    private func clearStream() {
        generation = UUID()
        records = []
        cursor = nil
        receiptPending = ""
        receiptFailed = ""
        receipt = nil
        copied = ""
        failed = false
        loading = false
    }
    private func reset() {
        balance.reset()
        clearStream()
    }
    private func refresh(done: @escaping () -> Void = {}) {
        clearStream()
        guard current else { balance.reset(); balance.failed = true; done(); return }
        let token = generation
        balance.reload(profileID, owner: owner, dates: dates) {
            guard generation == token, !balance.failed, current else { done(); return }
            if bucket == nil { currency = balance.buckets.first?["currency"] as? String ?? "" }
            done()
            if !currency.isEmpty { loadPage(nil) }
        }
    }
    private func reloadStream() {
        clearStream()
        if !currency.isEmpty { loadPage(nil) }
    }
    private func loadPage(_ after: String?) {
        guard current, !loading, !balance.loading, !currency.isEmpty else { return }
        var payload = dates
        payload["profileId"] = profileID
        payload["currency"] = currency
        payload["pageSize"] = 25
        if !payouts {
            if status != "all" { payload["status"] = status }
            if !orderID.isEmpty { payload["orderID"] = orderID }
        }
        if let after { payload[payouts ? "settlementCursor" : "cursor"] = after }
        let token = generation
        loading = true
        failed = false
        PPProviderApplicationManager.shared().readFinance("getMyProviderLedger", payload: payload) { response, error in
            guard generation == token, current else { return }
            loading = false
            guard error == nil, let result = response as? Row,
                  let page = result[payouts ? "settlements" : "rows"] as? [Row],
                  page.allSatisfy({ $0["currency"] as? String == currency }) else { failed = true; return }
            let key = payouts ? "settlementId" : "id"
            var known = Set(records.compactMap { $0[key] as? String })
            records.append(contentsOf: page.filter { row in
                guard let id = row[key] as? String, !id.isEmpty else { return false }
                return known.insert(id).inserted
            })
            let next = result[payouts ? "nextSettlementCursor" : "nextCursor"] as? String
            cursor = next != after && next?.isEmpty == false ? next : nil
        }
    }
    private func openReceipt(_ id: String) {
        guard current, !id.isEmpty, receiptPending.isEmpty else { return }
        let token = generation
        receiptPending = id
        receiptFailed = ""
        PPProviderApplicationManager.shared().readFinance("getProviderSettlementReceipt", payload: ["settlementId": id]) { raw, error in
            guard token == generation, current else { return }
            receiptPending = ""
            guard error == nil, let result = raw as? Row, result["profileId"] as? String == profileID,
                  let type = result["contentType"] as? String, ["application/pdf", "image/png", "image/jpeg"].contains(type),
                  let encoded = result["contentBase64"] as? String, encoded.utf8.count <= 2796204,
                  let data = Data(base64Encoded: encoded), !data.isEmpty, data.count <= 2 * 1024 * 1024 else {
                receiptFailed = id
                return
            }
            receipt = PPFinanceReceipt(data: data, pdf: type == "application/pdf")
        }
    }
}

