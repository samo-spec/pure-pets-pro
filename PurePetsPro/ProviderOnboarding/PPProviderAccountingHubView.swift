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
    static func date(_ raw: Any?, statement: Bool = false) -> String {
        let value: Date?
        if let number = raw as? NSNumber, number.doubleValue.isFinite {
            value = Date(timeIntervalSince1970: number.doubleValue / 1000)
        } else if let input = raw as? String {
            let parser = ISO8601DateFormatter()
            parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            value = parser.date(from: input) ?? ISO8601DateFormatter().date(from: input)
        } else { value = nil }
        guard let value else { return "—" }
        if statement { return statementDay(value) }
        return value.formatted(.dateTime.day().month(.abbreviated).year().locale(locale))
    }
    // The callable filters whole UTC days. The pickers and statement must use the same day boundary.
    static var statementCalendar: Calendar {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = .gmt
        return gregorian
    }
    static func statementDay(_ value: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = statementCalendar
        formatter.timeZone = statementCalendar.timeZone
        formatter.dateStyle = .medium
        return formatter.string(from: value)
    }
    static func utcDay(_ value: Date) -> String {
        let day = statementCalendar.dateComponents([.year, .month, .day], from: value)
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
    enum Failure { case unavailable, denied }
    @Published private(set) var failure: Failure?
    var failed: Bool { failure != nil }
    @Published var loading = false
    private var generation = UUID()
    func reset() {
        generation = UUID()
        buckets = []
        summary = [:]
        failure = nil
        loading = false
    }
    func denyAccess() {
        reset()
        failure = .denied
    }
    func reload(_ profile: String, owner: String, dates: Row = [:], done: @escaping () -> Void = {}) {
        reset()
        guard !owner.isEmpty, owner == PPDeliveryCompanyService.currentAccountUID() else { denyAccess(); done(); return }
        let captured = generation
        loading = true
        var payload = dates
        payload["profileId"] = profile
        PPProviderApplicationManager.shared().readFinance("getMyProviderAccountingSummary", payload: payload) { value, error in
            defer { done() }
            guard captured == self.generation else { return }
            self.loading = false
            guard owner == PPDeliveryCompanyService.currentAccountUID() else { self.denyAccess(); return }
            if let error {
                self.failure = PPProviderApplicationManager.isSubscriptionAccessDeniedError(error as NSError) ? .denied : .unavailable
                return
            }
            guard let row = value as? Row, row["profileId"] as? String == profile,
                  let totals = row["totals"] as? [Row] else { self.failure = .unavailable; return }
            let codes = totals.compactMap { $0["currency"] as? String }
            guard totals.count == Set(codes).count, codes.allSatisfy({ $0.count == 3 }) else { self.failure = .unavailable; return }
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
                    Stepper(value: $index, in: 1...count) {
                        Text(verbatim: String(format: PPFinanceFormat.label("receiptPage"),
                                              locale: PPFinanceFormat.locale, index, count))
                    }.padding()
                }
            }
            .navigationTitle(PPFinanceFormat.label("receipt"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(Language.get("Close", alter: nil)) { dismiss() }
                }
            }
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

// MARK: - Statement period

private struct PPFinancePeriod: Equatable {
    let from: Date
    let to: Date

    var title: String {
        let first = PPFinanceFormat.statementDay(from)
        return from == to ? first : first + " – " + PPFinanceFormat.statementDay(to)
    }
}

private struct PPFinancePeriodSheet: View {
    private enum Choice { case all, week, month, custom }
    @Environment(\.dismiss) private var dismiss
    @State private var choice: Choice
    @State private var from: Date
    @State private var to: Date
    private let today: Date
    let apply: (PPFinancePeriod?) -> Void

    init(period: PPFinancePeriod?, apply: @escaping (PPFinancePeriod?) -> Void) {
        let calendar = PPFinanceFormat.statementCalendar
        let day = calendar.startOfDay(for: .now)
        today = day
        let end = min(period?.to ?? day, day)
        let start = min(period?.from ?? calendar.date(byAdding: .day, value: -29, to: end) ?? end, end)
        let initial: Choice
        if period == nil { initial = .all }
        else if end == day, start == calendar.date(byAdding: .day, value: -6, to: day) { initial = .week }
        else if end == day, start == calendar.dateInterval(of: .month, for: day)?.start { initial = .month }
        else { initial = .custom }
        _choice = State(initialValue: initial)
        _from = State(initialValue: start)
        _to = State(initialValue: end)
        self.apply = apply
    }

    private var selection: PPFinancePeriod? {
        let calendar = PPFinanceFormat.statementCalendar
        switch choice {
        case .all: return nil
        case .week: return .init(from: calendar.date(byAdding: .day, value: -6, to: today) ?? today, to: today)
        case .month: return .init(from: calendar.dateInterval(of: .month, for: today)?.start ?? today, to: today)
        case .custom: return .init(from: calendar.startOfDay(for: from), to: calendar.startOfDay(for: to))
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(PPFinanceFormat.label("dateRange"), selection: $choice) {
                        Text(PPFinanceFormat.label("allDates")).tag(Choice.all)
                        Text(PPFinanceFormat.label("week")).tag(Choice.week)
                        Text(PPFinanceFormat.label("month")).tag(Choice.month)
                        Text(PPFinanceFormat.label("customDates")).tag(Choice.custom)
                    }.pickerStyle(.inline).labelsHidden()
                    if choice == .custom {
                        DatePicker(PPFinanceFormat.label("from"), selection: $from, in: ...to, displayedComponents: .date)
                        DatePicker(PPFinanceFormat.label("to"), selection: $to, in: from...today, displayedComponents: .date)
                    } else if let selection {
                        Text(verbatim: selection.title).foregroundStyle(.secondary)
                    }
                } footer: {
                    Text(PPFinanceFormat.label("dateBasis") + " " + PPFinanceFormat.label("utc"))
                }
            }
            .navigationTitle(PPFinanceFormat.label("dateRange"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(Language.get("Cancel", alter: nil)) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(Language.get("Apply", alter: nil)) { apply(selection); dismiss() }
                }
            }
        }
        .environment(\.calendar, PPFinanceFormat.statementCalendar)
        .environment(\.timeZone, PPFinanceFormat.statementCalendar.timeZone)
        .privacySensitive()
    }
}

