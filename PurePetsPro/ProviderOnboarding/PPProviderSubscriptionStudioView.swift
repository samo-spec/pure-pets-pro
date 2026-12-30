import SwiftUI
import UIKit
import CoreFoundation

/// Read-only presentation. The order ledger retains the actual rate at the time of sale.
private struct PPPartnerCommissionSchedule {
    struct Entry: Identifiable {
        let id: String
        let basisPoints: Int
    }
    let version: Int
    let partnerBps: Int?
    let products: [Entry]
    let services: [Entry]

    init?(_ raw: NSDictionary) {
        func integer(_ value: Any?, maximum: Int) -> Int? {
            guard let value = value as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID(),
                  let number = Int(exactly: value.doubleValue), (0...maximum).contains(number) else { return nil }
            return number
        }
        func list(_ key: String) -> [Entry]? {
            guard let rows = raw[key] as? [String: Any], rows.count <= 50 else { return nil }
            var result: [Entry] = []
            for id in rows.keys.sorted() {
                guard !id.isEmpty, id.utf16.count <= 128,
                      let bps = integer(rows[id], maximum: 10_000) else { return nil }
                result.append(Entry(id: id, basisPoints: bps))
            }
            return result
        }
        guard let version = integer(raw["version"], maximum: 9_007_199_254_740_991),
              let products = list("products"), let services = list("services") else { return nil }
        self.version = version
        self.products = products
        self.services = services
        if raw["defaultBps"] is NSNull {
            partnerBps = nil
        } else {
            guard let value = integer(raw["defaultBps"], maximum: 10_000) else { return nil }
            partnerBps = value
        }
    }
}

/// Options are immutable values captured from the server-normalized plan preview.
private struct PPSubscriptionPlanOption: Identifiable, Sendable {
    let id: String
    let title: String
    let subtitle: String
    let priceLine: String
    let planHash: String
    let isPercentagePricing: Bool
    let recommended: Bool
    let rate: Double?
    let features: [String]
}

private struct PPFinanceRoute: Identifiable {
    let id: String
    var order = ""
    var payouts = false
}

private struct PPSubscriptionRequestIntent: Identifiable, Sendable {
    let id = UUID().uuidString
    let profileID: String
    let action: String
    let planID: String
    let planHash: String
    let version: Int
    let title: String
    let planTitle: String
    let priceLine: String
    let agreementVersion: Int?
    let firstMarketplaceTerm: Bool
}

/// UIKit owns selection and push/back. This view never chooses a primary plan.
@MainActor
public struct PPProviderSubscriptionStudioView: View {
    private let selectedProfileID: String?
    private let workforceOnly: Bool
    private let onSelect: (String) -> Void
    private let onApplications: (Bool) -> Void
    private let onMarketplaceSetup: ((String) -> Void)?
    private let onMessage: (String, String) -> Void
    private let onClose: () -> Void

    private let opensAccounting: Bool
    private let accountingOrderID: String
    private let showsPayoutsFirst: Bool
    @State private var presentedInitial = false
    @State private var finance: PPFinanceRoute?
    @State private var comparing: PPSubscriptionPlanOption?
    @State private var selectedComparison: PPSubscriptionPlanOption?
    @State private var records: [PPProviderOwnedSubscription] = []
    @State private var selectedRecord: PPProviderOwnedSubscription?
    @State private var availablePlans: [PPSubscriptionPlanOption] = []
    @State private var lifecycleState: PPProviderOnboardingState?
    @State private var isLoading = true
    @State private var isRefreshing = false
    @State private var refreshQueued = false
    @State private var errorMessage: String?
    @State private var cancelObservation: (() -> Void)?
    @State private var observationGeneration = UUID()
    @State private var requestGeneration = UUID()
    @State private var boundUID = ""
    @State private var teamsPresented = false
    @State private var requestIntent: PPSubscriptionRequestIntent?
    @State private var requestNotes = ""
    @State private var submissionError: String?
    @State private var isSubmitting = false
    @State private var submissionGeneration = UUID()
    @State private var reviewedPayload: [String: Any]?
    @State private var pendingMessage: (title: String, body: String)?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.sizeCategory) private var sizeCategory
    @Environment(\.scenePhase) private var scenePhase
    private var palette: PPProPalette { .resolve(colorScheme) }
    private var isDetail: Bool { selectedProfileID != nil }

    init(selectedProfileID: String?, workforceOnly: Bool, onSelect: @escaping (String) -> Void,
         onApplications: @escaping (Bool) -> Void, onMessage: @escaping (String, String) -> Void,
         onClose: @escaping () -> Void, opensAccounting: Bool = false,
         accountingOrderID: String = "", showsPayoutsFirst: Bool = false,
         onMarketplaceSetup: ((String) -> Void)? = nil) {
        self.opensAccounting = opensAccounting
        self.accountingOrderID = accountingOrderID
        self.showsPayoutsFirst = showsPayoutsFirst
        self.selectedProfileID = selectedProfileID
        self.workforceOnly = workforceOnly
        self.onSelect = onSelect
        self.onApplications = onApplications
        self.onMarketplaceSetup = onMarketplaceSetup
        self.onMessage = onMessage
        self.onClose = onClose
    }

    public var body: some View {
        // This stack supplies the existing toolbar only. UIKit performs every
        // selection push, so there is no competing SwiftUI destination/path.
        NavigationStack {
            ZStack {
                palette.canvas.ignoresSafeArea()
                if isLoading {
                    ProgressView(text("ProSubscription_Loading"))
                        .font(PPBrandFont.medium(16, relativeTo: .body)).tint(palette.accentText)
                } else if let errorMessage {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            recovery(errorMessage)
                            if !isDetail {
                                action("ProSubscription_AddFeature", symbol: "plus.circle") { onApplications(true) }
                                action("ProSubscriptions_ViewApplications", symbol: "clock") { onApplications(false) }
                            }
                        }.padding(20)
                    }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 24) {
                            if isDetail {
                                if let selectedRecord { detail(selectedRecord) }
                                else { recovery(text("ProSubscriptions_Unavailable")) }
                            } else {
                                inventory
                            }
                        }
                        .frame(maxWidth: 700, alignment: .leading)
                        .padding(20)
                        .frame(maxWidth: .infinity)
                    }
                    .refreshable {
                        await withCheckedContinuation { continuation in
                            reloadData { continuation.resume() }
                        }
                    }
                }
            }
            .foregroundStyle(palette.text)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) { subscriptionHeader }
            .tint(palette.accentText)
        }
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
        .onAppear { startObserving() }
        .onDisappear { stopObserving() }
        .onChange(of: PPDeliveryCompanyService.currentAccountUID()) { _, _ in
            requestIntent = nil
            reviewedPayload = nil
            startObserving()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && !isSubmitting && errorMessage == nil { reloadData() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .ppProviderFinanceChanged)) { _ in
            if scenePhase == .active && !isSubmitting { reloadData() }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("PPProSessionTransitionWillBeginNotification"))) { _ in
            stopObserving()
            boundUID = ""
            teamsPresented = false
            selectedComparison = nil
            comparing = nil
            finance = nil
            requestIntent = nil
            reviewedPayload = nil
            requestNotes = ""
            records = []
            selectedRecord = nil
            availablePlans = []
            lifecycleState = nil
            errorMessage = text("ProSubscriptions_AccountChanged")
        }
        .sheet(item: $finance, onDismiss: { if scenePhase == .active { reloadData() } }) { route in
            PPProviderAccountingHubView(profileID: route.id, owner: boundUID,
                initialOrderID: route.order, payoutsFirst: route.payouts,
                showPlan: {
                    finance = nil
                    if !isDetail { onSelect(route.id) }
                }, close: { finance = nil })
        }
        .sheet(isPresented: $teamsPresented) {
            PPPartnerTeamSheet(uid: boundUID, profileID: selectedProfileID)
        }
        .sheet(item: $comparing, onDismiss: finishComparison) { plan in comparison(plan) }
        .sheet(item: $requestIntent, onDismiss: showPendingMessage) { intent in requestComposer(intent) }
        .accessibilityIdentifier(isDetail ? "pro.subscription.detail" : "pro.subscription.inventory")
    }

    // Custom native chrome avoids the system's circular toolbar containers.
    private var subscriptionHeader: some View {
        HStack(spacing: 12) {
            Button(action: onClose) {
                subscriptionChromeIcon(isDetail ? "chevron.backward" : "xmark", loading: false)
            }
            .buttonStyle(PPProHomeControlStyle())
            .accessibilityLabel(text(isDetail ? "ProSubscriptions_Back" : "Close"))
            Text(text(isDetail ? "ProSubscriptions_DetailsTitle" : "ProSubscriptions_ListTitle"))
                .font(PPBrandFont.bold(17, relativeTo: .headline))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Button { reloadData() } label: {
                subscriptionChromeIcon("arrow.clockwise", loading: isRefreshing)
            }
            .buttonStyle(PPProHomeControlStyle())
            .disabled(isRefreshing || isSubmitting)
            .accessibilityLabel(text("ProSubscriptions_Refresh"))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(palette.canvas)
    }

    private func subscriptionChromeIcon(_ symbol: String, loading: Bool) -> some View {
        Group {
            if loading { ProgressView().tint(palette.accentText) }
            else { Image(systemName: symbol).font(.system(size: 19, weight: .semibold)) }
        }
        .foregroundStyle(palette.accentText)
        .frame(width: 44, height: 44)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(palette.hairline, lineWidth: 0.5) }
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func text(_ key: String) -> String { Language.get(key, alter: nil) }
    private func title(_ record: PPProviderOwnedSubscription) -> String {
        let plan = record.profile.localizedPlanName()
        return plan.isEmpty ? text("PartnerSub_NoPlan") : plan
    }
    private func providerTitle(_ record: PPProviderOwnedSubscription) -> String {
        PPProviderApplicationManager.localizedTitle(for: record.profile.providerType)
    }
    private func status(_ record: PPProviderOwnedSubscription) -> String {
        let status = record.subscriptionStatus
        let known = ["active", "expired", "paused", "cancelled", "unmanaged", "unavailable"]
        return text("PartnerSub_Status_" + (known.contains(status) ? status : "unavailable"))
    }
    private func operationTitle(_ record: PPProviderOwnedSubscription) -> String {
        let states = ["active", "setup_required", "restricted", "suspended", "reactivation_review", "offboarded",
                      "warning", "paused", "disabled", "inactive"]
        return text("ProSubscriptions_Operation_" + (states.contains(record.operationalStatus) ? record.operationalStatus : "unknown"))
    }
    private func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: Language.isRTL() ? "ar" : "en")
        formatter.dateStyle = .medium
        return formatter.string(from: date)
    }
    private func endText(_ record: PPProviderOwnedSubscription) -> String {
        if let date = record.profile.subscriptionExpiresAt() { return dateText(date) }
        return text(record.profile.billingInterval == "one_time" ? "PartnerSub_NoEnd" : "ProSubscriptions_DateNotRecorded")
    }

    private var inventory: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text(text("ProSubscriptions_ListTitle"))
                    .font(PPBrandFont.bold(30, relativeTo: .title)).accessibilityAddTraits(.isHeader)
                Text(text("ProSubscriptions_ListBody"))
                    .font(PPBrandFont.regular(17, relativeTo: .body)).foregroundStyle(palette.secondary)
            }
            action("PartnerTeam_title", symbol: "person.2") { teamsPresented = true }
            if records.isEmpty {
                notice(workforceOnly ? "ProSubscriptions_WorkforceBody" : "ProSubscriptions_EmptyBody", symbol: "rectangle.stack")
                if workforceOnly { notice("ProSubscription_DriverRequirement", symbol: "person.crop.rectangle") }
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(records, id: \.profile.profileID) { record in
                        let layout = sizeCategory.isAccessibilityCategory ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) :
                            AnyLayout(HStackLayout(alignment: .center, spacing: 6))
                        layout {
                            Button { onSelect(record.profile.profileID) } label: { inventoryRow(record) }
                                .buttonStyle(PPProHomeControlStyle())
                                .accessibilityHint(text("ProSubscriptions_ChooseHint"))
                                .accessibilityIdentifier("pro.subscription.choose." + record.profile.profileID)
                            PPProviderBalanceLink(profile: record.profile.profileID, owner: record.userID) {
                                finance = PPFinanceRoute(id: record.profile.profileID)
                            }.padding(14)
                        }
                        if record.profile.profileID != records.last?.profile.profileID {
                            Divider().padding(.leading, 70).accessibilityHidden(true)
                        }
                    }
                }
                .background(palette.surface, in: RoundedRectangle(cornerRadius: 24))
            }
            VStack(alignment: .leading, spacing: 12) {
                Text(text("ProStatus_ExpandTitle"))
                    .font(PPBrandFont.bold(22, relativeTo: .title3))
                    .accessibilityAddTraits(.isHeader)
                Text(text("ProStatus_ExpandBody"))
                    .font(PPBrandFont.regular(16, relativeTo: .body))
                    .foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button { onApplications(true) } label: {
                    Label(text("ProSubscription_AddFeature"), systemImage: "plus.circle")
                        .font(PPBrandFont.bold(17, relativeTo: .headline))
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .foregroundStyle(Color.white)
                        .background(palette.accentStrong, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(PPProHomeControlStyle())
                .disabled(isRefreshing || isSubmitting || lifecycleState?.isBlocked == true ||
                    (lifecycleState?.initialDataAuthoritative == true && lifecycleState?.eligibleProviderTypes().isEmpty == true))
                .accessibilityIdentifier("pro.subscription.applyAdditional")
                action("ProSubscriptions_ViewApplications", symbol: "clock") { onApplications(false) }
            }
            .padding(18)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 22))
        }
    }

    // An application can name a plan before staff have started a term.
    private func isOwnedMarketplace(_ record: PPProviderOwnedSubscription) -> Bool {
        !boundUID.isEmpty && record.userID == boundUID && record.profile.providerType == .marketplace &&
            record.profile.profileID == boundUID + "_marketplace"
    }

    private func needsFirstTerm(_ record: PPProviderOwnedSubscription) -> Bool {
        isOwnedMarketplace(record) && record.subscriptionStatus == "unmanaged" &&
            record.version == 0 && !record.profile.hasManagedSubscription()
    }

    private func pendingRequest(_ record: PPProviderOwnedSubscription) -> Bool {
        record.subscriptionRequest["status"] as? String == "pending"
    }

    private func inventoryRow(_ record: PPProviderOwnedSubscription) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: PPProviderApplicationManager.symbolName(for: record.profile.providerType))
                .font(.system(size: 20, weight: .medium)).foregroundStyle(palette.accentText)
                .frame(width: 42, height: 46).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(providerTitle(record)).font(PPBrandFont.medium(14, relativeTo: .subheadline)).foregroundStyle(palette.secondary)
                Text(title(record)).font(PPBrandFont.bold(21, relativeTo: .title3)).foregroundStyle(palette.text)
                if isOwnedMarketplace(record) && record.operationalStatus == "setup_required" {
                    Text(operationTitle(record))
                        .font(PPBrandFont.medium(15, relativeTo: .body)).foregroundStyle(palette.accentText)
                }
                Text(status(record)).font(PPBrandFont.medium(15, relativeTo: .body)).foregroundStyle(palette.text)
                if record.profile.hasManagedSubscription() {
                    Text(String(format: text("ProSubscriptions_EndFormat"), endText(record)))
                        .font(PPBrandFont.regular(14, relativeTo: .subheadline)).foregroundStyle(palette.secondary)
                }
                if pendingRequest(record) {
                    Label(text("ProSubscriptions_RequestPending"), systemImage: "clock")
                        .font(PPBrandFont.medium(14, relativeTo: .subheadline)).foregroundStyle(palette.accentText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            Image(systemName: layoutDirection == .rightToLeft ? "chevron.left" : "chevron.right")
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(palette.secondary)
                .padding(.top, 18).accessibilityHidden(true)
        }
        .padding(18).contentShape(Rectangle())
    }

    // The owner endpoint and the live profile may arrive in either order.
    // If they disagree, never offer a second request against the old agreement.
    private func termMismatch(_ record: PPProviderOwnedSubscription) -> Bool {
        guard isOwnedMarketplace(record), let state = lifecycleState,
              state.uid == boundUID, state.initialDataAuthoritative,
              let profile = state.profilesByType.values.first(where: { $0.profileID == record.profile.profileID }) else {
            return false
        }
        let liveVersion = (profile.subscription["version"] as? NSNumber)?.intValue ?? 0
        return liveVersion != record.version || profile.effectiveSubscriptionStatus() != record.subscriptionStatus
    }

    private func requiresVerification(_ record: PPProviderOwnedSubscription) -> Bool {
        guard ["unmanaged", "active", "paused", "expired", "cancelled"].contains(record.subscriptionStatus),
              !termMismatch(record) else { return true }
        if record.subscriptionStatus == "unmanaged" {
            guard needsFirstTerm(record) else { return true }
            if record.requestFlowAvailable && record.requestActions.contains("change_plan") && !pendingRequest(record) {
                return PPPartnerCommissionSchedule(record.commissionRules as NSDictionary) == nil
            }
        }
        return false
    }

    private func requestAllowed(_ record: PPProviderOwnedSubscription) -> Bool {
        !isOwnedMarketplace(record) || (record.requestFlowAvailable && !pendingRequest(record) &&
            !requiresVerification(record))
    }

    @ViewBuilder private var marketplaceSupport: some View {
        if let url = URL(string: "https://purepets.qa/support") {
            Link(destination: url) {
                Label(text("ProviderContactSupportButton"), systemImage: "arrow.up.forward")
                    .font(PPBrandFont.bold(16, relativeTo: .headline))
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .foregroundStyle(palette.accentText)
            .accessibilityIdentifier("pro.subscription.marketplace.support")
        }
    }

    @ViewBuilder private func marketplaceNextStep(_ record: PPProviderOwnedSubscription) -> some View {
        if requiresVerification(record) {
            notice("ProSubscriptions_MarketVerify", symbol: "arrow.clockwise")
            action("ProSubscriptions_Refresh", symbol: "arrow.clockwise") { startObserving() }
            marketplaceSupport
        } else if record.subscriptionStatus == "active" &&
                    ["setup_required", "active"].contains(record.operationalStatus) {
            let setup = record.operationalStatus == "setup_required"
            Button {
                guard selectedRecord === record, isOwnedMarketplace(record),
                      record.profile.profileID == selectedProfileID, boundUID == PPDeliveryCompanyService.currentAccountUID(),
                      !isRefreshing, !isSubmitting, !termMismatch(record) else { return }
                // The native status controller verifies the application and actual entitlement.
                // When presented by that same screen, simply return to its setup section.
                if let onMarketplaceSetup { onMarketplaceSetup(record.profile.profileID) }
                else { onApplications(false) }
            } label: {
                Text(text(setup ? "ProSubscriptions_MarketSetup" : "ProSubscriptions_MarketStatus"))
                    .font(PPBrandFont.bold(17, relativeTo: .headline))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .foregroundStyle(setup ? Color.white : palette.accentText)
                    .background(setup ? palette.accentStrong : palette.accentSoft,
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(PPProHomeControlStyle())
            .disabled(isRefreshing || isSubmitting)
            .accessibilityIdentifier("pro.subscription.marketplace.status")
        } else if !pendingRequest(record) {
            if !record.requestFlowAvailable {
                notice("ProSubscriptions_MarketStaff", symbol: "person.2")
                marketplaceSupport
            } else if record.subscriptionStatus == "paused" {
                notice("ProSubscriptions_MarketPaused", symbol: "pause.circle")
                marketplaceSupport
            } else if record.requestActions.isEmpty && record.subscriptionStatus != "active" {
                notice("ProSubscriptions_MarketNoRequest", symbol: "info.circle")
                marketplaceSupport
            }
        }
    }

    @ViewBuilder private func detail(_ record: PPProviderOwnedSubscription) -> some View {
        let marketplace = isOwnedMarketplace(record)
        let firstTerm = needsFirstTerm(record)
        VStack(alignment: .leading, spacing: 10) {
            Label(providerTitle(record), systemImage: PPProviderApplicationManager.symbolName(for: record.profile.providerType))
                .font(PPBrandFont.medium(16, relativeTo: .subheadline)).foregroundStyle(palette.accentText)
            Text(title(record)).font(PPBrandFont.bold(32, relativeTo: .title)).accessibilityAddTraits(.isHeader)
            if firstTerm && !record.profile.planID.isEmpty {
                Text(text("ProSubscriptions_MarketChosen"))
                    .font(PPBrandFont.regular(15, relativeTo: .body)).foregroundStyle(palette.secondary)
            }
            if !record.displayName.isEmpty && record.displayName != record.userID {
                Text(record.displayName).font(PPBrandFont.regular(17, relativeTo: .body)).foregroundStyle(palette.secondary)
            }
        }
        VStack(spacing: 16) {
            fact("ProSubscriptions_TermStatus", value: status(record))
            if !record.currentPriceLine.isEmpty { fact("ProSubscriptions_Price", value: record.currentPriceLine, forceLTR: true) }
            if let started = record.profile.subscription["startedAt"] as? NSNumber, started.doubleValue.isFinite {
                fact("PartnerSub_TermStarts", value: dateText(Date(timeIntervalSince1970: started.doubleValue / 1000)))
            }
            if !firstTerm { fact("PartnerSub_TermEnds", value: endText(record)) }
            fact("PartnerSub_Operations", value: operationTitle(record))
        }
        .padding(20).background(palette.surface, in: RoundedRectangle(cornerRadius: 24))
        if marketplace {
            marketplaceNextStep(record)
            if pendingRequest(record) { requestState(record) }
            if firstTerm && requestAllowed(record) { planOptions(record) }
        } else if record.subscriptionStatus == "unmanaged" {
            notice("PartnerSub_UnmanagedHint", symbol: "info.circle")
        }
        expiry(record)
        PPProviderBalanceLink(profile: record.profile.profileID, owner: record.userID) {
            finance = PPFinanceRoute(id: record.profile.profileID)
        }
        if record.userID == boundUID && record.profile.operationalState == "active" {
            action("PartnerTeam_title", symbol: "person.2") { teamsPresented = true }
        }
        commissionSchedule(record)
        agreement(record)
        selectedProfileWarnings(record)
        if !marketplace || !pendingRequest(record) { requestState(record) }
        if requestAllowed(record) {
            requestActions(record, firstTerm: firstTerm)
        }
        if !marketplace {
            notice(record.requestFlowAvailable ? "ProSubscriptions_ReviewRequired" : "ProSubscriptions_RequestsUnavailable", symbol: "checkmark.shield")
        } else if record.subscriptionStatus == "active" && !record.requestFlowAvailable && !pendingRequest(record) {
            notice("ProSubscriptions_RequestsUnavailable", symbol: "checkmark.shield")
        }
    }

    @ViewBuilder private func requestActions(_ record: PPProviderOwnedSubscription, firstTerm: Bool) -> some View {
        if record.requestActions.contains("renew") {
            action("ProSubscriptions_RequestRenewal", symbol: "arrow.clockwise") {
                prepareRequest(record, action: "renew", plan: nil)
            }
        }
        if record.requestActions.contains("cancel") {
            action("PartnerFinance_cancel", symbol: "calendar.badge.minus") {
                prepareRequest(record, action: "cancel", plan: nil)
            }
        }
        if !firstTerm { planOptions(record) }
    }

    @ViewBuilder private func planOptions(_ record: PPProviderOwnedSubscription) -> some View {
        if record.requestActions.contains("change_plan") {
            let firstTerm = needsFirstTerm(record)
            VStack(alignment: .leading, spacing: 14) {
                Text(text(firstTerm ? "ProSubscriptions_MarketFirst" : "ProSubscriptions_ChangePlanTitle"))
                    .font(PPBrandFont.bold(21, relativeTo: .title3)).accessibilityAddTraits(.isHeader)
                Text(text(firstTerm ? "ProSubscriptions_MarketFirstHint" : "ProSubscriptions_ReviewRequired"))
                    .font(PPBrandFont.regular(15, relativeTo: .body)).foregroundStyle(palette.secondary)
                if !record.profile.planID.isEmpty && !availablePlans.contains(where: { $0.id == record.profile.planID }) {
                    VStack(alignment: .leading, spacing: 10) {
                        planMarker(firstTerm: firstTerm)
                        Text(title(record)).font(PPBrandFont.bold(20, relativeTo: .headline))
                        if !record.currentPriceLine.isEmpty {
                            Text(record.currentPriceLine).font(PPBrandFont.bold(18, relativeTo: .title3))
                                .foregroundStyle(palette.accentText).environment(\.layoutDirection, .leftToRight)
                        }
                        Text(text(firstTerm ? "ProSubscriptions_MarketPlanUnavailable" : "ProSubscriptions_CurrentPlanUnavailable"))
                            .font(PPBrandFont.regular(15, relativeTo: .body)).foregroundStyle(palette.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(20).frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 20))
                    .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(palette.accentText, lineWidth: 1.5) }
                    .accessibilityElement(children: .contain).accessibilityAddTraits(.isSelected)
                }
                if availablePlans.isEmpty {
                    notice("ProSubscriptions_NoPlans", symbol: "rectangle.stack")
                    if isOwnedMarketplace(record) && record.subscriptionStatus != "paused" { marketplaceSupport }
                } else {
                    ForEach(availablePlans) { plan in
                        let isCurrentPlan = !record.profile.planID.isEmpty && plan.id == record.profile.planID
                        VStack(alignment: .leading, spacing: 10) {
                            Text(plan.title).font(PPBrandFont.bold(20, relativeTo: .headline))
                            if isCurrentPlan {
                                planMarker(firstTerm: firstTerm)
                            } else if plan.recommended {
                                Text(text("ProSubscriptions_Recommended")).font(PPBrandFont.medium(14, relativeTo: .subheadline)).foregroundStyle(palette.accentText)
                            }
                            if !plan.subtitle.isEmpty {
                                Text(plan.subtitle).font(PPBrandFont.regular(15, relativeTo: .body)).foregroundStyle(palette.secondary)
                            }
                            Text(plan.priceLine).font(PPBrandFont.bold(18, relativeTo: .title3))
                                .foregroundStyle(palette.accentText)
                                .environment(\.layoutDirection, .leftToRight)
                            if !isCurrentPlan || !["active", "paused"].contains(record.subscriptionStatus) {
                                action(firstTerm ? "ProSubscriptions_MarketReviewPlan" : "PartnerFinance_compare",
                                       symbol: firstTerm ? "doc.text" : "rectangle.split.2x1") {
                                    comparing = plan
                                }
                            }
                        }
                        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
                        .background(isCurrentPlan ? palette.accentSoft : palette.surface, in: RoundedRectangle(cornerRadius: 20))
                        .overlay {
                            RoundedRectangle(cornerRadius: 20)
                                .strokeBorder(isCurrentPlan ? palette.accentText : .clear, lineWidth: 1.5)
                        }
                        .accessibilityElement(children: .contain)
                        .accessibilityAddTraits(isCurrentPlan ? .isSelected : [])
                    }
                }
            }
        }
    }

    private func planMarker(firstTerm: Bool) -> some View {
        Label(text(firstTerm ? "ProSubscriptions_MarketChosen" : "ProSubscriptions_CurrentPlan"),
              systemImage: firstTerm ? "doc.text" : "checkmark.circle.fill")
            .font(PPBrandFont.medium(14, relativeTo: .subheadline)).foregroundStyle(palette.accentText)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func selectedProfileWarnings(_ record: PPProviderOwnedSubscription) -> some View {
        // Extra owner-visible documents/restrictions come only from the exact
        // canonical profile observed by the existing manager, never another type.
        if lifecycleState?.uid == boundUID,
           let profile = lifecycleState?.profilesByType.values.first(where: { $0.profileID == record.profile.profileID }) {
            if !profile.expiringDocuments(withinDays: 30).isEmpty {
                notice("ProSubscriptions_DocumentsExpiring", symbol: "doc.badge.clock")
            }
            if profile.isRestricted() { notice("ProSubscriptions_Restricted", symbol: "hand.raised") }
            if profile.areNewOrdersBlocked() { notice("ProSubscription_OrdersBlocked", symbol: "shippingbox") }
            if profile.arePayoutsBlocked() { notice("ProSubscription_PayoutsHeld", symbol: "lock") }
        }
    }

    @ViewBuilder private func requestState(_ record: PPProviderOwnedSubscription) -> some View {
        if let requestStatus = record.subscriptionRequest["status"] as? String,
           ["pending", "approved", "rejected"].contains(requestStatus) {
            VStack(alignment: .leading, spacing: 8) {
                Label(text("ProSubscriptions_RequestStatus_" + requestStatus), systemImage: "doc.text.magnifyingglass")
                    .font(PPBrandFont.bold(18, relativeTo: .headline))
                if let action = record.subscriptionRequest["action"] as? String {
                    let initial = isOwnedMarketplace(record) &&
                        (record.subscriptionRequest["commandAction"] as? String == "create" || needsFirstTerm(record))
                    Text(initial ? text("ProSubscriptions_MarketFirst") : requestTitle(action))
                        .font(PPBrandFont.medium(15, relativeTo: .body))
                }
                if requestStatus == "rejected" { resubmit(record) }
                if requestStatus == "pending" {
                    Text(text(isOwnedMarketplace(record) ? "ProSubscriptions_MarketPending" : "ProSubscriptions_ReviewRequired"))
                        .font(PPBrandFont.regular(15, relativeTo: .body))
                }
            }
            .foregroundStyle(palette.secondary).padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 20))
        }
    }


    private func format(_ key: String) -> String { PPFinanceFormat.label(key) }

    private func featureLines(_ raw: Any?) -> [String] {
        let items = raw as? [[String: Any]] ?? []
        return items.filter { $0["enabled"] as? Bool != false }
            .sorted { ($0["sortOrder"] as? Int ?? 0) < ($1["sortOrder"] as? Int ?? 0) }
            .compactMap { item in
                let name = PPFinanceFormat.localized(item["title"])
                guard !name.isEmpty else { return nil }
                let limit: String
                if let n = item["limitValue"] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() {
                    limit = n.stringValue
                } else { limit = item["limitValue"] as? String ?? "" }
                return [name, limit].filter { !$0.isEmpty }.joined(separator: " · ")
            }
    }

    private func requestTitle(_ action: String) -> String {
        switch action {
        case "cancel": return format("cancel")
        case "renew": return text("ProSubscriptions_RequestRenewal")
        default: return text("ProSubscriptions_RequestPlan")
        }
    }

    @ViewBuilder private func expiry(_ record: PPProviderOwnedSubscription) -> some View {
        if let expiry = record.profile.subscriptionExpiresAt(), record.subscriptionStatus == "active" {
            let days = max(0, Int(ceil(expiry.timeIntervalSinceNow / 86400)))
            if days <= 14 {
                let tint = days <= 3 ? Color(uiColor: .systemRed) : Color(uiColor: .systemOrange)
                HStack(spacing: 14) {
                    ZStack {
                        Circle().stroke(tint.opacity(0.16), lineWidth: 4)
                        Circle().trim(from: 0, to: CGFloat(days) / 14)
                            .stroke(tint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Text(days.formatted()).font(PPBrandFont.bold(16, relativeTo: .body))
                    }.frame(width: 60, height: 60).accessibilityHidden(true)
                    Text(String(format: format("remaining"), days)).font(PPBrandFont.bold(18, relativeTo: .headline))
                }
            }
        }
    }

    private func commissionSchedule(_ record: PPProviderOwnedSubscription) -> some View {
        let rules = PPPartnerCommissionSchedule(record.commissionRules as NSDictionary)
        let snapshot = record.profile.subscription["planSnapshot"] as? [String: Any]
        return VStack(alignment: .leading, spacing: 12) {
            Text(text("PartnerTerms_commission"))
                .font(PPBrandFont.bold(21, relativeTo: .title3)).accessibilityAddTraits(.isHeader)
            fact("PartnerTerms_planRate", value: PPFinanceFormat.rate(snapshot?["platformCommissionRate"]))
            if let rules {
                let partner = rules.partnerBps.map { PPFinanceFormat.rate(Double($0) / 100) }
                fact("PartnerTerms_partnerRate", value: partner ?? text("PartnerTerms_usePlan"))
                commissionItems("PartnerTerms_products", entries: rules.products)
                commissionItems("PartnerTerms_services", entries: rules.services)
                Text(text("PartnerTerms_priority"))
                    .font(PPBrandFont.regular(15, relativeTo: .body)).foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if rules.version > 0 {
                    fact("PartnerTerms_revision", value: String(rules.version), forceLTR: true)
                }
            } else {
                notice("PartnerTerms_missing", symbol: "exclamationmark.circle")
            }
        }
        .padding(18)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 20))
        .accessibilityIdentifier("pro.subscription.commission")
        .privacySensitive()
    }

    @ViewBuilder private func commissionItems(_ key: String, entries: [PPPartnerCommissionSchedule.Entry]) -> some View {
        if !entries.isEmpty {
            DisclosureGroup(text(key)) {
                ForEach(entries) { row in
                    let layout = sizeCategory.isAccessibilityCategory
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
                        : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
                    layout {
                        Text(verbatim: row.id)
                            .font(PPBrandFont.medium(16, relativeTo: .body))
                            .environment(\.layoutDirection, .leftToRight)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(PPFinanceFormat.rate(Double(row.basisPoints) / 100))
                            .font(PPBrandFont.bold(17, relativeTo: .body)).layoutPriority(1)
                    }
                    .padding(.vertical, 8)
                    .accessibilityElement(children: .combine)
                }
            }
            .font(PPBrandFont.bold(16, relativeTo: .body))
            .frame(minHeight: 44)
        }
    }

    @ViewBuilder private func agreement(_ record: PPProviderOwnedSubscription) -> some View {
        let snapshot = record.profile.subscription["planSnapshot"] as? [String: Any] ?? [:]
        let included = featureLines(snapshot["localizedFeatures"])
        if !included.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(text("PartnerTerms_included")).font(PPBrandFont.bold(21, relativeTo: .title3))
                    .accessibilityAddTraits(.isHeader)
                ForEach(included.indices, id: \.self) { index in
                    Label(included[index], systemImage: "checkmark").font(PPBrandFont.medium(16, relativeTo: .body))
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        if !record.billingInvoices.isEmpty || !record.subscriptionHistory.isEmpty {
            DisclosureGroup(format("history")) {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(record.billingInvoices.indices, id: \.self) { index in
                        let invoice = record.billingInvoices[index]
                        Divider()
                        Text(PPFinanceFormat.localized(invoice["planName"])).font(PPBrandFont.bold(18, relativeTo: .headline))
                        Text(PPFinanceFormat.money(invoice["collectedAmount"], invoice["currency"] as? String ?? ""))
                        Text(PPFinanceFormat.date(invoice["createdAt"]))
                        if let ref = invoice["paymentReference"] as? String { Text(verbatim: ref).privacySensitive() }
                    }
                    ForEach(record.subscriptionHistory.indices, id: \.self) { index in
                        let item = record.subscriptionHistory[index]
                        Divider()
                        Text(PPFinanceFormat.localized(item["planName"]))
                        Text(PPFinanceFormat.date(item["periodStartedAt"] ?? item["createdAt"]) + " – " +
                            PPFinanceFormat.date(item["expiresAt"])).foregroundStyle(palette.secondary)
                    }
                }.padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(PPBrandFont.medium(17, relativeTo: .body))
            .padding(18).background(palette.surface, in: RoundedRectangle(cornerRadius: 20))
        }
    }

    private func comparison(_ plan: PPSubscriptionPlanOption) -> some View {
        NavigationStack {
            ScrollView {
                if let current = selectedRecord {
                    let firstTerm = needsFirstTerm(current)
                    let snapshot = current.profile.subscription["planSnapshot"] as? [String: Any] ?? [:]
                    let rate = snapshot["platformCommissionRate"] as? NSNumber
                    let layout = sizeCategory.isAccessibilityCategory ? AnyLayout(VStackLayout(alignment: .leading, spacing: 20)) :
                        AnyLayout(HStackLayout(alignment: .top, spacing: 14))
                    VStack(alignment: .leading, spacing: 20) {
                        layout {
                            if !firstTerm {
                                column(format("current"), title(current), current.currentPriceLine, rate?.doubleValue,
                                       featureLines(snapshot["localizedFeatures"]))
                            }
                            column(format("proposed"), plan.title, plan.priceLine, plan.rate, plan.features)
                        }
                        commissionSchedule(current)
                        notice(firstTerm ? "ProSubscriptions_MarketFirstHint" : "ProSubscriptions_ReviewRequired",
                               symbol: "checkmark.shield")
                        Button {
                            selectedComparison = plan
                            comparing = nil
                        } label: {
                            Text(text(firstTerm ? "ProSubscriptions_RequestThisPlan" : "ProSubscriptions_RequestPlan"))
                                .frame(maxWidth: .infinity, minHeight: 52)
                                .foregroundStyle(Color.white)
                                .background(palette.accentStrong, in: RoundedRectangle(cornerRadius: 16))
                        }.buttonStyle(PPProHomeControlStyle())
                            .disabled(isRefreshing || isSubmitting || !requestAllowed(current) ||
                                      !current.requestActions.contains("change_plan") ||
                                      (isOwnedMarketplace(current) && plan.id == current.profile.planID &&
                                       ["active", "paused"].contains(current.subscriptionStatus)))
                    }.padding(20)
                }
            }
            .background(palette.canvas).foregroundStyle(palette.text)
            .navigationTitle(selectedRecord.map { needsFirstTerm($0) } == true
                             ? text("ProSubscriptions_MarketReviewPlan") : format("compare"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(text("Close")) { comparing = nil } }
        }.environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
    }
    private func column(_ caption: String, _ name: String, _ price: String, _ commission: Double?, _ features: [String]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(caption).foregroundStyle(palette.secondary)
            Text(name).font(PPBrandFont.bold(21, relativeTo: .headline))
            Text(price).font(PPBrandFont.medium(17, relativeTo: .body))
            Divider()
            Text(text("PartnerTerms_planRate")).foregroundStyle(palette.secondary)
            Text(PPFinanceFormat.rate(commission)).font(PPBrandFont.bold(19, relativeTo: .headline))
            ForEach(features.indices, id: \.self) { index in Label(features[index], systemImage: "checkmark") }
        }
        .font(PPBrandFont.regular(15, relativeTo: .body))
        .fixedSize(horizontal: false, vertical: true).padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 18))
    }

    private func finishComparison() {
        guard let plan = selectedComparison, let current = selectedRecord else { return }
        selectedComparison = nil
        guard requestAllowed(current), current.requestActions.contains("change_plan"),
              !(isOwnedMarketplace(current) && plan.id == current.profile.planID &&
                ["active", "paused"].contains(current.subscriptionStatus)),
              availablePlans.contains(where: { $0.id == plan.id && $0.planHash == plan.planHash }) else {
            onMessage(text("ProSubscriptions_RequestNotAcceptedTitle"), text("ProSubscriptions_RequestNotAcceptedBody"))
            return
        }
        prepareRequest(current, action: "change_plan", plan: plan)
    }

    @ViewBuilder private func resubmit(_ record: PPProviderOwnedSubscription) -> some View {
        let request = record.subscriptionRequest
        if let publicNote = request["partnerMessage"] as? String, !publicNote.isEmpty {
            Text(verbatim: publicNote).foregroundStyle(palette.text)
        }
        if requestAllowed(record), let kind = request["action"] as? String, record.requestActions.contains(kind) {
            if kind == "change_plan" {
                if let plan = availablePlans.first(where: { $0.id == request["planId"] as? String }) {
                    action("PartnerFinance_resubmit", symbol: "pencil") { comparing = plan }
                }
            } else {
                action("PartnerFinance_resubmit", symbol: "pencil") { prepareRequest(record, action: kind, plan: nil) }
            }
        }
    }

    private func fact(_ key: String, value: String, forceLTR: Bool = false) -> some View {
        Group {
            if sizeCategory.isAccessibilityCategory {
                VStack(alignment: .leading, spacing: 5) {
                    factLabel(key); factValue(value).environment(\.layoutDirection, forceLTR ? .leftToRight : layoutDirection)
                }
            } else {
                HStack(alignment: .top, spacing: 16) {
                    factLabel(key); Spacer(minLength: 8)
                    factValue(value).environment(\.layoutDirection, forceLTR ? .leftToRight : layoutDirection)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
    private func factLabel(_ key: String) -> some View {
        Text(text(key)).font(PPBrandFont.regular(15, relativeTo: .body)).foregroundStyle(palette.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
    private func factValue(_ value: String) -> some View {
        Text(value).font(PPBrandFont.bold(16, relativeTo: .body)).fixedSize(horizontal: false, vertical: true)
    }
    private func notice(_ key: String, symbol: String) -> some View {
        Label(text(key), systemImage: symbol).font(PPBrandFont.regular(16, relativeTo: .body))
            .foregroundStyle(palette.secondary).fixedSize(horizontal: false, vertical: true)
    }
    private func action(_ key: String, symbol: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Label(text(key), systemImage: symbol).font(PPBrandFont.bold(16, relativeTo: .headline))
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(Rectangle())
        }
        .foregroundStyle(palette.accentText).buttonStyle(PPProHomeControlStyle())
        .disabled(isSubmitting || isRefreshing)
    }
    private func recovery(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Image(systemName: "exclamationmark.circle").font(.system(size: 28)).foregroundStyle(palette.accentText)
            Text(message).font(PPBrandFont.regular(18, relativeTo: .body)).fixedSize(horizontal: false, vertical: true)
            action("TryAgain", symbol: "arrow.clockwise") { reloadData() }
        }
        .padding(24).frame(maxWidth: 600, alignment: .leading)
    }

    private func startObserving() {
        stopObserving()
        // Rebinding cannot retain an in-flight mutation UI from another auth
        // session. Its server outcome is reconciled by the owned read instead.
        isSubmitting = false
        requestIntent = nil
        reviewedPayload = nil
        requestNotes = ""
        submissionError = nil
        pendingMessage = nil
        boundUID = PPDeliveryCompanyService.currentAccountUID()
        records = []; selectedRecord = nil; availablePlans = []; lifecycleState = nil
        isLoading = true; errorMessage = nil
        let generation = observationGeneration
        let uid = boundUID
        let registration = PPProviderApplicationManager.shared().observeProviderState(forCurrentUser: { state, _ in
            guard generation == observationGeneration, uid == PPDeliveryCompanyService.currentAccountUID() else { return }
            guard state?.uid == uid, state?.initialDataAuthoritative == true, state?.isBlocked == false else {
                lifecycleState = nil
                if state?.isBlocked == true {
                    stopObserving()
                    records = []; selectedRecord = nil; availablePlans = []
                    finance = nil; comparing = nil; requestIntent = nil; reviewedPayload = nil
                    isLoading = false; isSubmitting = false
                    errorMessage = text("ProSubscriptions_AccessDeniedMessage")
                }
                return
            }
            lifecycleState = state
            guard errorMessage == nil else { return }
            reloadData()
        })
        cancelObservation = { registration.remove() }
        reloadData()
    }
    private func stopObserving() {
        observationGeneration = UUID(); requestGeneration = UUID()
        submissionGeneration = UUID()
        cancelObservation?(); cancelObservation = nil
        isRefreshing = false
        refreshQueued = false
    }
    private func drainQueuedRefresh() {
        if errorMessage != nil { refreshQueued = false; return }
        guard errorMessage == nil, refreshQueued, !isRefreshing, !isSubmitting else { return }
        refreshQueued = false
        reloadData()
    }
    private func reloadData(completion: (() -> Void)? = nil) {
        guard !isRefreshing, !isSubmitting else { refreshQueued = true; completion?(); return }
        refreshQueued = false
        let uid = boundUID
        guard !uid.isEmpty, uid == PPDeliveryCompanyService.currentAccountUID() else {
            records = []; selectedRecord = nil; isLoading = false
            errorMessage = text("ProSubscriptions_AccountChanged"); completion?(); return
        }
        isRefreshing = true
        requestGeneration = UUID()
        let generation = requestGeneration
        if let profileID = selectedProfileID {
            PPProviderApplicationManager.shared().fetchSubscriptionOptions(forProfileID: profileID) { record, plans, error in
                defer { completion?() }
                guard generation == requestGeneration, uid == boundUID, uid == PPDeliveryCompanyService.currentAccountUID() else { return }
                isLoading = false; isRefreshing = false
                defer { drainQueuedRefresh() }
                guard let record, record.userID == uid, record.profile.profileID == profileID, error == nil else {
                    selectedRecord = nil; availablePlans = []
                    errorMessage = error.map { PPProviderApplicationManager.subscriptionReadErrorMessage($0 as NSError) }
                        ?? text("ProSubscriptions_Unavailable")
                    return
                }
                selectedRecord = record
                if opensAccounting && !presentedInitial {
                    presentedInitial = true
                    finance = PPFinanceRoute(id: profileID, order: accountingOrderID, payouts: showsPayoutsFirst)
                }
                availablePlans = (plans ?? []).map { plan in
                    PPSubscriptionPlanOption(id: plan.planID, title: plan.localizedName(), subtitle: plan.localizedDescriptionText(),
                        priceLine: plan.localizedPriceLine(), planHash: plan.subscriptionPlanHash,
                        isPercentagePricing: plan.costType == .percentage, recommended: plan.recommended,
                        rate: plan.subscriptionCommission?.doubleValue, features: featureLines(plan.subscriptionFeatures))
                }
                errorMessage = nil
            }
        } else {
            PPProviderApplicationManager.shared().fetchOwnedSubscriptions { subscriptions, error in
                defer { completion?() }
                guard generation == requestGeneration, uid == boundUID, uid == PPDeliveryCompanyService.currentAccountUID() else { return }
                isLoading = false; isRefreshing = false
                defer { drainQueuedRefresh() }
                let filtered = (subscriptions ?? []).filter { $0.userID == uid }
                records = filtered.sorted { a, b in
                    let aActive = a.subscriptionStatus == "active" || a.operationalStatus == "active"
                    let bActive = b.subscriptionStatus == "active" || b.operationalStatus == "active"
                    if aActive != bActive { return aActive && !bActive }
                    return (a.profile.subscriptionExpiresAt() ?? Date.distantPast) > (b.profile.subscriptionExpiresAt() ?? Date.distantPast)
                }
                errorMessage = error.map { PPProviderApplicationManager.subscriptionReadErrorMessage($0 as NSError) }
            }
        }
    }

    private func prepareRequest(_ record: PPProviderOwnedSubscription, action: String, plan: PPSubscriptionPlanOption?) {
        guard record.userID == boundUID, boundUID == PPDeliveryCompanyService.currentAccountUID(),
              selectedRecord === record, !isRefreshing, !isSubmitting, requestIntent == nil,
              record.profile.profileID == selectedProfileID, record.requestActions.contains(action),
              requestAllowed(record) else { return }
        requestNotes = ""; submissionError = nil; reviewedPayload = nil
        submissionGeneration = UUID()
        requestIntent = PPSubscriptionRequestIntent(profileID: record.profile.profileID, action: action,
            planID: plan?.id ?? "", planHash: plan?.planHash ?? "", version: record.version,
            title: providerTitle(record), planTitle: plan?.title ?? title(record),
            priceLine: plan?.priceLine ?? record.currentPriceLine,
            agreementVersion: PPPartnerCommissionSchedule(record.commissionRules as NSDictionary)?.version,
            firstMarketplaceTerm: needsFirstTerm(record) && action == "change_plan")
    }
    private func requestComposer(_ intent: PPSubscriptionRequestIntent) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(intent.firstMarketplaceTerm ? text("ProSubscriptions_MarketFirst") : requestTitle(intent.action))
                        .font(PPBrandFont.bold(28, relativeTo: .title2)).accessibilityAddTraits(.isHeader)
                    Text(intent.title).font(PPBrandFont.medium(16, relativeTo: .subheadline)).foregroundStyle(palette.secondary)
                    Text(intent.planTitle).font(PPBrandFont.bold(23, relativeTo: .title3))
                    if !intent.priceLine.isEmpty {
                        Text(intent.priceLine).font(PPBrandFont.medium(18, relativeTo: .body))
                    }
                    if reviewedPayload == nil && !currentIntent(intent) {
                        notice("PartnerTerms_changed", symbol: "arrow.clockwise")
                    }
                    notice(intent.firstMarketplaceTerm ? "ProSubscriptions_MarketFirstHint" : "ProSubscriptions_ReviewRequired",
                           symbol: "checkmark.shield")
                    Text(intent.action == "cancel" ? format("reason") : text("ProSubscriptions_Notes")).font(PPBrandFont.bold(16, relativeTo: .headline))
                    TextEditor(text: $requestNotes)
                        .font(PPBrandFont.regular(17, relativeTo: .body)).frame(minHeight: 120)
                        .padding(10).background(palette.surface, in: RoundedRectangle(cornerRadius: 16))
                        .accessibilityLabel(intent.action == "cancel" ? format("reason") : text("ProSubscriptions_Notes"))
                        .disabled(isSubmitting || reviewedPayload != nil)
                        .onChange(of: requestNotes) { _, _ in
                            while requestNotes.utf16.count > 500 { requestNotes.removeLast() }
                        }
                    Text(String(format: text("ProSubscriptions_NotesCount"), requestNotes.utf16.count))
                        .font(PPBrandFont.regular(13, relativeTo: .caption)).foregroundStyle(palette.secondary)
                    if let submissionError {
                        Label(submissionError, systemImage: "exclamationmark.circle")
                            .font(PPBrandFont.medium(16, relativeTo: .body)).fixedSize(horizontal: false, vertical: true)
                    }
                }.padding(24)
            }
            VStack(spacing: 8) {
                Button { submit(intent) } label: {
                    HStack {
                        if isSubmitting { ProgressView() }
                        Text(text(reviewedPayload == nil ? "ProSubscriptions_SubmitRequest" : "ProSubscriptions_RetrySameRequest"))
                            .font(PPBrandFont.bold(18, relativeTo: .headline))
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 16))
                }.disabled(isSubmitting || isRefreshing || (reviewedPayload == nil && !currentIntent(intent)) ||
                    (intent.action == "cancel" &&
                    requestNotes.trimmingCharacters(in: .whitespacesAndNewlines).count < 3))
                .accessibilityIdentifier("pro.subscription.request.submit")
                Button(text("Cancel")) { requestIntent = nil }.frame(minHeight: 44).disabled(isSubmitting)
            }.foregroundStyle(palette.accentText).padding(20)
        }
        .background(palette.canvas).foregroundStyle(palette.text)
        .environment(\.layoutDirection, Language.isRTL() ? .rightToLeft : .leftToRight)
        .interactiveDismissDisabled(isSubmitting)
    }
    private func currentIntent(_ intent: PPSubscriptionRequestIntent) -> Bool {
        guard let current = selectedRecord, current.userID == boundUID, current.profile.profileID == intent.profileID,
              current.version == intent.version, current.requestActions.contains(intent.action), requestAllowed(current),
              errorMessage == nil else { return false }
        if intent.action == "cancel" { return true }
        guard let rules = PPPartnerCommissionSchedule(current.commissionRules as NSDictionary),
              rules.version == intent.agreementVersion else { return false }
        return intent.action == "renew" ||
            availablePlans.contains(where: { $0.id == intent.planID && $0.planHash == intent.planHash })
    }

    private func submit(_ intent: PPSubscriptionRequestIntent) {
        guard !isSubmitting, boundUID == PPDeliveryCompanyService.currentAccountUID(), intent.profileID == selectedProfileID else { return }
        let uid = boundUID
        let generation = submissionGeneration
        if reviewedPayload == nil {
            guard !isRefreshing, currentIntent(intent) else { return }
            let notes = requestNotes.trimmingCharacters(in: .whitespacesAndNewlines)
            guard notes.utf16.count <= 500, intent.action != "cancel" || notes.count >= 3 else { return }
            var payload: [String: Any] = ["profileId": intent.profileID, "action": intent.action,
                "expectedVersion": intent.version, "idempotencyKey": intent.id, "notes": notes]
            if intent.action != "cancel" {
                guard let version = intent.agreementVersion else { return }
                payload["expectedCommissionVersion"] = version
            }
            if intent.action == "change_plan" {
                payload["planId"] = intent.planID
                payload["expectedPlanHash"] = intent.planHash
            }
            reviewedPayload = payload
        }
        guard let payload = reviewedPayload else { return }
        isSubmitting = true; submissionError = nil
        PPProviderApplicationManager.shared().submitSubscriptionRequest(payload) { result, error in
            guard generation == submissionGeneration, uid == boundUID, uid == PPDeliveryCompanyService.currentAccountUID() else { return }
            isSubmitting = false
            if let error, PPProviderApplicationManager.isDefinitiveSubscriptionRequestError(error as NSError) {
                pendingMessage = (text("ProSubscriptions_RequestNotAcceptedTitle"), text("ProSubscriptions_RequestNotAcceptedBody"))
                requestIntent = nil; reviewedPayload = nil
                reloadData()
                return
            }
            guard error == nil, result?["ok"] as? Bool == true else {
                submissionError = text("ProSubscriptions_RequestFailed"); drainQueuedRefresh(); return
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            pendingMessage = (text("ProSubscriptions_RequestSentTitle"), text("ProSubscriptions_RequestSentBody"))
            requestIntent = nil; reviewedPayload = nil
            reloadData()
        }
    }
    private func showPendingMessage() {
        guard let message = pendingMessage, boundUID == PPDeliveryCompanyService.currentAccountUID() else { return }
        pendingMessage = nil
        onMessage(message.title, message.body)
    }
}