// MARK: - Statement paper

private struct PPStatementPaper: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = min(23, rect.width / 2, rect.height / 2)
        let count = max(1, Int((rect.width / 14).rounded()))
        let step = rect.width / CGFloat(count)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
        path.addQuadCurve(to: CGPoint(x: rect.minX + radius, y: rect.minY), control: rect.origin)
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + radius),
                          control: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        for index in 0..<count {
            let x = rect.maxX - CGFloat(index) * step
            path.addLine(to: CGPoint(x: x - step / 2, y: rect.maxY - min(step / 2, rect.height / 2)))
            path.addLine(to: CGPoint(x: x - step, y: rect.maxY))
        }
        path.closeSubpath()
        return path
    }
}

private struct PPStatementArtwork: View {
    var body: some View {
        ZStack {
            Ellipse().fill(Color.black.opacity(0.08)).frame(width: 76, height: 5).offset(y: 30)
            RoundedRectangle(cornerRadius: 5).fill(Color(uiColor: .ppPrimary).opacity(0.45))
                .frame(width: 36, height: 44).rotationEffect(.degrees(-15)).offset(x: -12, y: 5)
            RoundedRectangle(cornerRadius: 5).fill(Color(uiColor: .ppPressedAction))
                .frame(width: 36, height: 46).rotationEffect(.degrees(-10)).offset(x: -8, y: 3)
            VStack(spacing: 3) {
                Image(systemName: "pawprint.fill").font(.system(size: 14))
                ForEach(0..<3) { i in
                    Capsule().frame(width: i == 1 ? 16 : 22, height: 2).opacity(0.5)
                }
            }
            .foregroundStyle(Color(uiColor: .ppPrimary))
            .frame(width: 39, height: 53)
            .background(Color.white, in: PPStatementPaper())
            .overlay(PPStatementPaper().stroke(Color(uiColor: .ppPrimary).opacity(0.3), lineWidth: 0.7))
            .rotationEffect(.degrees(8)).offset(x: 4, y: -2)
            Image(systemName: "pawprint.fill").font(.system(size: 11)).foregroundStyle(Color.brown)
                .frame(width: 24, height: 24)
                .background(Color(red: 1, green: 0.83, blue: 0.55), in: Circle())
                .overlay(Circle().inset(by: 2).stroke(Color.orange, lineWidth: 1))
                .shadow(color: Color.orange, radius: 0, x: -1, y: 1).offset(x: 21, y: 16)
            Image(systemName: "sparkle").font(.system(size: 8)).foregroundStyle(.orange).offset(x: 30, y: -21)
            Image(systemName: "sparkle").font(.system(size: 6)).foregroundStyle(.pink).offset(x: -33, y: -11)
        }
        .frame(width: 86, height: 70)
        .accessibilityHidden(true)
    }
}

private struct PPFinanceAmount: View {
    let raw: Any?
    let currency: String
    var prominent = false
    var voided = false

    // Keep the ISO code next to the amount in both directions, with the currency's own precision.
    private var digits: String? {
        guard let amount = raw as? NSNumber, amount.doubleValue.isFinite, currency.count == 3 else { return nil }
        let format = NumberFormatter()
        format.locale = Locale(identifier: "en_US")
        format.numberStyle = .currencyISOCode
        format.currencyCode = currency
        format.positivePrefix = ""
        format.positiveSuffix = ""
        format.negativePrefix = format.minusSign
        format.negativeSuffix = ""
        return format.string(from: amount)
    }

    var body: some View {
        let number = digits
        let value = Text(verbatim: number ?? "—")
            .font(prominent ? PPBrandFont.bold(43, relativeTo: .largeTitle) : PPBrandFont.bold(19, relativeTo: .headline))
            .monospacedDigit().strikethrough(voided)
        let code = Text(verbatim: currency)
            .font(prominent ? PPBrandFont.bold(20, relativeTo: .headline) : PPBrandFont.medium(13, relativeTo: .caption))
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: prominent ? 6 : 3) {
                value
                if number != nil { code }
            }.fixedSize()
            VStack(alignment: Language.isRTL() ? .trailing : .leading, spacing: 1) {
                value.minimumScaleFactor(0.75).fixedSize(horizontal: false, vertical: true)
                if number != nil { code }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(PPFinanceFormat.money(raw, currency))
    }
}