// Existing Objective-C entry point is retained. UIKit owns every profile push.
@objc(PPProviderSubscriptionStudioHostingController)
public final class PPProviderSubscriptionStudioHostingController: UIViewController {
    @objc public var selectedSubscriptionProfileID: String?
    @objc public var accountingOrderID: String?
    @objc public var opensAccounting = false
    @objc public var showsPayoutsFirst = false
    @objc public var workforceOnly = false
    @objc public var onSelectSubscription: ((String) -> Void)?
    @objc public var onApplications: ((Bool) -> Void)?
    @objc public var onMarketplaceSetup: ((String) -> Void)?
    @objc public var onMessage: ((String, String) -> Void)?
    private var onCloseHandler: (() -> Void)?
    private var onUpgradePlanHandler: ((PPProviderType) -> Void)?

    @objc public init(onUpgradePlan: ((PPProviderType) -> Void)? = nil, onClose: (() -> Void)? = nil) {
        onUpgradePlanHandler = onUpgradePlan
        onCloseHandler = onClose
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    public override func viewDidLoad() {
        super.viewDidLoad()
        PPBrandFont.registerIfNeeded()
        view.backgroundColor = UIColor.ppBackground
        let studio = PPProviderSubscriptionStudioView(selectedProfileID: selectedSubscriptionProfileID, workforceOnly: workforceOnly,
            onSelect: { [weak self] in self?.onSelectSubscription?($0) },
            onApplications: { [weak self] in self?.onApplications?($0) },
            onMessage: { [weak self] in self?.onMessage?($0, $1) },
            onClose: { [weak self] in self?.onCloseHandler?() },
            opensAccounting: opensAccounting, accountingOrderID: accountingOrderID ?? "", showsPayoutsFirst: showsPayoutsFirst,
            onMarketplaceSetup: onMarketplaceSetup)
        let host = UIHostingController(rootView: studio)
        addChild(host); host.view.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor), host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor), host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        host.didMove(toParent: self)
    }
}