private struct PPFinanceRecord: Identifiable {
    let id: String
    let data: [String: Any]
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @StateObject private var balance = PPProviderBalance()
    @State private var generation = UUID()
    @State private var currency = ""
    @State private var status = "all"
    @State private var payouts = false
    @State private var orderID = ""
    @State private var records: [PPFinanceRecord] = []
    @State private var expandedRecords: Set<String> = []
    @State private var breakdownExpanded = false
    @State private var cursor: String?
    @State private var loading = false
    @State private var failed = false
    @State private var period: PPFinancePeriod?
    @State private var editingPeriod = false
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
        guard let period else { return [:] }
        return ["fromDate": PPFinanceFormat.utcDay(period.from), "toDate": PPFinanceFormat.utcDay(period.to)]
    }
    private func label(_ key: String) -> String { PPFinanceFormat.label(key) }
    private var bucket: Row? { balance.buckets.first { ($0["currency"] as? String) == currency } }

    private var paperField: Color { Color(uiColor: .ppWarmPorcelain) }
    private var ledgerFiltered: Bool { !payouts && (status != "all" || !orderID.isEmpty) }
    private var disclosureMotion: Animation? { reduceMotion ? nil : .easeInOut(duration: 0.2) }

    var body: some View {
        VStack(spacing: 0) {
            heading
            GeometryReader { viewport in
                ScrollView {
                    if balance.loading || !started {
                        progress.frame(minHeight: viewport.size.height * 0.72)
                    } else if balance.failed || balance.summary.isEmpty {
                        accountUnavailable.frame(minHeight: viewport.size.height * 0.72)
                    } else {
                        statementContent
                    }
                }
                .refreshable { await withCheckedContinuation { continuation in
                    refresh { continuation.resume() }
                } }
            }
        }
        .background(paperField.ignoresSafeArea())
        .foregroundStyle(palette.text)
        .font(PPBrandFont.medium(16, relativeTo: .body))
        .buttonStyle(PPProHomeControlStyle())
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
        .task(id: copied) {
            guard !copied.isEmpty else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { copied = "" }
        }
        .sheet(item: $receipt) { document in PPFinanceDocument(receipt: document) }
        .sheet(isPresented: $editingPeriod) {
            PPFinancePeriodSheet(period: period) { selection in
                guard current, period != selection else { return }
                period = selection
                refresh()
            }
            .presentationDetents(size.isAccessibilitySize ? [.large] : [.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .environment(\.locale, PPFinanceFormat.locale)
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
        .tint(palette.accentText)
    }

    private var statementContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            statement
            if let hold = balance.summary["payoutHoldReason"] as? String, !hold.isEmpty {
                Label(label("hold"), systemImage: "lock.fill")
                    .font(PPBrandFont.medium(16, relativeTo: .subheadline))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(uiColor: .ppWarning).opacity(0.14), in: RoundedRectangle(cornerRadius: 18))
                    .padding(.top, 14)
            }
            activityControls.padding(.top, 16)
            activity
        }
        .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 28)
        .frame(maxWidth: 720, alignment: .leading).frame(maxWidth: .infinity)
    }

    private var accountUnavailable: some View {
        let denied = balance.failure == .denied || !current
        return VStack(spacing: 14) {
            Image(systemName: denied ? "lock" : "info.circle")
                .font(.title).foregroundStyle(palette.accentText)
                .frame(width: 64, height: 64).background(palette.accentSoft, in: Circle())
                .accessibilityHidden(true)
            Text(label(denied ? "accessTitle" : "loadTitle"))
                .font(PPBrandFont.bold(23, relativeTo: .title2)).accessibilityAddTraits(.isHeader)
            Text(label(denied ? "accessMessage" : "loadMessage"))
                .foregroundStyle(palette.secondary)
            Button { refresh() } label: {
                Label(Language.get("TryAgain", alter: nil), systemImage: "arrow.clockwise")
                    .font(PPBrandFont.bold(17, relativeTo: .headline))
                    .padding(.horizontal, 24).frame(minHeight: 50)
                    .foregroundStyle(Color.white)
                    .background(palette.accentStrong, in: RoundedRectangle(cornerRadius: 16))
            }.padding(.top, 10)
            if !denied, period != nil {
                Button { editingPeriod = true } label: {
                    Text(label("dateRange")).foregroundStyle(palette.accentText).frame(minHeight: 44)
                }
            }
        }
        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        .padding(24).frame(maxWidth: 440).frame(maxWidth: .infinity)
    }

    private var heading: some View {
        HStack(spacing: 10) {
            Button(action: close) {
                Image(systemName: "xmark").frame(width: 44, height: 44)
                    .background(palette.surface, in: Circle()).contentShape(Rectangle())
            }.accessibilityLabel(Language.get("Close", alter: nil))
            Text(label("title")).font(PPBrandFont.bold(20, relativeTo: .title2))
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity).accessibilityAddTraits(.isHeader)
            Button { refresh() } label: {
                Image(systemName: "arrow.clockwise").frame(width: 44, height: 44)
                    .background(palette.surface, in: Circle()).contentShape(Rectangle())
            }
            .disabled(loading || balance.loading)
            .opacity(loading || balance.loading ? 0.5 : 1)
            .accessibilityLabel(Language.get("ProSubscriptions_Refresh", alter: nil))
        }
        .font(.system(size: 17, weight: .medium))
        .padding(.horizontal, 20).padding(.vertical, 10).frame(maxWidth: 720)
    }

    // MARK: - Statement

    private var statement: some View {
        VStack(alignment: .leading, spacing: 0) {
            statementHeading
            Button { editingPeriod = true } label: {
                HStack(spacing: 8) {
                    Image(systemName: "calendar").foregroundStyle(palette.accentText)
                    Text(verbatim: period?.title ?? label("allDates"))
                        .font(PPBrandFont.bold(16, relativeTo: .subheadline))
                    chevron
                }
                .foregroundStyle(palette.secondary)
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .disabled(!receiptPending.isEmpty)
            .accessibilityLabel(label("dateRange"))
            .accessibilityValue(period?.title ?? label("allDates"))
            .accessibilityIdentifier("pro.finance.period")
            perforation
            if let bucket {
                amounts(bucket)
            } else {
                statementIntro
            }
            perforation
            planButton.padding(.vertical, 6)
        }
        .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            PPStatementPaper().fill(palette.surface)
                .shadow(color: palette.shadow, radius: 10, y: 5)
        }
    }

    private var statementHeading: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) :
            AnyLayout(HStackLayout(spacing: 10))
        return layout {
            HStack(spacing: 10) {
                Image(systemName: "pawprint.fill").font(.title3).foregroundStyle(palette.accentText)
                    .accessibilityHidden(true)
                Text(label("statement")).font(PPBrandFont.bold(26, relativeTo: .title2))
                    .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if balance.buckets.count > 1 {
                Menu {
                    Picker(label("currency"), selection: Binding(get: { currency }, set: { code in
                        guard code != currency else { return }
                        currency = code
                        reloadStream()
                    })) {
                        ForEach(balance.buckets.compactMap { $0["currency"] as? String }, id: \.self) { code in
                            Text(verbatim: code).tag(code)
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(verbatim: currency).font(PPBrandFont.bold(15, relativeTo: .subheadline))
                        chevron
                    }
                    .fixedSize().padding(.horizontal, 11).frame(minHeight: 44)
                    .foregroundStyle(palette.accentText)
                    .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 14))
                }
                .accessibilityLabel(label("currency")).accessibilityValue(currency)
                .accessibilityIdentifier("pro.finance.currency")
            }
        }
    }

    private var chevron: some View {
        Image(systemName: "chevron.down").font(.system(size: 11, weight: .medium)).accessibilityHidden(true)
    }

    private var perforation: some View {
        HStack(spacing: 0) {
            Circle().fill(paperField).frame(width: 18, height: 18)
            Canvas { context, size in
                var line = Path()
                line.move(to: CGPoint(x: 0, y: 0.5))
                line.addLine(to: CGPoint(x: size.width, y: 0.5))
                context.stroke(line, with: .foreground, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            .foregroundStyle(palette.hairline).frame(height: 1)
            Circle().fill(paperField).frame(width: 18, height: 18)
        }
        .padding(.horizontal, -29)
        .accessibilityHidden(true)
    }

    private var statementIntro: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) :
            AnyLayout(HStackLayout(spacing: 16))
        return layout {
            PPStatementArtwork()
            VStack(alignment: .leading, spacing: 5) {
                Text(label("salesAndCommission")).font(PPBrandFont.bold(20, relativeTo: .headline))
                Text(label("separateCurrencies")).font(PPBrandFont.regular(16, relativeTo: .subheadline))
                    .foregroundStyle(palette.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 10).accessibilityElement(children: .combine)
    }

    private func amounts(_ totals: Row) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            VStack(alignment: .leading, spacing: 3) {
                Text(label("pending")).foregroundStyle(palette.secondary)
                PPFinanceAmount(raw: totals["pendingBalance"], currency: currency, prominent: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("pro.finance.pending")
            Button {
                withAnimation(disclosureMotion) { breakdownExpanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Text(label(breakdownExpanded ? "hideDetails" : "showDetails"))
                        .font(PPBrandFont.bold(16, relativeTo: .subheadline))
                    chevron.rotationEffect(.degrees(breakdownExpanded ? 180 : 0))
                }
                .frame(minHeight: 44).contentShape(Rectangle()).foregroundStyle(palette.accentText)
            }
            .accessibilityIdentifier("pro.finance.breakdown")
            if breakdownExpanded {
                VStack(alignment: .leading, spacing: 10) {
                    fact("gross", PPFinanceFormat.money(totals["grossSales"], currency))
                    fact("commission", PPFinanceFormat.money(totals["platformCommission"], currency))
                    fact("settledEntries", PPFinanceFormat.money(totals["settledBalance"], currency))
                    if let last = balance.summary["lastSettlementAt"] as? String {
                        fact("lastAccountPayout", PPFinanceFormat.date(last, statement: true))
                    }
                }.padding(.bottom, 10)
            }
        }
        .padding(.top, 8)
    }

    private var planButton: some View {
        let plan = PPFinanceFormat.localized(balance.summary["activePlanName"])
        let rate = PPFinanceFormat.rate(balance.summary["activeCommissionRate"])
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) :
            AnyLayout(HStackLayout(spacing: 10))
        return Button(action: showPlan) {
            HStack(spacing: 10) {
                Image(systemName: "doc.text").font(.system(size: 16)).foregroundStyle(palette.accentText)
                    .frame(width: 30, height: 32).background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
                layout {
                    Text(verbatim: plan.isEmpty ? label("plan") : plan)
                        .font(PPBrandFont.bold(17, relativeTo: .headline))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if rate != "—" {
                        Text(verbatim: String(format: label("planRate"), rate))
                            .font(PPBrandFont.bold(15, relativeTo: .subheadline))
                            .foregroundStyle(palette.accentText)
                    }
                }.fixedSize(horizontal: false, vertical: true)
                Image(systemName: "chevron.forward").font(.caption).foregroundStyle(palette.secondary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityHint(label("plan"))
        .accessibilityIdentifier("pro.finance.plan")
    }

    // MARK: - Ledger and payouts

    private var activityControls: some View {
        let tabs = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        return VStack(alignment: .leading, spacing: 0) {
            tabs {
                tab(false)
                tab(true)
            }
            .background(alignment: .bottom) { Rectangle().fill(palette.hairline).frame(height: 1) }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(label("activity"))
            if !payouts {
                Menu {
                    Picker(label("status"), selection: Binding(get: { status }, set: { value in
                        guard value != status else { return }
                        status = value
                        reloadStream()
                    })) {
                        ForEach(["all", "pending", "settled", "voided"], id: \.self) { value in
                            Text(statusTitle(value)).tag(value)
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "slider.horizontal.3").foregroundStyle(palette.accentText)
                        Text(statusTitle(status)).font(PPBrandFont.bold(16, relativeTo: .subheadline))
                        chevron.foregroundStyle(palette.secondary)
                    }
                    .foregroundStyle(palette.text)
                    .frame(minHeight: 52).contentShape(Rectangle())
                }
                .accessibilityLabel(label("status")).accessibilityValue(statusTitle(status))
                .accessibilityIdentifier("pro.finance.status")
                if !orderID.isEmpty {
                    Button {
                        orderID = ""
                        reloadStream()
                    } label: {
                        HStack(spacing: 8) {
                            Text(verbatim: orderTitle(orderID))
                            Image(systemName: "xmark").font(.caption)
                        }
                        .padding(.horizontal, 14).frame(minHeight: 44).foregroundStyle(palette.accentText)
                        .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .accessibilityLabel(label("clearOrder")).accessibilityValue(orderTitle(orderID))
                }
            }
            if payouts || period != nil {
                scopeNote("dateBasis")
            }
            if ledgerFiltered {
                scopeNote("ledgerScope")
            }
        }
        .padding(.bottom, 4)
    }

    private func tab(_ showPayouts: Bool) -> some View {
        let selected = payouts == showPayouts
        return Button {
            guard !selected else { return }
            payouts = showPayouts
            reloadStream()
        } label: {
            Text(label(showPayouts ? "payouts" : "ledger"))
                .font(PPBrandFont.bold(17, relativeTo: .headline))
                .foregroundStyle(selected ? palette.accentText : palette.secondary)
                .multilineTextAlignment(.center).padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 48)
                .overlay(alignment: .bottom) {
                    if selected {
                        Capsule().fill(palette.accentText).frame(height: 3).padding(.horizontal, 18)
                    }
                }
                .contentShape(Rectangle())
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(showPayouts ? "pro.finance.payouts" : "pro.finance.ledger")
    }

    private func scopeNote(_ key: String) -> some View {
        Text(label(key)).font(PPBrandFont.regular(15, relativeTo: .footnote))
            .foregroundStyle(palette.secondary).fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 6)
    }

    private func statusTitle(_ status: String) -> String {
        switch status {
        case "all": return label("all")
        case "pending", "settled", "voided": return label("state_" + status)
        default: return label("ledger")
        }
    }

    private func orderTitle(_ id: String) -> String {
        guard !id.isEmpty else { return label("ledger") }
        let reference = id.hasPrefix("#") ? id : "#" + id
        return String(format: label("orderTitle"), "\u{2066}" + reference + "\u{2069}")
    }

    @ViewBuilder private var activity: some View {
        if !records.isEmpty {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(records) { record in
                    activityRow(record)
                        .overlay(alignment: .top) {
                            if record.id != records.first?.id {
                                Rectangle().fill(palette.hairline).frame(height: 1).accessibilityHidden(true)
                            }
                        }
                }
            }
            .padding(.horizontal, 15)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 20))
        }
        if loading {
            progress.padding(.vertical, 24)
        } else if failed {
            retry { loadPage(cursor) }
        } else if let cursor {
            Button { loadPage(cursor) } label: {
                HStack(spacing: 8) {
                    Text(label("more")).font(PPBrandFont.bold(16, relativeTo: .headline))
                    chevron
                }
                .frame(maxWidth: .infinity, minHeight: 52).contentShape(Rectangle())
                .foregroundStyle(palette.accentText)
            }
            .accessibilityIdentifier("pro.finance.more")
        } else if records.isEmpty {
            emptyActivity
        }
    }

    private var emptyActivity: some View {
        let filtered = period != nil || ledgerFiltered
        let title: String
        let explanation: String
        if filtered {
            title = payouts ? "noMatchingPayouts" : "noMatchingEntries"
            explanation = "adjustFilters"
        } else if payouts {
            title = "noPayouts"
            explanation = "payoutsIntro"
        } else if bucket != nil {
            title = "noEntriesForSelection"
            explanation = "transfersOnly"
        } else {
            title = "noEntries"
            explanation = "entriesIntro"
        }
        return VStack(spacing: 8) {
            Text(label(title)).font(PPBrandFont.bold(20, relativeTo: .headline))
                .accessibilityAddTraits(.isHeader)
            Text(label(explanation)).font(PPBrandFont.regular(16, relativeTo: .subheadline))
                .foregroundStyle(palette.secondary).frame(maxWidth: 310)
            if filtered {
                Button {
                    let datesChanged = period != nil
                    period = nil
                    if !payouts { status = "all"; orderID = "" }
                    if datesChanged { refresh() } else { reloadStream() }
                } label: {
                    Text(label("clearFilters")).font(PPBrandFont.bold(16, relativeTo: .headline))
                        .padding(.horizontal, 16).frame(minHeight: 44)
                        .foregroundStyle(palette.accentText)
                        .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 14))
                }.padding(.top, 10)
            }
        }
        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 14).padding(.vertical, 26)
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("pro.finance.empty")
    }

    private var progress: some View {
        ProgressView {
            Text(label("loading")).font(PPBrandFont.regular(16, relativeTo: .subheadline))
                .foregroundStyle(palette.secondary).multilineTextAlignment(.center)
        }.tint(palette.accentText).padding(.horizontal, 20).frame(maxWidth: .infinity)
    }

    private func retry(_ action: @escaping () -> Void) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "exclamationmark.circle").font(.title2).foregroundStyle(palette.accentText)
                .accessibilityHidden(true)
            Text(label("failure")).foregroundStyle(palette.secondary).multilineTextAlignment(.center)
            Button(action: action) {
                Label(Language.get("TryAgain", alter: nil), systemImage: "arrow.clockwise")
                    .foregroundStyle(palette.accentText).padding(.horizontal, 16).frame(minHeight: 44)
                    .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .padding(20).frame(maxWidth: .infinity)
    }

    // MARK: - Activity detail

    private func fact(_ key: String, _ value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(label(key)).foregroundStyle(palette.secondary).fixedSize()
                Spacer(minLength: 0)
                Text(verbatim: value).fixedSize()
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(label(key)).foregroundStyle(palette.secondary)
                Text(verbatim: value)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func activityRow(_ record: PPFinanceRecord) -> some View {
        let row = record.data
        let state = row["status"] as? String ?? ""
        let reversed = payouts && state == "reversed"
        let voided = !payouts && state == "voided"
        let expanded = expandedRecords.contains(record.id)
        let title = activityTitle(row, state: state)
        let amount = activityAmount(row, muted: reversed || voided, voided: voided)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(disclosureMotion) {
                    if expanded { _ = expandedRecords.remove(record.id) }
                    else { _ = expandedRecords.insert(record.id) }
                }
            } label: {
                HStack(alignment: .center, spacing: 10) {
                    if !size.isAccessibilitySize { statusMark(state) }
                    ViewThatFits(in: .horizontal) {
                        if !size.isAccessibilitySize {
                            HStack(spacing: 10) {
                                title.fixedSize()
                                Spacer(minLength: 0)
                                amount.fixedSize()
                            }
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            title
                            amount
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    chevron.foregroundStyle(palette.secondary).rotationEffect(.degrees(expanded ? 180 : 0))
                }
                .frame(minHeight: 48).padding(.vertical, 7).contentShape(Rectangle())
            }
            .accessibilityHint(label(expanded ? "hideDetails" : "recordDetails"))
            if voided || reversed {
                Text(label(voided ? "excluded" : "reversalNote"))
                    .font(PPBrandFont.regular(15, relativeTo: .footnote)).foregroundStyle(palette.secondary)
                    .padding(.leading, size.isAccessibilitySize ? 0 : 50).padding(.bottom, 8)
            }
            if expanded {
                VStack(alignment: .leading, spacing: 10) {
                    if payouts {
                        fact("orders", (row["entryCount"] as? NSNumber)?.stringValue ?? "—")
                        if let reference = row["transferReference"] as? String, !reference.isEmpty {
                            copyReference(reference, id: record.id)
                        }
                    } else {
                        if let order = row["orderID"] as? String, !order.isEmpty { fact("order", order) }
                        fact("gross", PPFinanceFormat.money(row["grossSaleAmount"], currency))
                        fact("rate", PPFinanceFormat.rate(row["commissionRatePercent"]))
                        fact("commission", PPFinanceFormat.money(row["platformCommissionAmount"], currency))
                        fact("net", PPFinanceFormat.money(row["providerNetAmount"], currency))
                    }
                }
                .padding(14).background(palette.canvas, in: RoundedRectangle(cornerRadius: 14))
                .padding(.bottom, 8)
            }
            if payouts, row["hasReceipt"] as? Bool == true {
                receiptAction(record.id)
                    .padding(.leading, size.isAccessibilitySize ? 0 : 50)
            }
        }
        .padding(.vertical, 5)
    }

    private func statusMark(_ state: String) -> some View {
        let symbol: String
        let color: Color
        let settled = Color(uiColor: .ppQuickActionServices)
        switch (payouts, state) {
        case (false, "pending"): (symbol, color) = ("clock", palette.accentText)
        case (false, "settled"): (symbol, color) = ("checkmark.circle", settled)
        case (false, "voided"): (symbol, color) = ("minus.circle", palette.secondary)
        case (true, "completed"): (symbol, color) = ("building.columns", settled)
        case (true, "reversed"): (symbol, color) = ("arrow.uturn.backward", palette.secondary)
        default: (symbol, color) = ("doc.text", palette.secondary)
        }
        return Image(systemName: symbol).font(.system(size: 17, weight: .medium))
            .foregroundStyle(color).frame(width: 40, height: 40)
            .background(color.opacity(0.11), in: RoundedRectangle(cornerRadius: 14))
            .accessibilityHidden(true)
    }

    private func activityTitle(_ row: Row, state: String) -> some View {
        let title: String
        let detail: String
        if payouts {
            switch state {
            case "completed": title = label("transferred")
            case "reversed": title = label("reversedPayout")
            default: title = label("payout")
            }
            detail = PPFinanceFormat.date(row["settledAt"], statement: true)
        } else {
            title = orderTitle(row["orderID"] as? String ?? "")
            detail = statusTitle(state) + " · " + PPFinanceFormat.date(row["createdAt"], statement: true)
        }
        return VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: title).font(PPBrandFont.bold(17, relativeTo: .headline))
                .foregroundStyle(payouts && state == "reversed" ? palette.accentText : palette.text)
            Text(verbatim: detail).font(PPBrandFont.medium(15, relativeTo: .footnote))
                .foregroundStyle(palette.secondary)
        }
    }

    private func activityAmount(_ row: Row, muted: Bool, voided: Bool) -> some View {
        PPFinanceAmount(raw: row[payouts ? "netPayoutAmount" : "providerNetAmount"], currency: currency, voided: voided)
            .foregroundStyle(muted ? palette.secondary : palette.text)
    }

    private func copyReference(_ reference: String, id: String) -> some View {
        Button {
            guard current else { return }
            UIPasteboard.general.setItems([["public.utf8-plain-text": reference]],
                options: [.localOnly: true, .expirationDate: Date.now.addingTimeInterval(120)])
            copied = id
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(label(copied == id ? "copied" : "transferReference")).foregroundStyle(palette.secondary)
                Label(reference, systemImage: copied == id ? "checkmark" : "doc.on.doc")
                    .foregroundStyle(palette.accentText)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
        }
        .accessibilityHint(label("copy"))
    }

    private func receiptAction(_ id: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if receiptFailed == id {
                Text(label("failure")).foregroundStyle(palette.secondary)
            }
            Button { openReceipt(id) } label: {
                HStack(spacing: 8) {
                    if receiptPending == id { ProgressView() }
                    else { Image(systemName: "doc.text") }
                    Text(label(receiptFailed == id ? "retryReceipt" : "receipt"))
                        .font(PPBrandFont.bold(16, relativeTo: .subheadline))
                }
                .frame(minHeight: 44).foregroundStyle(palette.accentText).contentShape(Rectangle())
            }
            .disabled(!receiptPending.isEmpty)
            .opacity(!receiptPending.isEmpty && receiptPending != id ? 0.5 : 1)
            .accessibilityIdentifier("pro.finance.receipt")
        }
    }

    // MARK: - Account-scoped reads

    private func clearStream() {
        generation = UUID()
        records = []
        expandedRecords = []
        cursor = nil
        receiptPending = ""
        receiptFailed = ""
        receipt = nil
        copied = ""
        failed = false
        loading = false
    }
    private func reset() {
        editingPeriod = false
        breakdownExpanded = false
        balance.reset()
        clearStream()
    }
    private func refresh(done: @escaping () -> Void = {}) {
        clearStream()
        guard current else { balance.denyAccess(); done(); return }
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
    // A revoked profile must not leave a previously loaded statement or receipt on screen.
    private func clearIfAccessLost(_ error: Error?) -> Bool {
        let denied = error.map { PPProviderApplicationManager.isSubscriptionAccessDeniedError($0 as NSError) } ?? false
        guard !current || denied else { return false }
        clearStream()
        editingPeriod = false
        balance.denyAccess()
        return true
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
            guard generation == token, !clearIfAccessLost(error) else { return }
            loading = false
            guard error == nil, let result = response as? Row,
                  let page = result[payouts ? "settlements" : "rows"] as? [Row],
                  page.allSatisfy({ $0["currency"] as? String == currency }) else { failed = true; return }
            let key = payouts ? "settlementId" : "id"
            var known = Set(records.map(\.id))
            var additions: [PPFinanceRecord] = []
            for row in page {
                guard let id = row[key] as? String, !id.isEmpty else { failed = true; return }
                if known.insert(id).inserted { additions.append(PPFinanceRecord(id: id, data: row)) }
            }
            records.append(contentsOf: additions)
            let next = result[payouts ? "nextSettlementCursor" : "nextCursor"] as? String
            cursor = next != after && next?.isEmpty == false ? next : nil
        }
    }
    private func openReceipt(_ id: String) {
        guard current, !editingPeriod, !id.isEmpty, receiptPending.isEmpty else { return }
        let token = generation
        receiptPending = id
        receiptFailed = ""
        PPProviderApplicationManager.shared().readFinance("getProviderSettlementReceipt", payload: ["settlementId": id]) { raw, error in
            guard token == generation, !clearIfAccessLost(error) else { return }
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

